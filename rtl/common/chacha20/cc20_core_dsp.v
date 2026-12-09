`default_nettype none

//------------------------------------------------------------------------------
// File name   : cc20_core_dsp.v
// Author      : Asle307
// Project     : myCC20P1305
// Description : ChaCha20 block generator for the DSP variant: five chained
//               rounds of four quarter rounds (20 QR), one block per 4 clocks.
//------------------------------------------------------------------------------

module cc20_core_dsp (
    input  wire         i_clk,
    input  wire         i_rst_n,
    input  wire         i_flush,

    input  wire [255:0] i_key,
    input  wire [ 95:0] i_nonce,
    input  wire         i_start,

    output wire         o_otk_r_valid,
    output wire         o_otk_s_valid,

    input  wire         i_reserve_ready,
    output wire         o_reserve,
    output wire [127:0] o_ks_data,
    output wire         o_ks_write
);

    localparam [127:0] LP_CONSTANT = 128'h6b206574_79622d32_3320646e_61707865;

    // A block passes the ring 4 times (5 rounds each). The ring has 11 stages:
    // 5 rounds of 2 plus r_in_p. With one launch every 4 clocks, a block
    // returns after 11, 22 and 33 clocks, which land on phases 3, 2 and 1 and
    // never collide with a launch on phase 0. An even ring depth would collide.
    //
    // The rounds are fixed as column, diagonal, column, diagonal, column. A
    // pass of 5 rounds is odd, so the next pass must start with a diagonal.
    // cc20_state_q on the feedback path makes a column round act as a diagonal
    // round, so passes 2 and 4 run in the q domain and the output also goes
    // through cc20_state_q.

    reg [ 31:0] r_counter;
    reg [  1:0] r_phase;
    reg         r_active;

    reg [10:0] r_valid;
    (* max_fanout = 16 *) reg r_fb_sel;

    reg [511:0] r_in_p;

    wire [511:0] w_initial;
    wire [511:0] w_round [0:5];
    wire [511:0] w_q;

    wire w_feedback  = r_fb_sel;
    wire w_launch    = r_active && (r_phase == 2'd0) && ((r_counter == 32'd0) || i_reserve_ready);
    wire w_issue     = w_feedback || w_launch;
    wire w_out_valid = r_valid[10] && (r_phase == 2'd0);

    assign w_initial        = {i_nonce, r_counter, i_key, LP_CONSTANT};
    assign w_round[0] = r_in_p;
    assign o_reserve  = w_launch && (r_counter != 32'd0);

    genvar g;
    generate
        for (g = 0; g < 5; g = g + 1) begin : g_round
            cc20_round_dsp #(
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

        .o_state (w_q)
    );

    cc20_out_dsp u_out (
        .i_clk         (i_clk),
        .i_rst_n       (i_rst_n),
        .i_flush       (i_flush || i_start),

        .i_key         (i_key),
        .i_nonce       (i_nonce),

        .i_block       (w_q),
        .i_valid       (w_out_valid),

        .o_otk_r_valid (o_otk_r_valid),
        .o_otk_s_valid (o_otk_s_valid),

        .o_ks_data     (o_ks_data),
        .o_ks_write    (o_ks_write)
    );

    always @(posedge i_clk) begin
        r_in_p <= w_feedback ? w_q : w_initial;
    end

    always @(posedge i_clk) begin
        if (!i_rst_n || i_flush) begin
            r_active   <= 1'b0;
            r_phase    <= 2'd0;
            r_counter  <= 32'd0;
            r_valid    <= 11'd0;
            r_fb_sel   <= 1'b0;
        end
        else begin
            if (i_start) begin
                r_counter  <= 32'd0;
                r_phase    <= 2'd0;
                r_active   <= 1'b1;
                r_valid    <= 11'd0;
                r_fb_sel   <= 1'b0;
            end
            else begin
                if (r_active || (r_valid != 11'd0)) begin
                    r_phase <= r_phase + 1'b1;
                end

                if (w_launch) begin
                    r_counter <= r_counter + 1'b1;
                    if (r_counter == 32'hffffffff) begin
                        r_active <= 1'b0;
                    end
                end

                r_valid    <= {r_valid[9:0], w_issue};
                r_fb_sel   <= r_valid[9] && (r_phase != 2'd3);
            end
        end
    end

endmodule

`default_nettype wire
