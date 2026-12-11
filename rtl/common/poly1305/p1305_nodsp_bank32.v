`default_nettype none

//------------------------------------------------------------------------------
// File name   : p1305_nodsp_bank32.v
// Author      : Asle307
// Project     : myCC20P1305
// Description : Single-port 32-entry KCM coefficient bank.
//------------------------------------------------------------------------------

(* use_dsp = "no", multstyle = "logic" *)
module p1305_nodsp_bank32 (
    input  wire         i_clk,
    input  wire         i_fill,
    input  wire [  4:0] i_wa,
    input  wire [129:0] i_wd,
    input  wire [  4:0] i_ra,
    output reg  [129:0] o_q
);
    (* ram_style = "distributed", ramstyle = "MLAB, no_rw_check" *) reg [129:0] r_mem [0:31];
    wire [4:0] w_addr = i_fill ? i_wa : i_ra;

    always @(posedge i_clk) begin
        if (i_fill) begin
            r_mem[w_addr] <= i_wd;
        end
        o_q <= r_mem[w_addr];
    end
endmodule

`default_nettype wire
