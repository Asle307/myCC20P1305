`default_nettype none

//------------------------------------------------------------------------------
// File name   : p1305_dsp_pairs.v
// Author      : Asle307
// Project     : myCC20P1305
// Description : 40-DSP behavioral multiplier array (5x4 pairs of 2-DSP
//               17-bit-shift cascades) for 130x130-bit Poly1305 multiplication.
//------------------------------------------------------------------------------

module p1305_dsp_pairs (
    input  wire          i_clk,

    input  wire [ 129:0] i_a,
    input  wire [ 129:0] i_b,

    output wire [1199:0] o_q_flat
);

    wire [ 25:0] w_a_limb [0:4];
    wire [ 16:0] w_b_dig  [0:7];

    genvar i, j;
    generate
        for (i = 0; i < 5; i = i + 1) begin : g_a_split
            assign w_a_limb[i] = i_a[i * 26 +: 26];
        end
        for (j = 0; j < 7; j = j + 1) begin : g_b_split
            assign w_b_dig[j] = i_b[j * 17 +: 17];
        end
    endgenerate
    assign w_b_dig[7] = {6'd0, i_b[129:119]};

    generate
        for (i = 0; i < 5; i = i + 1) begin : g_row
            for (j = 0; j < 4; j = j + 1) begin : g_pair
                // Pipeline aligns with DSP48E2 AREG/BREG/MREG/PREG and PCIN>>17:
                //   even: AREG=1, BREG=1, MREG=1, PREG=1 (outputs PCOUT and P[16:0])
                //   odd : AREG=2, BREG=2, MREG=1, PREG=1 (P_odd = a*b_odd + PCIN>>>17)
                // Max magnitude < 2^43 << 2^47, so 48-bit signed arithmetic never overflows.
                reg signed [26:0] r_ae;
                reg signed [17:0] r_be;
                reg signed [47:0] r_me;
                reg signed [47:0] r_pe;

                reg signed [17:0] r_bo1;
                reg signed [26:0] r_ao2;
                reg signed [17:0] r_bo2;
                reg signed [47:0] r_mo;
                reg signed [47:0] r_po;

                reg        [16:0] r_lo17;

                always @(posedge i_clk) begin
                    r_ae  <= $signed({1'b0, w_a_limb[i]});
                    r_be  <= $signed({1'b0, w_b_dig[j * 2]});
                    r_me  <= r_ae * r_be;
                    r_pe  <= r_me;

                    r_bo1 <= $signed({1'b0, w_b_dig[j * 2 + 1]});
                    r_ao2 <= r_ae;
                    r_bo2 <= r_bo1;
                    r_mo  <= r_ao2 * r_bo2;
                    r_po  <= (r_pe >>> 17) + r_mo;

                    r_lo17 <= r_pe[16:0];
                end

                if (j < 3) begin : g_q60
                    assign o_q_flat[(i * 4 + j) * 60 +: 60] = {r_po[42:0], r_lo17};
                end
                else begin : g_q54
                    assign o_q_flat[(i * 4 + j) * 60 +: 60] = {6'd0, r_po[36:0], r_lo17};
                end
            end
        end
    endgenerate

endmodule

`default_nettype wire
