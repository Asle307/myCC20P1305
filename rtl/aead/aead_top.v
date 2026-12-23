`default_nettype none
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

    output wire [127:0] o_data,
    output wire [ 15:0] o_keep,
    output wire         o_last,
    output wire         o_valid,
    input  wire         i_ready,

    output wire [127:0] o_tag,
    output wire         o_auth_ok,
    output wire         o_tag_valid,
    input  wire         i_tag_ready
);
    reg  r_decrypt;
    wire w_start, w_stop, w_init, w_load_s_en;

    wire [127:0] w_stream;
    wire         w_stream_valid, w_advance;

    wire [129:0] w_h;
    wire         w_h_ge_p;
    wire [127:0] w_r, w_mac_block, w_lengths;
    wire         w_mac_ready, w_mac_valid, w_send_lengths;

    wire [15:0] w_keep;
    wire        w_last, w_payload, w_push;
    wire        w_reduce_en, w_add_en;

    // Chốt tag đầu vào ngay khi nhận lệnh giải mã; r_decrypt chỉ cập nhật sau cạnh này.
    wire w_expected_en = w_start && i_decrypt;

    always @(posedge i_clk) begin
        if (w_start) begin
            r_decrypt <= i_decrypt;
        end
    end

    aead_control u_control (
        .i_clk          (i_clk),
        .i_rst_n        (i_rst_n),

        .i_aad_len      (i_aad_len),
        .i_msg_len      (i_msg_len),
        .i_cmd_valid    (i_cmd_valid),
        .o_cmd_ready    (o_cmd_ready),
        .o_start        (w_start),
        .o_stop         (w_stop),

        .i_valid        (i_valid),
        .o_ready        (o_ready),
        .i_out_valid    (o_valid),
        .i_out_ready    (i_ready),

        .i_stream_valid (w_stream_valid),
        .o_advance      (w_advance),
        .o_init         (w_init),
        .o_load_s_en    (w_load_s_en),

        .o_lengths      (w_lengths),
        .i_mac_ready    (w_mac_ready),
        .o_mac_valid    (w_mac_valid),
        .o_send_lengths (w_send_lengths),

        .o_keep         (w_keep),
        .o_last         (w_last),
        .o_payload      (w_payload),
        .o_push         (w_push),

        .o_reduce_en    (w_reduce_en),
        .o_add_en       (w_add_en),
        .o_tag_valid    (o_tag_valid),
        .i_tag_ready    (i_tag_ready)
    );

    cc20_core u_stream (
        .i_clk      (i_clk),
        .i_rst_n    (i_rst_n),

        .i_key      (i_key),
        .i_nonce    (i_nonce),
        .i_start    (w_start),
        .i_stop     (w_stop),

        .o_data     (w_stream),
        .o_valid    (w_stream_valid),
        .i_ready    (w_advance)
    );

    aead_datapath u_datapath (
        .i_clk          (i_clk),
        .i_rst_n        (i_rst_n),

        .i_stream       (w_stream),
        .i_data         (i_data),
        .i_keep         (w_keep),
        .i_last         (w_last),
        .i_decrypt      (r_decrypt),
        .i_payload      (w_payload),
        .i_push         (w_push),

        .i_lengths      (w_lengths),
        .o_mac_block    (w_mac_block),
        .i_send_lengths (w_send_lengths),

        .o_data         (o_data),
        .o_keep         (o_keep),
        .o_last         (o_last),
        .o_valid        (o_valid),
        .i_ready        (i_ready)
    );

    // Khối 0: w_init chốt r đã clamping ở beat đầu, w_load_s_en chốt s ở beat thứ hai.
    assign w_r = w_stream & 128'h0ffffffc_0ffffffc_0ffffffc_0fffffff;

    // i_last của Poly1305 đánh dấu khối độ dài, không phải beat payload cuối.
    p1305_core u_mac (
        .i_clk      (i_clk),
        .i_rst_n    (i_rst_n),

        .i_r        (w_r),
        .i_init     (w_init),

        .i_block    (w_mac_block),
        .i_valid    (w_mac_valid),
        .i_last     (w_send_lengths),
        .o_ready    (w_mac_ready),

        .o_h        (w_h),
        .o_h_ge_p   (w_h_ge_p)
    );

    aead_tag u_tag (
        .i_clk          (i_clk),

        .i_expected     (i_tag),
        .i_expected_en  (w_expected_en),
        .i_decrypt      (r_decrypt),

        .i_s            (w_stream),
        .i_load_s_en    (w_load_s_en),

        .i_h            (w_h),
        .i_h_ge_p       (w_h_ge_p),
        .i_reduce_en    (w_reduce_en),
        .i_add_en       (w_add_en),

        .i_tag_valid    (o_tag_valid),
        .o_tag          (o_tag),
        .o_auth_ok      (o_auth_ok)
    );
endmodule
`default_nettype wire
