`default_nettype none

//------------------------------------------------------------------------------
// File name   : p1305_nodsp_table32.v
// Author      : Asle307
// Project     : myCC20P1305
// Description : 26-bank registered-read KCM coefficient table.
//------------------------------------------------------------------------------

(* use_dsp = "no", multstyle = "logic" *)
module p1305_nodsp_table32 (
    input  wire         i_clk,
    input  wire         i_fill,
    input  wire [  4:0] i_wa,
    input  wire [129:0] i_wd,
    input  wire [129:0] i_x,
    output wire [3379:0] o_terms
);
    genvar b;
    generate
        for (b = 0; b < 26; b = b + 1) begin : g_bank
            wire [129:0] w_q;
            p1305_nodsp_bank32 u_bank (
                .i_clk (i_clk), .i_fill (i_fill), .i_wa (i_wa), .i_wd (i_wd),
                .i_ra (i_x[b * 5 +: 5]), .o_q (w_q)
            );
            assign o_terms[b * 130 +: 130] = w_q;
        end
    endgenerate
endmodule

`default_nettype wire
