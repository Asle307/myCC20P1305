`default_nettype none
`timescale 1ns/1ps
module p1305_digit_product (
    input  wire         i_clk,

    input  wire [937:0] i_values,

    output reg  [157:0] o_u,
    output reg  [  4:0] o_c
);
    wire [157:0] w_term [0:6];

    genvar g;
    generate
        for (g = 0; g < 7; g = g + 1) begin : g_align
            assign w_term[g] = {24'd0, i_values[134*g +: 134]} << (4*g);
        end
    endgenerate

    wire [157:0] w_csa_sum;
    wire [157:0] w_csa_carry;
    p1305_csa_7to2 #(
        .P_WIDTH    (158)
    ) u_csa_7to2 (
        .i_term0    (w_term[0]),
        .i_term1    (w_term[1]),
        .i_term2    (w_term[2]),

        .i_term3    (w_term[3]),
        .i_term4    (w_term[4]),
        .i_term5    (w_term[5]),

        .i_term6    (w_term[6]),

        .o_sum      (w_csa_sum),
        .o_carry    (w_csa_carry)
    );

    wire [26:0] w_ch0 = {1'b0, w_csa_sum[ 25:  0]} + {1'b0, w_csa_carry[ 25:  0]};
    wire [26:0] w_ch1 = {1'b0, w_csa_sum[ 51: 26]} + {1'b0, w_csa_carry[ 51: 26]};
    wire [26:0] w_ch2 = {1'b0, w_csa_sum[ 77: 52]} + {1'b0, w_csa_carry[ 77: 52]};
    wire [26:0] w_ch3 = {1'b0, w_csa_sum[103: 78]} + {1'b0, w_csa_carry[103: 78]};
    wire [26:0] w_ch4 = {1'b0, w_csa_sum[129:104]} + {1'b0, w_csa_carry[129:104]};
    wire [27:0] w_ch5 = w_csa_sum[157:130] + w_csa_carry[157:130];

    always @(posedge i_clk) begin
        o_u <= {w_ch5, w_ch4[25:0], w_ch3[25:0], w_ch2[25:0], w_ch1[25:0], w_ch0[25:0]};
        o_c <= {w_ch4[26], w_ch3[26], w_ch2[26], w_ch1[26], w_ch0[26]};
    end
endmodule
`default_nettype wire
