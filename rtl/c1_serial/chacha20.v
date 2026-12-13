`default_nettype none
//------------------------------------------------------------------------------
// File name   : chacha20.v
// Author      : Asle307
// Project     : myCC20P1305
// Description : ChaCha20 block stream with two clocks per round.
//------------------------------------------------------------------------------
`timescale 1ns/1ps
(* use_dsp = "no" *)
module chacha20 (
    input  wire         i_clk,
    input  wire         i_rst_n,

    input  wire [255:0] i_key,
    input  wire [ 95:0] i_nonce,
    input  wire         i_start,
    input  wire         i_stop,

    output reg  [511:0] o_block,
    output reg          o_valid,
    input  wire         i_ready
);
    localparam [127:0] LP_SIGMA = 128'h6b206574_79622d32_3320646e_61707865;
    localparam [  5:0] LP_LAST  = 6'd39;

    reg [255:0] r_key;
    reg [ 95:0] r_nonce;
    reg [ 31:0] r_counter, r_counter_p;
    reg [  5:0] r_step;
    reg         r_active, r_pending;

    // Keep the finished matrix until its feedforward sum can enter the output.
    wire w_advance, w_push;
    assign w_advance = r_active && (!r_pending || !o_valid || i_ready);
    assign w_push    = w_advance && r_pending;

    always @(posedge i_clk) begin
        if (!i_rst_n) begin
            r_active  <= 1'b0;
            r_pending <= 1'b0;
            r_step    <= 6'd0;
            r_counter <= 32'd0;
            o_valid   <= 1'b0;
        end
        else begin
            if (i_start || i_stop) begin
                r_active  <= i_start && !i_stop;
                r_pending <= 1'b0;
                r_step    <= 6'd0;
                r_counter <= 32'd0;
                o_valid   <= 1'b0;
            end
            else begin
                if (w_advance) begin
                    r_pending <= (r_step == LP_LAST);
                    if (r_step == LP_LAST) begin
                        r_step    <= 6'd0;
                        r_counter <= r_counter + 32'd1;
                    end
                    else begin
                        r_step <= r_step + 6'd1;
                    end
                end
                if (!o_valid || i_ready) begin
                    o_valid <= w_push;
                end
            end
        end
    end

    always @(posedge i_clk) begin
        if (i_start) begin
            r_key   <= i_key;
            r_nonce <= i_nonce;
        end
        if (w_advance && (r_step == LP_LAST)) begin
            r_counter_p <= r_counter;
        end
    end

    // Step zero starts the new block while the old block uses its saved counter.
    wire [511:0] w_seed, w_feed;
    assign w_seed = {r_nonce, r_counter,   r_key, LP_SIGMA};
    assign w_feed = {r_nonce, r_counter_p, r_key, LP_SIGMA};

    reg [31:0] r_work [0:15];
    reg [31:0] r_src  [0:15];
    reg [31:0] r_next [0:15];

    genvar j;
    generate
        for (j = 0; j < 16; j = j + 1) begin : g_word
            always @(*) begin
                r_src[j] = r_work[j];
                if (r_step == 6'd0) begin
                    r_src[j] = w_seed[32*j +: 32];
                end
            end

            always @(posedge i_clk) begin
                if (w_advance) begin
                    r_work[j] <= r_next[j];
                end
                if (w_push) begin
                    o_block[32*j +: 32] <= r_work[j] + w_feed[32*j +: 32];
                end
            end
        end
    endgenerate

    reg  [127:0] r_row [0:1];
    wire [127:0] w_qr  [0:1];

    // The two halves of each round touch disjoint words, so write back in place.
    always @(*) begin
        r_row[0] = {r_src[0], r_src[4], r_src[ 8], r_src[12]};
        r_row[1] = {r_src[1], r_src[5], r_src[ 9], r_src[13]};
        case (r_step[1:0])
            2'd1: begin
                r_row[0] = {r_src[2], r_src[6], r_src[10], r_src[14]};
                r_row[1] = {r_src[3], r_src[7], r_src[11], r_src[15]};
            end
            2'd2: begin
                r_row[0] = {r_src[0], r_src[5], r_src[10], r_src[15]};
                r_row[1] = {r_src[1], r_src[6], r_src[11], r_src[12]};
            end
            2'd3: begin
                r_row[0] = {r_src[2], r_src[7], r_src[ 8], r_src[13]};
                r_row[1] = {r_src[3], r_src[4], r_src[ 9], r_src[14]};
            end
            default: begin
            end
        endcase
    end

    genvar k;
    generate
        for (k = 0; k < 2; k = k + 1) begin : g_half_round
            cc20_qr u_qr (
                .i_row (r_row[k]),
                .o_row (w_qr[k])
            );
        end
    endgenerate

    integer index;
    always @(*) begin
        for (index = 0; index < 16; index = index + 1) begin
            r_next[index] = r_src[index];
        end
        case (r_step[1:0])
            2'd0: begin
                {r_next[0], r_next[4], r_next[ 8], r_next[12]} = w_qr[0];
                {r_next[1], r_next[5], r_next[ 9], r_next[13]} = w_qr[1];
            end
            2'd1: begin
                {r_next[2], r_next[6], r_next[10], r_next[14]} = w_qr[0];
                {r_next[3], r_next[7], r_next[11], r_next[15]} = w_qr[1];
            end
            2'd2: begin
                {r_next[0], r_next[5], r_next[10], r_next[15]} = w_qr[0];
                {r_next[1], r_next[6], r_next[11], r_next[12]} = w_qr[1];
            end
            2'd3: begin
                {r_next[2], r_next[7], r_next[ 8], r_next[13]} = w_qr[0];
                {r_next[3], r_next[4], r_next[ 9], r_next[14]} = w_qr[1];
            end
        endcase
    end
endmodule
`default_nettype wire
