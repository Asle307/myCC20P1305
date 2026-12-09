`default_nettype none

//------------------------------------------------------------------------------
// File name   : p1305_dsp_reduce.v
// Author      : Asle307
// Project     : myCC20P1305
// Description : Reduces the column sums and the message block into one 135-bit
//               partial value.
//------------------------------------------------------------------------------

(* use_dsp = "no", multstyle = "logic" *)
module p1305_dsp_reduce (
    input  wire         i_clk,

    input  wire [239:0] i_columns,
    input  wire [128:0] i_block,

    output wire [134:0] o_x
);
    wire signed [47:0] w_col    [0:4];
    wire signed [28:0] w_hi     [0:4];
    wire signed [ 3:0] w_center [0:4];
    wire        [129:0] w_block = {1'b0, i_block};

    reg  signed [28:0] r_z [0:4];
    reg  signed [26:0] r_x [0:4];

    genvar m;
    generate
        for (m = 0; m < 5; m = m + 1) begin : g_unpack
            assign w_col[m]          = $signed(i_columns[m * 48 +: 48]);
            assign o_x[m * 27 +: 27] = r_x[m];
            assign w_center[m]       = (r_z[m] >>> 26) + $signed({3'd0, r_z[m][25]});
        end
    endgenerate

    wire signed [47:0] w_col_shift_0 = w_col[4] >>> 26;
    wire signed [47:0] w_col_shift_1 = w_col[0] >>> 26;
    wire signed [47:0] w_col_shift_2 = w_col[1] >>> 26;
    wire signed [47:0] w_col_shift_3 = w_col[2] >>> 26;
    wire signed [47:0] w_col_shift_4 = w_col[3] >>> 26;

    assign w_hi[0] = w_col_shift_0[28:0];
    assign w_hi[1] = w_col_shift_1[28:0];
    assign w_hi[2] = w_col_shift_2[28:0];
    assign w_hi[3] = w_col_shift_3[28:0];
    assign w_hi[4] = w_col_shift_4[28:0];

    wire [28:0] w_z0_a = {3'b000, w_col[0][25:0]};
    wire [28:0] w_z0_b = w_hi[0];
    wire [28:0] w_z0_c = {w_hi[0][26:0], 2'b00};
    wire [28:0] w_z0_s = w_z0_a ^ w_z0_b ^ w_z0_c;
    wire [28:0] w_z0_k = {(w_z0_a & w_z0_b) | (w_z0_b & w_z0_c) | (w_z0_a & w_z0_c), 1'b0};

    integer j;

    always @(posedge i_clk) begin
        r_z[0] <= $signed(w_z0_s) + $signed(w_z0_k) + $signed({3'b000, w_block[0 +: 26]});
        for (j = 1; j < 5; j = j + 1) begin
            r_z[j] <= $signed({3'b000, w_col[j][25:0]}) + w_hi[j] + $signed({3'b000, w_block[j * 26 +: 26]});
        end

        r_x[0] <= $signed({r_z[0][25], r_z[0][25:0]})
                + $signed({{23{w_center[4][3]}}, w_center[4]})
                + $signed({{21{w_center[4][3]}}, w_center[4], 2'b00});
        for (j = 1; j < 5; j = j + 1) begin
            r_x[j] <= $signed({r_z[j][25], r_z[j][25:0]})
                    + $signed({{23{w_center[j - 1][3]}}, w_center[j - 1]});
        end
    end
endmodule

`default_nettype wire
