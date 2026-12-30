// ============================================================================
// pid_ip - Bo dieu khien PID so nguyen, he so Q8.8, co gioi han tich phan
//
//   e[n] = setpoint - feedback
//   I[n] = clamp(I[n-1] + Ki*e[n], -i_lim, +i_lim)          (chong windup)
//   u[n] = sat(round(Kp*e[n] + I[n] + Kd*(e[n]-e[n-1])), out_min, out_max)
//
// - Ki, Kd la he so ROI RAC: Ki = Ki_lt*Ts, Kd = Kd_lt/Ts
// - Dung chung 1 bo nhan, FSM 6 trang thai
// - start lay mau moi ngo vao; done len 1 xung, 5 chu ky sau canh lay mau
// - start khi busy = 1 bi bo qua
// - Yeu cau: out_min <= out_max
// ============================================================================
module pid_ip (
    input  wire               clk,
    input  wire               rst_n,     // reset dong bo, tich cuc thap
    input  wire               clear,     // xoa tich phan va mau truoc
    input  wire               start,     // xung lay mau (moi Ts mot xung)

    input  wire signed [15:0] setpoint,  // so nguyen
    input  wire signed [15:0] feedback,  // so nguyen
    input  wire signed [15:0] kp,        // Q8.8 co dau
    input  wire signed [15:0] ki,        // Q8.8 co dau
    input  wire signed [15:0] kd,        // Q8.8 co dau
    input  wire        [14:0] i_lim,     // gioi han |I|, don vi cua ngo ra
    input  wire signed [15:0] out_min,
    input  wire signed [15:0] out_max,

    output reg  signed [15:0] u,
    output reg                done,
    output wire               busy,
    output reg                i_sat,     // tich phan dang bi kep
    output reg                u_sat      // ngo ra dang bi kep
);
    localparam S_IDLE = 3'd0, S_P = 3'd1, S_I = 3'd2,
               S_D    = 3'd3, S_SUM = 3'd4, S_OUT = 3'd5;
    reg [2:0] state;
    assign busy = (state != S_IDLE);

    // ---- Thanh ghi chot ngo vao ----
    reg signed [15:0] kp_r, ki_r, kd_r, omin_r, omax_r;
    reg        [14:0] ilim_r;
    reg signed [16:0] e, e_prev;         // hieu 2 so 16 bit -> 17 bit
    reg               has_prev;          // 0: mau dau tien, khau D = 0

    // ---- Bo nhan dung chung: 16 x 18 -> 34 bit, 8 bit le ----
    wire signed [17:0] de = has_prev ? (e - e_prev) : 18'sd0;
    reg  signed [15:0] mul_a;
    reg  signed [17:0] mul_b;
    always @(*) begin
        case (state)
            S_I:     begin mul_a = ki_r; mul_b = e;  end
            S_D:     begin mul_a = kd_r; mul_b = de; end
            default: begin mul_a = kp_r; mul_b = e;  end
        endcase
    end
    wire signed [33:0] prod = mul_a * mul_b;
    reg  signed [33:0] p_term, i_inc, d_term;

    // ---- Tich phan co kep: |integ| <= 32767.0 -> 16.8 = 24 bit ----
    reg  signed [23:0] integ;
    wire signed [34:0] i_next = integ + i_inc;
    wire signed [23:0] i_hi   = {1'b0, ilim_r, 8'b0};   // i_lim * 256
    wire signed [23:0] i_lo   = -i_hi;

    // ---- Tong, lam tron, bao hoa ----
    reg  signed [35:0] sum;
    wire signed [35:0] sum_rnd = sum + 36'sd128;        // +0.5
    wire signed [27:0] sum_int = sum_rnd[35:8];         // bo 8 bit le

    always @(posedge clk) begin
        if (!rst_n) begin
            state <= S_IDLE;
            {kp_r, ki_r, kd_r, omin_r, omax_r} <= 80'd0;
            ilim_r <= 15'd0;
            e <= 17'sd0;  e_prev <= 17'sd0;  has_prev <= 1'b0;
            p_term <= 34'sd0;  i_inc <= 34'sd0;  d_term <= 34'sd0;
            integ <= 24'sd0;  sum <= 36'sd0;
            u <= 16'sd0;  done <= 1'b0;  i_sat <= 1'b0;  u_sat <= 1'b0;
        end else if (clear) begin
            // Huy phep tinh dang chay, giu nguyen u
            state <= S_IDLE;
            integ <= 24'sd0;  e_prev <= 17'sd0;  has_prev <= 1'b0;
            done  <= 1'b0;    i_sat  <= 1'b0;    u_sat    <= 1'b0;
        end else begin
            done <= 1'b0;
            case (state)
                S_IDLE: if (start) begin
                    e      <= setpoint - feedback;
                    kp_r   <= kp;       ki_r   <= ki;   kd_r <= kd;
                    ilim_r <= i_lim;
                    omin_r <= out_min;  omax_r <= out_max;
                    state  <= S_P;
                end
                S_P: begin p_term <= prod;  state <= S_I; end
                S_I: begin i_inc  <= prod;  state <= S_D; end
                S_D: begin
                    d_term <= prod;
                    if      (i_next > i_hi) begin integ <= i_hi; i_sat <= 1'b1; end
                    else if (i_next < i_lo) begin integ <= i_lo; i_sat <= 1'b1; end
                    else             begin integ <= i_next[23:0]; i_sat <= 1'b0; end
                    e_prev   <= e;
                    has_prev <= 1'b1;
                    state    <= S_SUM;
                end
                S_SUM: begin sum <= p_term + integ + d_term; state <= S_OUT; end
                S_OUT: begin
                    if      (sum_int > omax_r) begin u <= omax_r; u_sat <= 1'b1; end
                    else if (sum_int < omin_r) begin u <= omin_r; u_sat <= 1'b1; end
                    else              begin u <= sum_int[15:0]; u_sat <= 1'b0; end
                    done  <= 1'b1;
                    state <= S_IDLE;
                end
                default: state <= S_IDLE;
            endcase
        end
    end
endmodule
