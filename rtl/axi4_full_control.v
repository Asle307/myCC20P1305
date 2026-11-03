`default_nettype none

// AXI4 control endpoint. Only aligned 32-bit single-beat INCR register
// accesses have side effects; all other accepted requests are drained.
module axi4_full_control #(
    parameter integer C_AXI_ID_WIDTH = 16,
    parameter integer C_AXI_ADDR_WIDTH = 16
) (
    input  wire                         i_clk,
    input  wire                         i_rst_n,

    input  wire [C_AXI_ADDR_WIDTH-1:0]   s_axi_awaddr,
    input  wire [C_AXI_ID_WIDTH-1:0]     s_axi_awid,
    input  wire [7:0]                   s_axi_awlen,
    input  wire [2:0]                   s_axi_awsize,
    input  wire [1:0]                   s_axi_awburst,
    input  wire                         s_axi_awlock,
    input  wire [15:0]                  s_axi_awuser,
    input  wire                         s_axi_awvalid,
    output wire                         s_axi_awready,

    input  wire [31:0]                  s_axi_wdata,
    input  wire [3:0]                   s_axi_wstrb,
    input  wire                         s_axi_wlast,
    input  wire                         s_axi_wvalid,
    output wire                         s_axi_wready,

    output wire [C_AXI_ID_WIDTH-1:0]     s_axi_bid,
    output wire [1:0]                   s_axi_bresp,
    output wire                         s_axi_bvalid,
    input  wire                         s_axi_bready,

    input  wire [C_AXI_ADDR_WIDTH-1:0]   s_axi_araddr,
    input  wire [C_AXI_ID_WIDTH-1:0]     s_axi_arid,
    input  wire [7:0]                   s_axi_arlen,
    input  wire [2:0]                   s_axi_arsize,
    input  wire [1:0]                   s_axi_arburst,
    input  wire                         s_axi_arlock,
    input  wire [15:0]                  s_axi_aruser,
    input  wire                         s_axi_arvalid,
    output wire                         s_axi_arready,

    output wire [31:0]                  s_axi_rdata,
    output wire [C_AXI_ID_WIDTH-1:0]     s_axi_rid,
    output wire [1:0]                   s_axi_rresp,
    output wire                         s_axi_rlast,
    output wire                         s_axi_rvalid,
    input  wire                         s_axi_rready,

    output wire [255:0]                 o_key,
    output wire [127:0]                 o_tag_in,
    output wire [95:0]                  o_nonce,
    output wire [63:0]                  o_aad_addr,
    output wire [63:0]                  o_src_addr,
    output wire [63:0]                  o_dst_addr,
    output wire [63:0]                  o_aad_len,
    output wire [63:0]                  o_payload_len,
    output wire                         o_mode_encrypt,
    output reg                          o_start,
    output reg                          o_abort,
    output wire                         o_irq,

    input  wire [127:0]                 i_job_tag,
    input  wire [63:0]                  i_job_cycles,
    input  wire [31:0]                  i_metric_input_starved,
    input  wire [31:0]                  i_metric_output_stalled,
    input  wire [31:0]                  i_metric_axi_read_beats,
    input  wire [31:0]                  i_metric_axi_write_beats,
    input  wire [31:0]                  i_metric_axi_read_bursts,
    input  wire [31:0]                  i_metric_axi_write_bursts,
    input  wire [31:0]                  i_metric_axi_stall_cycles,
    input  wire [31:0]                  i_metric_error_count,
    input  wire [7:0]                   i_job_error,
    input  wire [7:0]                   i_job_live_error,
    input  wire                         i_job_fault,
    input  wire                         i_job_ready,
    input  wire                         i_job_done,
    input  wire                         i_job_auth_ok
);

    localparam [1:0] LP_OKAY   = 2'b00;
    localparam [1:0] LP_SLVERR = 2'b10;
    localparam [31:0] LP_VERSION = 32'h01022010;

    // Address and data channels have separate one-entry holds.
    reg [C_AXI_ADDR_WIDTH-1:0] r_awaddr;
    reg [C_AXI_ID_WIDTH-1:0]   r_awid;
    reg [8:0]                  r_wremaining;
    reg                        r_aw_pending, r_write_bad;
    reg [31:0]                 r_wdata;
    reg [3:0]                  r_wstrb;
    reg                        r_wlast, r_w_pending;
    reg [C_AXI_ID_WIDTH-1:0]   r_bid;
    reg [1:0]                  r_bresp;
    reg                        r_bvalid;

    reg [31:0]                 r_rdata;
    reg [C_AXI_ID_WIDTH-1:0]   r_rid;
    reg [8:0]                  r_rremaining;
    reg [1:0]                  r_rresp;
    reg                        r_rlast, r_rvalid;

    // The array retains stable configuration for the active session.
    reg [31:0] r_key [0:7];
    reg [31:0] r_nonce [0:2];
    reg [31:0] r_tag_in [0:3];
    reg [127:0] r_tag_out;
    reg [63:0] r_aad_addr, r_src_addr, r_dst_addr;
    reg [63:0] r_aad_len, r_payload_len, r_cycles;
    reg [7:0]  r_error_code;
    reg [1:0]  r_irq_status, r_irq_enable;
    reg        r_mode, r_busy, r_done, r_auth_ok, r_aborting;

    // Exclusive monitoring is unsupported: AxLOCK is ignored and ordinary
    // register accesses return OKAY rather than EXOKAY (Arm IHI 0022H A7.2).
    wire        w_unused_locks = s_axi_awlock ^ s_axi_arlock;
    wire        w_unused_user = (^s_axi_awuser) ^ (^s_axi_aruser);
    wire        w_write_commit;
    wire        w_write_last;
    wire [31:0] w_command;
    wire [2:0]  w_key_index;
    wire [1:0]  w_nonce_index, w_nonce_read_index, w_tag_index;
    reg         w_register_error;
    reg         w_read_error;
    reg [31:0]  w_read_data;
    integer     index;

    function [31:0] f_write_bytes;
        input [31:0] i_old;
        input [31:0] i_new;
        input [3:0]  i_strobes;
        integer lane;
        begin
            f_write_bytes = i_old;
            for (lane = 0; lane < 4; lane = lane + 1) begin
                if (i_strobes[lane]) begin
                    f_write_bytes[lane * 8 +: 8] = i_new[lane * 8 +: 8];
                end
            end
        end
    endfunction

    assign s_axi_awready = i_rst_n && !r_aw_pending && !r_bvalid;
    assign s_axi_wready  = i_rst_n && !r_w_pending && !r_bvalid;
    assign s_axi_bid     = r_bid;
    assign s_axi_bresp   = r_bresp;
    assign s_axi_bvalid  = i_rst_n && r_bvalid;
    assign s_axi_arready = i_rst_n && !r_rvalid;
    assign s_axi_rdata   = r_rdata;
    assign s_axi_rid     = r_rid;
    assign s_axi_rresp   = r_rresp;
    assign s_axi_rlast   = r_rlast;
    assign s_axi_rvalid  = i_rst_n && r_rvalid;

    assign w_write_commit = r_aw_pending && r_w_pending && !r_bvalid;
    assign w_write_last   = (r_wremaining == 9'd1);
    assign w_command      = f_write_bytes(32'd0, r_wdata, r_wstrb);
    assign w_key_index = r_awaddr[4:2] - 3'd2;
    assign w_nonce_index = r_awaddr[3:2] - 2'd2;
    assign w_nonce_read_index = s_axi_araddr[3:2] - 2'd2;
    assign w_tag_index = r_awaddr[3:2] - 2'd3;

    assign o_key = {r_key[7], r_key[6], r_key[5], r_key[4],
                    r_key[3], r_key[2], r_key[1], r_key[0]};
    assign o_nonce = {r_nonce[2], r_nonce[1], r_nonce[0]};
    assign o_tag_in = {r_tag_in[3], r_tag_in[2], r_tag_in[1], r_tag_in[0]};
    assign o_aad_addr = r_aad_addr;
    assign o_src_addr = r_src_addr;
    assign o_dst_addr = r_dst_addr;
    assign o_aad_len = r_aad_len;
    assign o_payload_len = r_payload_len;
    assign o_mode_encrypt = r_mode;
    assign o_irq = |(r_irq_status & r_irq_enable);

    // Check all permissions before committing any register side effects.
    always @(*) begin
        w_register_error = 1'b0;
        case (r_awaddr)
            16'h0000: begin
                if ((w_command & 32'hffffffe0) != 0 ||
                    (w_command[4] && r_busy) ||
                    (w_command[0] && w_command[3]) ||
                    (w_command[0] && (r_busy || !i_job_ready)) ||
                    (w_command[3] && (!r_busy || r_aborting))) begin
                    w_register_error = 1'b1;
                end
            end
            16'h0004, 16'h0074, 16'h0078, 16'h007c, 16'h0080,
            16'h0084, 16'h0088, 16'h008c, 16'h0090,
            16'h0094, 16'h0098, 16'h009c, 16'h00a0: begin
                w_register_error = 1'b1;
            end
            16'h0008, 16'h000c, 16'h0010, 16'h0014,
            16'h0018, 16'h001c, 16'h0020, 16'h0024,
            16'h0028, 16'h002c, 16'h0030, 16'h0034,
            16'h0038, 16'h003c, 16'h0040, 16'h0044,
            16'h0048, 16'h004c, 16'h0050, 16'h0054,
            16'h0058, 16'h005c, 16'h0060, 16'h0064,
            16'h0068: begin
                if (r_busy) begin
                    w_register_error = 1'b1;
                end
            end
            16'h006c, 16'h0070: begin
                if ((w_command & 32'hfffffffc) != 0) begin
                    w_register_error = 1'b1;
                end
            end
            default: begin
                w_register_error = 1'b1;
            end
        endcase
    end

    // AR snapshots data and status, so a stalled response cannot change.
    always @(*) begin
        w_read_data  = 32'd0;
        w_read_error = 1'b0;
        case (s_axi_araddr)
            16'h0000: w_read_data = {30'd0, r_mode, 1'b0};
            16'h0004: w_read_data = {26'd0, r_aborting, (r_error_code != 0),
                                     r_auth_ok, r_done, r_busy, (!r_busy && i_job_ready)};
            16'h0008, 16'h000c, 16'h0010, 16'h0014,
            16'h0018, 16'h001c, 16'h0020, 16'h0024: w_read_data = 32'd0;
            16'h0028, 16'h002c, 16'h0030: w_read_data = r_nonce[w_nonce_read_index];
            16'h0034: w_read_data = r_aad_addr[31:0];
            16'h0038: w_read_data = r_aad_addr[63:32];
            16'h003c: w_read_data = r_src_addr[31:0];
            16'h0040: w_read_data = r_src_addr[63:32];
            16'h0044: w_read_data = r_dst_addr[31:0];
            16'h0048: w_read_data = r_dst_addr[63:32];
            16'h004c: w_read_data = r_aad_len[31:0];
            16'h0050: w_read_data = r_aad_len[63:32];
            16'h0054: w_read_data = r_payload_len[31:0];
            16'h0058: w_read_data = r_payload_len[63:32];
            16'h005c, 16'h0060, 16'h0064, 16'h0068: begin
                if (r_done && r_mode && r_error_code == 0) begin
                    w_read_data = r_tag_out[((s_axi_araddr - 16'h005c) >> 2) * 32 +: 32];
                end
            end
            16'h006c: w_read_data = {30'd0, r_irq_status};
            16'h0070: w_read_data = {30'd0, r_irq_enable};
            16'h0074: w_read_data = {24'd0, r_error_code};
            16'h0078: w_read_data = r_cycles[31:0];
            16'h007c: w_read_data = r_cycles[63:32];
            16'h0080: w_read_data = LP_VERSION;
            16'h0084: w_read_data = i_metric_input_starved;
            16'h0088: w_read_data = i_metric_output_stalled;
            16'h008c: w_read_data = i_metric_axi_read_beats;
            16'h0090: w_read_data = i_metric_axi_write_beats;
            16'h0094: w_read_data = i_metric_axi_read_bursts;
            16'h0098: w_read_data = i_metric_axi_write_bursts;
            16'h009c: w_read_data = i_metric_axi_stall_cycles;
            16'h00a0: w_read_data = i_metric_error_count;
            default: w_read_error = 1'b1;
        endcase
    end

    always @(posedge i_clk) begin
        if (!i_rst_n) begin
            r_awaddr <= 0;
            r_awid <= 0;
            r_wremaining <= 0;
            r_aw_pending <= 1'b0;
            r_write_bad <= 1'b0;
            r_wdata <= 0;
            r_wstrb <= 0;
            r_wlast <= 1'b0;
            r_w_pending <= 1'b0;
            r_bid <= 0;
            r_bresp <= LP_OKAY;
            r_bvalid <= 1'b0;
            r_rdata <= 0;
            r_rid <= 0;
            r_rremaining <= 0;
            r_rresp <= LP_OKAY;
            r_rlast <= 1'b0;
            r_rvalid <= 1'b0;
        end
        else begin
            if (s_axi_awvalid && s_axi_awready) begin
                r_awaddr <= s_axi_awaddr;
                r_awid <= s_axi_awid;
                r_wremaining <= {1'b0, s_axi_awlen} + 9'd1;
                r_aw_pending <= 1'b1;
                r_write_bad <= (s_axi_awlen != 0) || (s_axi_awsize != 3'd2) ||
                               (s_axi_awburst != 2'b01) ||
                               (s_axi_awaddr[1:0] != 0);
            end
            if (s_axi_wvalid && s_axi_wready) begin
                r_wdata <= s_axi_wdata;
                r_wstrb <= s_axi_wstrb;
                r_wlast <= s_axi_wlast;
                r_w_pending <= 1'b1;
            end
            if (w_write_commit) begin
                r_w_pending <= 1'b0;
                if (w_write_last) begin
                    r_aw_pending <= 1'b0;
                    r_bid <= r_awid;
                    r_bresp <= (r_write_bad || !r_wlast || w_register_error) ?
                               LP_SLVERR : LP_OKAY;
                    r_bvalid <= 1'b1;
                end
                else begin
                    r_wremaining <= r_wremaining - 1'b1;
                    r_write_bad <= 1'b1;
                end
            end
            else if (r_bvalid && s_axi_bready) begin
                r_bvalid <= 1'b0;
            end

            if (s_axi_arvalid && s_axi_arready) begin
                r_rid <= s_axi_arid;
                r_rremaining <= {1'b0, s_axi_arlen} + 9'd1;
                r_rvalid <= 1'b1;
                r_rlast <= (s_axi_arlen == 0);
                if ((s_axi_arlen != 0) || (s_axi_arsize != 3'd2) ||
                    (s_axi_arburst != 2'b01) ||
                    (s_axi_araddr[1:0] != 0) || w_read_error) begin
                    r_rdata <= 32'd0;
                    r_rresp <= LP_SLVERR;
                end
                else begin
                    r_rdata <= w_read_data;
                    r_rresp <= LP_OKAY;
                end
            end
            else if (r_rvalid && s_axi_rready) begin
                if (r_rremaining == 9'd1) begin
                    r_rvalid <= 1'b0;
                    r_rlast <= 1'b0;
                end
                else begin
                    r_rremaining <= r_rremaining - 1'b1;
                    r_rlast <= (r_rremaining == 9'd2);
                end
            end
        end
    end

    always @(posedge i_clk) begin
        if (!i_rst_n) begin
            for (index = 0; index < 8; index = index + 1) begin
                r_key[index] <= 0;
            end
            for (index = 0; index < 3; index = index + 1) begin
                r_nonce[index] <= 0;
            end
            for (index = 0; index < 4; index = index + 1) begin
                r_tag_in[index] <= 0;
            end
            r_tag_out <= 0;
            r_aad_addr <= 0;
            r_src_addr <= 0;
            r_dst_addr <= 0;
            r_aad_len <= 0;
            r_payload_len <= 0;
            r_cycles <= 0;
            r_error_code <= 0;
            r_irq_status <= 0;
            r_irq_enable <= 0;
            r_mode <= 1'b0;
            r_busy <= 1'b0;
            r_done <= 1'b0;
            r_auth_ok <= 1'b0;
            r_aborting <= 1'b0;
            o_start <= 1'b0;
            o_abort <= 1'b0;
        end
        else begin
            o_start <= 1'b0;
            o_abort <= 1'b0;
            if (w_write_commit && w_write_last && !r_write_bad && r_wlast &&
                !w_register_error && |r_wstrb) begin
                case (r_awaddr)
                    16'h0000: begin
                        if (w_command[2]) begin
                            r_done <= 1'b0;
                            r_auth_ok <= 1'b0;
                        end
                        if (w_command[4]) begin
                            // Clearing a fault also invalidates its job result.
                            r_error_code <= 0;
                            r_done <= 1'b0;
                            r_auth_ok <= 1'b0;
                            r_tag_out <= 0;
                        end
                        if (w_command[0]) begin
                            r_mode <= w_command[1];
                            r_busy <= 1'b1;
                            r_done <= 1'b0;
                            r_auth_ok <= 1'b0;
                            r_error_code <= 0;
                            r_aborting <= 1'b0;
                            o_start <= 1'b1;
                        end
                        if (w_command[3]) begin
                            r_aborting <= 1'b1;
                            o_abort <= 1'b1;
                        end
                    end
                    16'h0008, 16'h000c, 16'h0010, 16'h0014,
                    16'h0018, 16'h001c, 16'h0020, 16'h0024:
                        r_key[w_key_index] <=
                            f_write_bytes(r_key[w_key_index], r_wdata, r_wstrb);
                    16'h0028, 16'h002c, 16'h0030:
                        r_nonce[w_nonce_index] <=
                            f_write_bytes(r_nonce[w_nonce_index], r_wdata, r_wstrb);
                    16'h0034: r_aad_addr[31:0] <= f_write_bytes(r_aad_addr[31:0], r_wdata, r_wstrb);
                    16'h0038: r_aad_addr[63:32] <= f_write_bytes(r_aad_addr[63:32], r_wdata, r_wstrb);
                    16'h003c: r_src_addr[31:0] <= f_write_bytes(r_src_addr[31:0], r_wdata, r_wstrb);
                    16'h0040: r_src_addr[63:32] <= f_write_bytes(r_src_addr[63:32], r_wdata, r_wstrb);
                    16'h0044: r_dst_addr[31:0] <= f_write_bytes(r_dst_addr[31:0], r_wdata, r_wstrb);
                    16'h0048: r_dst_addr[63:32] <= f_write_bytes(r_dst_addr[63:32], r_wdata, r_wstrb);
                    16'h004c: r_aad_len[31:0] <= f_write_bytes(r_aad_len[31:0], r_wdata, r_wstrb);
                    16'h0050: r_aad_len[63:32] <= f_write_bytes(r_aad_len[63:32], r_wdata, r_wstrb);
                    16'h0054: r_payload_len[31:0] <= f_write_bytes(r_payload_len[31:0], r_wdata, r_wstrb);
                    16'h0058: r_payload_len[63:32] <= f_write_bytes(r_payload_len[63:32], r_wdata, r_wstrb);
                    16'h005c, 16'h0060, 16'h0064, 16'h0068:
                        r_tag_in[w_tag_index] <=
                            f_write_bytes(r_tag_in[w_tag_index], r_wdata, r_wstrb);
                    16'h006c: r_irq_status <= r_irq_status & ~w_command[1:0];
                    16'h0070: begin
                        if (r_wstrb[0]) begin
                            r_irq_enable <= r_wdata[1:0];
                        end
                    end
                    default: begin
                    end
                endcase
            end
            // Job completion wins over software clear on the same edge.
            if (i_job_fault && r_busy && i_job_live_error != 0 && r_error_code == 0) begin
                r_error_code <= i_job_live_error;
                r_auth_ok <= 1'b0;
                r_irq_status[1] <= 1'b1;
            end
            if (i_job_done && r_busy) begin
                r_busy <= 1'b0;
                r_aborting <= 1'b0;
                r_done <= 1'b1;
                r_auth_ok <= !r_mode && (i_job_error == 0) && i_job_auth_ok;
                r_error_code <= i_job_error;
                r_cycles <= i_job_cycles;
                r_irq_status[0] <= 1'b1;
                if (i_job_error != 0) begin
                    r_irq_status[1] <= 1'b1;
                end
                if (r_mode && i_job_error == 0) begin
                    r_tag_out <= i_job_tag;
                end
                else begin
                    r_tag_out <= 0;
                end
            end
        end
    end

endmodule

`default_nettype wire
