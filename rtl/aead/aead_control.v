`default_nettype none
`timescale 1ns/1ps
module aead_control (
    input  wire         i_clk,
    input  wire         i_rst_n,

    input  wire [ 31:0] i_aad_len,
    input  wire [ 31:0] i_msg_len,
    input  wire         i_cmd_valid,
    output wire         o_cmd_ready,
    output wire         o_start,
    output wire         o_stop,

    input  wire         i_valid,
    output wire         o_ready,
    input  wire         i_out_valid,
    input  wire         i_out_ready,

    input  wire         i_stream_valid,
    output wire         o_advance,
    output wire         o_init,
    output wire         o_load_s_en,

    output wire [127:0] o_lengths,
    input  wire         i_mac_ready,
    output wire         o_mac_valid,
    output wire         o_send_lengths,

    output wire [ 15:0] o_keep,
    output wire         o_last,
    output wire         o_payload,
    output wire         o_push,

    output wire         o_reduce_en,
    output wire         o_add_en,
    output wire         o_tag_valid,
    input  wire         i_tag_ready
);
    localparam [3:0] ST_IDLE   = 4'd0,
                     ST_KEY_R  = 4'd1,
                     ST_AAD    = 4'd2,
                     ST_MSG    = 4'd3,
                     ST_LENGTH = 4'd4,
                     ST_FINAL  = 4'd5,
                     ST_ADD    = 4'd6,
                     ST_TAG    = 4'd7,
                     ST_KEY_S  = 4'd8;

    reg [  3:0] r_state;
    reg [ 31:0] r_aad_len, r_msg_len, r_left;

    wire w_in_fire;

    assign o_cmd_ready = (r_state == ST_IDLE);
    assign o_start     = i_cmd_valid && o_cmd_ready;
    assign o_stop      = o_tag_valid && i_tag_ready;
    assign o_init      = (r_state == ST_KEY_R) && i_stream_valid;

    // AAD không dùng dòng khóa. Phần tải phải vào MAC và ngõ ra cùng lúc.
    assign o_payload   = (r_state == ST_MSG);
    assign o_ready     = i_mac_ready && ((r_state == ST_AAD) ||
                         (o_payload && i_stream_valid && (!i_out_valid || i_out_ready)));
    assign w_in_fire   = i_valid && o_ready;
    assign o_push      = w_in_fire && o_payload;
    assign o_load_s_en = (r_state == ST_KEY_S) && i_stream_valid;
    assign o_advance   = o_init || o_load_s_en || o_push;
    assign o_last      = (r_left <= 32'd16);
    assign o_keep      = (r_left >= 32'd16) ? 16'hffff : (16'd1 << r_left[3:0]) - 16'd1;

    assign o_lengths      = {32'd0, r_msg_len, 32'd0, r_aad_len};
    assign o_send_lengths = (r_state == ST_LENGTH);
    assign o_mac_valid    = w_in_fire || o_send_lengths;

    // Chờ bên nhận lấy beat cuối trước khi trả thẻ.
    assign o_reduce_en = (r_state == ST_FINAL) && i_mac_ready;
    assign o_add_en    = (r_state == ST_ADD);
    assign o_tag_valid = (r_state == ST_TAG) && !i_out_valid;

    always @(posedge i_clk) begin
        if (o_start) begin
            r_aad_len <= i_aad_len;
            r_msg_len <= i_msg_len;
        end
    end

    always @(posedge i_clk) begin
        if (!i_rst_n) begin
            r_state <= ST_IDLE;
            r_left  <= 32'd0;
        end
        else begin
            case (r_state)
                ST_IDLE: begin
                    if (o_start) begin
                        r_state <= ST_KEY_R;
                    end
                end
                ST_KEY_R: begin
                    if (o_init) begin
                        r_state <= ST_KEY_S;
                    end
                end
                ST_KEY_S: begin
                    if (o_load_s_en) begin
                        r_left <= (r_aad_len != 32'd0) ? r_aad_len : r_msg_len;
                        if (r_aad_len != 32'd0) begin
                            r_state <= ST_AAD;
                        end
                        else begin
                            r_state <= (r_msg_len != 32'd0) ? ST_MSG : ST_LENGTH;
                        end
                    end
                end
                ST_AAD, ST_MSG: begin
                    if (w_in_fire) begin
                        if (o_last) begin
                            r_left  <= r_msg_len;
                            r_state <= (!o_payload && r_msg_len != 32'd0) ? ST_MSG : ST_LENGTH;
                        end
                        else begin
                            r_left <= r_left - 32'd16;
                        end
                    end
                end
                ST_LENGTH: begin
                    if (i_mac_ready) begin
                        r_state <= ST_FINAL;
                    end
                end
                ST_FINAL: begin
                    if (i_mac_ready) begin
                        r_state <= ST_ADD;
                    end
                end
                ST_ADD: r_state <= ST_TAG;
                ST_TAG: begin
                    if (o_stop) begin
                        r_state <= ST_IDLE;
                    end
                end
                default: r_state <= ST_IDLE;
            endcase
        end
    end
endmodule
`default_nettype wire
