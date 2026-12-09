`default_nettype none

//------------------------------------------------------------------------------
// File name   : p1305_dsp_align.v
// Author      : Asle307
// Project     : myCC20P1305
// Description : Shifts the DSP lane products into aligned x1 and x5 column
//               terms.
//------------------------------------------------------------------------------

(* use_dsp = "no", multstyle = "logic" *)
module p1305_dsp_align (
    input  wire [1919:0] i_products,

    output wire [3839:0] o_x1,
    output wire [3839:0] o_x5
);
    wire signed [47:0] w_prod [0:39];
    wire signed [47:0] w_x1 [0:4][0:15];
    wire signed [47:0] w_x5 [0:4][0:15];

    genvar i, j;
    generate
        for (i = 0; i < 40; i = i + 1) begin : g_product
            assign w_prod[i] = i_products[i * 48 +: 48];
        end
        for (i = 0; i < 5; i = i + 1) begin : g_row
            for (j = 0; j < 16; j = j + 1) begin : g_col
                assign o_x1[(i * 16 + j) * 48 +: 48] = w_x1[i][j];
                assign o_x5[(i * 16 + j) * 48 +: 48] = w_x5[i][j];
            end
        end
    endgenerate

    assign w_x1[0][ 0] = $signed({22'd0, w_prod[ 0][25:0]});
    assign w_x1[0][ 1] = $signed({22'd0, w_prod[ 1][ 8:0], 17'd0});
    assign w_x1[0][ 2] = 48'sd0;
    assign w_x1[0][ 3] = 48'sd0;
    assign w_x1[0][ 4] = 48'sd0;
    assign w_x1[0][ 5] = 48'sd0;
    assign w_x1[0][ 6] = 48'sd0;
    assign w_x1[0][ 7] = 48'sd0;
    assign w_x1[0][ 8] = 48'sd0;
    assign w_x1[0][ 9] = 48'sd0;
    assign w_x1[0][10] = 48'sd0;
    assign w_x1[0][11] = 48'sd0;
    assign w_x1[0][12] = 48'sd0;
    assign w_x1[0][13] = 48'sd0;
    assign w_x1[0][14] = 48'sd0;
    assign w_x1[0][15] = 48'sd0;

    assign w_x5[0][ 0] = (w_prod[ 7] >>> 11);
    assign w_x5[0][ 1] = (w_prod[13] >>> 19);
    assign w_x5[0][ 2] = (w_prod[14] >>>  2);
    assign w_x5[0][ 3] = $signed({22'd0, w_prod[15][10:0], 15'd0});
    assign w_x5[0][ 4] = (w_prod[20] >>> 10);
    assign w_x5[0][ 5] = $signed({22'd0, w_prod[21][18:0],  7'd0});
    assign w_x5[0][ 6] = $signed({22'd0, w_prod[22][ 1:0], 24'd0});
    assign w_x5[0][ 7] = (w_prod[26] >>> 18);
    assign w_x5[0][ 8] = (w_prod[27] >>>  1);
    assign w_x5[0][ 9] = $signed({22'd0, w_prod[28][ 9:0], 16'd0});
    assign w_x5[0][10] = (w_prod[32] >>> 26);
    assign w_x5[0][11] = (w_prod[33] >>>  9);
    assign w_x5[0][12] = $signed({22'd0, w_prod[34][17:0],  8'd0});
    assign w_x5[0][13] = $signed({22'd0, w_prod[35][ 0:0], 25'd0});
    assign w_x5[0][14] = 48'sd0;
    assign w_x5[0][15] = 48'sd0;

    assign w_x1[1][ 0] = (w_prod[ 0] >>> 26);
    assign w_x1[1][ 1] = (w_prod[ 1] >>>  9);
    assign w_x1[1][ 2] = $signed({22'd0, w_prod[ 2][17:0],  8'd0});
    assign w_x1[1][ 3] = $signed({22'd0, w_prod[ 3][ 0:0], 25'd0});
    assign w_x1[1][ 4] = $signed({22'd0, w_prod[ 8][25:0]});
    assign w_x1[1][ 5] = $signed({22'd0, w_prod[ 9][ 8:0], 17'd0});
    assign w_x1[1][ 6] = 48'sd0;
    assign w_x1[1][ 7] = 48'sd0;
    assign w_x1[1][ 8] = 48'sd0;
    assign w_x1[1][ 9] = 48'sd0;
    assign w_x1[1][10] = 48'sd0;
    assign w_x1[1][11] = 48'sd0;
    assign w_x1[1][12] = 48'sd0;
    assign w_x1[1][13] = 48'sd0;
    assign w_x1[1][14] = 48'sd0;
    assign w_x1[1][15] = 48'sd0;

    assign w_x5[1][ 0] = (w_prod[15] >>> 11);
    assign w_x5[1][ 1] = (w_prod[21] >>> 19);
    assign w_x5[1][ 2] = (w_prod[22] >>>  2);
    assign w_x5[1][ 3] = $signed({22'd0, w_prod[23][10:0], 15'd0});
    assign w_x5[1][ 4] = (w_prod[28] >>> 10);
    assign w_x5[1][ 5] = $signed({22'd0, w_prod[29][18:0],  7'd0});
    assign w_x5[1][ 6] = $signed({22'd0, w_prod[30][ 1:0], 24'd0});
    assign w_x5[1][ 7] = (w_prod[34] >>> 18);
    assign w_x5[1][ 8] = (w_prod[35] >>>  1);
    assign w_x5[1][ 9] = $signed({22'd0, w_prod[36][ 9:0], 16'd0});
    assign w_x5[1][10] = 48'sd0;
    assign w_x5[1][11] = 48'sd0;
    assign w_x5[1][12] = 48'sd0;
    assign w_x5[1][13] = 48'sd0;
    assign w_x5[1][14] = 48'sd0;
    assign w_x5[1][15] = 48'sd0;

    assign w_x1[2][ 0] = (w_prod[ 2] >>> 18);
    assign w_x1[2][ 1] = (w_prod[ 3] >>>  1);
    assign w_x1[2][ 2] = $signed({22'd0, w_prod[ 4][ 9:0], 16'd0});
    assign w_x1[2][ 3] = (w_prod[ 8] >>> 26);
    assign w_x1[2][ 4] = (w_prod[ 9] >>>  9);
    assign w_x1[2][ 5] = $signed({22'd0, w_prod[10][17:0],  8'd0});
    assign w_x1[2][ 6] = $signed({22'd0, w_prod[11][ 0:0], 25'd0});
    assign w_x1[2][ 7] = $signed({22'd0, w_prod[16][25:0]});
    assign w_x1[2][ 8] = $signed({22'd0, w_prod[17][ 8:0], 17'd0});
    assign w_x1[2][ 9] = 48'sd0;
    assign w_x1[2][10] = 48'sd0;
    assign w_x1[2][11] = 48'sd0;
    assign w_x1[2][12] = 48'sd0;
    assign w_x1[2][13] = 48'sd0;
    assign w_x1[2][14] = 48'sd0;
    assign w_x1[2][15] = 48'sd0;

    assign w_x5[2][ 0] = (w_prod[23] >>> 11);
    assign w_x5[2][ 1] = (w_prod[29] >>> 19);
    assign w_x5[2][ 2] = (w_prod[30] >>>  2);
    assign w_x5[2][ 3] = $signed({22'd0, w_prod[31][10:0], 15'd0});
    assign w_x5[2][ 4] = (w_prod[36] >>> 10);
    assign w_x5[2][ 5] = $signed({22'd0, w_prod[37][18:0],  7'd0});
    assign w_x5[2][ 6] = $signed({22'd0, w_prod[38][ 1:0], 24'd0});
    assign w_x5[2][ 7] = 48'sd0;
    assign w_x5[2][ 8] = 48'sd0;
    assign w_x5[2][ 9] = 48'sd0;
    assign w_x5[2][10] = 48'sd0;
    assign w_x5[2][11] = 48'sd0;
    assign w_x5[2][12] = 48'sd0;
    assign w_x5[2][13] = 48'sd0;
    assign w_x5[2][14] = 48'sd0;
    assign w_x5[2][15] = 48'sd0;

    assign w_x1[3][ 0] = (w_prod[ 4] >>> 10);
    assign w_x1[3][ 1] = $signed({22'd0, w_prod[ 5][18:0],  7'd0});
    assign w_x1[3][ 2] = $signed({22'd0, w_prod[ 6][ 1:0], 24'd0});
    assign w_x1[3][ 3] = (w_prod[10] >>> 18);
    assign w_x1[3][ 4] = (w_prod[11] >>>  1);
    assign w_x1[3][ 5] = $signed({22'd0, w_prod[12][ 9:0], 16'd0});
    assign w_x1[3][ 6] = (w_prod[16] >>> 26);
    assign w_x1[3][ 7] = (w_prod[17] >>>  9);
    assign w_x1[3][ 8] = $signed({22'd0, w_prod[18][17:0],  8'd0});
    assign w_x1[3][ 9] = $signed({22'd0, w_prod[19][ 0:0], 25'd0});
    assign w_x1[3][10] = $signed({22'd0, w_prod[24][25:0]});
    assign w_x1[3][11] = $signed({22'd0, w_prod[25][ 8:0], 17'd0});
    assign w_x1[3][12] = 48'sd0;
    assign w_x1[3][13] = 48'sd0;
    assign w_x1[3][14] = 48'sd0;
    assign w_x1[3][15] = 48'sd0;

    assign w_x5[3][ 0] = (w_prod[31] >>> 11);
    assign w_x5[3][ 1] = (w_prod[37] >>> 19);
    assign w_x5[3][ 2] = (w_prod[38] >>>  2);
    assign w_x5[3][ 3] = $signed({22'd0, w_prod[39][10:0], 15'd0});
    assign w_x5[3][ 4] = 48'sd0;
    assign w_x5[3][ 5] = 48'sd0;
    assign w_x5[3][ 6] = 48'sd0;
    assign w_x5[3][ 7] = 48'sd0;
    assign w_x5[3][ 8] = 48'sd0;
    assign w_x5[3][ 9] = 48'sd0;
    assign w_x5[3][10] = 48'sd0;
    assign w_x5[3][11] = 48'sd0;
    assign w_x5[3][12] = 48'sd0;
    assign w_x5[3][13] = 48'sd0;
    assign w_x5[3][14] = 48'sd0;
    assign w_x5[3][15] = 48'sd0;

    assign w_x1[4][ 0] = (w_prod[ 5] >>> 19);
    assign w_x1[4][ 1] = (w_prod[ 6] >>>  2);
    assign w_x1[4][ 2] = $signed({22'd0, w_prod[ 7][10:0], 15'd0});
    assign w_x1[4][ 3] = (w_prod[12] >>> 10);
    assign w_x1[4][ 4] = $signed({22'd0, w_prod[13][18:0],  7'd0});
    assign w_x1[4][ 5] = $signed({22'd0, w_prod[14][ 1:0], 24'd0});
    assign w_x1[4][ 6] = (w_prod[18] >>> 18);
    assign w_x1[4][ 7] = (w_prod[19] >>>  1);
    assign w_x1[4][ 8] = $signed({22'd0, w_prod[20][ 9:0], 16'd0});
    assign w_x1[4][ 9] = (w_prod[24] >>> 26);
    assign w_x1[4][10] = (w_prod[25] >>>  9);
    assign w_x1[4][11] = $signed({22'd0, w_prod[26][17:0],  8'd0});
    assign w_x1[4][12] = $signed({22'd0, w_prod[27][ 0:0], 25'd0});
    assign w_x1[4][13] = $signed({22'd0, w_prod[32][25:0]});
    assign w_x1[4][14] = $signed({22'd0, w_prod[33][ 8:0], 17'd0});
    assign w_x1[4][15] = 48'sd0;

    assign w_x5[4][ 0] = (w_prod[39] >>> 11);
    assign w_x5[4][ 1] = 48'sd0;
    assign w_x5[4][ 2] = 48'sd0;
    assign w_x5[4][ 3] = 48'sd0;
    assign w_x5[4][ 4] = 48'sd0;
    assign w_x5[4][ 5] = 48'sd0;
    assign w_x5[4][ 6] = 48'sd0;
    assign w_x5[4][ 7] = 48'sd0;
    assign w_x5[4][ 8] = 48'sd0;
    assign w_x5[4][ 9] = 48'sd0;
    assign w_x5[4][10] = 48'sd0;
    assign w_x5[4][11] = 48'sd0;
    assign w_x5[4][12] = 48'sd0;
    assign w_x5[4][13] = 48'sd0;
    assign w_x5[4][14] = 48'sd0;
    assign w_x5[4][15] = 48'sd0;
endmodule

`default_nettype wire
