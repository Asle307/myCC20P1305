`default_nettype none
//------------------------------------------------------------------------------
// File name   : poly1305.v
// Author      : Asle307
// Project     : myCC20P1305
// Description : Poly1305 accumulator with six parallel nibble lookups.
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
    localparam ST_IDLE  = 3'd0;
    localparam ST_LOAD  = 3'd1;
    localparam ST_READY = 3'd2;
    localparam ST_ADD   = 3'd3;
    localparam ST_SCAN  = 3'd4;
    localparam ST_FOLD  = 3'd5;

    reg [2:0] r_state;
    reg [3:0] r_count;

    reg [127:0] r_block_p;
    reg [129:0] r_h;
    reg [143:0] r_digits;
    reg [148:0] r_product;

    assign o_ready = (r_state == ST_READY) && !i_init;
    assign o_h     = r_h;

    always @(posedge i_clk) begin
        if (!i_rst_n) begin
            r_state <= ST_IDLE;
            r_count <= 4'd0;
        end
        else begin
            if (i_init) begin
                r_state <= ST_LOAD;
                r_count <= 4'd0;
            end
            else begin
                case (r_state)
                    ST_LOAD: begin
                        r_count <= r_count + 4'd1;
                        if (r_count == 4'd15) begin
                            r_state <= ST_READY;
                        end
                    end
                    ST_READY: begin
                        if (i_valid) begin
                            r_state <= ST_ADD;
                        end
                    end
                    ST_ADD: begin
                        r_state <= ST_SCAN;
                        r_count <= 4'd6;
                    end
                    ST_SCAN: begin
                        if (r_count == 4'd0) begin
                            r_state <= ST_FOLD;
                        end
                        else begin
                            r_count <= r_count - 4'd1;
                        end
                    end
                    ST_FOLD: begin
                        r_state <= ST_READY;
                    end
                    default: begin
                        r_state <= ST_IDLE;
                    end
                endcase
            end
        end
    end

    // The clamped key is below 2^124, so even 15r fits in 128 bits.
    reg [127:0] r_key;
    reg [127:0] r_multiple;
    wire        w_write;

    assign w_write = (r_state == ST_LOAD) && !i_init;

    always @(posedge i_clk) begin
        if (i_init) begin
            r_key      <= i_r;
            r_multiple <= 128'd0;
        end
        else if (w_write) begin
            r_multiple <= r_multiple + r_key;
        end
    end

    // All six copies are rewritten before the first read used by the MAC.
    wire [148:0] w_term [0:5];
    genvar g;
    generate
        for (g = 0; g < 6; g = g + 1) begin : g_lookup
            wire [127:0] w_value;
            kcm_table u_table (
                .i_clk (i_clk),

                .i_multiple (r_multiple),
                .i_addr     (r_count),
                .i_write    (w_write),

                .o_value (w_value),
                .i_digit (r_digits[120 + 4*g +: 4])
            );

            assign w_term[g] = {21'd0, w_value} << (4*g);
        end
    endgenerate

    // Horner step: multiply by 2^24, replacing each 2^130 by 5.
    // digit*r < 2^148; feedback < 2^130 + 5*2^43, so 149 bits suffice.
    wire [148:0] w_low;
    wire [148:0] w_high;

    assign w_low  = {19'd0, r_product[105:0], 24'd0};
    assign w_high = {106'd0, r_product[148:106]};

    // Keep just one carry-propagating addition in the scan feedback path.
    function [297:0] f_csa;
        input [148:0] a;
        input [148:0] b;
        input [148:0] c;
        begin
            f_csa = {a ^ b ^ c, ((a & b) | (a & c) | (b & c)) << 1'd1};
        end
    endfunction

    // Reduce each group of six table reads before entering the feedback loop.
    wire [148:0] w_s0, w_c0, w_s1, w_c1, w_s2, w_c2;
    wire [148:0] w_sum, w_carry;
    reg  [148:0] r_sum_p, r_carry_p;

    assign {w_s0, w_c0}       = f_csa(w_term[0], w_term[1], w_term[2]);
    assign {w_s1, w_c1}       = f_csa(w_term[3], w_term[4], w_term[5]);
    assign {w_s2, w_c2}       = f_csa(w_s0, w_c0, w_s1);
    assign {w_sum, w_carry}   = f_csa(w_s2, w_c2, w_c1);

    always @(posedge i_clk) begin
        r_sum_p   <= w_sum;
        r_carry_p <= w_carry;
    end

    // Compute both upper halves in parallel to limit carry propagation.
    wire [148:0] w_s3, w_c3, w_s4, w_c4, w_s5, w_c5;
    wire [ 75:0] w_lower;
    wire [ 73:0] w_upper, w_upper_inc;

    assign {w_s3, w_c3} = f_csa(w_low, w_high, w_high << 2'd2);
    assign {w_s4, w_c4} = f_csa(w_s3, r_sum_p, r_carry_p);
    assign {w_s5, w_c5} = f_csa(w_s4, w_c4, w_c3);
    assign w_lower      = {1'b0, w_s5[74:0]} + {1'b0, w_c5[74:0]};
    assign w_upper      = w_s5[148:75] + w_c5[148:75];
    assign w_upper_inc  = w_s5[148:75] + w_c5[148:75] + 74'd1;

    // Accept, add, prime the lookup, scan six groups MSB first, fold: 10 clocks.
    wire [130:0] w_input;
    assign w_input = {1'b0, r_h} + {3'b001, r_block_p};

    always @(posedge i_clk) begin
        if (i_valid && o_ready) begin
            r_block_p <= i_block;
        end
        if (r_state == ST_ADD) begin
            r_digits <= {13'd0, w_input};
        end
        else if (r_state == ST_SCAN) begin
            r_digits <= {r_digits[119:0], 24'd0};
            if (r_count == 4'd6) begin
                r_product <= 149'd0;
            end
            else begin
                r_product[74:0]   <= w_lower[74:0];
                r_product[148:75] <= w_lower[75] ? w_upper_inc : w_upper;
            end
        end
    end

    // Only the low 32 bits see the 22-bit wrap. Increment the rest in parallel.
    // If both pieces overflow, the low result is below 2^22 and can absorb +5.
    wire [21:0] w_wrap;
    wire [32:0] w_fold;
    wire [31:0] w_corrected;
    // Preserve the parallel increment; merging it with w_fold chains 18 CARRY8s.
    (* keep = "true" *) wire [97:0] w_top;
    wire        w_overflow;

    assign w_wrap      = {3'd0, r_product[148:130]} + {1'b0, r_product[148:130], 2'd0};
    assign w_fold      = {1'b0, r_product[31:0]} + {11'd0, w_wrap};
    assign w_corrected = r_product[31:0] + {10'd0, w_wrap} + 32'd5;
    assign w_top       = r_product[129:32] + 98'd1;
    assign w_overflow  = w_fold[32] && (&r_product[129:32]);

    always @(posedge i_clk) begin
        if (i_init) begin
            r_h <= 130'd0;
        end
        else if (r_state == ST_FOLD) begin
            r_h[129:32] <= w_fold[32] ? w_top : r_product[129:32];
            r_h[31:0]   <= w_overflow ? w_corrected : w_fold[31:0];
        end
    end
endmodule
`default_nettype wire
