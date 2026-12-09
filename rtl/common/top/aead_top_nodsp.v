`default_nettype none

//------------------------------------------------------------------------------
// File name   : aead_top_nodsp.v
// Author      : Asle307
// Project     : myCC20P1305
// Description : Top wrapper of the no-DSP variant; fixes USE_DSP to 0.
//------------------------------------------------------------------------------

module aead_top_nodsp (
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

    aead_dma #(.USE_DSP (0)) u_dma (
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
endmodule

`default_nettype wire
