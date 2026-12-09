`default_nettype none

//------------------------------------------------------------------------------
// File name   : cc20_state_q.v
// Author      : Asle307
// Project     : myCC20P1305
// Description : Fixed word permutation of the ChaCha20 state that turns column
//               rounds into diagonal rounds; wiring only.
//------------------------------------------------------------------------------

module cc20_state_q (
    input  wire [511:0] i_state,

    output wire [511:0] o_state
);

    // Row r keeps its rows, column k takes the word from column (r - k) mod 4.
    // The map is its own inverse, and a column round on q(s) equals q of a
    // diagonal round on s.
    genvar r, k;
    generate
        for (r = 0; r < 4; r = r + 1) begin : g_row
            for (k = 0; k < 4; k = k + 1) begin : g_col
                assign o_state[(r * 4 + k) * 32 +: 32] =
                       i_state[(r * 4 + ((r + 4 - k) % 4)) * 32 +: 32];
            end
        end
    endgenerate

endmodule

`default_nettype wire
