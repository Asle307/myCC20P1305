`default_nettype none
`timescale 1ns/1ps
module cc20_serializer (
    input  wire         i_clk,
    input  wire         i_rst_n,

    input  wire [511:0] i_matrix,
    input  wire         i_flush,
    input  wire         i_valid,
    output wire         o_ready,

    output wire [127:0] o_words,
    output wire [  1:0] o_lane,
    output wire         o_valid,
    input  wire         i_ready
);
    reg [383:0] r_tail;
    reg [  1:0] r_lane;
    reg         r_key_block;

    wire w_lane_zero  = (r_lane == 2'd0);
    assign o_ready    = w_lane_zero && i_ready;
    assign o_valid    = !w_lane_zero || i_valid;
    wire w_block_fire = i_valid && o_ready;
    wire w_beat_fire  = o_valid && i_ready;

    always @(posedge i_clk) begin
        if (!i_rst_n || i_flush) begin
            r_lane      <= 2'd0;
            r_key_block <= 1'b1;
        end
        else if (w_block_fire) begin
            r_lane <= 2'd1;
        end
        else if (w_beat_fire) begin
            // Khối 0 chỉ cấp khóa Poly1305 dài 256 bit ở hai nhóm đầu.
            r_lane      <= r_key_block ? 2'd0 : (r_lane + 2'd1);
            r_key_block <= 1'b0;
        end
    end

    always @(posedge i_clk) begin
        if (w_block_fire) begin
            r_tail <= i_matrix[511:128];
        end
    end

    // Nhóm 0 lấy trực tiếp từ ma trận, các nhóm sau lấy từ phần đã lưu.
    wire [511:0] w_matrix = {r_tail, i_matrix[127:0]};

    assign o_words = w_matrix[r_lane * 128 +: 128];
    assign o_lane  = r_lane;
endmodule
`default_nettype wire
