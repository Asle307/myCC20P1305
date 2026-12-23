`default_nettype none
`timescale 1ns/1ps
module aead_tag (
    input  wire         i_clk,

    input  wire [127:0] i_expected,
    input  wire         i_expected_en,
    input  wire         i_decrypt,

    input  wire [127:0] i_s,
    input  wire         i_load_s_en,

    input  wire [129:0] i_h,
    input  wire         i_h_ge_p,
    input  wire         i_reduce_en,
    input  wire         i_add_en,

    input  wire         i_tag_valid,
    output wire [127:0] o_tag,
    output wire         o_auth_ok
);
    reg [127:0] r_expected;
    reg [127:0] r_s;
    reg         r_carry_p;

    // Với H >= p, hiệu H - p chỉ từ 0 đến 4 nên ba bit thấp là đủ.
    wire [ 2:0] w_sub_lo = i_h[2:0] + 3'd5;

    wire [63:0] w_h_lo = i_h_ge_p ? {61'd0, w_sub_lo} : i_h[ 63: 0];
    wire [63:0] w_h_hi = i_h_ge_p ? 64'd0             : i_h[127:64];

    // Dùng chung bộ cộng 64 bit cho nửa thấp (i_reduce_en) và nửa cao (i_add_en).
    // Ghi đè từng nửa r_s trong khi i_h giữ nguyên từ ST_FINAL đến ST_TAG.
    wire [63:0] w_add_a   = i_reduce_en ? w_h_lo     : w_h_hi;
    wire [63:0] w_add_b   = i_reduce_en ? r_s[63:0]  : r_s[127:64];
    wire        w_add_cin = i_reduce_en ? 1'b0       : r_carry_p;
    wire [64:0] w_add_sum = {1'b0, w_add_a} + {1'b0, w_add_b} + {64'd0, w_add_cin};

    always @(posedge i_clk) begin
        if (i_expected_en) begin
            r_expected <= i_expected;
        end
        if (i_load_s_en) begin
            r_s <= i_s;
        end
        else if (i_reduce_en) begin
            r_s[63:0] <= w_add_sum[63:0];
            r_carry_p <= w_add_sum[64];
        end
        else if (i_add_en) begin
            r_s[127:64] <= w_add_sum[63:0];
        end
    end

    // Chỉ xuất r_s khi cả hai nửa đã chuyển từ khóa dùng một lần thành thẻ.
    assign o_tag     = (i_tag_valid && !i_decrypt) ? r_s : 128'd0;
    assign o_auth_ok = i_tag_valid && (!i_decrypt || (r_s == r_expected));
endmodule
`default_nettype wire
