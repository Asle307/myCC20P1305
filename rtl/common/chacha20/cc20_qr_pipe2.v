`default_nettype none

//------------------------------------------------------------------------------
// File name   : cc20_qr_pipe2.v
// Author      : Asle307
// Project     : myCC20P1305
// Description : ChaCha20 quarter round in two pipeline stages; the stage
//               register keeps raw b and d so their XORs fold into adder LUTs.
//------------------------------------------------------------------------------

module cc20_qr_pipe2 (
    input  wire        i_clk,

    input  wire [31:0] i_a,
    input  wire [31:0] i_b,
    input  wire [31:0] i_c,
    input  wire [31:0] i_d,

    output reg  [31:0] o_a,
    output reg  [31:0] o_b,
    output reg  [31:0] o_c,
    output reg  [31:0] o_d
);

    // RFC 8439 quarter round:
    //   1: a1 = a  + b;   d1 = (d  ^ a1) <<< 16
    //   2: c2 = c  + d1;  b2 = (b  ^ c2) <<< 12
    //   3: a3 = a1 + b2;  d3 = (d1 ^ a3) <<< 8
    //   4: c4 = c2 + d3;  b4 = (b2 ^ c4) <<< 7
    //
    // The stage register stores a1, b, c2, d instead of a1, b2, c2, d1, and
    // stage 2 rebuilds b2 and d1. An XOR that only feeds an adder lives inside
    // the adder's LUTs for free; an XOR that goes into a register needs 32
    // LUTs of its own. Storing raw b and d keeps b2 and d1 out of registers:
    // about 192 LUT per QR instead of 256, with the same 128 register bits.

    reg [31:0] r_a1_p;
    reg [31:0] r_b_p;
    reg [31:0] r_c2_p;
    reg [31:0] r_d_p;

    // Stage 1: d1 only feeds the c2 adder.
    wire [31:0] w_a1     = i_a + i_b;
    wire [31:0] w_d1_xor = i_d ^ w_a1;
    wire [31:0] w_d1     = {w_d1_xor[15:0], w_d1_xor[31:16]};
    wire [31:0] w_c2     = i_c + w_d1;

    // Stage 2: b2 is rebuilt from raw b and only feeds the a3 adder.
    wire [31:0] w_b2_xor = r_b_p ^ r_c2_p;
    wire [31:0] w_b2     = {w_b2_xor[19:0], w_b2_xor[31:20]};
    wire [31:0] w_a3     = r_a1_p + w_b2;

    // d1 is rebuilt from raw d; both copies of d ^ a1 sit inside adder LUTs.
    wire [31:0] w_d1r_xor = r_d_p ^ r_a1_p;
    wire [31:0] w_d1r     = {w_d1r_xor[15:0], w_d1r_xor[31:16]};
    wire [31:0] w_d3_xor  = w_d1r ^ w_a3;
    wire [31:0] w_d3      = {w_d3_xor[23:0], w_d3_xor[31:24]};
    wire [31:0] w_c4      = r_c2_p + w_d3;

    // d3 and b4 go into the output register, so these XORs keep their LUTs.
    wire [31:0] w_b4_xor = w_b2 ^ w_c4;
    wire [31:0] w_b4     = {w_b4_xor[24:0], w_b4_xor[31:25]};

    always @(posedge i_clk) begin
        r_a1_p <= w_a1;
        r_b_p  <= i_b;
        r_c2_p <= w_c2;
        r_d_p  <= i_d;

        o_a    <= w_a3;
        o_b    <= w_b4;
        o_c    <= w_c4;
        o_d    <= w_d3;
    end

endmodule

`default_nettype wire
