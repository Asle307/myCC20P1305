`default_nettype none
//------------------------------------------------------------------------------
// File name   : aead_top.v
// Author      : Asle307
// Project     : myCC20P1305
// Description : One RFC 8439 record, with a shared streaming MAC and tag check.
//------------------------------------------------------------------------------
`timescale 1ns/1ps
module aead_top (
    input  wire         i_clk,
    input  wire         i_rst_n,

    input  wire [255:0] i_key,
    input  wire [127:0] i_tag,
    input  wire [ 95:0] i_nonce,
    input  wire [ 31:0] i_aad_len,
    input  wire [ 31:0] i_msg_len,
    input  wire         i_decrypt,
    input  wire         i_cmd_valid,
    output wire         o_cmd_ready,

    input  wire [127:0] i_data,
    input  wire         i_valid,
    output wire         o_ready,

    output reg  [127:0] o_data,
    output reg  [ 15:0] o_keep,
    output reg          o_last,
    output reg          o_valid,
    input  wire         i_ready,

    output wire [127:0] o_tag,
    output wire         o_auth_ok,
    output wire         o_tag_valid,
    input  wire         i_tag_ready
);
    localparam [3:0] ST_IDLE   = 4'd0,
                     ST_KEY    = 4'd1,
                     ST_AAD    = 4'd2,
                     ST_MSG    = 4'd3,
                     ST_LENGTH = 4'd4,
                     ST_FINAL  = 4'd5,
                     ST_ADD    = 4'd6,
                     ST_TAG    = 4'd7;

    reg [  3:0] r_state;
    reg [  1:0] r_lane;
    reg [ 31:0] r_aad_len, r_msg_len, r_left;
    reg [127:0] r_expected, r_s, r_low, r_tag;
    reg         r_decrypt;

    wire [511:0] w_stream;
    wire [127:0] w_r, w_plain_xor, w_padded, w_mac_block;
    wire [129:0] w_h;
    wire [130:0] w_plus_five;
    wire [ 15:0] w_keep;
    wire         w_start, w_stop, w_init, w_stream_valid, w_advance;
    wire         w_mac_ready, w_mac_valid, w_payload, w_accept, w_last;
    reg  [127:0] r_mask;
    integer      byte_index;

    assign o_cmd_ready = (r_state == ST_IDLE);
    assign w_start     = i_cmd_valid && o_cmd_ready;
    assign w_stop      = o_tag_valid && i_tag_ready;
    assign w_init      = (r_state == ST_KEY) && w_stream_valid;
    assign w_r         = w_stream[127:0] & 128'h0ffffffc_0ffffffc_0ffffffc_0fffffff;

    // Hold each 512-bit keystream block until all four slices have transferred.
    assign w_payload   = (r_state == ST_MSG);
    assign w_advance   = w_init || (w_accept && w_payload && (r_lane == 2'd3));
    assign w_plain_xor = i_data ^ w_stream[{r_lane, 7'd0} +: 128];
    assign w_last      = (r_left <= 32'd16);
    assign w_keep      = (r_left >= 32'd16) ? 16'hffff : (16'd1 << r_left[3:0]) - 16'd1;
    always @(*) begin
        for (byte_index = 0; byte_index < 16; byte_index = byte_index + 1) begin
            r_mask[byte_index * 8 +: 8] = {8{w_keep[byte_index]}};
        end
    end

    // Both directions authenticate ciphertext, never provisional plaintext.
    assign w_padded    = ((w_payload && !r_decrypt) ? w_plain_xor : i_data) & r_mask;
    assign w_mac_block = (r_state == ST_LENGTH) ? {32'd0, r_msg_len, 32'd0, r_aad_len} : w_padded;
    assign o_ready     = w_mac_ready && ((r_state == ST_AAD) ||
                         (w_payload && w_stream_valid && (!o_valid || i_ready)));
    assign w_accept    = i_valid && o_ready;
    assign w_mac_valid = w_accept || (r_state == ST_LENGTH);

    chacha20 u_stream (
        .i_clk   (i_clk),
        .i_rst_n (i_rst_n),

        .i_key   (i_key),
        .i_nonce (i_nonce),
        .i_start (w_start),
        .i_stop  (w_stop),

        .o_block (w_stream),
        .o_valid (w_stream_valid),
        .i_ready (w_advance)
    );

    poly1305 u_mac (
        .i_clk   (i_clk),
        .i_rst_n (i_rst_n),

        .i_r     (w_r),
        .i_init  (w_init),

        .i_block (w_mac_block),
        .i_valid (w_mac_valid),
        .o_ready (w_mac_ready),

        .o_h     (w_h)
    );

    // h < 2^130. Carry out of h + 5 selects the canonical residue mod 2^130-5.
    assign w_plus_five = {1'b0, w_h} + 131'd5;
    assign o_tag       = r_decrypt ? 128'd0 : r_tag;
    assign o_auth_ok   = !r_decrypt || (r_tag == r_expected);
    assign o_tag_valid = (r_state == ST_TAG) && !o_valid;

    always @(posedge i_clk) begin
        if (w_start) begin
            r_expected <= i_tag;
            r_decrypt  <= i_decrypt;
            r_aad_len  <= i_aad_len;
            r_msg_len  <= i_msg_len;
        end
        if (w_init) begin
            r_s <= w_stream[255:128];
        end
        if (w_accept && w_payload) begin
            o_data <= w_plain_xor & r_mask;
            o_keep <= w_keep;
            o_last <= w_last;
        end
        if (r_state == ST_FINAL && w_mac_ready) begin
            r_low <= w_plus_five[130] ? w_plus_five[127:0] : w_h[127:0];
        end
        if (r_state == ST_ADD) begin
            r_tag <= r_low + r_s;
        end
    end

    always @(posedge i_clk) begin
        if (!i_rst_n) begin
            r_state <= ST_IDLE;
            r_left  <= 32'd0;
            r_lane  <= 2'd0;
            o_valid <= 1'b0;
        end
        else begin
            if (w_accept && w_payload) begin
                o_valid <= 1'b1;
            end
            else if (i_ready) begin
                o_valid <= 1'b0;
            end
            case (r_state)
                ST_IDLE: begin
                    if (w_start) begin
                        r_state <= ST_KEY;
                        r_lane  <= 2'd0;
                    end
                end
                ST_KEY: begin
                    if (w_init) begin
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
                    if (w_accept) begin
                        if (w_payload) begin
                            r_lane <= r_lane + 2'd1;
                        end
                        if (w_last) begin
                            r_left  <= r_msg_len;
                            r_state <= (!w_payload && r_msg_len != 32'd0) ? ST_MSG : ST_LENGTH;
                        end
                        else begin
                            r_left <= r_left - 32'd16;
                        end
                    end
                end
                ST_LENGTH: begin
                    if (w_mac_ready) begin
                        r_state <= ST_FINAL;
                    end
                end
                ST_FINAL: begin
                    if (w_mac_ready) begin
                        r_state <= ST_ADD;
                    end
                end
                ST_ADD: r_state <= ST_TAG;
                ST_TAG: begin
                    if (w_stop) begin
                        r_state <= ST_IDLE;
                    end
                end
                default: r_state <= ST_IDLE;
            endcase
        end
    end
endmodule
`default_nettype wire
