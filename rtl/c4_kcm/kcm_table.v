`default_nettype none
//------------------------------------------------------------------------------
// File name   : kcm_table.v
// Author      : Asle307
// Project     : myCC20P1305
// Description : One distributed bank of sixteen multiples of the Poly1305 key.
//------------------------------------------------------------------------------
`timescale 1ns/1ps
module kcm_table (
    input  wire         i_clk,

    input  wire [127:0] i_multiple,
    input  wire [  3:0] i_addr,
    input  wire         i_write,

    output wire [127:0] o_value,
    input  wire [  3:0] i_digit
);
    // Load replaces every entry before scan. No read during load is consumed.
    (* ram_style = "distributed" *)
    (* ramstyle = "MLAB, no_rw_check" *)
    reg [127:0] r_table [0:15];

    always @(posedge i_clk) begin
        if (i_write) begin
            r_table[i_addr] <= i_multiple;
        end
    end

    assign o_value = r_table[i_digit];
endmodule
`default_nettype wire
