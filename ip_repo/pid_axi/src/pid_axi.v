// ============================================================================
// pid_axi - Boc AXI4-Lite cho pid_ip. CPU ghi/doc nguyen tu 32 bit.
//
//   0x00 CTRL     ghi: bit0 = start, bit1 = clear
//                 doc: bit0 = done (giu den lan start/clear sau), bit1 = busy,
//                      bit2 = i_sat, bit3 = u_sat
//   0x04 SETPOINT   0x08 FEEDBACK                (so nguyen 16 bit co dau)
//   0x0C KP         0x10 KI        0x14 KD       (Q8.8)
//   0x18 I_LIM      0x1C OUT_MIN   0x20 OUT_MAX
//   0x24 U          chi doc, da mo rong dau 32 bit
// ============================================================================
module pid_axi (
    input  wire        s_axi_aclk,
    input  wire        s_axi_aresetn,
    // Kenh ghi
    input  wire [5:0]  s_axi_awaddr,
    input  wire [2:0]  s_axi_awprot,
    input  wire        s_axi_awvalid,
    output wire        s_axi_awready,
    input  wire [31:0] s_axi_wdata,
    input  wire [3:0]  s_axi_wstrb,     // khong dung: luon ghi ca tu
    input  wire        s_axi_wvalid,
    output wire        s_axi_wready,
    output wire [1:0]  s_axi_bresp,
    output reg         s_axi_bvalid,
    input  wire        s_axi_bready,
    // Kenh doc
    input  wire [5:0]  s_axi_araddr,
    input  wire [2:0]  s_axi_arprot,
    input  wire        s_axi_arvalid,
    output wire        s_axi_arready,
    output reg  [31:0] s_axi_rdata,
    output wire [1:0]  s_axi_rresp,
    output reg         s_axi_rvalid,
    input  wire        s_axi_rready
);
    wire clk = s_axi_aclk, rst_n = s_axi_aresetn;
    assign s_axi_bresp = 2'b00;         // luon OKAY
    assign s_axi_rresp = 2'b00;

    // Thanh ghi cau hinh: chi so = dia chi / 4 (dung 1..8)
    reg  [15:0] r [1:8];
    reg         start, clear, done_flag;
    wire signed [15:0] u;
    wire        done, busy, i_sat, u_sat;

    // ---- Ghi: nhan dia chi va du lieu cung luc ----
    wire       wr = s_axi_awvalid && s_axi_wvalid && !s_axi_bvalid;
    wire [3:0] wi = s_axi_awaddr[5:2];
    assign s_axi_awready = wr;
    assign s_axi_wready  = wr;

    integer k;
    always @(posedge clk) begin
        if (!rst_n) begin
            s_axi_bvalid <= 1'b0;
            start <= 1'b0;  clear <= 1'b0;  done_flag <= 1'b0;
            for (k = 1; k <= 8; k = k + 1) r[k] <= 16'd0;
        end else begin
            start <= 1'b0;                      // start, clear chi la 1 xung
            clear <= 1'b0;
            if (done) done_flag <= 1'b1;
            if (wr) begin
                s_axi_bvalid <= 1'b1;
                if (wi == 4'd0) begin
                    start <= s_axi_wdata[0];
                    clear <= s_axi_wdata[1];
                    if (s_axi_wdata[1:0] != 2'b00) done_flag <= 1'b0;
                end else if (wi <= 4'd8)
                    r[wi] <= s_axi_wdata[15:0];
            end else if (s_axi_bready)
                s_axi_bvalid <= 1'b0;
        end
    end

    // ---- Doc ----
    wire [3:0] ri = s_axi_araddr[5:2];
    assign s_axi_arready = !s_axi_rvalid;
    always @(posedge clk) begin
        if (!rst_n) begin
            s_axi_rvalid <= 1'b0;
            s_axi_rdata  <= 32'd0;
        end else if (s_axi_arvalid && s_axi_arready) begin
            s_axi_rvalid <= 1'b1;
            if      (ri == 4'd0) s_axi_rdata <= {28'd0, u_sat, i_sat, busy, done_flag};
            else if (ri <= 4'd8) s_axi_rdata <= {{16{r[ri][15]}}, r[ri]};
            else if (ri == 4'd9) s_axi_rdata <= {{16{u[15]}}, u};
            else                 s_axi_rdata <= 32'd0;
        end else if (s_axi_rready)
            s_axi_rvalid <= 1'b0;
    end

    // ---- Loi PID ----
    pid_ip core (
        .clk(clk), .rst_n(rst_n), .clear(clear), .start(start),
        .setpoint(r[1]), .feedback(r[2]),
        .kp(r[3]), .ki(r[4]), .kd(r[5]),
        .i_lim(r[6][14:0]), .out_min(r[7]), .out_max(r[8]),
        .u(u), .done(done), .busy(busy), .i_sat(i_sat), .u_sat(u_sat));
endmodule
