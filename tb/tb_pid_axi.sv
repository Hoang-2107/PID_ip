`timescale 1ns/1ps
// Kiem tra lop boc AXI4-Lite: ghi/doc thanh ghi, start/done, lech AW-W, B/R bi giu
module tb_pid_axi;
    reg clk = 0, rst_n = 0;  always #5 clk = ~clk;
    reg [5:0] awaddr = 0, araddr = 0;  reg [31:0] wdata = 0;
    reg awvalid = 0, wvalid = 0, bready = 0, arvalid = 0, rready = 0;
    wire awready, wready, bvalid, arready, rvalid;
    wire [1:0] bresp, rresp;  wire [31:0] rdata;
    pid_axi dut (.s_axi_aclk(clk), .s_axi_aresetn(rst_n),
        .s_axi_awaddr(awaddr), .s_axi_awprot(3'd0), .s_axi_awvalid(awvalid), .s_axi_awready(awready),
        .s_axi_wdata(wdata), .s_axi_wstrb(4'hf), .s_axi_wvalid(wvalid), .s_axi_wready(wready),
        .s_axi_bresp(bresp), .s_axi_bvalid(bvalid), .s_axi_bready(bready),
        .s_axi_araddr(araddr), .s_axi_arprot(3'd0), .s_axi_arvalid(arvalid), .s_axi_arready(arready),
        .s_axi_rdata(rdata), .s_axi_rresp(rresp), .s_axi_rvalid(rvalid), .s_axi_rready(rready));

    integer errors = 0, checks = 0, i, y_q8;  reg [31:0] v;
    task chk(input integer got, exp, input string msg);
        begin checks++; if (got !== exp) begin errors++; $display("FAIL %s: %0d, mong doi %0d", msg, got, exp); end end
    endtask
    // skew: 0 = cung luc, 1 = AW truoc, 2 = W truoc; hold: so chu ky giu bready/rready thap
    task wr(input [5:0] a, input [31:0] d, input integer skew, hold);
        begin
            @(negedge clk) awaddr = a; wdata = d; awvalid = (skew != 2); wvalid = (skew != 1);
            if (skew != 0) begin
                repeat (3) @(negedge clk);
                chk(awready | wready, 0, "ready som"); awvalid = 1; wvalid = 1;
            end
            #1 while (!(awready && wready)) begin @(negedge clk); #1; end
            @(negedge clk) awvalid = 0; wvalid = 0;
            repeat (hold) begin chk(bvalid, 1, "giu bvalid"); @(negedge clk); end
            bready = 1; while (!bvalid) @(negedge clk);
            @(negedge clk) bready = 0; chk(bvalid, 0, "ha bvalid");
        end
    endtask
    task rd(input [5:0] a, input integer hold);
        begin
            @(negedge clk) araddr = a; arvalid = 1;
            #1 while (!arready) begin @(negedge clk); #1; end
            @(negedge clk) arvalid = 0; v = rdata;
            repeat (hold) begin chk(rvalid, 1, "giu rvalid"); chk(rdata, v, "giu rdata"); @(negedge clk); end
            rready = 1; while (!rvalid) @(negedge clk);
            v = rdata;
            @(negedge clk) rready = 0; chk(rvalid, 0, "ha rvalid");
        end
    endtask
    task pid(input integer fb);          // giong ham pid_step() trong C
        begin
            wr(6'h08, fb, 0, 0); wr(6'h00, 1, 0, 0);
            i = 0; do begin rd(6'h00, 0); i++; end while (!v[0] && i < 20);
            chk(v[0], 1, "done"); rd(6'h24, 0);
        end
    endtask
    initial begin
        repeat (3) @(negedge clk); rst_n = 1;
        for (int a = 1; a <= 8; a++) wr(a*4, a*1000 - 5000, a % 3, a % 4);
        for (int a = 1; a <= 8; a++) begin rd(a*4, a % 4); chk(v, a*1000 - 5000, "doc lai"); end
        rd(6'h28, 0); chk(v, 0, "dia chi trong");
        wr(6'h24, 77, 0, 0); rd(6'h24, 0); chk(v, 0, "U chi doc");
        // Kp=1.5, e=+-100 -> +-150
        wr(6'h04, 100, 0, 0); wr(6'h0c, 384, 0, 0); wr(6'h10, 0, 0, 0); wr(6'h14, 0, 0, 0);
        wr(6'h18, 1000, 0, 0); wr(6'h1c, -1200, 0, 0); wr(6'h20, 1200, 0, 0);
        pid(0);   chk(v, 150, "P duong");
        rd(0, 0); chk(v, 1, "done giu nguyen");
        pid(200); chk(v, -150, "P am, mo rong dau");
        wr(0, 2, 0, 0); rd(0, 0); chk(v, 0, "clear xoa done");
        // Vong kin y het chuong trinh C
        wr(6'h04, 1000, 0, 0); wr(6'h0c, 512, 0, 0); wr(6'h10, 13, 0, 0); wr(6'h14, 128, 0, 0);
        wr(6'h18, 1050, 0, 0); y_q8 = 0;
        for (int n = 0; n <= 400; n++) begin
            pid(y_q8 >>> 8);
            if (n % 50 == 0) $display("n=%0d  y=%0d  u=%0d", n, y_q8 >>> 8, $signed(v));
            y_q8 = y_q8 + (($signed(v)*256 - y_q8) >>> 6);
        end
        $display("%0d phep kiem tra, %0d loi -> %s", checks, errors, errors ? "FAIL" : "PASS");
        $finish;
    end
endmodule
