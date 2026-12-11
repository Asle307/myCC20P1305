`default_nettype none

//------------------------------------------------------------------------------
// File name   : cc20_ring.v
// Author      : Asle307
// Project     : myCC20P1305
// Description : ChaCha20 five-round feedback datapath.
//------------------------------------------------------------------------------

module cc20_ring (
    input  wire         i_clk,

    input  wire [511:0] i_initial,
    input  wire         i_feedback,
    output wire [511:0] o_state
);

    // The rounds are fixed as column, diagonal, column, diagonal, column. A
    // pass of 5 rounds is odd, so the next pass must start with a diagonal.
    // cc20_state_q on the feedback path makes a column round act as a diagonal
    // round, so passes 2 and 4 run in the q domain and the output also goes
    // through cc20_state_q.

    reg  [511:0] r_in_p;
    wire [511:0] w_round [0:5];

    assign w_round[0] = r_in_p;

    genvar g;
    generate
        for (g = 0; g < 5; g = g + 1) begin : g_round
            cc20_round #(
                .P_DIAGONAL ((g % 2) != 0)
            ) u_round (
                .i_clk       (i_clk),

                .i_state_in  (w_round[g]),

                .o_state_out (w_round[g + 1])
            );
        end
    endgenerate

    cc20_state_q u_q (
        .i_state (w_round[5]),

        .o_state (o_state)
    );

    always @(posedge i_clk) begin
        r_in_p <= i_feedback ? o_state : i_initial;
    end

endmodule

`default_nettype wire
