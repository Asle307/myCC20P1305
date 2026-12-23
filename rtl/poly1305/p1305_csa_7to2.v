`default_nettype none
`timescale 1ns/1ps
module p1305_csa_7to2 #(
    parameter P_WIDTH = 132
) (
    input  wire [P_WIDTH-1:0] i_term0,
    input  wire [P_WIDTH-1:0] i_term1,
    input  wire [P_WIDTH-1:0] i_term2,

    input  wire [P_WIDTH-1:0] i_term3,
    input  wire [P_WIDTH-1:0] i_term4,
    input  wire [P_WIDTH-1:0] i_term5,

    input  wire [P_WIDTH-1:0] i_term6,

    output wire [P_WIDTH-1:0] o_sum,
    output wire [P_WIDTH-1:0] o_carry
);
    wire [P_WIDTH-1:0] w_a [0:4];
    wire [P_WIDTH-1:0] w_b [0:4];
    wire [P_WIDTH-1:0] w_c [0:4];
    wire [P_WIDTH-1:0] w_sum [0:4];
    wire [P_WIDTH-1:0] w_carry [0:4];

    assign {w_a[0], w_b[0], w_c[0]} = {i_term0, i_term1, i_term2};
    assign {w_a[1], w_b[1], w_c[1]} = {i_term3, i_term4, i_term5};

    assign {w_a[2], w_b[2], w_c[2]} = {w_sum[0], w_carry[0], w_sum[1]};
    assign {w_a[3], w_b[3], w_c[3]} = {w_sum[2], w_carry[2], w_carry[1]};

    // Nén 7 → 5 → 4 → 3 → 2. Đưa i_term6 vào ở tầng cuối.
    assign {w_a[4], w_b[4], w_c[4]} = {w_sum[3], w_carry[3], i_term6};

    genvar g;
    generate
        for (g = 0; g < 5; g = g + 1) begin : g_csa
            assign w_sum[g]   = w_a[g] ^ w_b[g] ^ w_c[g];
            assign w_carry[g] = ((w_a[g] & w_b[g]) |
                                 (w_b[g] & w_c[g]) |
                                 (w_c[g] & w_a[g])) << 1'd1;
        end
    endgenerate

    assign o_sum   = w_sum[4];
    assign o_carry = w_carry[4];
endmodule
`default_nettype wire
