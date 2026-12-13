`default_nettype none
//------------------------------------------------------------------------------
// File name   : cc20_qr.v
// Author      : Asle307
// Project     : myCC20P1305
// Description : Two-stage ChaCha20 quarter round.
//------------------------------------------------------------------------------
`timescale 1ns/1ps
(* use_dsp = "no" *)
module cc20_qr (
    input  wire         i_clk,

    input  wire [127:0] i_row,
    output wire [127:0] o_row
);
    wire [31:0] w_a, w_b, w_c, w_d;
    assign {w_a, w_b, w_c, w_d} = i_row;

    wire [31:0] w_a1, w_x1, w_d1;
    assign w_a1 = w_a + w_b;
    assign w_x1 = w_d ^ w_a1;
    assign w_d1 = {w_x1[15:0], w_x1[31:16]};

    wire [31:0] w_c2, w_x2, w_b2;
    assign w_c2 = w_c + w_d1;
    assign w_x2 = w_b ^ w_c2;
    assign w_b2 = {w_x2[19:0], w_x2[31:20]};

    // Only the second clock of each round commits the QR to the matrix.
    reg [31:0] r_a1_p, r_b2_p, r_c2_p, r_d1_p;
    always @(posedge i_clk) begin
        r_a1_p <= w_a1;
        r_b2_p <= w_b2;
        r_c2_p <= w_c2;
        r_d1_p <= w_d1;
    end

    wire [31:0] w_a3, w_x3, w_d3;
    assign w_a3 = r_a1_p + r_b2_p;
    assign w_x3 = r_d1_p ^ w_a3;
    assign w_d3 = {w_x3[23:0], w_x3[31:24]};

    wire [31:0] w_c4, w_x4, w_b4;
    assign w_c4 = r_c2_p + w_d3;
    assign w_x4 = r_b2_p ^ w_c4;
    assign w_b4 = {w_x4[24:0], w_x4[31:25]};

    assign o_row = {w_a3, w_b4, w_c4, w_d3};
endmodule
`default_nettype wire
