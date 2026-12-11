`default_nettype none

//------------------------------------------------------------------------------
// File name   : p1305_dsp_fold_5x26.v
// Author      : Asle307
// Project     : myCC20P1305
// Description : 3-stage fabric reduction and carry-select modulo 2^130 - 5 fold
//               for 20 partial products plus a 129-bit delayed addend.
//------------------------------------------------------------------------------

(* use_dsp = "no", multstyle = "logic" *)
module p1305_dsp_fold_5x26 (
    input  wire          i_clk,

    input  wire [1199:0] i_q_flat,
    input  wire [ 128:0] i_c,

    output wire [ 129:0] o_y_comb
);

    wire [59:0] w_q [0:4][0:3];
    wire [25:0] w_c [0:4];

    genvar i, j;
    generate
        for (i = 0; i < 5; i = i + 1) begin : g_row
            for (j = 0; j < 4; j = j + 1) begin : g_pair
                assign w_q[i][j] = i_q_flat[(i * 4 + j) * 60 +: 60];
            end
        end
        for (i = 0; i < 4; i = i + 1) begin : g_c_lo
            assign w_c[i] = i_c[i * 26 +: 26];
        end
    endgenerate
    assign w_c[4] = {1'b0, i_c[128:104]};

    // Stage 5: group weight 2^(26*m) (x1) and weight 2^(130 + 26*m) (x5).
    // Disjoint bit slices are packed into 26-bit lanes and summed via a
    // balanced ternary tree. Max x1 < 2^29, max x5 < 2^29.
    reg [29:0] r_sum_x1 [0:4];
    reg [28:0] r_sum_x5 [0:4];

    // Stage 6: column sums col[m] = x1[m] + 5*x5[m] (<= 42*(2^26-1) < 2^32)
    // and 6-bit high-carry fold into 27-bit limbs r_z[0..4] (<= 2^26 + 64).
    reg [26:0] r_z [0:4];

    // Packed 26-bit addends per column (combinational inputs to Stage 5).
    wire [25:0] w_x1_0_a = w_q[0][0][25:0];
    wire [25:0] w_x1_0_b = w_c[0];

    wire [25:0] w_x1_1_a = w_q[0][0][51:26];
    wire [25:0] w_x1_1_b = {w_q[0][1][17:0], 8'd0};
    wire [25:0] w_x1_1_c = w_q[1][0][25:0];
    wire [25:0] w_x1_1_d = w_c[1];

    wire [25:0] w_x1_2_a = {w_q[0][2][9:0], 8'd0, w_q[0][0][59:52]};
    wire [25:0] w_x1_2_b = w_q[0][1][43:18];
    wire [25:0] w_x1_2_c = w_q[1][0][51:26];
    wire [25:0] w_x1_2_d = {w_q[1][1][17:0], 8'd0};
    wire [25:0] w_x1_2_e = w_q[2][0][25:0];
    wire [25:0] w_x1_2_f = w_c[2];

    wire [25:0] w_x1_3_a = {w_q[1][2][9:0], w_q[0][1][59:44]};
    wire [25:0] w_x1_3_b = w_q[0][2][35:10];
    wire [25:0] w_x1_3_c = {w_q[0][3][1:0], 16'd0, w_q[1][0][59:52]};
    wire [25:0] w_x1_3_d = w_q[1][1][43:18];
    wire [25:0] w_x1_3_e = {w_q[2][1][17:0], 8'd0};
    wire [25:0] w_x1_3_f = w_q[2][0][51:26];
    wire [25:0] w_x1_3_g = w_q[3][0][25:0];
    wire [25:0] w_x1_3_h = w_c[3];

    wire [25:0] w_x1_4_a = {w_q[1][3][1:0], w_q[0][2][59:36]};
    wire [25:0] w_x1_4_b = w_q[0][3][27:2];
    wire [25:0] w_x1_4_c = {w_q[2][2][9:0], w_q[1][1][59:44]};
    wire [25:0] w_x1_4_d = w_q[1][2][35:10];
    wire [25:0] w_x1_4_e = {w_q[3][1][17:0], w_q[2][0][59:52]};
    wire [25:0] w_x1_4_f = w_q[2][1][43:18];
    wire [25:0] w_x1_4_g = w_q[3][0][51:26];
    wire [25:0] w_x1_4_h = w_q[4][0][25:0];
    wire [25:0] w_x1_4_i = w_c[4];

    wire [25:0] w_x5_0_a = w_q[0][3][53:28];
    wire [25:0] w_x5_0_b = {w_q[2][3][1:0], w_q[1][2][59:36]};
    wire [25:0] w_x5_0_c = w_q[1][3][27:2];
    wire [25:0] w_x5_0_d = {w_q[3][2][9:0], w_q[2][1][59:44]};
    wire [25:0] w_x5_0_e = w_q[2][2][35:10];
    wire [25:0] w_x5_0_f = {w_q[4][1][17:0], w_q[3][0][59:52]};
    wire [25:0] w_x5_0_g = w_q[3][1][43:18];
    wire [25:0] w_x5_0_h = w_q[4][0][51:26];

    wire [25:0] w_x5_1_a = w_q[1][3][53:28];
    wire [25:0] w_x5_1_b = {w_q[3][3][1:0], w_q[2][2][59:36]};
    wire [25:0] w_x5_1_c = w_q[2][3][27:2];
    wire [25:0] w_x5_1_d = {w_q[4][2][9:0], w_q[3][1][59:44]};
    wire [25:0] w_x5_1_e = w_q[3][2][35:10];
    wire [25:0] w_x5_1_f = {18'd0, w_q[4][0][59:52]};
    wire [25:0] w_x5_1_g = w_q[4][1][43:18];

    wire [25:0] w_x5_2_a = w_q[2][3][53:28];
    wire [25:0] w_x5_2_b = {w_q[4][3][1:0], w_q[3][2][59:36]};
    wire [25:0] w_x5_2_c = w_q[3][3][27:2];
    wire [25:0] w_x5_2_d = {10'd0, w_q[4][1][59:44]};
    wire [25:0] w_x5_2_e = w_q[4][2][35:10];

    wire [25:0] w_x5_3_a = w_q[3][3][53:28];
    wire [25:0] w_x5_3_b = {2'd0, w_q[4][2][59:36]};
    wire [25:0] w_x5_3_c = w_q[4][3][27:2];

    wire [25:0] w_x5_4_a = w_q[4][3][53:28];

    // Stage 5 balanced ternary tree wires.
    wire [27:0] w_t1_2_0 = {2'b00, w_x1_2_a} + {2'b00, w_x1_2_b} + {2'b00, w_x1_2_c};
    wire [27:0] w_t1_2_1 = {2'b00, w_x1_2_d} + {2'b00, w_x1_2_e} + {2'b00, w_x1_2_f};

    wire [27:0] w_t1_3_0 = {2'b00, w_x1_3_a} + {2'b00, w_x1_3_b} + {2'b00, w_x1_3_c};
    wire [27:0] w_t1_3_1 = {2'b00, w_x1_3_d} + {2'b00, w_x1_3_e} + {2'b00, w_x1_3_f};
    wire [27:0] w_t1_3_2 = {2'b00, w_x1_3_g} + {2'b00, w_x1_3_h};

    wire [27:0] w_t1_4_0 = {2'b00, w_x1_4_a} + {2'b00, w_x1_4_b} + {2'b00, w_x1_4_c};
    wire [27:0] w_t1_4_1 = {2'b00, w_x1_4_d} + {2'b00, w_x1_4_e} + {2'b00, w_x1_4_f};
    wire [27:0] w_t1_4_2 = {2'b00, w_x1_4_g} + {2'b00, w_x1_4_h} + {2'b00, w_x1_4_i};

    wire [27:0] w_t5_0_0 = {2'b00, w_x5_0_a} + {2'b00, w_x5_0_b} + {2'b00, w_x5_0_c};
    wire [27:0] w_t5_0_1 = {2'b00, w_x5_0_d} + {2'b00, w_x5_0_e} + {2'b00, w_x5_0_f};
    wire [27:0] w_t5_0_2 = {2'b00, w_x5_0_g} + {2'b00, w_x5_0_h};

    wire [27:0] w_t5_1_0 = {2'b00, w_x5_1_a} + {2'b00, w_x5_1_b} + {2'b00, w_x5_1_c};
    wire [27:0] w_t5_1_1 = {2'b00, w_x5_1_d} + {2'b00, w_x5_1_e} + {2'b00, w_x5_1_f};

    wire [27:0] w_t5_2_0 = {2'b00, w_x5_2_a} + {2'b00, w_x5_2_b} + {2'b00, w_x5_2_c};
    wire [27:0] w_t5_2_1 = {2'b00, w_x5_2_d} + {2'b00, w_x5_2_e};

    // Stage 6 combinational column sums and 6-bit carries.
    wire [31:0] w_col [0:4];
    wire [ 5:0] w_hi  [0:4];

    generate
        for (i = 0; i < 5; i = i + 1) begin : g_col
            assign w_col[i] = {2'b00, r_sum_x1[i]}
                             + {3'b000, r_sum_x5[i]}
                             + {1'b0, r_sum_x5[i], 2'b00};
            assign w_hi[i]  = w_col[i][31:26];
        end
    endgenerate

    always @(posedge i_clk) begin
        r_sum_x1[0] <= {4'd0, w_x1_0_a} + {4'd0, w_x1_0_b};
        r_sum_x1[1] <= {4'd0, w_x1_1_a} + {4'd0, w_x1_1_b} + {4'd0, w_x1_1_c} + {4'd0, w_x1_1_d};
        r_sum_x1[2] <= {2'b00, w_t1_2_0} + {2'b00, w_t1_2_1};
        r_sum_x1[3] <= {2'b00, w_t1_3_0} + {2'b00, w_t1_3_1} + {2'b00, w_t1_3_2};
        r_sum_x1[4] <= {2'b00, w_t1_4_0} + {2'b00, w_t1_4_1} + {2'b00, w_t1_4_2};

        r_sum_x5[0] <= {1'b0, w_t5_0_0} + {1'b0, w_t5_0_1} + {1'b0, w_t5_0_2};
        r_sum_x5[1] <= {1'b0, w_t5_1_0} + {1'b0, w_t5_1_1} + {3'b000, w_x5_1_g};
        r_sum_x5[2] <= {1'b0, w_t5_2_0} + {1'b0, w_t5_2_1};
        r_sum_x5[3] <= {3'b000, w_x5_3_a} + {3'b000, w_x5_3_b} + {3'b000, w_x5_3_c};
        r_sum_x5[4] <= {3'b000, w_x5_4_a};

        r_z[0] <= {1'b0, w_col[0][25:0]}
                + {21'd0, w_hi[4]}
                + {19'd0, w_hi[4], 2'b00};
        r_z[1] <= {1'b0, w_col[1][25:0]} + {21'd0, w_hi[0]};
        r_z[2] <= {1'b0, w_col[2][25:0]} + {21'd0, w_hi[1]};
        r_z[3] <= {1'b0, w_col[3][25:0]} + {21'd0, w_hi[2]};
        r_z[4] <= {1'b0, w_col[4][25:0]} + {21'd0, w_hi[3]};
    end

    // Stage 7: 27-bit carry-select across 5 limbs plus single overflow fold +5.
    // Proof: if r_z[4][26] == 1, then r_z[4][25:0] <= 13, so total sum < 2^130
    // and w_ovf == 0; thus s0_a and +5 never apply simultaneously.
    wire [25:0] w_lo   [0:4];
    wire        w_cz   [0:4];
    wire [26:0] w_s0_a;
    wire [26:0] w_s0_b;
    wire [26:0] w_sm_0 [1:4];
    wire [26:0] w_sm_1 [1:4];
    wire        w_cin_a [1:4];
    wire        w_cin_b [1:4];
    wire        w_ovf;

    generate
        for (i = 0; i < 5; i = i + 1) begin : g_z_unpack
            assign w_lo[i] = r_z[i][25:0];
            assign w_cz[i] = r_z[i][26];
        end
    endgenerate

    assign w_s0_a = {1'b0, w_lo[0]} + (w_cz[4] ? 27'd5 : 27'd0);
    assign w_s0_b = {1'b0, w_lo[0]} + 27'd5;

    generate
        for (i = 1; i < 5; i = i + 1) begin : g_limb_cs
            assign w_sm_0[i] = {1'b0, w_lo[i]} + {26'd0, w_cz[i - 1]};
            assign w_sm_1[i] = {1'b0, w_lo[i]} + {25'd0, w_cz[i - 1], ~w_cz[i - 1]};
        end
    endgenerate

    assign w_cin_a[1] = w_s0_a[26];
    assign w_cin_a[2] = w_cin_a[1] ? w_sm_1[1][26] : w_sm_0[1][26];
    assign w_cin_a[3] = w_cin_a[2] ? w_sm_1[2][26] : w_sm_0[2][26];
    assign w_cin_a[4] = w_cin_a[3] ? w_sm_1[3][26] : w_sm_0[3][26];
    assign w_ovf      = w_cin_a[4] ? w_sm_1[4][26] : w_sm_0[4][26];

    assign w_cin_b[1] = w_s0_b[26];
    assign w_cin_b[2] = w_cin_b[1] ? w_sm_1[1][26] : w_sm_0[1][26];
    assign w_cin_b[3] = w_cin_b[2] ? w_sm_1[2][26] : w_sm_0[2][26];
    assign w_cin_b[4] = w_cin_b[3] ? w_sm_1[3][26] : w_sm_0[3][26];

    assign o_y_comb[25:0]    = w_ovf ? w_s0_b[25:0] : w_s0_a[25:0];
    assign o_y_comb[51:26]   = (w_ovf ? w_cin_b[1] : w_cin_a[1]) ? w_sm_1[1][25:0] : w_sm_0[1][25:0];
    assign o_y_comb[77:52]   = (w_ovf ? w_cin_b[2] : w_cin_a[2]) ? w_sm_1[2][25:0] : w_sm_0[2][25:0];
    assign o_y_comb[103:78]  = (w_ovf ? w_cin_b[3] : w_cin_a[3]) ? w_sm_1[3][25:0] : w_sm_0[3][25:0];
    assign o_y_comb[129:104] = (w_ovf ? w_cin_b[4] : w_cin_a[4]) ? w_sm_1[4][25:0] : w_sm_0[4][25:0];

endmodule

`default_nettype wire
