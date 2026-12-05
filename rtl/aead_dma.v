`default_nettype none

module aead_dma #(
    parameter USE_DSP = 1,
    parameter USE_BRAM = 1
) (
    (* X_INTERFACE_PARAMETER = "ASSOCIATED_BUSIF s_axi:s_axis:m_axis, ASSOCIATED_RESET i_rst_n" *)
    input  wire         i_clk,
    input  wire         i_rst_n,

    input  wire [ 31:0] s_axi_wdata,
    input  wire [  5:0] s_axi_awaddr,
    input  wire [  5:0] s_axi_araddr,
    input  wire [  3:0] s_axi_wstrb,
    input  wire         s_axi_awvalid,
    output reg          s_axi_awready,
    input  wire         s_axi_wvalid,
    output reg          s_axi_wready,
    output reg  [  1:0] s_axi_bresp,
    output reg          s_axi_bvalid,
    input  wire         s_axi_bready,
    input  wire         s_axi_arvalid,
    output reg          s_axi_arready,
    output reg  [ 31:0] s_axi_rdata,
    output reg  [  1:0] s_axi_rresp,
    output reg          s_axi_rvalid,
    input  wire         s_axi_rready,

    input  wire [127:0] s_axis_tdata,
    input  wire [ 15:0] s_axis_tkeep,
    input  wire         s_axis_tvalid,
    output wire         s_axis_tready,
    input  wire         s_axis_tlast,

    output wire [127:0] m_axis_tdata,
    output wire [ 15:0] m_axis_tkeep,
    output wire         m_axis_tvalid,
    input  wire         m_axis_tready,
    output wire         m_axis_tlast
);

    reg [31:0] r_key [0:7];
    reg [31:0] r_nonce [0:2];
    reg [31:0] r_aad_len, r_pl_len;
    reg r_mode, r_busy, r_done, r_auth_ok, r_err_frame;
    reg r_start, r_soft_reset;
    reg r_aw_pending, r_w_pending;
    reg [5:0] r_awaddr;
    reg [31:0] r_wdata;
    reg [3:0] r_wstrb;
    wire [255:0] w_key = {r_key[7], r_key[6], r_key[5], r_key[4],
                          r_key[3], r_key[2], r_key[1], r_key[0]};
    wire [95:0] w_nonce = {r_nonce[2], r_nonce[1], r_nonce[0]};
    wire w_done, w_auth_ok, w_err_frame;
    wire w_aw_fire = s_axi_awvalid && s_axi_awready;
    wire w_w_fire = s_axi_wvalid && s_axi_wready;
    wire w_commit = !s_axi_bvalid && (r_aw_pending || w_aw_fire) &&
                    (r_w_pending || w_w_fire);
    wire [5:0] w_addr = r_aw_pending ? r_awaddr : s_axi_awaddr;
    wire [31:0] w_data = r_w_pending ? r_wdata : s_axi_wdata;
    wire [3:0] w_strb = r_w_pending ? r_wstrb : s_axi_wstrb;
    wire w_ctrl = w_commit && (w_addr == 6'h00) && w_strb[0];
    wire w_reset_cmd = w_ctrl && w_data[2];
    wire w_start_cmd = w_ctrl && w_data[0] && !w_data[2] && !r_busy;
    integer i;
    integer b;

    always @(*) begin
        s_axi_awready = !r_aw_pending && !s_axi_bvalid;
        s_axi_wready = !r_w_pending && !s_axi_bvalid;
        s_axi_arready = !s_axi_rvalid;
    end

    generate
        if (USE_DSP != 0) begin : g_dsp
            aead_engine_dsp #(.USE_BRAM (USE_BRAM)) u_engine (
                .i_clk (i_clk), .i_rst_n (i_rst_n && !r_soft_reset),
                .i_key (w_key), .i_nonce (w_nonce),
                .i_aad_len (r_aad_len), .i_pl_len (r_pl_len),
                .i_mode (r_mode), .i_start (r_start), .o_busy (),
                .o_done_pulse (w_done), .o_auth_ok (w_auth_ok), .o_err_frame (w_err_frame),
                .s_axis_tdata (s_axis_tdata), .s_axis_tkeep (s_axis_tkeep),
                .s_axis_tvalid (s_axis_tvalid), .s_axis_tready (s_axis_tready),
                .s_axis_tlast (s_axis_tlast), .m_axis_tdata (m_axis_tdata),
                .m_axis_tkeep (m_axis_tkeep), .m_axis_tvalid (m_axis_tvalid),
                .m_axis_tready (m_axis_tready), .m_axis_tlast (m_axis_tlast)
            );
        end
        else begin : g_nodsp
            aead_engine_nodsp #(.USE_BRAM (USE_BRAM)) u_engine (
                .i_clk (i_clk), .i_rst_n (i_rst_n && !r_soft_reset),
                .i_key (w_key), .i_nonce (w_nonce),
                .i_aad_len (r_aad_len), .i_pl_len (r_pl_len),
                .i_mode (r_mode), .i_start (r_start), .o_busy (),
                .o_done_pulse (w_done), .o_auth_ok (w_auth_ok), .o_err_frame (w_err_frame),
                .s_axis_tdata (s_axis_tdata), .s_axis_tkeep (s_axis_tkeep),
                .s_axis_tvalid (s_axis_tvalid), .s_axis_tready (s_axis_tready),
                .s_axis_tlast (s_axis_tlast), .m_axis_tdata (m_axis_tdata),
                .m_axis_tkeep (m_axis_tkeep), .m_axis_tvalid (m_axis_tvalid),
                .m_axis_tready (m_axis_tready), .m_axis_tlast (m_axis_tlast)
            );
        end
    endgenerate

    always @(posedge i_clk) begin
        if (!i_rst_n) begin
            r_aad_len <= 0; r_pl_len <= 0;
            r_mode <= 0; r_busy <= 0; r_done <= 0; r_auth_ok <= 0; r_err_frame <= 0;
            r_start <= 0; r_soft_reset <= 0;
            r_aw_pending <= 0; r_w_pending <= 0;
            r_awaddr <= 0; r_wdata <= 0; r_wstrb <= 0;
            s_axi_bvalid <= 0; s_axi_bresp <= 0;
            s_axi_rvalid <= 0; s_axi_rresp <= 0; s_axi_rdata <= 0;
            for (i = 0; i < 8; i = i + 1) begin
                r_key[i] <= 0;
            end
            for (i = 0; i < 3; i = i + 1) begin
                r_nonce[i] <= 0;
            end
        end
        else begin
            r_start <= 0;
            r_soft_reset <= 0;
            if (w_aw_fire) begin
                r_awaddr <= s_axi_awaddr;
                r_aw_pending <= 1;
            end
            if (w_w_fire) begin
                r_wdata <= s_axi_wdata;
                r_wstrb <= s_axi_wstrb;
                r_w_pending <= 1;
            end
            if (s_axi_bvalid && s_axi_bready) begin
                s_axi_bvalid <= 0;
            end
            if (w_commit) begin
                r_aw_pending <= 0;
                r_w_pending <= 0;
                s_axi_bvalid <= 1;
                s_axi_bresp <= 0;
                if (w_ctrl && !r_busy) begin
                    r_mode <= w_data[1];
                end
                if (!r_busy) begin
                    for (b = 0; b < 4; b = b + 1) begin
                        if (w_strb[b]) begin
                            if (w_addr == 6'h08) begin
                                r_aad_len[b*8 +: 8] <= w_data[b*8 +: 8];
                            end
                            if (w_addr == 6'h0c) begin
                                r_pl_len[b*8 +: 8] <= w_data[b*8 +: 8];
                            end
                            for (i = 0; i < 8; i = i + 1) begin
                                if (w_addr == 6'h10 + i*4) begin
                                    r_key[i][b*8 +: 8] <= w_data[b*8 +: 8];
                                end
                            end
                            for (i = 0; i < 3; i = i + 1) begin
                                if (w_addr == 6'h30 + i*4) begin
                                    r_nonce[i][b*8 +: 8] <= w_data[b*8 +: 8];
                                end
                            end
                        end
                    end
                end
            end
            if (w_done && r_busy) begin
                r_busy <= 0; r_done <= 1;
                r_auth_ok <= w_auth_ok; r_err_frame <= w_err_frame;
            end
            if (w_start_cmd) begin
                r_start <= 1; r_busy <= 1; r_done <= 0;
                r_auth_ok <= 0; r_err_frame <= 0;
            end
            if (w_reset_cmd) begin
                r_soft_reset <= 1; r_busy <= 0; r_done <= 0;
                r_auth_ok <= 0; r_err_frame <= 0;
            end
            if (s_axi_rvalid && s_axi_rready) begin
                s_axi_rvalid <= 0;
            end
            if (s_axi_arvalid && s_axi_arready) begin
                s_axi_rvalid <= 1;
                s_axi_rresp <= 0;
                case (s_axi_araddr)
                    6'h00: s_axi_rdata <= {30'd0, r_mode, 1'b0};
                    6'h04: s_axi_rdata <= {28'd0, r_err_frame, r_auth_ok, r_done, r_busy};
                    6'h08: s_axi_rdata <= r_aad_len;
                    6'h0c: s_axi_rdata <= r_pl_len;
                    6'h10, 6'h14, 6'h18, 6'h1c, 6'h20, 6'h24, 6'h28, 6'h2c:
                        s_axi_rdata <= r_key[(s_axi_araddr - 6'h10) >> 2];
                    6'h30, 6'h34, 6'h38:
                        s_axi_rdata <= r_nonce[(s_axi_araddr - 6'h30) >> 2];
                    default: s_axi_rdata <= 0;
                endcase
            end
        end
    end
endmodule

`default_nettype wire
