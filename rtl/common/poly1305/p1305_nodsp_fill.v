`default_nettype none

//------------------------------------------------------------------------------
// File name   : p1305_nodsp_fill.v
// Author      : Asle307
// Project     : myCC20P1305
// Description : Accumulate a base modulo 2^130 - 5 for KCM filling.
//------------------------------------------------------------------------------

(* use_dsp = "no", multstyle = "logic" *)
module p1305_nodsp_fill (
    input  wire         i_clk,
    input  wire         i_rst_n,
    input  wire         i_clear,
    input  wire         i_step,
    input  wire [129:0] i_base,
    output reg  [129:0] o_mult
);
    wire [130:0] w_sum;
    wire [130:0] w_csa_s;
    wire [130:0] w_csa_c;
    wire [130:0] w_sub;

    assign w_sum = {1'b0, o_mult} + {1'b0, i_base};
    assign w_csa_s = {1'b0, o_mult} ^ {1'b0, i_base} ^ 131'd5;
    assign w_csa_c = (({1'b0, o_mult} & {1'b0, i_base}) |
                      ({1'b0, o_mult} & 131'd5) |
                      ({1'b0, i_base} & 131'd5)) << 1;
    assign w_sub = w_csa_s + w_csa_c;

    always @(posedge i_clk) begin
        if (!i_rst_n) begin
            o_mult <= 130'd0;
        end
        else if (i_clear) begin
            o_mult <= 130'd0;
        end
        else if (i_step) begin
            o_mult <= w_sub[130] ? w_sub[129:0] : w_sum[129:0];
        end
    end
endmodule
`default_nettype wire
