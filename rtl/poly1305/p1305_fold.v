`default_nettype none
`timescale 1ns/1ps
module p1305_fold (
    input  wire         i_clk,

    input  wire [131:0] i_sum,
    input  wire [  3:0] i_c,

    output reg  [129:0] o_h
);
    // Tầng 1: gấp hai bit [131:130] xuống [3:0] với hệ số 5.
    // Hai bộ cộng đưa bit nhớ vào các vị trí 26, 52, 78 và 102, không cần CSA.
    wire [32:0] w_low_sum  = {1'b0, i_sum[31:0]} +
                             {6'd0, i_c[0], 22'd0, i_sum[131:130], i_sum[131:130]};
    wire [98:0] w_high_sum = {1'b0, i_sum[129:32]} +
                             {28'd0, i_c[3], 23'd0, i_c[2], 25'd0, i_c[1], 20'd0};

    reg [31:0] r_low_p;
    reg [97:0] r_high_p;
    reg        r_low_carry_p;
    reg        r_high_carry_p;
    reg        r_low_wrap_on_five_p;
    reg        r_high_all1_p;

    always @(posedge i_clk) begin
        r_low_p              <= w_low_sum[31:0];
        r_high_p             <= w_high_sum[97:0];
        r_low_carry_p        <= w_low_sum[32];
        r_high_carry_p       <= w_high_sum[98];
        r_low_wrap_on_five_p <= w_low_sum[31:0] >= 32'hffff_fffb;
        r_high_all1_p        <= &w_high_sum[97:0];
    end

    // Khi có nhớ, phần thấp nhỏ hơn 2^27 và phần cao nhỏ hơn 2^71.
    // Cộng 5 vào phần thấp hoặc 1 vào phần cao không gây tràn lần nữa.
    wire        w_wrap       = r_high_carry_p || (r_low_carry_p && r_high_all1_p);
    wire        w_high_inc   = r_low_carry_p || (r_high_carry_p && r_low_wrap_on_five_p);
    wire [31:0] w_low_final  = r_low_p + (w_wrap ? 32'd5 : 32'd0);
    wire [97:0] w_high_final = r_high_p + {97'd0, w_high_inc};

    always @(posedge i_clk) begin
        o_h <= {w_high_final, w_low_final};
    end
endmodule
`default_nettype wire
