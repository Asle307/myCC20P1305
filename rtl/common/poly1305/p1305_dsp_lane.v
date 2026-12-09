`default_nettype none

//------------------------------------------------------------------------------
// File name   : p1305_dsp_lane.v
// Author      : Asle307
// Project     : myCC20P1305
// Description : One DSP48E2 multiplier lane, 27 x 18 signed with a registered
//               48-bit product.
//------------------------------------------------------------------------------

(* altera_attribute = "-name AUTO_SHIFT_REGISTER_RECOGNITION OFF" *)
module p1305_dsp_lane (
    input  wire               i_clk,

    input  wire signed [26:0] i_x,
    input  wire signed [17:0] i_key,

    output reg  signed [47:0] o_product
);
    reg  signed [26:0] r_a;
    reg  signed [17:0] r_b;
    (* use_dsp = "yes", multstyle = "dsp", altera_attribute = "-name AUTO_SHIFT_REGISTER_RECOGNITION OFF" *) reg signed [44:0] r_m;

    always @(posedge i_clk) begin
        r_a       <= i_x;
        r_b       <= i_key;
        r_m       <= r_a * r_b;
        o_product <= r_m;
    end
endmodule

`default_nettype wire
