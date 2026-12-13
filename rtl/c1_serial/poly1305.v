`default_nettype none
//------------------------------------------------------------------------------
// File name   : poly1305.v
// Author      : Asle307
// Project     : myCC20P1305
// Description : Poly1305 accumulator with a serial 16-bit key digit multiplier.
//------------------------------------------------------------------------------
`timescale 1ns/1ps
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
    localparam [3:0] ST_WAIT_KEY = 4'd15,
                     ST_READY    = 4'd0,
                     ST_REDUCE   = 4'd1,
                     ST_FIRST    = 4'd9;

    reg [3:0] r_phase;
    wire      w_accept;

    reg [129:0] r_h;
    reg [127:0] r_key;
    reg [130:0] r_factor;
    reg [258:0] r_product;

    (* use_dsp = "no", multstyle = "logic" *) wire [146:0] w_digit_product;
    wire [146:0] w_step;

    wire [128:0] w_high;
    wire [130:0] w_fold;
    wire [129:0] w_reduced;

    assign o_ready  = (r_phase == ST_READY) && !i_init;
    assign w_accept = i_valid && o_ready;
    assign o_h      = r_h;

    always @(posedge i_clk) begin
        if (!i_rst_n) begin
            r_phase <= ST_WAIT_KEY;
        end
        else begin
            if (i_init) begin
                r_phase <= ST_READY;
            end
            else if (w_accept) begin
                r_phase <= ST_FIRST;
            end
            else if (r_phase != ST_WAIT_KEY && r_phase != ST_READY) begin
                r_phase <= r_phase - 4'd1;
            end
        end
    end

    // Emit one low digit per step. The remaining carry stays below r_factor.
    assign w_digit_product = r_factor * r_key[15:0];
    assign w_step          = w_digit_product + {16'd0, r_product[258:128]};

    // Clamping gives r < 2^124, hence the product is below 2^255.
    // Fold 2^130 to 5; the first fold is below 2^130 + 5*2^125.
    assign w_high    = r_product[258:130];
    assign w_fold    = {1'b0, r_product[129:0]} + {2'd0, w_high} + {w_high, 2'd0};
    assign w_reduced = w_fold[129:0] + (w_fold[130] ? 130'd5 : 130'd0);

    always @(posedge i_clk) begin
        if (i_init) begin
            r_key <= i_r;
            r_h   <= 130'd0;
        end
        else if (w_accept) begin
            r_factor  <= {1'b0, r_h} + {3'b001, i_block};
            r_product <= 259'd0;
        end
        else if (r_phase == ST_REDUCE) begin
            r_h <= w_reduced;
        end
        else if (r_phase != ST_WAIT_KEY && r_phase != ST_READY) begin
            r_key     <= {r_key[15:0], r_key[127:16]};
            r_product <= {w_step, r_product[127:16]};
        end
    end
endmodule
`default_nettype wire
