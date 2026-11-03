`default_nettype none

// KV260 Full-only accelerator boundary: one control slave, one DDR master.
module aead_axi4f_core #(
    parameter integer C_S_AXI_ID_WIDTH = 16,
    parameter integer C_M_AXI_ID_WIDTH = 6
) (
    (* X_INTERFACE_INFO = "xilinx.com:signal:clock:1.0 i_clk CLK",
       X_INTERFACE_PARAMETER = "XIL_INTERFACENAME i_clk, ASSOCIATED_BUSIF S_AXI:M_AXI, ASSOCIATED_RESET i_rst_n" *)
    input  wire                         i_clk,
    (* X_INTERFACE_INFO = "xilinx.com:signal:reset:1.0 i_rst_n RST",
       X_INTERFACE_PARAMETER = "XIL_INTERFACENAME i_rst_n, POLARITY ACTIVE_LOW" *)
    input  wire                         i_rst_n,

    (* X_INTERFACE_INFO = "xilinx.com:interface:aximm:1.0 S_AXI AWADDR",
       X_INTERFACE_PARAMETER = "XIL_INTERFACENAME S_AXI, PROTOCOL AXI4, DATA_WIDTH 32, ADDR_WIDTH 16, ID_WIDTH 16, FREQ_HZ 199998001, AWUSER_WIDTH 16, ARUSER_WIDTH 16" *)
    input  wire [15:0]                  s_axi_awaddr,
    input  wire [C_S_AXI_ID_WIDTH-1:0]   s_axi_awid,
    input  wire [7:0]                   s_axi_awlen,
    input  wire [2:0]                   s_axi_awsize,
    input  wire [1:0]                   s_axi_awburst,
    input  wire                         s_axi_awlock,
    (* X_INTERFACE_INFO = "xilinx.com:interface:aximm:1.0 S_AXI AWUSER" *)
    input  wire [15:0]                  s_axi_awuser,
    input  wire                         s_axi_awvalid,
    output wire                         s_axi_awready,
    input  wire [31:0]                  s_axi_wdata,
    input  wire [3:0]                   s_axi_wstrb,
    input  wire                         s_axi_wlast,
    input  wire                         s_axi_wvalid,
    output wire                         s_axi_wready,
    output wire [C_S_AXI_ID_WIDTH-1:0]   s_axi_bid,
    output wire [1:0]                   s_axi_bresp,
    output wire                         s_axi_bvalid,
    input  wire                         s_axi_bready,
    input  wire [15:0]                  s_axi_araddr,
    input  wire [C_S_AXI_ID_WIDTH-1:0]   s_axi_arid,
    input  wire [7:0]                   s_axi_arlen,
    input  wire [2:0]                   s_axi_arsize,
    input  wire [1:0]                   s_axi_arburst,
    input  wire                         s_axi_arlock,
    (* X_INTERFACE_INFO = "xilinx.com:interface:aximm:1.0 S_AXI ARUSER" *)
    input  wire [15:0]                  s_axi_aruser,
    input  wire                         s_axi_arvalid,
    output wire                         s_axi_arready,
    output wire [31:0]                  s_axi_rdata,
    output wire [C_S_AXI_ID_WIDTH-1:0]   s_axi_rid,
    output wire [1:0]                   s_axi_rresp,
    output wire                         s_axi_rlast,
    output wire                         s_axi_rvalid,
    input  wire                         s_axi_rready,

    (* X_INTERFACE_INFO = "xilinx.com:interface:aximm:1.0 M_AXI AWADDR",
       X_INTERFACE_PARAMETER = "XIL_INTERFACENAME M_AXI, PROTOCOL AXI4, DATA_WIDTH 32, ADDR_WIDTH 40, ID_WIDTH 6, FREQ_HZ 199998001, AWUSER_WIDTH 1, ARUSER_WIDTH 1" *)
    output wire [39:0]                  m_axi_awaddr,
    output wire [C_M_AXI_ID_WIDTH-1:0]   m_axi_awid,
    output wire [7:0]                   m_axi_awlen,
    output wire [2:0]                   m_axi_awsize,
    output wire [1:0]                   m_axi_awburst,
    output wire [3:0]                   m_axi_awcache,
    output wire [2:0]                   m_axi_awprot,
    output wire                         m_axi_awlock,
    (* X_INTERFACE_INFO = "xilinx.com:interface:aximm:1.0 M_AXI AWUSER" *)
    output wire                         m_axi_awuser,
    output wire                         m_axi_awvalid,
    input  wire                         m_axi_awready,
    output wire [31:0]                  m_axi_wdata,
    output wire [3:0]                   m_axi_wstrb,
    output wire                         m_axi_wlast,
    output wire                         m_axi_wvalid,
    input  wire                         m_axi_wready,
    input  wire [C_M_AXI_ID_WIDTH-1:0]   m_axi_bid,
    input  wire [1:0]                   m_axi_bresp,
    input  wire                         m_axi_bvalid,
    output wire                         m_axi_bready,
    output wire [39:0]                  m_axi_araddr,
    output wire [C_M_AXI_ID_WIDTH-1:0]   m_axi_arid,
    output wire [7:0]                   m_axi_arlen,
    output wire [2:0]                   m_axi_arsize,
    output wire [1:0]                   m_axi_arburst,
    output wire [3:0]                   m_axi_arcache,
    output wire [2:0]                   m_axi_arprot,
    output wire                         m_axi_arlock,
    (* X_INTERFACE_INFO = "xilinx.com:interface:aximm:1.0 M_AXI ARUSER" *)
    output wire                         m_axi_aruser,
    output wire                         m_axi_arvalid,
    input  wire                         m_axi_arready,
    input  wire [31:0]                  m_axi_rdata,
    input  wire [C_M_AXI_ID_WIDTH-1:0]   m_axi_rid,
    input  wire [1:0]                   m_axi_rresp,
    input  wire                         m_axi_rlast,
    input  wire                         m_axi_rvalid,
    output wire                         m_axi_rready,

    output wire                         o_irq
);
    wire [255:0] w_key;
    wire [127:0] w_tag_in, w_job_tag;
    wire [95:0] w_nonce;
    wire [63:0] w_aad_addr, w_src_addr, w_dst_addr, w_aad_len, w_payload_len;
    wire [63:0] w_job_cycles;
    wire [7:0] w_job_error, w_job_live_error;
    wire w_job_fault;
    wire w_mode, w_start, w_abort, w_job_ready, w_job_done, w_job_auth;
    wire w_perf_input_starved, w_perf_output_stalled;
    wire [31:0] w_metric_input_starved, w_metric_output_stalled;
    wire [31:0] w_metric_axi_read_beats, w_metric_axi_write_beats;
    wire [31:0] w_metric_axi_read_bursts, w_metric_axi_write_bursts;
    wire [31:0] w_metric_axi_stall_cycles, w_metric_error_count;
    wire w_metric_axi_stall;

    wire [39:0] w_read_addr, w_write_addr;
    wire [31:0] w_read_bytes, w_write_bytes, w_read_data, w_write_data;

    assign m_axi_awuser = 1'b0;
    assign m_axi_aruser = 1'b0;
    wire [2:0] w_read_error, w_write_error;
    wire w_read_request, w_read_ready, w_read_abort, w_read_busy, w_read_done, w_read_fatal;
    wire w_write_request, w_write_ready, w_write_abort, w_write_busy, w_write_done, w_write_fatal;
    wire w_read_data_valid, w_read_data_ready, w_write_data_valid, w_write_data_ready;

    wire dut_clear_engine_errors;
    assign w_metric_axi_stall =
        (m_axi_arvalid && !m_axi_arready) || (m_axi_rvalid && !m_axi_rready) ||
        (m_axi_awvalid && !m_axi_awready) || (m_axi_wvalid && !m_axi_wready) ||
        (m_axi_bvalid && !m_axi_bready);

    axi4_full_control #(.C_AXI_ID_WIDTH(C_S_AXI_ID_WIDTH)) u_control (
        .i_clk(i_clk), .i_rst_n(i_rst_n),
        .s_axi_awaddr(s_axi_awaddr), .s_axi_awid(s_axi_awid), .s_axi_awlen(s_axi_awlen),
        .s_axi_awsize(s_axi_awsize), .s_axi_awburst(s_axi_awburst), .s_axi_awlock(s_axi_awlock),
        .s_axi_awuser(s_axi_awuser),
        .s_axi_awvalid(s_axi_awvalid), .s_axi_awready(s_axi_awready),
        .s_axi_wdata(s_axi_wdata), .s_axi_wstrb(s_axi_wstrb), .s_axi_wlast(s_axi_wlast),
        .s_axi_wvalid(s_axi_wvalid), .s_axi_wready(s_axi_wready),
        .s_axi_bid(s_axi_bid), .s_axi_bresp(s_axi_bresp), .s_axi_bvalid(s_axi_bvalid),
        .s_axi_bready(s_axi_bready),
        .s_axi_araddr(s_axi_araddr), .s_axi_arid(s_axi_arid), .s_axi_arlen(s_axi_arlen),
        .s_axi_arsize(s_axi_arsize), .s_axi_arburst(s_axi_arburst), .s_axi_arlock(s_axi_arlock),
        .s_axi_aruser(s_axi_aruser),
        .s_axi_arvalid(s_axi_arvalid), .s_axi_arready(s_axi_arready),
        .s_axi_rdata(s_axi_rdata), .s_axi_rid(s_axi_rid), .s_axi_rresp(s_axi_rresp),
        .s_axi_rlast(s_axi_rlast), .s_axi_rvalid(s_axi_rvalid), .s_axi_rready(s_axi_rready),
        .o_key(w_key), .o_tag_in(w_tag_in), .o_nonce(w_nonce),
        .o_aad_addr(w_aad_addr), .o_src_addr(w_src_addr), .o_dst_addr(w_dst_addr),
        .o_aad_len(w_aad_len), .o_payload_len(w_payload_len),
        .o_mode_encrypt(w_mode), .o_start(w_start), .o_abort(w_abort), .o_irq(o_irq),
        .i_job_tag(w_job_tag), .i_job_cycles(w_job_cycles),
        .i_metric_input_starved(w_metric_input_starved),
        .i_metric_output_stalled(w_metric_output_stalled),
        .i_metric_axi_read_beats(w_metric_axi_read_beats),
        .i_metric_axi_write_beats(w_metric_axi_write_beats),
        .i_metric_axi_read_bursts(w_metric_axi_read_bursts),
        .i_metric_axi_write_bursts(w_metric_axi_write_bursts),
        .i_metric_axi_stall_cycles(w_metric_axi_stall_cycles),
        .i_metric_error_count(w_metric_error_count),
        .i_job_error(w_job_error),
        .i_job_live_error(w_job_live_error), .i_job_fault(w_job_fault),
        .i_job_ready(w_job_ready), .i_job_done(w_job_done), .i_job_auth_ok(w_job_auth)
    );

    axi4_full_read #(.C_AXI_ID_WIDTH(C_M_AXI_ID_WIDTH)) u_read (
        .i_clk(i_clk), .i_rst_n(i_rst_n), .i_clear_error(dut_clear_engine_errors),
        .i_request_addr(w_read_addr), .i_request_bytes(w_read_bytes),
        .i_request_valid(w_read_request), .o_request_ready(w_read_ready), .i_abort(w_read_abort),
        .o_data(w_read_data), .o_data_valid(w_read_data_valid), .i_data_ready(w_read_data_ready),
        .o_error(w_read_error), .o_busy(w_read_busy), .o_done(w_read_done), .o_fatal(w_read_fatal),
        .m_axi_araddr(m_axi_araddr), .m_axi_arid(m_axi_arid), .m_axi_arlen(m_axi_arlen),
        .m_axi_arsize(m_axi_arsize), .m_axi_arburst(m_axi_arburst), .m_axi_arcache(m_axi_arcache),
        .m_axi_arprot(m_axi_arprot), .m_axi_arlock(m_axi_arlock),
        .m_axi_arvalid(m_axi_arvalid), .m_axi_arready(m_axi_arready),
        .m_axi_rdata(m_axi_rdata), .m_axi_rid(m_axi_rid), .m_axi_rresp(m_axi_rresp),
        .m_axi_rlast(m_axi_rlast), .m_axi_rvalid(m_axi_rvalid), .m_axi_rready(m_axi_rready)
    );

    axi4_full_write #(.C_AXI_ID_WIDTH(C_M_AXI_ID_WIDTH)) u_write (
        .i_clk(i_clk), .i_rst_n(i_rst_n), .i_clear_error(dut_clear_engine_errors),
        .i_request_addr(w_write_addr), .i_request_bytes(w_write_bytes),
        .i_request_valid(w_write_request), .o_request_ready(w_write_ready), .i_abort(w_write_abort),
        .i_data(w_write_data), .i_data_valid(w_write_data_valid), .o_data_ready(w_write_data_ready),
        .o_error(w_write_error), .o_busy(w_write_busy), .o_done(w_write_done), .o_fatal(w_write_fatal),
        .m_axi_awaddr(m_axi_awaddr), .m_axi_awid(m_axi_awid), .m_axi_awlen(m_axi_awlen),
        .m_axi_awsize(m_axi_awsize), .m_axi_awburst(m_axi_awburst), .m_axi_awcache(m_axi_awcache),
        .m_axi_awprot(m_axi_awprot), .m_axi_awlock(m_axi_awlock),
        .m_axi_awvalid(m_axi_awvalid), .m_axi_awready(m_axi_awready),
        .m_axi_wdata(m_axi_wdata), .m_axi_wstrb(m_axi_wstrb), .m_axi_wlast(m_axi_wlast),
        .m_axi_wvalid(m_axi_wvalid), .m_axi_wready(m_axi_wready),
        .m_axi_bid(m_axi_bid), .m_axi_bresp(m_axi_bresp), .m_axi_bvalid(m_axi_bvalid),
        .m_axi_bready(m_axi_bready)
    );

    aead_axi4f_job u_job (
        .i_clk(i_clk), .i_rst_n(i_rst_n),
        .i_key(w_key), .i_tag_in(w_tag_in), .i_nonce(w_nonce),
        .i_aad_addr(w_aad_addr), .i_src_addr(w_src_addr), .i_dst_addr(w_dst_addr),
        .i_aad_len(w_aad_len), .i_payload_len(w_payload_len),
        .i_mode_encrypt(w_mode), .i_start(w_start), .i_abort(w_abort),
        .o_clear_engines(dut_clear_engine_errors), .o_job_ready(w_job_ready), .o_job_done(w_job_done), .o_job_auth(w_job_auth),
        .o_job_error(w_job_error), .o_job_live_error(w_job_live_error),
        .o_job_fault(w_job_fault), .o_job_cycles(w_job_cycles), .o_job_tag(w_job_tag),
        .o_read_addr(w_read_addr), .o_read_bytes(w_read_bytes), .o_read_request(w_read_request),
        .i_read_ready(w_read_ready), .o_read_abort(w_read_abort), .i_read_error(w_read_error),
        .i_read_busy(w_read_busy), .i_read_done(w_read_done), .i_read_fatal(w_read_fatal),
        .o_write_addr(w_write_addr), .o_write_bytes(w_write_bytes), .o_write_request(w_write_request),
        .i_write_ready(w_write_ready), .o_write_abort(w_write_abort), .i_write_error(w_write_error),
        .i_write_busy(w_write_busy), .i_write_done(w_write_done), .i_write_fatal(w_write_fatal),
        .i_read_data(w_read_data), .i_read_valid(w_read_data_valid),
        .o_read_data_ready(w_read_data_ready), .o_write_data(w_write_data),
        .o_write_data_valid(w_write_data_valid), .i_write_data_ready(w_write_data_ready),
        .o_perf_input_starved(w_perf_input_starved),
        .o_perf_output_stalled(w_perf_output_stalled)
    );

    aead_axi4f_perf u_perf (
        .i_clk(i_clk), .i_rst_n(i_rst_n),
        .i_start(w_start), .i_done(w_job_done), .i_error(w_job_error != 0),
        .i_input_starved(w_perf_input_starved), .i_output_stalled(w_perf_output_stalled),
        .i_axi_read_beat(m_axi_rvalid && m_axi_rready),
        .i_axi_write_beat(m_axi_wvalid && m_axi_wready),
        .i_axi_read_burst(m_axi_arvalid && m_axi_arready),
        .i_axi_write_burst(m_axi_awvalid && m_axi_awready),
        .i_axi_stall(w_metric_axi_stall),
        .o_input_starved_cycles(w_metric_input_starved),
        .o_output_stalled_cycles(w_metric_output_stalled),
        .o_axi_read_beats(w_metric_axi_read_beats),
        .o_axi_write_beats(w_metric_axi_write_beats),
        .o_axi_read_bursts(w_metric_axi_read_bursts),
        .o_axi_write_bursts(w_metric_axi_write_bursts),
        .o_axi_stall_cycles(w_metric_axi_stall_cycles),
        .o_error_count(w_metric_error_count)
    );
endmodule

`default_nettype wire
