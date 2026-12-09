`default_nettype none

//------------------------------------------------------------------------------
// File name   : p1305_nodsp_boundary.v
// Author      : Asle307
// Project     : myCC20P1305
// Description : Boundary stage of the no-DSP Poly1305 tree: sums the last two
//               rows and the message block.
//------------------------------------------------------------------------------

(* use_dsp = "no", multstyle = "logic" *)
module p1305_nodsp_boundary (
    input  wire         i_clk,

    input  wire [131:0] i_row0,
    input  wire [131:0] i_row1,
    input  wire [128:0] i_n,
    input  wire         i_lo_en,

    output wire [131:0] o_sum,
    output wire [131:0] o_carry,
    output wire [131:0] o_x
);

    reg [60:0] r_lo;
    reg [60:0] r_mid;
    reg [11:0] r_hi;
    reg        r_mid_propagate;

    wire [59:0] w_mid;
    wire [11:0] w_hi;
    wire        w_carry120;

    p1305_nodsp_csa3to2 u_csa (
        .i_u0 (i_row0),
        .i_u1 (i_row1),
        .i_u2 (i_n),

        .o_v0 (o_sum),
        .o_v1 (o_carry)
    );

    always @(posedge i_clk) begin
        if (i_lo_en) begin
            r_lo            <= {1'b0, i_row0[59:0]} + {1'b0, i_row1[59:0]};
            r_mid           <= {1'b0, i_row0[119:60]} + {1'b0, i_row1[119:60]};
            r_hi            <= i_row0[131:120] + i_row1[131:120];
            r_mid_propagate <= &(i_row0[119:60] ^ i_row1[119:60]);
        end
    end

    assign w_carry120 = r_mid[60] || (r_mid_propagate && r_lo[60]);
    assign w_hi       = r_hi + {11'd0, w_carry120};
    assign w_mid      = r_mid[59:0] + {59'd0, r_lo[60]};
    assign o_x        = {w_hi, w_mid, r_lo[59:0]};

endmodule

`default_nettype wire
