`default_nettype none
//------------------------------------------------------------------------------
// File name   : poly1305.v
// Author      : Asle307
// Project     : myCC20P1305
// Description : Parallel radix-26 Poly1305 accumulator for padded AEAD blocks.
//------------------------------------------------------------------------------
`timescale 1ns/1ps
(* use_dsp = "no", multstyle = "logic" *)
module poly1305 (
    input  wire         i_clk,
    input  wire         i_rst_n,

    input  wire [127:0] i_r,
    input  wire         i_init,

    input  wire [127:0] i_block,
    input  wire         i_valid,
    output wire         o_ready,

    output wire [129:0] o_h
);
    localparam [1:0] ST_WAIT   = 2'd0,
                     ST_READY  = 2'd1,
                     ST_MUL    = 2'd2,
                     ST_REDUCE = 2'd3;
    reg [1:0] r_state;

    assign o_ready = (r_state == ST_READY) && !i_init;

    always @(posedge i_clk) begin
        if (!i_rst_n) begin
            r_state <= ST_WAIT;
        end
        else begin
            if (i_init) begin
                r_state <= ST_READY;
            end
            else begin
                case (r_state)
                    ST_READY: begin
                        if (i_valid) begin
                            r_state <= ST_MUL;
                        end
                    end
                    ST_MUL:    r_state <= ST_REDUCE;
                    ST_REDUCE: r_state <= ST_READY;
                    default:   r_state <= ST_WAIT;
                endcase
            end
        end
    end

    wire [129:0] w_key, w_message;
    wire [129:0] w_low, w_carry;
    reg  [ 27:0] r_input_p [0:4];

    assign w_key     = {2'b00, i_r};
    assign w_message = {2'b01, i_block};

    // B = 2^26. Precompute 5r for convolution terms wrapping past B^4,
    // since B^5 = 5 mod p. Only the four nonzero indices can wrap.
    reg [25:0] r_key [0:4];
    reg [28:0] r_five_key [1:4];

    genvar i, j;
    generate
        for (i = 0; i < 5; i = i + 1) begin : g_limb
            wire [25:0] w_r;
            assign w_r = w_key[26*i +: 26];

            always @(posedge i_clk) begin
                if (i_init) begin
                    r_key[i] <= w_r;
                end
            end
            if (i != 0) begin : g_wrap_key
                always @(posedge i_clk) begin
                    if (i_init) begin
                        r_five_key[i] <= {w_r, 2'b00} + {3'd0, w_r};
                    end
                end
            end

            // Keep the accumulator redundant on feedback: absorb the small
            // carry together with the next block, not through a 130-bit sum.
            always @(posedge i_clk) begin
                if (o_ready && i_valid) begin
                    r_input_p[i] <= {2'd0, w_low[26*i +: 26]}
                                  + {2'd0, w_carry[26*i +: 26]}
                                  + {2'd0, w_message[26*i +: 26]};
                end
            end
        end
    endgenerate

    // Each input is < 2B + 320 (at most 5 times a six-bit carry).
    // A product is < (2B + 320) * 5B < 16B^2, fitting 56 bits.
    wire [31:0] w_high [0:4];
    wire [ 5:0] w_overflow [0:4];
    generate
        for (i = 0; i < 5; i = i + 1) begin : g_column
            wire [31:0] w_bottom [0:4];
            wire [31:0] w_top [0:4];

            for (j = 0; j < 5; j = j + 1) begin : g_term
                (* use_dsp = "no", multstyle = "logic" *) wire [55:0] w_product;
                reg [55:0] r_product_p;

                if (j <= i) begin : g_direct
                    assign w_product = r_input_p[j] * r_key[i-j];
                end
                else begin : g_wrap
                    assign w_product = r_input_p[j] * r_five_key[5+i-j];
                end

                always @(posedge i_clk) begin
                    if (r_state == ST_MUL) begin
                        r_product_p <= w_product;
                    end
                end

                assign w_bottom[j] = {6'd0, r_product_p[25:0]};
                assign w_top[j]    = {2'd0, r_product_p[55:26]};
            end

            // Split before summing so each adder tree is only 32 bits wide.
            // High sums are < 43B (weight <= 21), and column 4 is < 11B
            // (weight 5). Even after folding, a limb is < 5B + 5*11B < 64B.
            wire [31:0] w_low_sum, w_from_prev;
            reg  [31:0] r_h;

            assign w_low_sum  = w_bottom[0] + w_bottom[1] + w_bottom[2]
                              + w_bottom[3] + w_bottom[4];
            assign w_high[i]  = w_top[0] + w_top[1] + w_top[2] + w_top[3] + w_top[4];

            if (i == 0) begin : g_fold
                assign w_from_prev = w_high[4] + (w_high[4] << 2);
                assign w_carry[25:0] = {20'd0, w_overflow[4]} + {18'd0, w_overflow[4], 2'b00};
            end
            else begin : g_shift
                assign w_from_prev = w_high[i-1];
                assign w_carry[26*i +: 26] = {20'd0, w_overflow[i-1]};
            end

            always @(posedge i_clk) begin
                if (i_init) begin
                    r_h <= 32'd0;
                end
                else if (r_state == ST_REDUCE) begin
                    r_h <= w_low_sum + w_from_prev;
                end
            end

            assign w_low[26*i +: 26] = r_h[25:0];
            assign w_overflow[i]     = r_h[31:26];
        end
    endgenerate

    // Normalize only for readout. The carry word is < 2^110, so one
    // conditional subtraction suffices. Adding five detects h >= p.
    wire [129:0] w_sum;
    wire [130:0] w_minus_p;

    assign w_sum     = w_low + w_carry;
    assign w_minus_p = {1'b0, w_low} + {1'b0, w_carry} + 131'd5;
    assign o_h       = w_minus_p[130] ? w_minus_p[129:0] : w_sum;
endmodule
`default_nettype wire
