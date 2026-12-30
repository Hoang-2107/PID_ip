`timescale 1ns/1ps
// Testbench tu kiem tra: so DUT voi mo hinh tham chieu 64 bit
module tb_pid_ip;
    reg clk = 0, rst_n = 0, clear = 0, start = 0;
    always #5 clk = ~clk;
    reg signed [15:0] sp = 0, pv = 0, kp = 0, ki = 0, kd = 0, omin = 0, omax = 0;
    reg [14:0] ilim = 0;
    wire signed [15:0] u;
    wire done, busy, i_sat, u_sat;

    pid_ip dut (.clk(clk), .rst_n(rst_n), .clear(clear), .start(start),
        .setpoint(sp), .feedback(pv), .kp(kp), .ki(ki), .kd(kd), .i_lim(ilim),
        .out_min(omin), .out_max(omax), .u(u), .done(done), .busy(busy),
        .i_sat(i_sat), .u_sat(u_sat));

    integer errors = 0, checks = 0, n, k;
    // ---- Mo hinh tham chieu ----
    longint m_i = 0, m_ep = 0, m_e, m_d, m_lim, m_s, m_u;
    bit m_first = 1, m_is, m_us;
    task model;
        begin
            m_e = longint'(sp) - longint'(pv);
            m_d = m_first ? 0 : m_e - m_ep;
            m_lim = longint'(ilim) * 256;
            m_i = m_i + longint'(ki) * m_e;
            m_is = 0;
            if (m_i >  m_lim) begin m_i =  m_lim; m_is = 1; end
            if (m_i < -m_lim) begin m_i = -m_lim; m_is = 1; end
            m_s = longint'(kp)*m_e + m_i + longint'(kd)*m_d;
            m_u = (m_s + 128) >>> 8;
            m_us = 0;
            if      (m_u > omax) begin m_u = omax; m_us = 1; end
            else if (m_u < omin) begin m_u = omin; m_us = 1; end
            m_ep = m_e; m_first = 0;
        end
    endtask
    task chk(input bit ok, input string msg);
        begin
            checks++;
            if (!ok) begin
                errors++;
                if (errors < 20) $display("FAIL t=%0t %s u=%0d mong doi=%0d", $time, msg, u, m_u);
            end
        end
    endtask
    task sample;                        // chay 1 mau va so ket qua
        begin
            model;
            @(negedge clk) start = 1;
            @(negedge clk) start = 0;
            n = 0;
            while (!done && n < 20) begin @(negedge clk); n++; end
            chk(n == 5, "do tre");
            chk(u === m_u[15:0] && i_sat === m_is && u_sat === m_us, "ket qua");
        end
    endtask
    task do_clear;
        begin
            @(negedge clk) clear = 1;
            @(negedge clk) clear = 0;
            m_i = 0; m_ep = 0; m_first = 1;
        end
    endtask
    task set(input integer a, b, c, l, lo, hi);
        begin kp = a; ki = b; kd = c; ilim = l; omin = lo; omax = hi; end
    endtask
    function signed [15:0] rnd16;
        input integer dummy;
        case ($urandom_range(7))
            0: rnd16 = 16'sh7fff;
            1: rnd16 = 16'sh8000;
            2: rnd16 = 0;
            3, 4: rnd16 = $signed($urandom_range(1024)) - 512;
            default: rnd16 = $urandom;
        endcase
    endfunction

    // ---- Vong kin: doi tuong bac 1, y += (u - y)/64 ----
    integer y_q8, peak;
    task closed_loop(input integer lim, input string name);
        begin
            do_clear;
            set(512, 13, 128, lim, -1200, 1200);    // Kp=2 Ki~0.05 Kd=0.5
            sp = 1000; y_q8 = 0; peak = 0;
            for (k = 0; k < 1500; k++) begin
                pv = y_q8 >>> 8;
                sample;
                y_q8 = y_q8 + ((u*256 - y_q8) >>> 6);
                if ((y_q8 >>> 8) > peak) peak = y_q8 >>> 8;
            end
            $display("  %s: i_lim=%0d dinh=%0d vot lo=%0d cuoi=%0d",
                     name, lim, peak, peak-1000, y_q8 >>> 8);
            chk((y_q8 >>> 8) >= 995 && (y_q8 >>> 8) <= 1005, "xac lap");
        end
    endtask

    initial begin
        $dumpfile("tb_pid_ip.vcd"); $dumpvars(0, tb_pid_ip);
        repeat (3) @(negedge clk);
        rst_n = 1;
        chk(u === 0 && !busy && !done, "reset");

        // 1. Tung khau, so tinh tay duoc
        pv = 0; sp = 100;
        set(384, 0, 0, 1000, -32768, 32767); sample; chk(u === 150, "P: 1.5*100");
        do_clear; set(0, 128, 0, 1000, -32768, 32767);
        sample; chk(u === 50, "I lan 1"); sample; chk(u === 100, "I lan 2");
        do_clear; set(0, 0, 512, 1000, -32768, 32767);
        sample; chk(u === 0, "D mau dau"); sp = 110; sample; chk(u === 20, "D: 2*10");
        // 2. Kep tich phan, roi thoat ngay khi doi dau sai so
        do_clear; set(0, 256, 0, 250, -32768, 32767); sp = 100;
        repeat (10) sample;
        chk(u === 250 && i_sat, "kep +");
        sp = -100; sample; chk(u === 150 && !i_sat, "thoat kep");
        repeat (10) sample;
        chk(u === -250 && i_sat, "kep -");
        // 3. start khi busy bi bo qua
        model;
        @(negedge clk) start = 1; repeat (3) @(negedge clk); start = 0;
        n = 0; repeat (15) begin @(negedge clk); if (done) n++; end
        chk(n == 1 && u === m_u[15:0], "start khi busy");
        // 4. clear giua chung
        @(negedge clk) start = 1; @(negedge clk) start = 0;
        do_clear; n = 0; repeat (10) begin @(negedge clk); if (done) n++; end
        chk(n == 0 && !busy, "clear giua chung"); sample;
        // 5. Ngau nhien, co gia tri bien
        for (k = 0; k < 20000; k++) begin
            sp = rnd16(0); pv = rnd16(0);
            if (k % 10 == 0) begin
                set(rnd16(0), rnd16(0), rnd16(0), $urandom, rnd16(0), rnd16(0));
                if (omin > omax) begin omin = -32768; omax = 32767; end
            end
            if ($urandom_range(49) == 0) do_clear;
            sample;
        end
        // 6. Vong kin
        $display("Vong kin (setpoint = 1000):");
        closed_loop(32767, "gan nhu khong gioi han");
        closed_loop(1050,  "co gioi han           ");

        $display("%0d phep kiem tra, %0d loi -> %s", checks, errors, errors ? "FAIL" : "PASS");
        $finish;
    end
endmodule
