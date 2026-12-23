`default_nettype none
`timescale 1ns/1ps
module aead_avalon_dma (
    input  wire         i_clk,
    input  wire         i_rst_n,

    output reg  [127:0] o_tag,
    input  wire         i_start,
    input  wire         i_clear,
    output wire         o_busy,
    output reg          o_done,
    output reg          o_auth_ok,
    output reg          o_err,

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

    output wire [ 31:0] o_avm_rd_addr,
    output reg  [  4:0] o_avm_rd_burstcount,
    output reg          o_avm_rd_read,
    input  wire         i_avm_rd_waitrequest,
    input  wire [127:0] i_avm_rd_readdata,
    input  wire [  1:0] i_avm_rd_response,
    input  wire         i_avm_rd_readdatavalid,

    output wire [ 31:0] o_avm_wr_addr,
    output wire [127:0] o_avm_wr_writedata,
    output wire [ 15:0] o_avm_wr_byteenable,
    output reg  [  4:0] o_avm_wr_burstcount,
    output wire         o_avm_wr_write,
    input  wire         i_avm_wr_waitrequest,
    input  wire [  1:0] i_avm_wr_response,
    input  wire         i_avm_wr_writeresponsevalid
);
    localparam [2:0] ST_IDLE     = 3'd0,
                     ST_DESC_REQ = 3'd1,
                     ST_DESC     = 3'd2,
                     ST_CMD      = 3'd3,
                     ST_DATA     = 3'd4,
                     ST_WAIT     = 3'd5;
    localparam [1:0] ST_WR_IDLE  = 2'd0,
                     ST_WR_DATA  = 2'd1,
                     ST_WR_RESP  = 2'd2;
    localparam [31:0] LP_BASE    = 32'h3fe0_0000;

    reg [  2:0] r_rd_state;
    reg [  1:0] r_wr_state;
    reg [ 15:0] r_rd_beat;
    reg [ 15:0] r_wr_beat;
    reg [ 15:0] r_rd_rem;
    reg [ 15:0] r_wr_rem;
    reg [  4:0] r_rd_inflight;
    reg [  4:0] r_wr_cnt;
    reg         r_tag_done;
    reg         r_auth_ok;
    reg [127:0] r_wr_data;
    reg [ 15:0] r_wr_strb;
    reg         r_wr_valid;

    (* ramstyle = "MLAB, no_rw_check" *) reg [127:0] r_rd_buf [0:31];
    reg [  4:0] r_fifo_wr_ptr;
    reg [  4:0] r_fifo_rd_ptr;
    reg [  5:0] r_fifo_cnt;
    reg [127:0] r_pipe_data;
    reg         r_pipe_valid;

    // Trang 0 chứa mô tả 48 byte. Giới hạn 255 trang nguồn bảo đảm cả hai chiều đều vừa.
    wire [20:0] w_aad_pad = {1'b0, o_aad_len[19:0]} + 21'd15;
    wire [20:0] w_msg_pad = {1'b0, o_msg_len[19:0]} + 21'd15;
    wire [17:0] w_beats   = {1'b0, w_aad_pad[20:4]} + {1'b0, w_msg_pad[20:4]};
    wire        w_bad_len = (|o_aad_len[31:20]) || (|o_msg_len[31:20]) || (w_beats > 18'd65280);

    // Mỗi burst tối đa 16 beat (256 byte) để khớp trực tiếp giới hạn AXI3 của f2h_axi_slave.
    wire [ 4:0] w_rd_burst = (r_rd_rem > 16'd16) ? 5'd16 : r_rd_rem[4:0];
    wire [ 4:0] w_wr_burst = (r_wr_rem > 16'd16) ? 5'd16 : r_wr_rem[4:0];
    wire        w_rd_req_fire = o_avm_rd_read && !i_avm_rd_waitrequest;
    wire        w_wr_fire     = o_avm_wr_write && !i_avm_wr_waitrequest;
    wire        w_desc_end    = (r_rd_state == ST_DESC) && i_avm_rd_readdatavalid && (r_rd_inflight == 5'd1);
    wire        w_rd_err      = i_avm_rd_readdatavalid && (i_avm_rd_response != 2'b00);
    wire        w_wr_err      = (r_wr_state == ST_WR_RESP) && i_avm_wr_writeresponsevalid && (i_avm_wr_response != 2'b00);
    wire        w_fault       = (i_clear && o_busy) || (w_desc_end && w_bad_len) || w_rd_err || w_wr_err;
    wire        w_stop        = o_err || w_fault;

    wire        w_fifo_push    = (r_rd_state == ST_DATA) && i_avm_rd_readdatavalid && !w_stop;
    wire        w_pipe_consume = o_core_valid && i_core_ready;
    wire        w_fifo_pop     = (r_fifo_cnt != 6'd0) && (!r_pipe_valid || w_pipe_consume) && !w_stop;
    wire        w_rd_can_issue = !o_avm_rd_read && (r_rd_inflight == 5'd0) && (r_rd_rem != 16'd0) &&
                                 ({1'b0, r_fifo_cnt} + {2'd0, w_rd_burst} <= 7'd32) && !w_stop;
    wire        w_rd_drained   = !o_avm_rd_read && (r_rd_inflight == 5'd0);

    assign o_avm_rd_addr    = {LP_BASE[31:20], r_rd_beat, 4'd0};
    assign o_avm_wr_addr    = {LP_BASE[31:21], 1'b1, r_wr_beat, 4'd0};
    assign o_busy           = (r_rd_state != ST_IDLE);
    assign o_cmd_valid      = (r_rd_state == ST_CMD) && !o_err;
    assign o_core_data      = r_pipe_data;
    assign o_core_valid     = r_pipe_valid && !o_err;
    assign o_core_tag_ready = 1'b1;

    // Giữ beat đang chờ đến khi được nhận, kể cả khi có lệnh hủy.
    assign o_core_ready        = !o_err && !r_wr_valid && (r_wr_rem != 16'd0) &&
                                 ((r_wr_state == ST_WR_DATA) ||
                                  ((r_wr_state == ST_WR_IDLE) &&
                                   ((r_rd_state == ST_DATA) || (r_rd_state == ST_WAIT))));
    assign o_avm_wr_writedata  = r_wr_data;
    assign o_avm_wr_byteenable = r_wr_valid ? r_wr_strb : 16'd0;
    assign o_avm_wr_write      = (r_wr_state == ST_WR_DATA) && (r_wr_valid || o_err);

    always @(posedge i_clk) begin
        if (w_fifo_push) begin
            r_rd_buf[r_fifo_wr_ptr] <= i_avm_rd_readdata;
        end
        if (w_fifo_pop) begin
            r_pipe_data <= r_rd_buf[r_fifo_rd_ptr];
        end
    end

    always @(posedge i_clk) begin
        if (!i_rst_n) begin
            r_rd_state          <= ST_IDLE;
            r_rd_beat           <= 16'd0;
            r_rd_rem            <= 16'd0;
            r_rd_inflight       <= 5'd0;
            r_tag_done          <= 1'b0;
            r_auth_ok           <= 1'b0;
            o_done              <= 1'b0;
            o_auth_ok           <= 1'b0;
            o_err               <= 1'b0;
            o_tag               <= 128'd0;
            o_avm_rd_read       <= 1'b0;
            o_avm_rd_burstcount <= 5'd1;
            r_fifo_wr_ptr       <= 5'd0;
            r_fifo_rd_ptr       <= 5'd0;
            r_fifo_cnt          <= 6'd0;
            r_pipe_valid        <= 1'b0;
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

            if (w_stop || (r_rd_state == ST_IDLE)) begin
                r_fifo_wr_ptr <= 5'd0;
                r_fifo_rd_ptr <= 5'd0;
                r_fifo_cnt    <= 6'd0;
                r_pipe_valid  <= 1'b0;
            end
            else begin
                if (w_fifo_push) begin
                    r_fifo_wr_ptr <= r_fifo_wr_ptr + 5'd1;
                end
                if (w_fifo_pop) begin
                    r_fifo_rd_ptr <= r_fifo_rd_ptr + 5'd1;
                    r_pipe_valid  <= 1'b1;
                end
                else if (w_pipe_consume) begin
                    r_pipe_valid <= 1'b0;
                end
                r_fifo_cnt <= r_fifo_cnt + {5'd0, w_fifo_push} - {5'd0, w_fifo_pop};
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
                        r_rd_beat           <= 16'd0;
                        o_avm_rd_burstcount <= 5'd3;
                        o_avm_rd_read       <= 1'b1;
                        r_rd_inflight       <= 5'd3;
                        r_rd_state          <= ST_DESC_REQ;
                    end
                end
                ST_DESC_REQ: begin
                    if (w_rd_req_fire) begin
                        o_avm_rd_read <= 1'b0;
                        r_rd_beat     <= 16'd256;
                        r_rd_state    <= ST_DESC;
                    end
                end
                ST_DESC: begin
                    if (i_avm_rd_readdatavalid) begin
                        r_rd_inflight <= r_rd_inflight - 5'd1;
                        case (r_rd_inflight)
                            5'd3: begin
                                o_aad_len <= i_avm_rd_readdata[31:0];
                                o_msg_len <= i_avm_rd_readdata[63:32];
                                o_decrypt <= i_avm_rd_readdata[64];
                            end
                            5'd2:    o_nonce        <= i_avm_rd_readdata[95:0];
                            5'd1:    o_expected_tag <= i_avm_rd_readdata;
                            default: ;
                        endcase
                        if (r_rd_inflight == 5'd1) begin
                            r_rd_rem   <= w_beats[15:0];
                            r_rd_state <= w_stop ? ST_WAIT : ST_CMD;
                        end
                    end
                end
                ST_CMD: begin
                    if (w_stop || i_cmd_ready) begin
                        r_rd_state <= (w_stop || (r_rd_rem == 16'd0)) ? ST_WAIT : ST_DATA;
                    end
                end
                ST_DATA: begin
                    if (w_rd_req_fire) begin
                        o_avm_rd_read <= 1'b0;
                        r_rd_beat     <= r_rd_beat + {11'd0, o_avm_rd_burstcount};
                        r_rd_rem      <= r_rd_rem - {11'd0, o_avm_rd_burstcount};
                    end
                    else if (w_rd_can_issue) begin
                        o_avm_rd_read       <= 1'b1;
                        o_avm_rd_burstcount <= w_rd_burst;
                        r_rd_inflight       <= w_rd_burst;
                    end

                    if (i_avm_rd_readdatavalid) begin
                        r_rd_inflight <= r_rd_inflight - 5'd1;
                    end

                    if (w_rd_drained && (w_stop || ((r_rd_rem == 16'd0) && (r_fifo_cnt == 6'd0) && !r_pipe_valid))) begin
                        r_rd_state <= ST_WAIT;
                    end
                end
                ST_WAIT: begin
                    if ((r_wr_state == ST_WR_IDLE) && (o_err || (r_tag_done && (r_wr_rem == 16'd0)))) begin
                        o_done     <= 1'b1;
                        o_auth_ok  <= !w_stop && r_auth_ok;
                        r_rd_state <= ST_IDLE;
                    end
                end
                default: r_rd_state <= ST_IDLE;
            endcase
        end
    end

    // Chỉ kết thúc burst ghi sau khi nhận đủ phản hồi writeresponsevalid.
    always @(posedge i_clk) begin
        if (!i_rst_n) begin
            r_wr_state          <= ST_WR_IDLE;
            r_wr_beat           <= 16'd0;
            r_wr_cnt            <= 5'd0;
            r_wr_rem            <= 16'd0;
            r_wr_valid          <= 1'b0;
            o_avm_wr_burstcount <= 5'd1;
        end
        else begin
            if (w_desc_end) begin
                r_wr_beat <= 16'd0;
                r_wr_rem  <= w_msg_pad[19:4];
            end
            if (o_core_ready && i_core_valid && !w_stop) begin
                r_wr_data  <= i_core_data;
                r_wr_strb  <= i_core_keep;
                r_wr_valid <= 1'b1;
                if (r_wr_state == ST_WR_IDLE) begin
                    o_avm_wr_burstcount <= w_wr_burst;
                    r_wr_cnt            <= w_wr_burst;
                    r_wr_state          <= ST_WR_DATA;
                end
            end
            if (w_wr_fire) begin
                r_wr_valid <= 1'b0;
                r_wr_cnt   <= r_wr_cnt - 5'd1;
                if (r_wr_cnt == 5'd1) begin
                    r_wr_state <= ST_WR_RESP;
                end
            end
            if ((r_wr_state == ST_WR_RESP) && i_avm_wr_writeresponsevalid) begin
                r_wr_beat  <= r_wr_beat + {11'd0, o_avm_wr_burstcount};
                r_wr_rem   <= r_wr_rem - {11'd0, o_avm_wr_burstcount};
                r_wr_state <= ST_WR_IDLE;
            end
        end
    end
endmodule
`default_nettype wire
