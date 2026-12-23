`default_nettype none
`timescale 1ns/1ps
module aead_axi_wrapper (
    (* X_INTERFACE_INFO = "xilinx.com:signal:clock:1.0 i_clk CLK" *)
    (* X_INTERFACE_PARAMETER = "ASSOCIATED_BUSIF s_axi:m_axi, ASSOCIATED_RESET i_rst_n" *)
    input  wire         i_clk,
    (* X_INTERFACE_INFO = "xilinx.com:signal:reset:1.0 i_rst_n RST" *)
    (* X_INTERFACE_PARAMETER = "POLARITY ACTIVE_LOW" *)
    input  wire         i_rst_n,

    (* X_INTERFACE_INFO = "xilinx.com:interface:aximm:1.0 s_axi WDATA" *)
    (* X_INTERFACE_PARAMETER = "XIL_INTERFACENAME s_axi, PROTOCOL AXI4LITE, DATA_WIDTH 32, ADDR_WIDTH 12" *)
    input  wire [ 31:0] i_s_axi_wdata,
    (* X_INTERFACE_INFO = "xilinx.com:interface:aximm:1.0 s_axi RDATA" *)
    output wire [ 31:0] o_s_axi_rdata,
    (* X_INTERFACE_INFO = "xilinx.com:interface:aximm:1.0 s_axi AWADDR" *)
    input  wire [ 11:0] i_s_axi_awaddr,
    (* X_INTERFACE_INFO = "xilinx.com:interface:aximm:1.0 s_axi ARADDR" *)
    input  wire [ 11:0] i_s_axi_araddr,
    (* X_INTERFACE_INFO = "xilinx.com:interface:aximm:1.0 s_axi WSTRB" *)
    input  wire [  3:0] i_s_axi_wstrb,
    (* X_INTERFACE_INFO = "xilinx.com:interface:aximm:1.0 s_axi AWPROT" *)
    input  wire [  2:0] i_s_axi_awprot,
    (* X_INTERFACE_INFO = "xilinx.com:interface:aximm:1.0 s_axi ARPROT" *)
    input  wire [  2:0] i_s_axi_arprot,
    (* X_INTERFACE_INFO = "xilinx.com:interface:aximm:1.0 s_axi BRESP" *)
    output wire [  1:0] o_s_axi_bresp,
    (* X_INTERFACE_INFO = "xilinx.com:interface:aximm:1.0 s_axi RRESP" *)
    output wire [  1:0] o_s_axi_rresp,
    (* X_INTERFACE_INFO = "xilinx.com:interface:aximm:1.0 s_axi AWVALID" *)
    input  wire         i_s_axi_awvalid,
    (* X_INTERFACE_INFO = "xilinx.com:interface:aximm:1.0 s_axi AWREADY" *)
    output wire         o_s_axi_awready,
    (* X_INTERFACE_INFO = "xilinx.com:interface:aximm:1.0 s_axi WVALID" *)
    input  wire         i_s_axi_wvalid,
    (* X_INTERFACE_INFO = "xilinx.com:interface:aximm:1.0 s_axi WREADY" *)
    output wire         o_s_axi_wready,
    (* X_INTERFACE_INFO = "xilinx.com:interface:aximm:1.0 s_axi BVALID" *)
    output wire         o_s_axi_bvalid,
    (* X_INTERFACE_INFO = "xilinx.com:interface:aximm:1.0 s_axi BREADY" *)
    input  wire         i_s_axi_bready,
    (* X_INTERFACE_INFO = "xilinx.com:interface:aximm:1.0 s_axi ARVALID" *)
    input  wire         i_s_axi_arvalid,
    (* X_INTERFACE_INFO = "xilinx.com:interface:aximm:1.0 s_axi ARREADY" *)
    output wire         o_s_axi_arready,
    (* X_INTERFACE_INFO = "xilinx.com:interface:aximm:1.0 s_axi RVALID" *)
    output wire         o_s_axi_rvalid,
    (* X_INTERFACE_INFO = "xilinx.com:interface:aximm:1.0 s_axi RREADY" *)
    input  wire         i_s_axi_rready,

    (* X_INTERFACE_INFO = "xilinx.com:interface:aximm:1.0 m_axi ARADDR" *)
    (* X_INTERFACE_PARAMETER = "XIL_INTERFACENAME m_axi, PROTOCOL AXI4, DATA_WIDTH 128, ADDR_WIDTH 64, MAX_BURST_LENGTH 256" *)
    output wire [ 63:0] o_m_axi_araddr,
    (* X_INTERFACE_INFO = "xilinx.com:interface:aximm:1.0 m_axi ARLEN" *)
    output wire [  7:0] o_m_axi_arlen,
    (* X_INTERFACE_INFO = "xilinx.com:interface:aximm:1.0 m_axi ARSIZE" *)
    output wire [  2:0] o_m_axi_arsize,
    (* X_INTERFACE_INFO = "xilinx.com:interface:aximm:1.0 m_axi ARBURST" *)
    output wire [  1:0] o_m_axi_arburst,
    (* X_INTERFACE_INFO = "xilinx.com:interface:aximm:1.0 m_axi ARCACHE" *)
    output wire [  3:0] o_m_axi_arcache,
    (* X_INTERFACE_INFO = "xilinx.com:interface:aximm:1.0 m_axi ARPROT" *)
    output wire [  2:0] o_m_axi_arprot,
    (* X_INTERFACE_INFO = "xilinx.com:interface:aximm:1.0 m_axi ARVALID" *)
    output wire         o_m_axi_arvalid,
    (* X_INTERFACE_INFO = "xilinx.com:interface:aximm:1.0 m_axi ARREADY" *)
    input  wire         i_m_axi_arready,

    (* X_INTERFACE_INFO = "xilinx.com:interface:aximm:1.0 m_axi RDATA" *)
    input  wire [127:0] i_m_axi_rdata,
    (* X_INTERFACE_INFO = "xilinx.com:interface:aximm:1.0 m_axi RRESP" *)
    input  wire [  1:0] i_m_axi_rresp,
    (* X_INTERFACE_INFO = "xilinx.com:interface:aximm:1.0 m_axi RLAST" *)
    input  wire         i_m_axi_rlast,
    (* X_INTERFACE_INFO = "xilinx.com:interface:aximm:1.0 m_axi RVALID" *)
    input  wire         i_m_axi_rvalid,
    (* X_INTERFACE_INFO = "xilinx.com:interface:aximm:1.0 m_axi RREADY" *)
    output wire         o_m_axi_rready,

    (* X_INTERFACE_INFO = "xilinx.com:interface:aximm:1.0 m_axi AWADDR" *)
    output wire [ 63:0] o_m_axi_awaddr,
    (* X_INTERFACE_INFO = "xilinx.com:interface:aximm:1.0 m_axi AWLEN" *)
    output wire [  7:0] o_m_axi_awlen,
    (* X_INTERFACE_INFO = "xilinx.com:interface:aximm:1.0 m_axi AWSIZE" *)
    output wire [  2:0] o_m_axi_awsize,
    (* X_INTERFACE_INFO = "xilinx.com:interface:aximm:1.0 m_axi AWBURST" *)
    output wire [  1:0] o_m_axi_awburst,
    (* X_INTERFACE_INFO = "xilinx.com:interface:aximm:1.0 m_axi AWCACHE" *)
    output wire [  3:0] o_m_axi_awcache,
    (* X_INTERFACE_INFO = "xilinx.com:interface:aximm:1.0 m_axi AWPROT" *)
    output wire [  2:0] o_m_axi_awprot,
    (* X_INTERFACE_INFO = "xilinx.com:interface:aximm:1.0 m_axi AWVALID" *)
    output wire         o_m_axi_awvalid,
    (* X_INTERFACE_INFO = "xilinx.com:interface:aximm:1.0 m_axi AWREADY" *)
    input  wire         i_m_axi_awready,

    (* X_INTERFACE_INFO = "xilinx.com:interface:aximm:1.0 m_axi WDATA" *)
    output wire [127:0] o_m_axi_wdata,
    (* X_INTERFACE_INFO = "xilinx.com:interface:aximm:1.0 m_axi WSTRB" *)
    output wire [ 15:0] o_m_axi_wstrb,
    (* X_INTERFACE_INFO = "xilinx.com:interface:aximm:1.0 m_axi WLAST" *)
    output wire         o_m_axi_wlast,
    (* X_INTERFACE_INFO = "xilinx.com:interface:aximm:1.0 m_axi WVALID" *)
    output wire         o_m_axi_wvalid,
    (* X_INTERFACE_INFO = "xilinx.com:interface:aximm:1.0 m_axi WREADY" *)
    input  wire         i_m_axi_wready,

    (* X_INTERFACE_INFO = "xilinx.com:interface:aximm:1.0 m_axi BRESP" *)
    input  wire [  1:0] i_m_axi_bresp,
    (* X_INTERFACE_INFO = "xilinx.com:interface:aximm:1.0 m_axi BVALID" *)
    input  wire         i_m_axi_bvalid,
    (* X_INTERFACE_INFO = "xilinx.com:interface:aximm:1.0 m_axi BREADY" *)
    output wire         o_m_axi_bready,

    output wire         o_dma_start,
    output wire         o_dma_done,
    output wire         o_dma_auth_ok,
    output wire         o_dma_err
);
    wire [255:0] w_key;
    wire         w_start;
    wire         w_busy;
    wire         w_done;
    wire         w_auth_ok;
    wire         w_err;
    wire         w_clear;
    wire [127:0] w_tag;

    wire [127:0] w_expected_tag;
    wire [ 95:0] w_nonce;
    wire [ 31:0] w_aad_len;
    wire [ 31:0] w_msg_len;
    wire         w_decrypt;
    wire         w_cmd_valid;
    wire         w_cmd_ready;

    wire [127:0] w_in_data;
    wire         w_in_valid;
    wire         w_in_ready;

    wire [127:0] w_out_data;
    wire [ 15:0] w_out_keep;
    wire         w_out_last;
    wire         w_out_valid;
    wire         w_out_ready;

    wire [127:0] w_core_tag;
    wire         w_core_auth_ok;
    wire         w_core_tag_valid;
    wire         w_core_tag_ready;

    assign o_dma_start   = w_start;
    assign o_dma_done    = w_done;
    assign o_dma_auth_ok = w_auth_ok;
    assign o_dma_err     = w_err;

    assign o_m_axi_arcache = 4'b0011;
    assign o_m_axi_arprot  = 3'b000;
    assign o_m_axi_awcache = 4'b0011;
    assign o_m_axi_awprot  = 3'b000;

    aead_axi_regs u_regs (
        .i_clk           (i_clk),
        .i_rst_n         (i_rst_n),

        .i_s_axi_wdata   (i_s_axi_wdata),
        .o_s_axi_rdata   (o_s_axi_rdata),
        .i_s_axi_awaddr  (i_s_axi_awaddr),
        .i_s_axi_araddr  (i_s_axi_araddr),
        .i_s_axi_wstrb   (i_s_axi_wstrb),
        .o_s_axi_bresp   (o_s_axi_bresp),
        .o_s_axi_rresp   (o_s_axi_rresp),
        .i_s_axi_awvalid (i_s_axi_awvalid),
        .o_s_axi_awready (o_s_axi_awready),
        .i_s_axi_wvalid  (i_s_axi_wvalid),
        .o_s_axi_wready  (o_s_axi_wready),
        .o_s_axi_bvalid  (o_s_axi_bvalid),
        .i_s_axi_bready  (i_s_axi_bready),
        .i_s_axi_arvalid (i_s_axi_arvalid),
        .o_s_axi_arready (o_s_axi_arready),
        .o_s_axi_rvalid  (o_s_axi_rvalid),
        .i_s_axi_rready  (i_s_axi_rready),

        .o_key           (w_key),
        .o_start         (w_start),
        .o_clear         (w_clear),

        .i_busy          (w_busy),
        .i_done          (w_done),
        .i_auth_ok       (w_auth_ok),
        .i_err           (w_err),
        .i_tag           (w_tag)
    );

    aead_axi_dma u_dma (
        .i_clk            (i_clk),
        .i_rst_n          (i_rst_n),

        .i_start          (w_start),
        .i_clear          (w_clear),
        .o_busy           (w_busy),
        .o_done           (w_done),
        .o_auth_ok        (w_auth_ok),
        .o_err            (w_err),
        .o_tag            (w_tag),

        .o_expected_tag   (w_expected_tag),
        .o_nonce          (w_nonce),
        .o_aad_len        (w_aad_len),
        .o_msg_len        (w_msg_len),
        .o_decrypt        (w_decrypt),
        .o_cmd_valid      (w_cmd_valid),
        .i_cmd_ready      (w_cmd_ready),

        .o_core_data      (w_in_data),
        .o_core_valid     (w_in_valid),
        .i_core_ready     (w_in_ready),

        .i_core_data      (w_out_data),
        .i_core_keep      (w_out_keep),
        .i_core_valid     (w_out_valid),
        .o_core_ready     (w_out_ready),

        .i_core_tag       (w_core_tag),
        .i_core_auth_ok   (w_core_auth_ok),
        .i_core_tag_valid (w_core_tag_valid),
        .o_core_tag_ready (w_core_tag_ready),

        .o_m_axi_araddr   (o_m_axi_araddr),
        .o_m_axi_arlen    (o_m_axi_arlen),
        .o_m_axi_arsize   (o_m_axi_arsize),
        .o_m_axi_arburst  (o_m_axi_arburst),
        .o_m_axi_arvalid  (o_m_axi_arvalid),
        .i_m_axi_arready  (i_m_axi_arready),

        .i_m_axi_rdata    (i_m_axi_rdata),
        .i_m_axi_rresp    (i_m_axi_rresp),
        .i_m_axi_rlast    (i_m_axi_rlast),
        .i_m_axi_rvalid   (i_m_axi_rvalid),
        .o_m_axi_rready   (o_m_axi_rready),

        .o_m_axi_awaddr   (o_m_axi_awaddr),
        .o_m_axi_awlen    (o_m_axi_awlen),
        .o_m_axi_awsize   (o_m_axi_awsize),
        .o_m_axi_awburst  (o_m_axi_awburst),
        .o_m_axi_awvalid  (o_m_axi_awvalid),
        .i_m_axi_awready  (i_m_axi_awready),

        .o_m_axi_wdata    (o_m_axi_wdata),
        .o_m_axi_wstrb    (o_m_axi_wstrb),
        .o_m_axi_wlast    (o_m_axi_wlast),
        .o_m_axi_wvalid   (o_m_axi_wvalid),
        .i_m_axi_wready   (i_m_axi_wready),

        .i_m_axi_bresp    (i_m_axi_bresp),
        .i_m_axi_bvalid   (i_m_axi_bvalid),
        .o_m_axi_bready   (o_m_axi_bready)
    );

    (* keep_hierarchy = "yes" *) aead_top u_core (
        .i_clk          (i_clk),
        .i_rst_n        (i_rst_n && !w_err),

        .i_key          (w_key),
        .i_tag          (w_expected_tag),
        .i_nonce        (w_nonce),
        .i_aad_len      (w_aad_len),
        .i_msg_len      (w_msg_len),
        .i_decrypt      (w_decrypt),
        .i_cmd_valid    (w_cmd_valid),
        .o_cmd_ready    (w_cmd_ready),

        .i_data         (w_in_data),
        .i_valid        (w_in_valid),
        .o_ready        (w_in_ready),

        .o_data         (w_out_data),
        .o_keep         (w_out_keep),
        .o_last         (w_out_last),
        .o_valid        (w_out_valid),
        .i_ready        (w_out_ready),

        .o_tag          (w_core_tag),
        .o_auth_ok      (w_core_auth_ok),
        .o_tag_valid    (w_core_tag_valid),
        .i_tag_ready    (w_core_tag_ready)
    );
endmodule
`default_nettype wire
