`default_nettype none
//------------------------------------------------------------------------------
// File name   : chacha20.v
// Author      : Asle307
// Project     : myCC20P1305
// Description : ChaCha20 block stream with one double round per clock.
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
    localparam [  3:0] LP_LAST  = 4'd9;

    reg [255:0] r_key;
    reg [ 95:0] r_nonce;
    reg [ 31:0] r_counter, r_counter_p;
    reg [  3:0] r_step;
    reg         r_active, r_pending;

    // Keep the finished matrix until its feedforward sum can enter the output.
    wire w_advance, w_push;
    assign w_advance = r_active && (!r_pending || !o_valid || i_ready);
    assign w_push    = w_advance && r_pending;

    always @(posedge i_clk) begin
        if (!i_rst_n) begin
            r_active  <= 1'b0;
            r_pending <= 1'b0;
            r_step    <= 4'd0;
            r_counter <= 32'd0;
            o_valid   <= 1'b0;
        end
        else begin
            if (i_start || i_stop) begin
                r_active  <= i_start && !i_stop;
                r_pending <= 1'b0;
                r_step    <= 4'd0;
                r_counter <= 32'd0;
                o_valid   <= 1'b0;
            end
            else begin
                if (w_advance) begin
                    r_pending <= (r_step == LP_LAST);
                    if (r_step == LP_LAST) begin
                        r_step    <= 4'd0;
                        r_counter <= r_counter + 32'd1;
                    end
                    else begin
                        r_step <= r_step + 4'd1;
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

    reg  [31:0] r_work [0:15];
    reg  [31:0] r_src  [0:15];
    wire [31:0] w_next [0:15];

    genvar j;
    generate
        for (j = 0; j < 16; j = j + 1) begin : g_word
            always @(*) begin
                r_src[j] = r_work[j];
                if (r_step == 4'd0) begin
                    r_src[j] = w_seed[32*j +: 32];
                end
            end

            always @(posedge i_clk) begin
                if (w_advance) begin
                    r_work[j] <= w_next[j];
                end
                if (w_push) begin
                    o_block[32*j +: 32] <= r_work[j] + w_feed[32*j +: 32];
                end
            end
        end
    endgenerate

    wire [127:0] w_column [0:3];
    wire [127:0] w_diag   [0:3];
    wire [127:0] w_col_qr [0:3];
    wire [127:0] w_dia_qr [0:3];
    wire [ 31:0] w_mid    [0:15];

    assign w_column[0] = {r_src[0], r_src[4], r_src[ 8], r_src[12]};
    assign w_column[1] = {r_src[1], r_src[5], r_src[ 9], r_src[13]};
    assign w_column[2] = {r_src[2], r_src[6], r_src[10], r_src[14]};
    assign w_column[3] = {r_src[3], r_src[7], r_src[11], r_src[15]};

    assign {w_mid[0], w_mid[4], w_mid[ 8], w_mid[12]} = w_col_qr[0];
    assign {w_mid[1], w_mid[5], w_mid[ 9], w_mid[13]} = w_col_qr[1];
    assign {w_mid[2], w_mid[6], w_mid[10], w_mid[14]} = w_col_qr[2];
    assign {w_mid[3], w_mid[7], w_mid[11], w_mid[15]} = w_col_qr[3];

    assign w_diag[0] = {w_mid[0], w_mid[5], w_mid[10], w_mid[15]};
    assign w_diag[1] = {w_mid[1], w_mid[6], w_mid[11], w_mid[12]};
    assign w_diag[2] = {w_mid[2], w_mid[7], w_mid[ 8], w_mid[13]};
    assign w_diag[3] = {w_mid[3], w_mid[4], w_mid[ 9], w_mid[14]};

    assign {w_next[0], w_next[5], w_next[10], w_next[15]} = w_dia_qr[0];
    assign {w_next[1], w_next[6], w_next[11], w_next[12]} = w_dia_qr[1];
    assign {w_next[2], w_next[7], w_next[ 8], w_next[13]} = w_dia_qr[2];
    assign {w_next[3], w_next[4], w_next[ 9], w_next[14]} = w_dia_qr[3];

    genvar k;
    generate
        for (k = 0; k < 4; k = k + 1) begin : g_double_round
            cc20_qr u_column (
                .i_row (w_column[k]),
                .o_row (w_col_qr[k])
            );

            cc20_qr u_diagonal (
                .i_row (w_diag[k]),
                .o_row (w_dia_qr[k])
            );
        end
    endgenerate
endmodule
`default_nettype wire
