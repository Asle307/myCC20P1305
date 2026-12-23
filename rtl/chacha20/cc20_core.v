`default_nettype none
`timescale 1ns/1ps
module cc20_core (
    input  wire         i_clk,
    input  wire         i_rst_n,

    input  wire [255:0] i_key,
    input  wire [ 95:0] i_nonce,
    input  wire         i_start,
    input  wire         i_stop,

    output wire [127:0] o_data,
    output wire         o_valid,
    input  wire         i_ready
);
    localparam [127:0] LP_SIGMA       = 128'h6b206574_79622d32_3320646e_61707865;
    // Bắt đầu B ở bước 21 để lệch pha với A nhưng vẫn đi từ vòng cột.
    // Khi không bị chặn, khoảng cách khởi động luân phiên 21 và 19 chu kỳ.
    localparam [  5:0] LP_SLOT_B_PREV = 6'd20;
    localparam [  5:0] LP_SLOT_B      = 6'd21;
    localparam [  5:0] LP_LAST        = 6'd39;

    reg [255:0] r_key;
    reg [ 95:0] r_nonce;

    always @(posedge i_clk) begin
        if (i_start) begin
            r_key   <= i_key;
            r_nonce <= i_nonce;
        end
    end

    reg [31:0] r_counter;
    reg [ 5:0] r_step;
    reg        r_active;
    reg        r_first;
    reg        r_pending;
    reg        r_b_started;

    // Giữ cả hai tầng QR cho đến khi bộ tách nhận ma trận vừa hoàn tất.
    wire w_serializer_ready;
    wire w_clk_en = r_active && (!r_pending || w_serializer_ready);

    always @(posedge i_clk) begin
        if (!i_rst_n) begin
            r_active    <= 1'b0;
            r_first     <= 1'b0;
            r_pending   <= 1'b0;
            r_b_started <= 1'b0;
            r_step      <= 6'd0;
            r_counter   <= 32'd0;
        end
        else begin
            if (i_start || i_stop) begin
                r_active    <= i_start && !i_stop;
                r_first     <= i_start && !i_stop;
                r_pending   <= 1'b0;
                r_b_started <= 1'b0;
                r_step      <= 6'd0;
                r_counter   <= 32'd0;
            end
            else if (w_clk_en) begin
                r_first   <= (r_step == LP_LAST) || (r_step == LP_SLOT_B_PREV);
                r_pending <= (r_step == LP_LAST) ||
                             ((r_step == LP_SLOT_B_PREV) && r_b_started);
                if (r_step == LP_SLOT_B) begin
                    r_b_started <= 1'b1;
                end
                if (r_step == LP_LAST) begin
                    r_step <= 6'd0;
                end
                else begin
                    r_step <= r_step + 6'd1;
                end
                if (r_first) begin
                    r_counter <= r_counter + 32'd1;
                end
            end
        end
    end

    // Khi nhận nhóm 0 của khối N, mạch khởi động N+2 và tăng bộ đếm lên N+3.
    // Lượt mới phải đợi nhóm 0 kế tiếp nên nhóm 3 vẫn dùng N dù có chu kỳ chờ.
    wire [ 31:0] w_feed_counter = r_counter - 32'd3;
    wire [511:0] w_seed         = {r_nonce, r_counter,      r_key, LP_SIGMA};
    wire [511:0] w_feed         = {r_nonce, w_feed_counter, r_key, LP_SIGMA};
    wire [511:0] w_matrix;

    cc20_round u_round (
        .i_clk      (i_clk),
        .i_clk_en   (w_clk_en),

        .i_seed     (w_seed),
        .i_first    (r_first),
        .i_diagonal (r_step[1]),

        .o_matrix   (w_matrix)
    );

    wire [127:0] w_beat_words;
    wire [  1:0] w_beat_lane;
    wire         w_beat_valid;
    wire         w_beat_ready;
    wire         w_flush = i_start || i_stop;

    cc20_serializer u_serializer (
        .i_clk      (i_clk),
        .i_rst_n    (i_rst_n),

        .i_matrix   (w_matrix),
        .i_flush    (w_flush),
        .i_valid    (r_pending),
        .o_ready    (w_serializer_ready),

        .o_words    (w_beat_words),
        .o_lane     (w_beat_lane),
        .o_valid    (w_beat_valid),
        .i_ready    (w_beat_ready)
    );

    cc20_feedforward u_feedforward (
        .i_clk      (i_clk),
        .i_rst_n    (i_rst_n),

        .i_seed     (w_feed),
        .i_words    (w_beat_words),
        .i_lane     (w_beat_lane),
        .i_flush    (w_flush),
        .i_valid    (w_beat_valid),
        .o_ready    (w_beat_ready),

        .o_data     (o_data),
        .o_valid    (o_valid),
        .i_ready    (i_ready)
    );
endmodule
`default_nettype wire
