`default_nettype none
`timescale 1ns/1ps
module aead_axi_dma (
    input  wire         i_clk,
    input  wire         i_rst_n,

    input  wire         i_start,
    input  wire         i_clear,
    output wire         o_busy,
    output reg          o_done,
    output reg          o_auth_ok,
    output reg          o_err,
    output reg  [127:0] o_tag,

    output reg  [127:0] o_expected_tag,
    output reg  [ 95:0] o_nonce,
    output reg  [ 31:0] o_aad_len,
    output reg  [ 31:0] o_msg_len,
    output reg          o_decrypt,
    output wire         o_cmd_valid,
    input  wire         i_cmd_ready,

    output wire [127:0] o_core_data,
    output wire         o_core_valid,
    input  wire         i_core_ready,

    input  wire [127:0] i_core_data,
    input  wire [ 15:0] i_core_keep,
    input  wire         i_core_valid,
    output wire         o_core_ready,

    input  wire [127:0] i_core_tag,
    input  wire         i_core_auth_ok,
    input  wire         i_core_tag_valid,
    output wire         o_core_tag_ready,

    output wire [ 63:0] o_m_axi_araddr,
    output reg  [  7:0] o_m_axi_arlen,
    output wire [  2:0] o_m_axi_arsize,
    output wire [  1:0] o_m_axi_arburst,
    output reg          o_m_axi_arvalid,
    input  wire         i_m_axi_arready,

    input  wire [127:0] i_m_axi_rdata,
    input  wire [  1:0] i_m_axi_rresp,
    input  wire         i_m_axi_rlast,
    input  wire         i_m_axi_rvalid,
    output wire         o_m_axi_rready,

    output wire [ 63:0] o_m_axi_awaddr,
    output reg  [  7:0] o_m_axi_awlen,
    output wire [  2:0] o_m_axi_awsize,
    output wire [  1:0] o_m_axi_awburst,
    output reg          o_m_axi_awvalid,
    input  wire         i_m_axi_awready,

    output wire [127:0] o_m_axi_wdata,
    output wire [ 15:0] o_m_axi_wstrb,
    output wire         o_m_axi_wlast,
    output wire         o_m_axi_wvalid,
    input  wire         i_m_axi_wready,

    input  wire [  1:0] i_m_axi_bresp,
    input  wire         i_m_axi_bvalid,
    output wire         o_m_axi_bready
);
    localparam [2:0] ST_IDLE = 3'd0, ST_DESC_AR = 3'd1, ST_DESC = 3'd2,
                     ST_CMD = 3'd3, ST_AR = 3'd4, ST_DATA = 3'd5, ST_WAIT = 3'd6;
    localparam [1:0] ST_WR_IDLE = 2'd0, ST_WR_DATA = 2'd1, ST_WR_RESP = 2'd2;
    localparam [63:0] LP_BASE = 64'h00000008_00000000;

    reg [  2:0] r_rd_state;
    reg [  1:0] r_wr_state;
    reg [  7:0] r_rd_page, r_wr_page;
    reg [ 15:0] r_rd_rem, r_wr_rem;
    reg [  7:0] r_rd_cnt, r_wr_cnt;
    reg         r_tag_done, r_auth_ok;
    reg [127:0] r_wr_data;
    reg [ 15:0] r_wr_strb;
    reg         r_wr_valid;

    // Trang 0 chứa mô tả. Giới hạn 255 trang nguồn bảo đảm cả hai chiều đều vừa.
    wire [20:0] w_aad_pad = {1'b0, o_aad_len[19:0]} + 21'd15;
    wire [20:0] w_msg_pad = {1'b0, o_msg_len[19:0]} + 21'd15;
    wire [17:0] w_beats   = {1'b0, w_aad_pad[20:4]} + {1'b0, w_msg_pad[20:4]};
    wire w_bad_len = (|o_aad_len[31:20]) || (|o_msg_len[31:20]) || (w_beats > 18'd65280);

    // Mỗi burst chưa phải cuối chiếm trọn một trang. ARLEN và AWLEN bằng số beat trừ 1.
    wire [7:0] w_rd_len = (|r_rd_rem[15:8]) ? 8'hff : r_rd_rem[7:0] - 8'd1;
    wire [7:0] w_wr_len = (|r_wr_rem[15:8]) ? 8'hff : r_wr_rem[7:0] - 8'd1;
    wire w_rd_fire = i_m_axi_rvalid && o_m_axi_rready;
    wire w_wr_fire = o_m_axi_wvalid && i_m_axi_wready;
    wire w_desc    = (r_rd_state == ST_DESC);
    wire w_desc_end = w_desc && w_rd_fire && i_m_axi_rlast;
    wire w_fault = (i_clear && o_busy) || (w_desc_end && w_bad_len) ||
                   (w_rd_fire && ((i_m_axi_rresp != 2'b00) || (i_m_axi_rlast != (r_rd_cnt == 8'd0)))) ||
                   (o_m_axi_bready && i_m_axi_bvalid && (i_m_axi_bresp != 2'b00));
    wire w_stop = o_err || w_fault;

    assign o_m_axi_araddr = {LP_BASE[63:20], r_rd_page, 12'd0};
    assign o_m_axi_awaddr = {LP_BASE[63:21], 1'b1, r_wr_page, 12'd0};
    assign o_busy           = (r_rd_state != ST_IDLE);
    assign o_cmd_valid      = (r_rd_state == ST_CMD) && !o_err;
    assign o_core_data      = i_m_axi_rdata;
    assign o_core_valid     = (r_rd_state == ST_DATA) && i_m_axi_rvalid && !o_err;
    assign o_m_axi_rready   = w_desc || ((r_rd_state == ST_DATA) && (i_core_ready || o_err));
    assign o_core_tag_ready = 1'b1;
    assign o_m_axi_arsize   = 3'd4;
    assign o_m_axi_arburst  = 2'b01;
    assign o_m_axi_awsize   = 3'd4;
    assign o_m_axi_awburst  = 2'b01;

    // Giữ beat đang chờ đến khi được nhận, kể cả khi có lệnh hủy.
    assign o_core_ready   = !o_err && !r_wr_valid && (r_wr_rem != 16'd0) &&
                            ((r_wr_state == ST_WR_DATA) || (r_wr_state == ST_WR_IDLE &&
                             (r_rd_state == ST_AR || r_rd_state == ST_DATA || r_rd_state == ST_WAIT)));
    assign o_m_axi_wdata  = r_wr_data;
    assign o_m_axi_wstrb  = r_wr_valid ? r_wr_strb : 16'd0;
    assign o_m_axi_wlast  = (r_wr_cnt == 8'd0);
    assign o_m_axi_wvalid = (r_wr_state == ST_WR_DATA) && (r_wr_valid || o_err);
    assign o_m_axi_bready = (r_wr_state == ST_WR_RESP) && !o_m_axi_awvalid;

    always @(posedge i_clk) begin
        if (!i_rst_n) begin
            r_rd_state      <= ST_IDLE;
            r_rd_page       <= 8'd0;
            r_rd_cnt        <= 8'd0;
            r_rd_rem        <= 16'd0;
            r_tag_done      <= 1'b0;
            o_done          <= 1'b0;
            o_auth_ok       <= 1'b0;
            o_err           <= 1'b0;
            o_tag           <= 128'd0;
            o_m_axi_arvalid <= 1'b0;
        end
        else begin
            if (w_fault) begin
                o_err <= 1'b1;
                o_tag <= 128'd0;
            end
            else if (i_core_tag_valid && !o_err) begin
                o_tag      <= i_core_tag;
                r_auth_ok  <= i_core_auth_ok;
                r_tag_done <= 1'b1;
            end
            case (r_rd_state)
                ST_IDLE: begin
                    if (i_clear || i_start) begin
                        o_done     <= 1'b0;
                        o_auth_ok  <= 1'b0;
                        o_err      <= 1'b0;
                        o_tag      <= 128'd0;
                        r_tag_done <= 1'b0;
                    end
                    if (i_start) begin
                        r_rd_page       <= 8'd0;
                        o_m_axi_arlen   <= 8'd2;
                        o_m_axi_arvalid <= 1'b1;
                        r_rd_cnt        <= 8'd2;
                        r_rd_state      <= ST_DESC_AR;
                    end
                end
                ST_DESC_AR: begin
                    if (i_m_axi_arready) begin
                        o_m_axi_arvalid <= 1'b0;
                        r_rd_page       <= 8'd1;
                        r_rd_state      <= ST_DESC;
                    end
                end
                ST_DESC: begin
                    if (w_rd_fire) begin
                        r_rd_cnt <= r_rd_cnt - 8'd1;
                        case (r_rd_cnt)
                            8'd2: begin
                                o_aad_len <= i_m_axi_rdata[31:0];
                                o_msg_len <= i_m_axi_rdata[63:32];
                                o_decrypt <= i_m_axi_rdata[64];
                            end
                            8'd1: o_nonce <= i_m_axi_rdata[95:0];
                            8'd0: o_expected_tag <= i_m_axi_rdata;
                            default: ;
                        endcase
                        if (i_m_axi_rlast) begin
                            r_rd_rem   <= w_beats[15:0];
                            r_rd_state <= w_stop ? ST_WAIT : ST_CMD;
                        end
                    end
                end
                ST_CMD: begin
                    if (w_stop || i_cmd_ready) begin
                        r_rd_state <= (w_stop || r_rd_rem == 16'd0) ? ST_WAIT : ST_AR;
                    end
                end
                ST_AR: begin
                    if (!o_m_axi_arvalid) begin
                        o_m_axi_arlen   <= w_rd_len;
                        o_m_axi_arvalid <= !w_stop;
                        if (w_stop) begin
                            r_rd_state <= ST_WAIT;
                        end
                    end
                    else if (i_m_axi_arready) begin
                        o_m_axi_arvalid <= 1'b0;
                        r_rd_page       <= r_rd_page + 8'd1;
                        r_rd_rem        <= (r_rd_rem > 16'd256) ? r_rd_rem - 16'd256 : 16'd0;
                        r_rd_cnt        <= o_m_axi_arlen;
                        r_rd_state      <= ST_DATA;
                    end
                end
                ST_DATA: begin
                    if (w_rd_fire) begin
                        r_rd_cnt <= r_rd_cnt - 8'd1;
                        if (i_m_axi_rlast) begin
                            r_rd_state <= (r_rd_rem == 16'd0 || w_stop) ? ST_WAIT : ST_AR;
                        end
                    end
                end
                ST_WAIT: begin
                    if ((r_wr_state == ST_WR_IDLE) && (o_err || (r_tag_done && r_wr_rem == 16'd0))) begin
                        o_done     <= 1'b1;
                        o_auth_ok  <= !w_stop && r_auth_ok;
                        r_rd_state <= ST_IDLE;
                    end
                end
                default: r_rd_state <= ST_IDLE;
            endcase
        end
    end

    // AW và W có thể đến theo thứ tự bất kỳ. Chỉ kết thúc burst sau phản hồi B.
    always @(posedge i_clk) begin
        if (!i_rst_n) begin
            r_wr_state      <= ST_WR_IDLE;
            r_wr_page       <= 8'd0;
            r_wr_cnt        <= 8'd0;
            r_wr_rem        <= 16'd0;
            r_wr_valid      <= 1'b0;
            o_m_axi_awvalid <= 1'b0;
        end
        else begin
            if (w_desc_end) begin
                r_wr_page <= 8'd0;
                r_wr_rem  <= w_msg_pad[19:4];
            end
            if (o_m_axi_awvalid && i_m_axi_awready) begin
                o_m_axi_awvalid <= 1'b0;
            end
            if (o_core_ready && i_core_valid && !w_stop) begin
                r_wr_data  <= i_core_data;
                r_wr_strb  <= i_core_keep;
                r_wr_valid <= 1'b1;
                if (r_wr_state == ST_WR_IDLE) begin
                    o_m_axi_awlen   <= w_wr_len;
                    o_m_axi_awvalid <= 1'b1;
                    r_wr_cnt        <= w_wr_len;
                    r_wr_state      <= ST_WR_DATA;
                end
            end
            if (w_wr_fire) begin
                r_wr_valid <= 1'b0;
                r_wr_cnt   <= r_wr_cnt - 8'd1;
                if (o_m_axi_wlast) begin
                    r_wr_state <= ST_WR_RESP;
                end
            end
            if (o_m_axi_bready && i_m_axi_bvalid) begin
                r_wr_page  <= r_wr_page + 8'd1;
                r_wr_rem   <= (r_wr_rem > 16'd256) ? r_wr_rem - 16'd256 : 16'd0;
                r_wr_state <= ST_WR_IDLE;
            end
        end
    end
endmodule
`default_nettype wire
