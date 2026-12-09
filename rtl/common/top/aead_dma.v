`default_nettype none

//------------------------------------------------------------------------------
// File name   : aead_dma.v
// Author      : Asle307
// Project     : myCC20P1305
// Description : AEAD top for DMA: AXI4-Lite control plus AXI4-Stream data,
//               selects the DSP or no-DSP engine.
//------------------------------------------------------------------------------

module aead_dma #(
    parameter USE_DSP = 1
) (
    (* X_INTERFACE_PARAMETER = "ASSOCIATED_BUSIF s_axi:s_axis:m_axis, ASSOCIATED_RESET i_rst_n" *)
    input  wire         i_clk,
    input  wire         i_rst_n,

    input  wire [ 31:0] s_axi_wdata,
    output wire [ 31:0] s_axi_rdata,
    input  wire [  5:0] s_axi_awaddr,
    input  wire [  5:0] s_axi_araddr,
    input  wire [  3:0] s_axi_wstrb,
    output wire [  1:0] s_axi_bresp,
    output wire [  1:0] s_axi_rresp,
    input  wire         s_axi_awvalid,
    output wire         s_axi_awready,
    input  wire         s_axi_wvalid,
    output wire         s_axi_wready,
    output wire         s_axi_bvalid,
    input  wire         s_axi_bready,
    input  wire         s_axi_arvalid,
    output wire         s_axi_arready,
    output wire         s_axi_rvalid,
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

    wire [255:0] w_key;
    wire [ 95:0] w_nonce;
    wire [ 31:0] w_aad_len, w_pl_len;
    wire         w_mode, w_start, w_soft_reset;
    wire         w_done, w_auth_ok, w_err_frame;

    aead_axil_regs u_regs (
        .i_clk   (i_clk),
        .i_rst_n (i_rst_n),

        .s_axi_wdata   (s_axi_wdata),
        .s_axi_rdata   (s_axi_rdata),
        .s_axi_awaddr  (s_axi_awaddr),
        .s_axi_araddr  (s_axi_araddr),
        .s_axi_wstrb   (s_axi_wstrb),
        .s_axi_bresp   (s_axi_bresp),
        .s_axi_rresp   (s_axi_rresp),
        .s_axi_awvalid (s_axi_awvalid),
        .s_axi_awready (s_axi_awready),
        .s_axi_wvalid  (s_axi_wvalid),
        .s_axi_wready  (s_axi_wready),
        .s_axi_bvalid  (s_axi_bvalid),
        .s_axi_bready  (s_axi_bready),
        .s_axi_arvalid (s_axi_arvalid),
        .s_axi_arready (s_axi_arready),
        .s_axi_rvalid  (s_axi_rvalid),
        .s_axi_rready  (s_axi_rready),

        .o_key        (w_key),
        .o_nonce      (w_nonce),
        .o_aad_len    (w_aad_len),
        .o_pl_len     (w_pl_len),
        .o_mode       (w_mode),
        .o_start      (w_start),
        .o_soft_reset (w_soft_reset),

        .i_done_pulse (w_done),
        .i_auth_ok    (w_auth_ok),
        .i_err_frame  (w_err_frame)
    );

    generate
        if (USE_DSP != 0) begin : g_dsp
            aead_engine_dsp u_engine (
                .i_clk   (i_clk),
                .i_rst_n (i_rst_n && !w_soft_reset),

                .i_key     (w_key),
                .i_nonce   (w_nonce),
                .i_aad_len (w_aad_len),
                .i_pl_len  (w_pl_len),
                .i_mode    (w_mode),
                .i_start   (w_start),

                .o_busy       (),
                .o_done_pulse (w_done),
                .o_auth_ok    (w_auth_ok),
                .o_err_frame  (w_err_frame),

                .s_axis_tdata  (s_axis_tdata),
                .s_axis_tkeep  (s_axis_tkeep),
                .s_axis_tvalid (s_axis_tvalid),
                .s_axis_tready (s_axis_tready),
                .s_axis_tlast  (s_axis_tlast),

                .m_axis_tdata  (m_axis_tdata),
                .m_axis_tkeep  (m_axis_tkeep),
                .m_axis_tvalid (m_axis_tvalid),
                .m_axis_tready (m_axis_tready),
                .m_axis_tlast  (m_axis_tlast)
            );
        end
        else begin : g_nodsp
            aead_engine_nodsp u_engine (
                .i_clk   (i_clk),
                .i_rst_n (i_rst_n && !w_soft_reset),

                .i_key     (w_key),
                .i_nonce   (w_nonce),
                .i_aad_len (w_aad_len),
                .i_pl_len  (w_pl_len),
                .i_mode    (w_mode),
                .i_start   (w_start),

                .o_busy       (),
                .o_done_pulse (w_done),
                .o_auth_ok    (w_auth_ok),
                .o_err_frame  (w_err_frame),

                .s_axis_tdata  (s_axis_tdata),
                .s_axis_tkeep  (s_axis_tkeep),
                .s_axis_tvalid (s_axis_tvalid),
                .s_axis_tready (s_axis_tready),
                .s_axis_tlast  (s_axis_tlast),

                .m_axis_tdata  (m_axis_tdata),
                .m_axis_tkeep  (m_axis_tkeep),
                .m_axis_tvalid (m_axis_tvalid),
                .m_axis_tready (m_axis_tready),
                .m_axis_tlast  (m_axis_tlast)
            );
        end
    endgenerate

endmodule

`default_nettype wire
