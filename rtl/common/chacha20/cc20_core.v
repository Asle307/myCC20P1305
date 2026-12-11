`default_nettype none

//------------------------------------------------------------------------------
// File name   : cc20_core.v
// Author      : Asle307
// Project     : myCC20P1305
// Description : Shared ChaCha20 block generator, issuing one block per four clocks.
//------------------------------------------------------------------------------

module cc20_core (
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

    reg [ 31:0] r_counter;
    reg [  1:0] r_phase;
    reg         r_active;

    reg [10:0] r_valid;
    (* max_fanout = 16 *) reg r_fb_sel;

    wire [511:0] w_initial;
    wire [511:0] w_q;

    wire w_feedback  = r_fb_sel;
    wire w_launch    = r_active && (r_phase == 2'd0) && ((r_counter == 32'd0) || i_reserve_ready);
    wire w_issue     = w_feedback || w_launch;
    wire w_out_valid = r_valid[10] && (r_phase == 2'd0);

    assign w_initial  = {i_nonce, r_counter, i_key, LP_CONSTANT};
    assign o_reserve  = w_launch && (r_counter != 32'd0);

    cc20_ring u_ring (
        .i_clk (i_clk),

        .i_initial  (w_initial),
        .i_feedback (w_feedback),
        .o_state    (w_q)
    );

    cc20_out u_out (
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
