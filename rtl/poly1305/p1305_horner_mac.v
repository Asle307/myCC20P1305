`default_nettype none
`timescale 1ns/1ps
module p1305_horner_mac (
    input  wire         i_clk,

    input  wire [937:0] i_values,
    input  wire [129:0] i_addend,
    input  wire         i_first,
    input  wire         i_last,

    output reg  [131:0] o_sum,
    output reg  [  3:0] o_c
);
    wire [157:0] w_u_p;
    wire [  4:0] w_uc_p;
    p1305_digit_product u_digit_product (
        .i_clk      (i_clk),

        .i_values   (i_values),

        .o_u        (w_u_p),
        .o_c        (w_uc_p)
    );

    wire [131:0] w_sum_fb = i_first ? 132'd0 : o_sum;
    wire [  3:0] w_c_fb   = i_first ?   4'd0 : o_c;

    // Gấp u[157:130], sum_fb[131:102] và các bit nhớ tại 2^130 với hệ số 5 = 1 + 4.
    // Tách 5 lần w_c_fb[3] thành 3 lần ở w_term2[1:0] và 2 lần ở w_term5[1:0].
    wire [131:0] w_term0 = {2'd0, w_u_p[129:0]};
    wire [131:0] w_term1 = {25'd0, w_c_fb[2], 1'b0, w_uc_p[3],
                            23'd0, w_c_fb[1], 1'b0, w_uc_p[2],
                            23'd0, w_c_fb[0], 1'b0, w_uc_p[1],
                            24'd0, w_u_p[157:130]};
    wire [131:0] w_term2 = {102'd0, w_u_p[157:130], w_c_fb[3], w_c_fb[3]};
    wire [131:0] w_term3 = {2'd0, w_sum_fb[101:0], 1'b0, w_uc_p[0],
                            23'd0, w_uc_p[4], 1'b0, w_uc_p[4]};
    wire [131:0] w_term4 = {102'd0, w_sum_fb[131:102]};
    wire [131:0] w_term5 = {100'd0, w_sum_fb[131:102], w_c_fb[3], 1'b0};
    wire [131:0] w_term6 = i_last ? {2'd0, i_addend} : 132'd0;

    wire [131:0] w_csa_sum;
    wire [131:0] w_csa_carry;
    p1305_csa_7to2 #(
        .P_WIDTH    (132)
    ) u_csa_7to2 (
        .i_term0    (w_term0),
        .i_term1    (w_term1),
        .i_term2    (w_term2),

        .i_term3    (w_term3),
        .i_term4    (w_term4),
        .i_term5    (w_term5),

        .i_term6    (w_term6),

        .o_sum      (w_csa_sum),
        .o_carry    (w_csa_carry)
    );

    // Cộng theo năm đoạn với mốc bit 102. Tổng dưới 2^132 nên đoạn cao không tràn.
    wire [26:0] w_ch0 = {1'b0, w_csa_sum[ 25:  0]} + {1'b0, w_csa_carry[ 25:  0]};
    wire [26:0] w_ch1 = {1'b0, w_csa_sum[ 51: 26]} + {1'b0, w_csa_carry[ 51: 26]};
    wire [26:0] w_ch2 = {1'b0, w_csa_sum[ 77: 52]} + {1'b0, w_csa_carry[ 77: 52]};
    wire [24:0] w_ch3 = {1'b0, w_csa_sum[101: 78]} + {1'b0, w_csa_carry[101: 78]};
    wire [29:0] w_ch4 = w_csa_sum[131:102] + w_csa_carry[131:102];

    always @(posedge i_clk) begin
        o_sum <= {w_ch4, w_ch3[23:0], w_ch2[25:0], w_ch1[25:0], w_ch0[25:0]};
        o_c   <= {w_ch3[24], w_ch2[26], w_ch1[26], w_ch0[26]};
    end
endmodule
`default_nettype wire
