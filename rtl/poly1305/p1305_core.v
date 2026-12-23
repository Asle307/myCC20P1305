`default_nettype none
`timescale 1ns/1ps
module p1305_core (
    input  wire         i_clk,
    input  wire         i_rst_n,

    input  wire [127:0] i_r,
    input  wire         i_init,

    input  wire [127:0] i_block,
    input  wire         i_valid,
    input  wire         i_last,
    output wire         o_ready,

    output wire [129:0] o_h,
    output reg          o_h_ge_p
);
    reg [8:0] r_pipe;
    reg [8:0] r_finish_pipe;
    reg       r_bank_sel;

    wire       w_load_r2_en;
    wire [4:0] w_wr_addr;
    wire       w_wr_en;
    wire       w_square;
    wire       w_preload;
    wire       w_accept;
    wire       w_merge;
    wire       w_finish;

    p1305_control u_control (
        .i_clk          (i_clk),
        .i_rst_n        (i_rst_n),

        .i_init         (i_init),
        .i_valid        (i_valid),
        .i_last         (i_last),
        .i_done         (r_pipe[8]),
        .i_finish_done  (r_finish_pipe[8]),

        .o_wr_addr      (w_wr_addr),
        .o_wr_en        (w_wr_en),
        .o_load_r2_en   (w_load_r2_en),

        .o_ready        (o_ready),
        .o_square       (w_square),
        .o_preload      (w_preload),
        .o_accept       (w_accept),
        .o_merge        (w_merge),
        .o_finish       (w_finish)
    );

    wire w_start_op = w_square || w_accept || w_merge || w_finish;

    always @(posedge i_clk) begin
        if (!i_rst_n || i_init) begin
            r_pipe        <= 9'd0;
            r_finish_pipe <= 9'd0;
            r_bank_sel    <= 1'b0;
        end
        else begin
            r_pipe        <= {r_pipe[7:0],        w_start_op};
            r_finish_pipe <= {r_finish_pipe[7:0], w_finish};
            if (w_start_op) begin
                // Chọn bảng r² cho dữ liệu và A·r², bảng r cho bước bình phương và kết gói.
                r_bank_sel <= w_accept || w_merge;
            end
        end
    end

    wire [129:0] w_fold_result;
    wire [129:0] w_lane_current;

    // Chỉ năm giá trị lớn nhất biểu diễn bằng 130 bit mới cần trừ p.
    wire w_fold_ge_p = (&w_fold_result[129:3]) &&
                       (w_fold_result[2] || (&w_fold_result[1:0]));

    p1305_lanes u_lanes (
        .i_clk          (i_clk),
        .i_rst_n        (i_rst_n),

        .i_fold_result  (w_fold_result),
        .i_block        (i_block),

        .i_init         (i_init),
        .i_preload      (w_preload),
        .i_accept       (w_accept),
        .i_merge        (w_merge),

        .o_current      (w_lane_current)
    );

    wire [129:0] w_coeff_r;
    wire [129:0] w_load_coeff = i_init ? {2'd0, i_r} : w_fold_result;
    // Sau 9 chu kỳ, kết quả nhánh cuối đã sẵn sàng cho bước kết gói.
    wire [129:0] w_x          = w_square ? w_coeff_r : w_lane_current;
    wire [129:0] w_m          = w_accept ? {2'b01, i_block} : 130'd0;

    reg [111:0] r_x_low;
    reg [ 27:0] r_digit_addr;
    reg [129:0] r_addend;
    reg [129:0] r_addend_p;

    reg [ 27:0] w_next_digit;
    always @(*) begin
        if (w_start_op) begin
            w_next_digit = {10'd0, w_x[129:112]};
        end
        else if (r_pipe[0]) begin
            w_next_digit = r_x_low[111:84];
        end
        else if (r_pipe[1]) begin
            w_next_digit = r_x_low[83:56];
        end
        else if (r_pipe[2]) begin
            w_next_digit = r_x_low[55:28];
        end
        else begin
            w_next_digit = r_x_low[27:0];
        end
    end

    always @(posedge i_clk) begin
        if (w_start_op) begin
            r_x_low  <= w_x[111:0];
            r_addend <= w_m;
        end
        r_digit_addr <= w_next_digit;

        // Phép cộng cuối đã dùng xong số hạng trước khi có kết quả rút gọn.
        if (r_pipe[3] || r_finish_pipe[8]) begin
            r_addend_p <= (r_finish_pipe[3] || r_finish_pipe[8]) ? w_fold_result : r_addend;
        end
        // Chốt cờ so sánh cùng H trước khi cộng hai nửa thẻ.
        if (r_finish_pipe[8]) begin
            o_h_ge_p <= w_fold_ge_p;
        end
    end

    // Lõi AEAD chỉ lấy H sau khi ghép xong hai nhánh.
    assign o_h = r_addend_p;

    wire [937:0] w_values;

    p1305_kcm_lookup u_lookup (
        .i_clk      (i_clk),

        .i_coeff    (w_load_coeff),
        .i_load_en  (i_init || w_load_r2_en),

        .i_wr_addr  (w_wr_addr),
        .i_wr_en    (w_wr_en),

        .i_digits   (r_digit_addr),
        .i_bank_sel (r_bank_sel),

        .o_values   (w_values),
        .o_coeff    (w_coeff_r)
    );

    wire [131:0] w_sum;
    wire [  3:0] w_c;

    p1305_horner_mac u_mac (
        .i_clk      (i_clk),

        .i_values   (w_values),
        .i_addend   (r_addend_p),
        .i_first    (r_pipe[1]),
        .i_last     (r_pipe[5]),

        .o_sum      (w_sum),
        .o_c        (w_c)
    );

    p1305_fold u_fold (
        .i_clk  (i_clk),

        .i_sum  (w_sum),
        .i_c    (w_c),

        .o_h    (w_fold_result)
    );
endmodule
`default_nettype wire
