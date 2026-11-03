`default_nettype none

// Vivado-template-style wrapper: S00_AXI is control, M00_AXI moves DDR data.
module aead_axi4f_v1_0 #(
    // Parameters for AXI Slave Bus Interface S00_AXI.
    parameter integer C_S00_AXI_DATA_WIDTH = 32,
    parameter integer C_S00_AXI_ADDR_WIDTH = 16,
    parameter integer C_S00_AXI_ID_WIDTH   = 16,
    // Parameters for AXI Master Bus Interface M00_AXI.
    parameter integer C_M00_AXI_DATA_WIDTH = 32,
    parameter integer C_M00_AXI_ADDR_WIDTH = 40,
    parameter integer C_M00_AXI_ID_WIDTH   = 6
) (
    (* X_INTERFACE_INFO = "xilinx.com:signal:clock:1.0 s00_axi_aclk CLK",
       X_INTERFACE_PARAMETER = "XIL_INTERFACENAME s00_axi_aclk, ASSOCIATED_BUSIF S00_AXI:M00_AXI, ASSOCIATED_RESET s00_axi_aresetn" *)
    input  wire                                   s00_axi_aclk,
    (* X_INTERFACE_INFO = "xilinx.com:signal:reset:1.0 s00_axi_aresetn RST",
       X_INTERFACE_PARAMETER = "XIL_INTERFACENAME s00_axi_aresetn, POLARITY ACTIVE_LOW" *)
    input  wire                                   s00_axi_aresetn,

    // Ports of AXI Slave Bus Interface S00_AXI.
    (* X_INTERFACE_INFO = "xilinx.com:interface:aximm:1.0 S00_AXI AWADDR",
       X_INTERFACE_PARAMETER = "XIL_INTERFACENAME S00_AXI, PROTOCOL AXI4, DATA_WIDTH 32, ADDR_WIDTH 16, ID_WIDTH 16, FREQ_HZ 199998001, AWUSER_WIDTH 16, ARUSER_WIDTH 16" *)
    input  wire [C_S00_AXI_ADDR_WIDTH-1:0]        s00_axi_awaddr,
    (* X_INTERFACE_INFO = "xilinx.com:interface:aximm:1.0 S00_AXI AWID" *)
    input  wire [C_S00_AXI_ID_WIDTH-1:0]          s00_axi_awid,
    (* X_INTERFACE_INFO = "xilinx.com:interface:aximm:1.0 S00_AXI AWLEN" *)
    input  wire [7:0]                             s00_axi_awlen,
    (* X_INTERFACE_INFO = "xilinx.com:interface:aximm:1.0 S00_AXI AWSIZE" *)
    input  wire [2:0]                             s00_axi_awsize,
    (* X_INTERFACE_INFO = "xilinx.com:interface:aximm:1.0 S00_AXI AWBURST" *)
    input  wire [1:0]                             s00_axi_awburst,
    (* X_INTERFACE_INFO = "xilinx.com:interface:aximm:1.0 S00_AXI AWLOCK" *)
    input  wire                                   s00_axi_awlock,
    (* X_INTERFACE_INFO = "xilinx.com:interface:aximm:1.0 S00_AXI AWUSER" *)
    input  wire [15:0]                            s00_axi_awuser,
    (* X_INTERFACE_INFO = "xilinx.com:interface:aximm:1.0 S00_AXI AWVALID" *)
    input  wire                                   s00_axi_awvalid,
    (* X_INTERFACE_INFO = "xilinx.com:interface:aximm:1.0 S00_AXI AWREADY" *)
    output wire                                   s00_axi_awready,

    (* X_INTERFACE_INFO = "xilinx.com:interface:aximm:1.0 S00_AXI WDATA" *)
    input  wire [C_S00_AXI_DATA_WIDTH-1:0]        s00_axi_wdata,
    (* X_INTERFACE_INFO = "xilinx.com:interface:aximm:1.0 S00_AXI WSTRB" *)
    input  wire [C_S00_AXI_DATA_WIDTH/8-1:0]      s00_axi_wstrb,
    (* X_INTERFACE_INFO = "xilinx.com:interface:aximm:1.0 S00_AXI WLAST" *)
    input  wire                                   s00_axi_wlast,
    (* X_INTERFACE_INFO = "xilinx.com:interface:aximm:1.0 S00_AXI WVALID" *)
    input  wire                                   s00_axi_wvalid,
    (* X_INTERFACE_INFO = "xilinx.com:interface:aximm:1.0 S00_AXI WREADY" *)
    output wire                                   s00_axi_wready,

    (* X_INTERFACE_INFO = "xilinx.com:interface:aximm:1.0 S00_AXI BID" *)
    output wire [C_S00_AXI_ID_WIDTH-1:0]          s00_axi_bid,
    (* X_INTERFACE_INFO = "xilinx.com:interface:aximm:1.0 S00_AXI BRESP" *)
    output wire [1:0]                             s00_axi_bresp,
    (* X_INTERFACE_INFO = "xilinx.com:interface:aximm:1.0 S00_AXI BVALID" *)
    output wire                                   s00_axi_bvalid,
    (* X_INTERFACE_INFO = "xilinx.com:interface:aximm:1.0 S00_AXI BREADY" *)
    input  wire                                   s00_axi_bready,

    (* X_INTERFACE_INFO = "xilinx.com:interface:aximm:1.0 S00_AXI ARADDR" *)
    input  wire [C_S00_AXI_ADDR_WIDTH-1:0]        s00_axi_araddr,
    (* X_INTERFACE_INFO = "xilinx.com:interface:aximm:1.0 S00_AXI ARID" *)
    input  wire [C_S00_AXI_ID_WIDTH-1:0]          s00_axi_arid,
    (* X_INTERFACE_INFO = "xilinx.com:interface:aximm:1.0 S00_AXI ARLEN" *)
    input  wire [7:0]                             s00_axi_arlen,
    (* X_INTERFACE_INFO = "xilinx.com:interface:aximm:1.0 S00_AXI ARSIZE" *)
    input  wire [2:0]                             s00_axi_arsize,
    (* X_INTERFACE_INFO = "xilinx.com:interface:aximm:1.0 S00_AXI ARBURST" *)
    input  wire [1:0]                             s00_axi_arburst,
    (* X_INTERFACE_INFO = "xilinx.com:interface:aximm:1.0 S00_AXI ARLOCK" *)
    input  wire                                   s00_axi_arlock,
    (* X_INTERFACE_INFO = "xilinx.com:interface:aximm:1.0 S00_AXI ARUSER" *)
    input  wire [15:0]                            s00_axi_aruser,
    (* X_INTERFACE_INFO = "xilinx.com:interface:aximm:1.0 S00_AXI ARVALID" *)
    input  wire                                   s00_axi_arvalid,
    (* X_INTERFACE_INFO = "xilinx.com:interface:aximm:1.0 S00_AXI ARREADY" *)
    output wire                                   s00_axi_arready,

    (* X_INTERFACE_INFO = "xilinx.com:interface:aximm:1.0 S00_AXI RDATA" *)
    output wire [C_S00_AXI_DATA_WIDTH-1:0]        s00_axi_rdata,
    (* X_INTERFACE_INFO = "xilinx.com:interface:aximm:1.0 S00_AXI RID" *)
    output wire [C_S00_AXI_ID_WIDTH-1:0]          s00_axi_rid,
    (* X_INTERFACE_INFO = "xilinx.com:interface:aximm:1.0 S00_AXI RRESP" *)
    output wire [1:0]                             s00_axi_rresp,
    (* X_INTERFACE_INFO = "xilinx.com:interface:aximm:1.0 S00_AXI RLAST" *)
    output wire                                   s00_axi_rlast,
    (* X_INTERFACE_INFO = "xilinx.com:interface:aximm:1.0 S00_AXI RVALID" *)
    output wire                                   s00_axi_rvalid,
    (* X_INTERFACE_INFO = "xilinx.com:interface:aximm:1.0 S00_AXI RREADY" *)
    input  wire                                   s00_axi_rready,

    // Ports of AXI Master Bus Interface M00_AXI.
    (* X_INTERFACE_INFO = "xilinx.com:interface:aximm:1.0 M00_AXI AWADDR",
       X_INTERFACE_PARAMETER = "XIL_INTERFACENAME M00_AXI, PROTOCOL AXI4, DATA_WIDTH 32, ADDR_WIDTH 40, ID_WIDTH 6, FREQ_HZ 199998001, AWUSER_WIDTH 1, ARUSER_WIDTH 1" *)
    output wire [C_M00_AXI_ADDR_WIDTH-1:0]        m00_axi_awaddr,
    (* X_INTERFACE_INFO = "xilinx.com:interface:aximm:1.0 M00_AXI AWID" *)
    output wire [C_M00_AXI_ID_WIDTH-1:0]          m00_axi_awid,
    (* X_INTERFACE_INFO = "xilinx.com:interface:aximm:1.0 M00_AXI AWLEN" *)
    output wire [7:0]                             m00_axi_awlen,
    (* X_INTERFACE_INFO = "xilinx.com:interface:aximm:1.0 M00_AXI AWSIZE" *)
    output wire [2:0]                             m00_axi_awsize,
    (* X_INTERFACE_INFO = "xilinx.com:interface:aximm:1.0 M00_AXI AWBURST" *)
    output wire [1:0]                             m00_axi_awburst,
    (* X_INTERFACE_INFO = "xilinx.com:interface:aximm:1.0 M00_AXI AWCACHE" *)
    output wire [3:0]                             m00_axi_awcache,
    (* X_INTERFACE_INFO = "xilinx.com:interface:aximm:1.0 M00_AXI AWPROT" *)
    output wire [2:0]                             m00_axi_awprot,
    (* X_INTERFACE_INFO = "xilinx.com:interface:aximm:1.0 M00_AXI AWLOCK" *)
    output wire                                   m00_axi_awlock,
    (* X_INTERFACE_INFO = "xilinx.com:interface:aximm:1.0 M00_AXI AWUSER" *)
    output wire                                   m00_axi_awuser,
    (* X_INTERFACE_INFO = "xilinx.com:interface:aximm:1.0 M00_AXI AWVALID" *)
    output wire                                   m00_axi_awvalid,
    (* X_INTERFACE_INFO = "xilinx.com:interface:aximm:1.0 M00_AXI AWREADY" *)
    input  wire                                   m00_axi_awready,

    (* X_INTERFACE_INFO = "xilinx.com:interface:aximm:1.0 M00_AXI WDATA" *)
    output wire [C_M00_AXI_DATA_WIDTH-1:0]        m00_axi_wdata,
    (* X_INTERFACE_INFO = "xilinx.com:interface:aximm:1.0 M00_AXI WSTRB" *)
    output wire [C_M00_AXI_DATA_WIDTH/8-1:0]      m00_axi_wstrb,
    (* X_INTERFACE_INFO = "xilinx.com:interface:aximm:1.0 M00_AXI WLAST" *)
    output wire                                   m00_axi_wlast,
    (* X_INTERFACE_INFO = "xilinx.com:interface:aximm:1.0 M00_AXI WVALID" *)
    output wire                                   m00_axi_wvalid,
    (* X_INTERFACE_INFO = "xilinx.com:interface:aximm:1.0 M00_AXI WREADY" *)
    input  wire                                   m00_axi_wready,

    (* X_INTERFACE_INFO = "xilinx.com:interface:aximm:1.0 M00_AXI BID" *)
    input  wire [C_M00_AXI_ID_WIDTH-1:0]          m00_axi_bid,
    (* X_INTERFACE_INFO = "xilinx.com:interface:aximm:1.0 M00_AXI BRESP" *)
    input  wire [1:0]                             m00_axi_bresp,
    (* X_INTERFACE_INFO = "xilinx.com:interface:aximm:1.0 M00_AXI BVALID" *)
    input  wire                                   m00_axi_bvalid,
    (* X_INTERFACE_INFO = "xilinx.com:interface:aximm:1.0 M00_AXI BREADY" *)
    output wire                                   m00_axi_bready,

    (* X_INTERFACE_INFO = "xilinx.com:interface:aximm:1.0 M00_AXI ARADDR" *)
    output wire [C_M00_AXI_ADDR_WIDTH-1:0]        m00_axi_araddr,
    (* X_INTERFACE_INFO = "xilinx.com:interface:aximm:1.0 M00_AXI ARID" *)
    output wire [C_M00_AXI_ID_WIDTH-1:0]          m00_axi_arid,
    (* X_INTERFACE_INFO = "xilinx.com:interface:aximm:1.0 M00_AXI ARLEN" *)
    output wire [7:0]                             m00_axi_arlen,
    (* X_INTERFACE_INFO = "xilinx.com:interface:aximm:1.0 M00_AXI ARSIZE" *)
    output wire [2:0]                             m00_axi_arsize,
    (* X_INTERFACE_INFO = "xilinx.com:interface:aximm:1.0 M00_AXI ARBURST" *)
    output wire [1:0]                             m00_axi_arburst,
    (* X_INTERFACE_INFO = "xilinx.com:interface:aximm:1.0 M00_AXI ARCACHE" *)
    output wire [3:0]                             m00_axi_arcache,
    (* X_INTERFACE_INFO = "xilinx.com:interface:aximm:1.0 M00_AXI ARPROT" *)
    output wire [2:0]                             m00_axi_arprot,
    (* X_INTERFACE_INFO = "xilinx.com:interface:aximm:1.0 M00_AXI ARLOCK" *)
    output wire                                   m00_axi_arlock,
    (* X_INTERFACE_INFO = "xilinx.com:interface:aximm:1.0 M00_AXI ARUSER" *)
    output wire                                   m00_axi_aruser,
    (* X_INTERFACE_INFO = "xilinx.com:interface:aximm:1.0 M00_AXI ARVALID" *)
    output wire                                   m00_axi_arvalid,
    (* X_INTERFACE_INFO = "xilinx.com:interface:aximm:1.0 M00_AXI ARREADY" *)
    input  wire                                   m00_axi_arready,

    (* X_INTERFACE_INFO = "xilinx.com:interface:aximm:1.0 M00_AXI RDATA" *)
    input  wire [C_M00_AXI_DATA_WIDTH-1:0]        m00_axi_rdata,
    (* X_INTERFACE_INFO = "xilinx.com:interface:aximm:1.0 M00_AXI RID" *)
    input  wire [C_M00_AXI_ID_WIDTH-1:0]          m00_axi_rid,
    (* X_INTERFACE_INFO = "xilinx.com:interface:aximm:1.0 M00_AXI RRESP" *)
    input  wire [1:0]                             m00_axi_rresp,
    (* X_INTERFACE_INFO = "xilinx.com:interface:aximm:1.0 M00_AXI RLAST" *)
    input  wire                                   m00_axi_rlast,
    (* X_INTERFACE_INFO = "xilinx.com:interface:aximm:1.0 M00_AXI RVALID" *)
    input  wire                                   m00_axi_rvalid,
    (* X_INTERFACE_INFO = "xilinx.com:interface:aximm:1.0 M00_AXI RREADY" *)
    output wire                                   m00_axi_rready,

    (* X_INTERFACE_INFO = "xilinx.com:signal:interrupt:1.0 o_irq INTERRUPT",
       X_INTERFACE_PARAMETER = "XIL_INTERFACENAME o_irq, SENSITIVITY LEVEL_HIGH, PORT_WIDTH 1" *)
    output wire                                   o_irq
);
    aead_axi4f_core #(
        .C_S_AXI_ID_WIDTH(C_S00_AXI_ID_WIDTH),
        .C_M_AXI_ID_WIDTH(C_M00_AXI_ID_WIDTH)
    ) aead_axi4f_core_inst (
        .i_clk(s00_axi_aclk),
        .i_rst_n(s00_axi_aresetn),
        .s_axi_awaddr(s00_axi_awaddr), .s_axi_awid(s00_axi_awid),
        .s_axi_awlen(s00_axi_awlen), .s_axi_awsize(s00_axi_awsize),
        .s_axi_awburst(s00_axi_awburst), .s_axi_awlock(s00_axi_awlock),
        .s_axi_awuser(s00_axi_awuser), .s_axi_awvalid(s00_axi_awvalid),
        .s_axi_awready(s00_axi_awready),
        .s_axi_wdata(s00_axi_wdata), .s_axi_wstrb(s00_axi_wstrb),
        .s_axi_wlast(s00_axi_wlast), .s_axi_wvalid(s00_axi_wvalid),
        .s_axi_wready(s00_axi_wready), .s_axi_bid(s00_axi_bid),
        .s_axi_bresp(s00_axi_bresp), .s_axi_bvalid(s00_axi_bvalid),
        .s_axi_bready(s00_axi_bready),
        .s_axi_araddr(s00_axi_araddr), .s_axi_arid(s00_axi_arid),
        .s_axi_arlen(s00_axi_arlen), .s_axi_arsize(s00_axi_arsize),
        .s_axi_arburst(s00_axi_arburst), .s_axi_arlock(s00_axi_arlock),
        .s_axi_aruser(s00_axi_aruser), .s_axi_arvalid(s00_axi_arvalid),
        .s_axi_arready(s00_axi_arready), .s_axi_rdata(s00_axi_rdata),
        .s_axi_rid(s00_axi_rid), .s_axi_rresp(s00_axi_rresp),
        .s_axi_rlast(s00_axi_rlast), .s_axi_rvalid(s00_axi_rvalid),
        .s_axi_rready(s00_axi_rready),
        .m_axi_awaddr(m00_axi_awaddr), .m_axi_awid(m00_axi_awid),
        .m_axi_awlen(m00_axi_awlen), .m_axi_awsize(m00_axi_awsize),
        .m_axi_awburst(m00_axi_awburst), .m_axi_awcache(m00_axi_awcache),
        .m_axi_awprot(m00_axi_awprot), .m_axi_awlock(m00_axi_awlock),
        .m_axi_awuser(m00_axi_awuser), .m_axi_awvalid(m00_axi_awvalid),
        .m_axi_awready(m00_axi_awready), .m_axi_wdata(m00_axi_wdata),
        .m_axi_wstrb(m00_axi_wstrb), .m_axi_wlast(m00_axi_wlast),
        .m_axi_wvalid(m00_axi_wvalid), .m_axi_wready(m00_axi_wready),
        .m_axi_bid(m00_axi_bid), .m_axi_bresp(m00_axi_bresp),
        .m_axi_bvalid(m00_axi_bvalid), .m_axi_bready(m00_axi_bready),
        .m_axi_araddr(m00_axi_araddr), .m_axi_arid(m00_axi_arid),
        .m_axi_arlen(m00_axi_arlen), .m_axi_arsize(m00_axi_arsize),
        .m_axi_arburst(m00_axi_arburst), .m_axi_arcache(m00_axi_arcache),
        .m_axi_arprot(m00_axi_arprot), .m_axi_arlock(m00_axi_arlock),
        .m_axi_aruser(m00_axi_aruser), .m_axi_arvalid(m00_axi_arvalid),
        .m_axi_arready(m00_axi_arready), .m_axi_rdata(m00_axi_rdata),
        .m_axi_rid(m00_axi_rid), .m_axi_rresp(m00_axi_rresp),
        .m_axi_rlast(m00_axi_rlast), .m_axi_rvalid(m00_axi_rvalid),
        .m_axi_rready(m00_axi_rready), .o_irq(o_irq)
    );

endmodule

`default_nettype wire
