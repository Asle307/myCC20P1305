`default_nettype none

//------------------------------------------------------------------------------
// File name   : p1305_nodsp_tree26.v
// Author      : Asle307
// Project     : myCC20P1305
// Description : 26-term carry-save reduction tree for the no-DSP Poly1305 path.
//------------------------------------------------------------------------------
(* use_dsp = "no", multstyle = "logic" *)
module p1305_nodsp_tree26 (
    input  wire             i_clk,

    input  wire [3379:0]    i_terms,

    output reg  [135:0]     o_row0,
    output reg  [135:0]     o_row1
);
    wire [129:0] w_t [0:25];
    wire [129:0] w_op [0:50];
    reg  [131:0] r_s1 [0:16];
    reg  [133:0] r_s2 [0:5];
    genvar i;
    generate
        for (i = 0; i < 26; i = i + 1) begin : g_unpack
            assign w_t[i] = i_terms[i * 130 +: 130];
        end
    endgenerate
    assign w_op[0] = w_t[0];
    assign w_op[1] = {w_t[1][124:0], w_t[1][129:125]};
    assign w_op[26] = {{(123){1'b0}}, w_t[1][129:125], 2'b00};
    assign w_op[2] = {w_t[2][119:0], w_t[2][129:120]};
    assign w_op[27] = {{(118){1'b0}}, w_t[2][129:120], 2'b00};
    assign w_op[3] = {w_t[3][114:0], w_t[3][129:115]};
    assign w_op[28] = {{(113){1'b0}}, w_t[3][129:115], 2'b00};
    assign w_op[4] = {w_t[4][109:0], w_t[4][129:110]};
    assign w_op[29] = {{(108){1'b0}}, w_t[4][129:110], 2'b00};
    assign w_op[5] = {w_t[5][104:0], w_t[5][129:105]};
    assign w_op[30] = {{(103){1'b0}}, w_t[5][129:105], 2'b00};
    assign w_op[6] = {w_t[6][99:0], w_t[6][129:100]};
    assign w_op[31] = {{(98){1'b0}}, w_t[6][129:100], 2'b00};
    assign w_op[7] = {w_t[7][94:0], w_t[7][129:95]};
    assign w_op[32] = {{(93){1'b0}}, w_t[7][129:95], 2'b00};
    assign w_op[8] = {w_t[8][89:0], w_t[8][129:90]};
    assign w_op[33] = {{(88){1'b0}}, w_t[8][129:90], 2'b00};
    assign w_op[9] = {w_t[9][84:0], w_t[9][129:85]};
    assign w_op[34] = {{(83){1'b0}}, w_t[9][129:85], 2'b00};
    assign w_op[10] = {w_t[10][79:0], w_t[10][129:80]};
    assign w_op[35] = {{(78){1'b0}}, w_t[10][129:80], 2'b00};
    assign w_op[11] = {w_t[11][74:0], w_t[11][129:75]};
    assign w_op[36] = {{(73){1'b0}}, w_t[11][129:75], 2'b00};
    assign w_op[12] = {w_t[12][69:0], w_t[12][129:70]};
    assign w_op[37] = {{(68){1'b0}}, w_t[12][129:70], 2'b00};
    assign w_op[13] = {w_t[13][64:0], w_t[13][129:65]};
    assign w_op[38] = {{(63){1'b0}}, w_t[13][129:65], 2'b00};
    assign w_op[14] = {w_t[14][59:0], w_t[14][129:60]};
    assign w_op[39] = {{(58){1'b0}}, w_t[14][129:60], 2'b00};
    assign w_op[15] = {w_t[15][54:0], w_t[15][129:55]};
    assign w_op[40] = {{(53){1'b0}}, w_t[15][129:55], 2'b00};
    assign w_op[16] = {w_t[16][49:0], w_t[16][129:50]};
    assign w_op[41] = {{(48){1'b0}}, w_t[16][129:50], 2'b00};
    assign w_op[17] = {w_t[17][44:0], w_t[17][129:45]};
    assign w_op[42] = {{(43){1'b0}}, w_t[17][129:45], 2'b00};
    assign w_op[18] = {w_t[18][39:0], w_t[18][129:40]};
    assign w_op[43] = {{(38){1'b0}}, w_t[18][129:40], 2'b00};
    assign w_op[19] = {w_t[19][34:0], w_t[19][129:35]};
    assign w_op[44] = {{(33){1'b0}}, w_t[19][129:35], 2'b00};
    assign w_op[20] = {w_t[20][29:0], w_t[20][129:30]};
    assign w_op[45] = {{(28){1'b0}}, w_t[20][129:30], 2'b00};
    assign w_op[21] = {w_t[21][24:0], w_t[21][129:25]};
    assign w_op[46] = {{(23){1'b0}}, w_t[21][129:25], 2'b00};
    assign w_op[22] = {w_t[22][19:0], w_t[22][129:20]};
    assign w_op[47] = {{(18){1'b0}}, w_t[22][129:20], 2'b00};
    assign w_op[23] = {w_t[23][14:0], w_t[23][129:15]};
    assign w_op[48] = {{(13){1'b0}}, w_t[23][129:15], 2'b00};
    assign w_op[24] = {w_t[24][9:0], w_t[24][129:10]};
    assign w_op[49] = {{(8){1'b0}}, w_t[24][129:10], 2'b00};
    assign w_op[25] = {w_t[25][4:0], w_t[25][129:5]};
    assign w_op[50] = {{(3){1'b0}}, w_t[25][129:5], 2'b00};

    always @(posedge i_clk) begin
        r_s1[0] <= {2'b0, w_op[0]} + {2'b0, w_op[1]} + {2'b0, w_op[2]};
    end
    always @(posedge i_clk) begin
        r_s1[1] <= {2'b0, w_op[3]} + {2'b0, w_op[4]} + {2'b0, w_op[5]};
    end
    always @(posedge i_clk) begin
        r_s1[2] <= {2'b0, w_op[6]} + {2'b0, w_op[7]} + {2'b0, w_op[8]};
    end
    always @(posedge i_clk) begin
        r_s1[3] <= {2'b0, w_op[9]} + {2'b0, w_op[10]} + {2'b0, w_op[11]};
    end
    always @(posedge i_clk) begin
        r_s1[4] <= {2'b0, w_op[12]} + {2'b0, w_op[13]} + {2'b0, w_op[14]};
    end
    always @(posedge i_clk) begin
        r_s1[5] <= {2'b0, w_op[15]} + {2'b0, w_op[16]} + {2'b0, w_op[17]};
    end
    always @(posedge i_clk) begin
        r_s1[6] <= {2'b0, w_op[18]} + {2'b0, w_op[19]} + {2'b0, w_op[20]};
    end
    always @(posedge i_clk) begin
        r_s1[7] <= {2'b0, w_op[21]} + {2'b0, w_op[22]} + {2'b0, w_op[23]};
    end
    always @(posedge i_clk) begin
        r_s1[8] <= {2'b0, w_op[24]} + {2'b0, w_op[25]} + {2'b0, w_op[26]};
    end
    always @(posedge i_clk) begin
        r_s1[9] <= {2'b0, w_op[27]} + {2'b0, w_op[28]} + {2'b0, w_op[29]};
    end
    always @(posedge i_clk) begin
        r_s1[10] <= {2'b0, w_op[30]} + {2'b0, w_op[31]} + {2'b0, w_op[32]};
    end
    always @(posedge i_clk) begin
        r_s1[11] <= {2'b0, w_op[33]} + {2'b0, w_op[34]} + {2'b0, w_op[35]};
    end
    always @(posedge i_clk) begin
        r_s1[12] <= {2'b0, w_op[36]} + {2'b0, w_op[37]} + {2'b0, w_op[38]};
    end
    always @(posedge i_clk) begin
        r_s1[13] <= {2'b0, w_op[39]} + {2'b0, w_op[40]} + {2'b0, w_op[41]};
    end
    always @(posedge i_clk) begin
        r_s1[14] <= {2'b0, w_op[42]} + {2'b0, w_op[43]} + {2'b0, w_op[44]};
    end
    always @(posedge i_clk) begin
        r_s1[15] <= {2'b0, w_op[45]} + {2'b0, w_op[46]} + {2'b0, w_op[47]};
    end
    always @(posedge i_clk) begin
        r_s1[16] <= {2'b0, w_op[48]} + {2'b0, w_op[49]} + {2'b0, w_op[50]};
    end

    always @(posedge i_clk) begin
        r_s2[0] <= {2'b0, r_s1[0]} + {2'b0, r_s1[1]} + {2'b0, r_s1[2]};
    end
    always @(posedge i_clk) begin
        r_s2[1] <= {2'b0, r_s1[3]} + {2'b0, r_s1[4]} + {2'b0, r_s1[5]};
    end
    always @(posedge i_clk) begin
        r_s2[2] <= {2'b0, r_s1[6]} + {2'b0, r_s1[7]} + {2'b0, r_s1[8]};
    end
    always @(posedge i_clk) begin
        r_s2[3] <= {2'b0, r_s1[9]} + {2'b0, r_s1[10]} + {2'b0, r_s1[11]};
    end
    always @(posedge i_clk) begin
        r_s2[4] <= {2'b0, r_s1[12]} + {2'b0, r_s1[13]} + {2'b0, r_s1[14]};
    end
    always @(posedge i_clk) begin
        r_s2[5] <= {2'b0, r_s1[15]} + {2'b0, r_s1[16]};
    end

    always @(posedge i_clk) begin
        o_row0 <= {2'b0, r_s2[0]} + {2'b0, r_s2[1]} + {2'b0, r_s2[2]};
        o_row1 <= {2'b0, r_s2[3]} + {2'b0, r_s2[4]} + {2'b0, r_s2[5]};
    end
endmodule
`default_nettype wire
