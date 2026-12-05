`default_nettype none

module p1305_dsp_lane (
    input  wire               i_clk,
    input  wire signed [26:0] i_x,
    input  wire signed [17:0] i_key,
    output reg  signed [47:0] o_product
);
    reg  signed [26:0] r_a;
    reg  signed [17:0] r_b;
    (* use_dsp = "yes" *) reg signed [44:0] r_m;
    always @(posedge i_clk) begin
        r_a       <= i_x;
        r_b       <= i_key;
        r_m       <= r_a * r_b;
        o_product <= r_m + 48'sd0;
    end
endmodule

(* use_dsp = "no" *)
module p1305_dsp_mac (
    input  wire         i_clk,
    input  wire         i_rst_n,
    input  wire         i_valid,
    input  wire [134:0] i_x,
    input  wire [129:0] i_key,
    input  wire [128:0] i_block,
    output wire [239:0] o_columns,
    output wire         o_columns_valid,
    output wire [134:0] o_x,
    output wire         o_valid
);
    function signed [47:0] f_sum4;
        input signed [47:0] a;
        input signed [47:0] b;
        input signed [47:0] c;
        input signed [47:0] d;
        reg [47:0] ua, ub, uc, s1, c1;
        begin
            ua = a;
            ub = b;
            uc = c;
            s1 = ua ^ ub ^ uc;
            c1 = {(ua & ub) | (ub & uc) | (ua & uc), 1'b0};
            f_sum4 = $signed(s1) + $signed(c1) + d;
        end
    endfunction

    reg  [  8:0] r_valid;
    reg  [128:0] r_block [0:6];
    wire [129:0] w_block = {1'b0, r_block[6]};

    (* max_fanout = 4 *) reg signed [26:0] r_in_x_lo [0:4];
    (* max_fanout = 4 *) reg signed [26:0] r_in_x_hi [0:4];
    (* max_fanout = 5 *) reg signed [17:0] r_in_k    [0:7];

    wire signed [47:0] w_prod [0:39];
    reg  signed [47:0] r_t1_x1 [0:4][0:3];
    reg  signed [47:0] r_t1_x5 [0:4][0:3];
    reg  signed [47:0] r_sum_x1 [0:4];
    reg  signed [47:0] r_sum_x5 [0:4];
    reg  signed [47:0] r_col [0:4];
    wire signed [28:0] w_hi [0:4];
    reg  signed [28:0] r_z [0:4];
    wire signed [ 3:0] w_center [0:4];
    reg  signed [26:0] r_x [0:4];

    integer j;
    genvar r, c;
    generate
        for (r = 0; r < 5; r = r + 1) begin : g_row
            for (c = 0; c < 8; c = c + 1) begin : g_col
                wire signed [26:0] w_x_op = (c < 4) ? r_in_x_lo[r] : r_in_x_hi[r];
                p1305_dsp_lane u_lane (
                    .i_clk     (i_clk),
                    .i_x       (w_x_op),
                    .i_key     (r_in_k[c]),
                    .o_product (w_prod[r * 8 + c])
                );
            end
        end
    endgenerate

    wire signed [47:0] w_p_0_0 = w_prod[0];
    wire signed [47:0] w_p_0_1 = w_prod[1];
    wire signed [47:0] w_p_0_2 = w_prod[2];
    wire signed [47:0] w_p_0_3 = w_prod[3];
    wire signed [47:0] w_p_0_4 = w_prod[4];
    wire signed [47:0] w_p_0_5 = w_prod[5];
    wire signed [47:0] w_p_0_6 = w_prod[6];
    wire signed [47:0] w_p_0_7 = w_prod[7];
    wire signed [47:0] w_p_1_0 = w_prod[8];
    wire signed [47:0] w_p_1_1 = w_prod[9];
    wire signed [47:0] w_p_1_2 = w_prod[10];
    wire signed [47:0] w_p_1_3 = w_prod[11];
    wire signed [47:0] w_p_1_4 = w_prod[12];
    wire signed [47:0] w_p_1_5 = w_prod[13];
    wire signed [47:0] w_p_1_6 = w_prod[14];
    wire signed [47:0] w_p_1_7 = w_prod[15];
    wire signed [47:0] w_p_2_0 = w_prod[16];
    wire signed [47:0] w_p_2_1 = w_prod[17];
    wire signed [47:0] w_p_2_2 = w_prod[18];
    wire signed [47:0] w_p_2_3 = w_prod[19];
    wire signed [47:0] w_p_2_4 = w_prod[20];
    wire signed [47:0] w_p_2_5 = w_prod[21];
    wire signed [47:0] w_p_2_6 = w_prod[22];
    wire signed [47:0] w_p_2_7 = w_prod[23];
    wire signed [47:0] w_p_3_0 = w_prod[24];
    wire signed [47:0] w_p_3_1 = w_prod[25];
    wire signed [47:0] w_p_3_2 = w_prod[26];
    wire signed [47:0] w_p_3_3 = w_prod[27];
    wire signed [47:0] w_p_3_4 = w_prod[28];
    wire signed [47:0] w_p_3_5 = w_prod[29];
    wire signed [47:0] w_p_3_6 = w_prod[30];
    wire signed [47:0] w_p_3_7 = w_prod[31];
    wire signed [47:0] w_p_4_0 = w_prod[32];
    wire signed [47:0] w_p_4_1 = w_prod[33];
    wire signed [47:0] w_p_4_2 = w_prod[34];
    wire signed [47:0] w_p_4_3 = w_prod[35];
    wire signed [47:0] w_p_4_4 = w_prod[36];
    wire signed [47:0] w_p_4_5 = w_prod[37];
    wire signed [47:0] w_p_4_6 = w_prod[38];
    wire signed [47:0] w_p_4_7 = w_prod[39];

    wire signed [47:0] w_x1_m0 [0:15];
    assign w_x1_m0[ 0] = $signed({22'd0, w_p_0_0[25:0]});
    assign w_x1_m0[ 1] = $signed({22'd0, w_p_0_1[8:0], 17'd0});
    assign w_x1_m0[ 2] = 48'sd0;
    assign w_x1_m0[ 3] = 48'sd0;
    assign w_x1_m0[ 4] = 48'sd0;
    assign w_x1_m0[ 5] = 48'sd0;
    assign w_x1_m0[ 6] = 48'sd0;
    assign w_x1_m0[ 7] = 48'sd0;
    assign w_x1_m0[ 8] = 48'sd0;
    assign w_x1_m0[ 9] = 48'sd0;
    assign w_x1_m0[10] = 48'sd0;
    assign w_x1_m0[11] = 48'sd0;
    assign w_x1_m0[12] = 48'sd0;
    assign w_x1_m0[13] = 48'sd0;
    assign w_x1_m0[14] = 48'sd0;
    assign w_x1_m0[15] = 48'sd0;
    wire signed [47:0] w_x5_m0 [0:15];
    assign w_x5_m0[ 0] = (w_p_0_7 >>> 11);
    assign w_x5_m0[ 1] = (w_p_1_5 >>> 19);
    assign w_x5_m0[ 2] = (w_p_1_6 >>> 2);
    assign w_x5_m0[ 3] = $signed({22'd0, w_p_1_7[10:0], 15'd0});
    assign w_x5_m0[ 4] = (w_p_2_4 >>> 10);
    assign w_x5_m0[ 5] = $signed({22'd0, w_p_2_5[18:0], 7'd0});
    assign w_x5_m0[ 6] = $signed({22'd0, w_p_2_6[1:0], 24'd0});
    assign w_x5_m0[ 7] = (w_p_3_2 >>> 18);
    assign w_x5_m0[ 8] = (w_p_3_3 >>> 1);
    assign w_x5_m0[ 9] = $signed({22'd0, w_p_3_4[9:0], 16'd0});
    assign w_x5_m0[10] = (w_p_4_0 >>> 26);
    assign w_x5_m0[11] = (w_p_4_1 >>> 9);
    assign w_x5_m0[12] = $signed({22'd0, w_p_4_2[17:0], 8'd0});
    assign w_x5_m0[13] = $signed({22'd0, w_p_4_3[0:0], 25'd0});
    assign w_x5_m0[14] = 48'sd0;
    assign w_x5_m0[15] = 48'sd0;
    wire signed [47:0] w_x1_m1 [0:15];
    assign w_x1_m1[ 0] = (w_p_0_0 >>> 26);
    assign w_x1_m1[ 1] = (w_p_0_1 >>> 9);
    assign w_x1_m1[ 2] = $signed({22'd0, w_p_0_2[17:0], 8'd0});
    assign w_x1_m1[ 3] = $signed({22'd0, w_p_0_3[0:0], 25'd0});
    assign w_x1_m1[ 4] = $signed({22'd0, w_p_1_0[25:0]});
    assign w_x1_m1[ 5] = $signed({22'd0, w_p_1_1[8:0], 17'd0});
    assign w_x1_m1[ 6] = 48'sd0;
    assign w_x1_m1[ 7] = 48'sd0;
    assign w_x1_m1[ 8] = 48'sd0;
    assign w_x1_m1[ 9] = 48'sd0;
    assign w_x1_m1[10] = 48'sd0;
    assign w_x1_m1[11] = 48'sd0;
    assign w_x1_m1[12] = 48'sd0;
    assign w_x1_m1[13] = 48'sd0;
    assign w_x1_m1[14] = 48'sd0;
    assign w_x1_m1[15] = 48'sd0;
    wire signed [47:0] w_x5_m1 [0:15];
    assign w_x5_m1[ 0] = (w_p_1_7 >>> 11);
    assign w_x5_m1[ 1] = (w_p_2_5 >>> 19);
    assign w_x5_m1[ 2] = (w_p_2_6 >>> 2);
    assign w_x5_m1[ 3] = $signed({22'd0, w_p_2_7[10:0], 15'd0});
    assign w_x5_m1[ 4] = (w_p_3_4 >>> 10);
    assign w_x5_m1[ 5] = $signed({22'd0, w_p_3_5[18:0], 7'd0});
    assign w_x5_m1[ 6] = $signed({22'd0, w_p_3_6[1:0], 24'd0});
    assign w_x5_m1[ 7] = (w_p_4_2 >>> 18);
    assign w_x5_m1[ 8] = (w_p_4_3 >>> 1);
    assign w_x5_m1[ 9] = $signed({22'd0, w_p_4_4[9:0], 16'd0});
    assign w_x5_m1[10] = 48'sd0;
    assign w_x5_m1[11] = 48'sd0;
    assign w_x5_m1[12] = 48'sd0;
    assign w_x5_m1[13] = 48'sd0;
    assign w_x5_m1[14] = 48'sd0;
    assign w_x5_m1[15] = 48'sd0;
    wire signed [47:0] w_x1_m2 [0:15];
    assign w_x1_m2[ 0] = (w_p_0_2 >>> 18);
    assign w_x1_m2[ 1] = (w_p_0_3 >>> 1);
    assign w_x1_m2[ 2] = $signed({22'd0, w_p_0_4[9:0], 16'd0});
    assign w_x1_m2[ 3] = (w_p_1_0 >>> 26);
    assign w_x1_m2[ 4] = (w_p_1_1 >>> 9);
    assign w_x1_m2[ 5] = $signed({22'd0, w_p_1_2[17:0], 8'd0});
    assign w_x1_m2[ 6] = $signed({22'd0, w_p_1_3[0:0], 25'd0});
    assign w_x1_m2[ 7] = $signed({22'd0, w_p_2_0[25:0]});
    assign w_x1_m2[ 8] = $signed({22'd0, w_p_2_1[8:0], 17'd0});
    assign w_x1_m2[ 9] = 48'sd0;
    assign w_x1_m2[10] = 48'sd0;
    assign w_x1_m2[11] = 48'sd0;
    assign w_x1_m2[12] = 48'sd0;
    assign w_x1_m2[13] = 48'sd0;
    assign w_x1_m2[14] = 48'sd0;
    assign w_x1_m2[15] = 48'sd0;
    wire signed [47:0] w_x5_m2 [0:15];
    assign w_x5_m2[ 0] = (w_p_2_7 >>> 11);
    assign w_x5_m2[ 1] = (w_p_3_5 >>> 19);
    assign w_x5_m2[ 2] = (w_p_3_6 >>> 2);
    assign w_x5_m2[ 3] = $signed({22'd0, w_p_3_7[10:0], 15'd0});
    assign w_x5_m2[ 4] = (w_p_4_4 >>> 10);
    assign w_x5_m2[ 5] = $signed({22'd0, w_p_4_5[18:0], 7'd0});
    assign w_x5_m2[ 6] = $signed({22'd0, w_p_4_6[1:0], 24'd0});
    assign w_x5_m2[ 7] = 48'sd0;
    assign w_x5_m2[ 8] = 48'sd0;
    assign w_x5_m2[ 9] = 48'sd0;
    assign w_x5_m2[10] = 48'sd0;
    assign w_x5_m2[11] = 48'sd0;
    assign w_x5_m2[12] = 48'sd0;
    assign w_x5_m2[13] = 48'sd0;
    assign w_x5_m2[14] = 48'sd0;
    assign w_x5_m2[15] = 48'sd0;
    wire signed [47:0] w_x1_m3 [0:15];
    assign w_x1_m3[ 0] = (w_p_0_4 >>> 10);
    assign w_x1_m3[ 1] = $signed({22'd0, w_p_0_5[18:0], 7'd0});
    assign w_x1_m3[ 2] = $signed({22'd0, w_p_0_6[1:0], 24'd0});
    assign w_x1_m3[ 3] = (w_p_1_2 >>> 18);
    assign w_x1_m3[ 4] = (w_p_1_3 >>> 1);
    assign w_x1_m3[ 5] = $signed({22'd0, w_p_1_4[9:0], 16'd0});
    assign w_x1_m3[ 6] = (w_p_2_0 >>> 26);
    assign w_x1_m3[ 7] = (w_p_2_1 >>> 9);
    assign w_x1_m3[ 8] = $signed({22'd0, w_p_2_2[17:0], 8'd0});
    assign w_x1_m3[ 9] = $signed({22'd0, w_p_2_3[0:0], 25'd0});
    assign w_x1_m3[10] = $signed({22'd0, w_p_3_0[25:0]});
    assign w_x1_m3[11] = $signed({22'd0, w_p_3_1[8:0], 17'd0});
    assign w_x1_m3[12] = 48'sd0;
    assign w_x1_m3[13] = 48'sd0;
    assign w_x1_m3[14] = 48'sd0;
    assign w_x1_m3[15] = 48'sd0;
    wire signed [47:0] w_x5_m3 [0:15];
    assign w_x5_m3[ 0] = (w_p_3_7 >>> 11);
    assign w_x5_m3[ 1] = (w_p_4_5 >>> 19);
    assign w_x5_m3[ 2] = (w_p_4_6 >>> 2);
    assign w_x5_m3[ 3] = $signed({22'd0, w_p_4_7[10:0], 15'd0});
    assign w_x5_m3[ 4] = 48'sd0;
    assign w_x5_m3[ 5] = 48'sd0;
    assign w_x5_m3[ 6] = 48'sd0;
    assign w_x5_m3[ 7] = 48'sd0;
    assign w_x5_m3[ 8] = 48'sd0;
    assign w_x5_m3[ 9] = 48'sd0;
    assign w_x5_m3[10] = 48'sd0;
    assign w_x5_m3[11] = 48'sd0;
    assign w_x5_m3[12] = 48'sd0;
    assign w_x5_m3[13] = 48'sd0;
    assign w_x5_m3[14] = 48'sd0;
    assign w_x5_m3[15] = 48'sd0;
    wire signed [47:0] w_x1_m4 [0:15];
    assign w_x1_m4[ 0] = (w_p_0_5 >>> 19);
    assign w_x1_m4[ 1] = (w_p_0_6 >>> 2);
    assign w_x1_m4[ 2] = $signed({22'd0, w_p_0_7[10:0], 15'd0});
    assign w_x1_m4[ 3] = (w_p_1_4 >>> 10);
    assign w_x1_m4[ 4] = $signed({22'd0, w_p_1_5[18:0], 7'd0});
    assign w_x1_m4[ 5] = $signed({22'd0, w_p_1_6[1:0], 24'd0});
    assign w_x1_m4[ 6] = (w_p_2_2 >>> 18);
    assign w_x1_m4[ 7] = (w_p_2_3 >>> 1);
    assign w_x1_m4[ 8] = $signed({22'd0, w_p_2_4[9:0], 16'd0});
    assign w_x1_m4[ 9] = (w_p_3_0 >>> 26);
    assign w_x1_m4[10] = (w_p_3_1 >>> 9);
    assign w_x1_m4[11] = $signed({22'd0, w_p_3_2[17:0], 8'd0});
    assign w_x1_m4[12] = $signed({22'd0, w_p_3_3[0:0], 25'd0});
    assign w_x1_m4[13] = $signed({22'd0, w_p_4_0[25:0]});
    assign w_x1_m4[14] = $signed({22'd0, w_p_4_1[8:0], 17'd0});
    assign w_x1_m4[15] = 48'sd0;
    wire signed [47:0] w_x5_m4 [0:15];
    assign w_x5_m4[ 0] = (w_p_4_7 >>> 11);
    assign w_x5_m4[ 1] = 48'sd0;
    assign w_x5_m4[ 2] = 48'sd0;
    assign w_x5_m4[ 3] = 48'sd0;
    assign w_x5_m4[ 4] = 48'sd0;
    assign w_x5_m4[ 5] = 48'sd0;
    assign w_x5_m4[ 6] = 48'sd0;
    assign w_x5_m4[ 7] = 48'sd0;
    assign w_x5_m4[ 8] = 48'sd0;
    assign w_x5_m4[ 9] = 48'sd0;
    assign w_x5_m4[10] = 48'sd0;
    assign w_x5_m4[11] = 48'sd0;
    assign w_x5_m4[12] = 48'sd0;
    assign w_x5_m4[13] = 48'sd0;
    assign w_x5_m4[14] = 48'sd0;
    assign w_x5_m4[15] = 48'sd0;

    wire signed [47:0] w_col_shift_0 = r_col[4] >>> 26;
    assign w_hi[0]                 = w_col_shift_0[28:0];
    assign w_center[0]             = (r_z[0] >>> 26) + $signed({3'd0, r_z[0][25]});
    assign o_columns[0 +: 48]   = r_col[0];
    assign o_x[0 +: 27]         = r_x[0];
    wire signed [47:0] w_col_shift_1 = r_col[0] >>> 26;
    assign w_hi[1]                 = w_col_shift_1[28:0];
    assign w_center[1]             = (r_z[1] >>> 26) + $signed({3'd0, r_z[1][25]});
    assign o_columns[48 +: 48]   = r_col[1];
    assign o_x[27 +: 27]         = r_x[1];
    wire signed [47:0] w_col_shift_2 = r_col[1] >>> 26;
    assign w_hi[2]                 = w_col_shift_2[28:0];
    assign w_center[2]             = (r_z[2] >>> 26) + $signed({3'd0, r_z[2][25]});
    assign o_columns[96 +: 48]   = r_col[2];
    assign o_x[54 +: 27]         = r_x[2];
    wire signed [47:0] w_col_shift_3 = r_col[2] >>> 26;
    assign w_hi[3]                 = w_col_shift_3[28:0];
    assign w_center[3]             = (r_z[3] >>> 26) + $signed({3'd0, r_z[3][25]});
    assign o_columns[144 +: 48]   = r_col[3];
    assign o_x[81 +: 27]         = r_x[3];
    wire signed [47:0] w_col_shift_4 = r_col[3] >>> 26;
    assign w_hi[4]                 = w_col_shift_4[28:0];
    assign w_center[4]             = (r_z[4] >>> 26) + $signed({3'd0, r_z[4][25]});
    assign o_columns[192 +: 48]   = r_col[4];
    assign o_x[108 +: 27]         = r_x[4];

    // Compress 4 terms in 29 bits via 3:2 CSA + ternary add for m=0 r_z.
    wire [28:0] w_z0_a = {3'b000, r_col[0][25:0]};
    wire [28:0] w_z0_b = w_hi[0];
    wire [28:0] w_z0_c = {w_hi[0][26:0], 2'b00};
    wire [28:0] w_z0_s = w_z0_a ^ w_z0_b ^ w_z0_c;
    wire [28:0] w_z0_k = {(w_z0_a & w_z0_b) | (w_z0_b & w_z0_c) | (w_z0_a & w_z0_c), 1'b0};

    always @(posedge i_clk) begin
        r_t1_x1[0][0] <= f_sum4(w_x1_m0[0], w_x1_m0[1], w_x1_m0[2], w_x1_m0[3]);
        r_t1_x5[0][0] <= f_sum4(w_x5_m0[0], w_x5_m0[1], w_x5_m0[2], w_x5_m0[3]);
        r_t1_x1[0][1] <= f_sum4(w_x1_m0[4], w_x1_m0[5], w_x1_m0[6], w_x1_m0[7]);
        r_t1_x5[0][1] <= f_sum4(w_x5_m0[4], w_x5_m0[5], w_x5_m0[6], w_x5_m0[7]);
        r_t1_x1[0][2] <= f_sum4(w_x1_m0[8], w_x1_m0[9], w_x1_m0[10], w_x1_m0[11]);
        r_t1_x5[0][2] <= f_sum4(w_x5_m0[8], w_x5_m0[9], w_x5_m0[10], w_x5_m0[11]);
        r_t1_x1[0][3] <= f_sum4(w_x1_m0[12], w_x1_m0[13], w_x1_m0[14], w_x1_m0[15]);
        r_t1_x5[0][3] <= f_sum4(w_x5_m0[12], w_x5_m0[13], w_x5_m0[14], w_x5_m0[15]);
        r_sum_x1[0] <= f_sum4(r_t1_x1[0][0], r_t1_x1[0][1], r_t1_x1[0][2], r_t1_x1[0][3]);
        r_sum_x5[0] <= f_sum4(r_t1_x5[0][0], r_t1_x5[0][1], r_t1_x5[0][2], r_t1_x5[0][3]);
        r_col[0]    <= r_sum_x1[0] + r_sum_x5[0] + $signed({r_sum_x5[0][45:0], 2'b00});
        r_z[0]      <= $signed(w_z0_s) + $signed(w_z0_k) + $signed({3'b000, w_block[0 +: 26]});
        r_x[0]      <= $signed({r_z[0][25], r_z[0][25:0]}) + $signed({{23{w_center[4][3]}}, w_center[4]}) + $signed({{21{w_center[4][3]}}, w_center[4], 2'b00});
        r_t1_x1[1][0] <= f_sum4(w_x1_m1[0], w_x1_m1[1], w_x1_m1[2], w_x1_m1[3]);
        r_t1_x5[1][0] <= f_sum4(w_x5_m1[0], w_x5_m1[1], w_x5_m1[2], w_x5_m1[3]);
        r_t1_x1[1][1] <= f_sum4(w_x1_m1[4], w_x1_m1[5], w_x1_m1[6], w_x1_m1[7]);
        r_t1_x5[1][1] <= f_sum4(w_x5_m1[4], w_x5_m1[5], w_x5_m1[6], w_x5_m1[7]);
        r_t1_x1[1][2] <= f_sum4(w_x1_m1[8], w_x1_m1[9], w_x1_m1[10], w_x1_m1[11]);
        r_t1_x5[1][2] <= f_sum4(w_x5_m1[8], w_x5_m1[9], w_x5_m1[10], w_x5_m1[11]);
        r_t1_x1[1][3] <= f_sum4(w_x1_m1[12], w_x1_m1[13], w_x1_m1[14], w_x1_m1[15]);
        r_t1_x5[1][3] <= f_sum4(w_x5_m1[12], w_x5_m1[13], w_x5_m1[14], w_x5_m1[15]);
        r_sum_x1[1] <= f_sum4(r_t1_x1[1][0], r_t1_x1[1][1], r_t1_x1[1][2], r_t1_x1[1][3]);
        r_sum_x5[1] <= f_sum4(r_t1_x5[1][0], r_t1_x5[1][1], r_t1_x5[1][2], r_t1_x5[1][3]);
        r_col[1]    <= r_sum_x1[1] + r_sum_x5[1] + $signed({r_sum_x5[1][45:0], 2'b00});
        r_z[1]      <= $signed({3'b000, r_col[1][25:0]}) + w_hi[1] + $signed({3'b000, w_block[26 +: 26]});
        r_x[1]      <= $signed({r_z[1][25], r_z[1][25:0]}) + $signed({{23{w_center[0][3]}}, w_center[0]});
        r_t1_x1[2][0] <= f_sum4(w_x1_m2[0], w_x1_m2[1], w_x1_m2[2], w_x1_m2[3]);
        r_t1_x5[2][0] <= f_sum4(w_x5_m2[0], w_x5_m2[1], w_x5_m2[2], w_x5_m2[3]);
        r_t1_x1[2][1] <= f_sum4(w_x1_m2[4], w_x1_m2[5], w_x1_m2[6], w_x1_m2[7]);
        r_t1_x5[2][1] <= f_sum4(w_x5_m2[4], w_x5_m2[5], w_x5_m2[6], w_x5_m2[7]);
        r_t1_x1[2][2] <= f_sum4(w_x1_m2[8], w_x1_m2[9], w_x1_m2[10], w_x1_m2[11]);
        r_t1_x5[2][2] <= f_sum4(w_x5_m2[8], w_x5_m2[9], w_x5_m2[10], w_x5_m2[11]);
        r_t1_x1[2][3] <= f_sum4(w_x1_m2[12], w_x1_m2[13], w_x1_m2[14], w_x1_m2[15]);
        r_t1_x5[2][3] <= f_sum4(w_x5_m2[12], w_x5_m2[13], w_x5_m2[14], w_x5_m2[15]);
        r_sum_x1[2] <= f_sum4(r_t1_x1[2][0], r_t1_x1[2][1], r_t1_x1[2][2], r_t1_x1[2][3]);
        r_sum_x5[2] <= f_sum4(r_t1_x5[2][0], r_t1_x5[2][1], r_t1_x5[2][2], r_t1_x5[2][3]);
        r_col[2]    <= r_sum_x1[2] + r_sum_x5[2] + $signed({r_sum_x5[2][45:0], 2'b00});
        r_z[2]      <= $signed({3'b000, r_col[2][25:0]}) + w_hi[2] + $signed({3'b000, w_block[52 +: 26]});
        r_x[2]      <= $signed({r_z[2][25], r_z[2][25:0]}) + $signed({{23{w_center[1][3]}}, w_center[1]});
        r_t1_x1[3][0] <= f_sum4(w_x1_m3[0], w_x1_m3[1], w_x1_m3[2], w_x1_m3[3]);
        r_t1_x5[3][0] <= f_sum4(w_x5_m3[0], w_x5_m3[1], w_x5_m3[2], w_x5_m3[3]);
        r_t1_x1[3][1] <= f_sum4(w_x1_m3[4], w_x1_m3[5], w_x1_m3[6], w_x1_m3[7]);
        r_t1_x5[3][1] <= f_sum4(w_x5_m3[4], w_x5_m3[5], w_x5_m3[6], w_x5_m3[7]);
        r_t1_x1[3][2] <= f_sum4(w_x1_m3[8], w_x1_m3[9], w_x1_m3[10], w_x1_m3[11]);
        r_t1_x5[3][2] <= f_sum4(w_x5_m3[8], w_x5_m3[9], w_x5_m3[10], w_x5_m3[11]);
        r_t1_x1[3][3] <= f_sum4(w_x1_m3[12], w_x1_m3[13], w_x1_m3[14], w_x1_m3[15]);
        r_t1_x5[3][3] <= f_sum4(w_x5_m3[12], w_x5_m3[13], w_x5_m3[14], w_x5_m3[15]);
        r_sum_x1[3] <= f_sum4(r_t1_x1[3][0], r_t1_x1[3][1], r_t1_x1[3][2], r_t1_x1[3][3]);
        r_sum_x5[3] <= f_sum4(r_t1_x5[3][0], r_t1_x5[3][1], r_t1_x5[3][2], r_t1_x5[3][3]);
        r_col[3]    <= r_sum_x1[3] + r_sum_x5[3] + $signed({r_sum_x5[3][45:0], 2'b00});
        r_z[3]      <= $signed({3'b000, r_col[3][25:0]}) + w_hi[3] + $signed({3'b000, w_block[78 +: 26]});
        r_x[3]      <= $signed({r_z[3][25], r_z[3][25:0]}) + $signed({{23{w_center[2][3]}}, w_center[2]});
        r_t1_x1[4][0] <= f_sum4(w_x1_m4[0], w_x1_m4[1], w_x1_m4[2], w_x1_m4[3]);
        r_t1_x5[4][0] <= f_sum4(w_x5_m4[0], w_x5_m4[1], w_x5_m4[2], w_x5_m4[3]);
        r_t1_x1[4][1] <= f_sum4(w_x1_m4[4], w_x1_m4[5], w_x1_m4[6], w_x1_m4[7]);
        r_t1_x5[4][1] <= f_sum4(w_x5_m4[4], w_x5_m4[5], w_x5_m4[6], w_x5_m4[7]);
        r_t1_x1[4][2] <= f_sum4(w_x1_m4[8], w_x1_m4[9], w_x1_m4[10], w_x1_m4[11]);
        r_t1_x5[4][2] <= f_sum4(w_x5_m4[8], w_x5_m4[9], w_x5_m4[10], w_x5_m4[11]);
        r_t1_x1[4][3] <= f_sum4(w_x1_m4[12], w_x1_m4[13], w_x1_m4[14], w_x1_m4[15]);
        r_t1_x5[4][3] <= f_sum4(w_x5_m4[12], w_x5_m4[13], w_x5_m4[14], w_x5_m4[15]);
        r_sum_x1[4] <= f_sum4(r_t1_x1[4][0], r_t1_x1[4][1], r_t1_x1[4][2], r_t1_x1[4][3]);
        r_sum_x5[4] <= f_sum4(r_t1_x5[4][0], r_t1_x5[4][1], r_t1_x5[4][2], r_t1_x5[4][3]);
        r_col[4]    <= r_sum_x1[4] + r_sum_x5[4] + $signed({r_sum_x5[4][45:0], 2'b00});
        r_z[4]      <= $signed({3'b000, r_col[4][25:0]}) + w_hi[4] + $signed({3'b000, w_block[104 +: 26]});
        r_x[4]      <= $signed({r_z[4][25], r_z[4][25:0]}) + $signed({{23{w_center[3][3]}}, w_center[3]});
    end

    always @(posedge i_clk) begin
        if (!i_rst_n) begin
            r_valid <= 9'd0;
        end
        else begin
            r_valid <= {r_valid[7:0], i_valid};
        end
        for (j = 0; j < 5; j = j + 1) begin
            r_in_x_lo[j] <= $signed(i_x[j * 27 +: 27]);
            r_in_x_hi[j] <= $signed(i_x[j * 27 +: 27]);
        end
        for (j = 0; j < 7; j = j + 1) begin
            r_in_k[j] <= $signed({1'b0, i_key[j * 17 +: 17]});
        end
        r_in_k[7] <= $signed({7'd0, i_key[129:119]});
        r_block[0] <= i_block;
        for (j = 1; j < 7; j = j + 1) begin
            r_block[j] <= r_block[j - 1];
        end
    end

    assign o_columns_valid = r_valid[6];
    assign o_valid         = r_valid[8];
endmodule

`default_nettype wire
