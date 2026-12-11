`default_nettype none

//------------------------------------------------------------------------------
// File name   : p1305_nodsp_fold.v
// Author      : Asle307
// Project     : myCC20P1305
// Description : Fold a three-operand sum modulo 2^130 - 5.
//------------------------------------------------------------------------------

(* use_dsp = "no", multstyle = "logic" *)
module p1305_nodsp_fold (
    input  wire         i_clk,
    input  wire [135:0] i_row0,
    input  wire [135:0] i_row1,
    input  wire [129:0] i_blk,
    output reg  [129:0] o_x
);
    wire [129:0] w_u0;
    wire [129:0] w_c_raw;
    wire [129:0] w_u1;
    wire [  6:0] w_hi_tot;
    wire [  9:0] w_wrap5;
    wire [129:0] w_s0;
    wire [129:0] w_c2;

    reg  [130:0] r_s0_p;
    reg  [130:0] r_s1_p;

    wire [ 64:0] w_lo5_sum;
    wire [ 64:0] w_lo5_majority;
    wire [ 65:0] w_lo5_carry;
    wire [ 64:0] w_lo10_sum;
    wire [ 64:0] w_lo10_majority;
    wire [ 65:0] w_lo10_carry;

    reg  [ 65:0] r_lo0_p;
    reg  [ 66:0] r_lo5_p;
    reg  [ 66:0] r_lo10_p;
    reg  [ 65:0] r_hi0_s_p;
    reg  [ 65:0] r_hi1_s_p;

    wire [ 66:0] w_hi0;
    wire [ 66:0] w_hi5;
    wire [ 66:0] w_hi10;

    assign w_u0 = i_row0[129:0] ^ i_row1[129:0] ^ i_blk[129:0];
    assign w_c_raw = (i_row0[129:0] & i_row1[129:0])
                   | (i_row0[129:0] & i_blk[129:0])
                   | (i_row1[129:0] & i_blk[129:0]);
    assign w_u1 = {w_c_raw[128:0], 1'b0};
    assign w_hi_tot = {1'b0, i_row0[135:130]}
                    + {1'b0, i_row1[135:130]}
                    + {6'd0, w_c_raw[129]};
    assign w_wrap5 = {1'b0, w_hi_tot, 2'b00} + {3'b000, w_hi_tot};
    assign w_s0 = w_u0 ^ w_u1 ^ {120'd0, w_wrap5};
    assign w_c2 = (w_u0 & w_u1)
                | (w_u0 & {120'd0, w_wrap5})
                | (w_u1 & {120'd0, w_wrap5});

    assign w_lo5_sum = r_s0_p[64:0] ^ r_s1_p[64:0] ^ 65'd5;
    assign w_lo5_majority = (r_s0_p[64:0] & r_s1_p[64:0])
                          | (r_s0_p[64:0] & 65'd5)
                          | (r_s1_p[64:0] & 65'd5);
    assign w_lo5_carry = {w_lo5_majority, 1'b0};
    assign w_lo10_sum = r_s0_p[64:0] ^ r_s1_p[64:0] ^ 65'd10;
    assign w_lo10_majority = (r_s0_p[64:0] & r_s1_p[64:0])
                           | (r_s0_p[64:0] & 65'd10)
                           | (r_s1_p[64:0] & 65'd10);
    assign w_lo10_carry = {w_lo10_majority, 1'b0};

    always @(posedge i_clk) begin
        r_s0_p <= {1'b0, w_s0};
        r_s1_p <= {w_c2, 1'b0};

        r_lo0_p <= {1'b0, r_s0_p[64:0]} + {1'b0, r_s1_p[64:0]};
        r_lo5_p <= {2'b00, w_lo5_sum} + {1'b0, w_lo5_carry};
        r_lo10_p <= {2'b00, w_lo10_sum} + {1'b0, w_lo10_carry};
        r_hi0_s_p <= r_s0_p[130:65];
        r_hi1_s_p <= r_s1_p[130:65];

        o_x <= (w_hi0[66:65] == 2'd0)
             ? {w_hi0[64:0], r_lo0_p[64:0]}
             : (w_hi5[66:65] == 2'd1)
             ? {w_hi5[64:0], r_lo5_p[64:0]}
             : {w_hi10[64:0], r_lo10_p[64:0]};
    end

    assign w_hi0 = {1'b0, r_hi0_s_p} + {1'b0, r_hi1_s_p}
                 + {66'd0, r_lo0_p[65]};
    assign w_hi5 = {1'b0, r_hi0_s_p} + {1'b0, r_hi1_s_p}
                 + {65'd0, r_lo5_p[66:65]};
    assign w_hi10 = {1'b0, r_hi0_s_p} + {1'b0, r_hi1_s_p}
                  + {65'd0, r_lo10_p[66:65]};
endmodule
`default_nettype wire
