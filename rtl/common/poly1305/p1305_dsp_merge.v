`default_nettype none

//------------------------------------------------------------------------------
// File name   : p1305_dsp_merge.v
// Author      : Asle307
// Project     : myCC20P1305
// Description : Pipelined Poly1305 lane sum and canonical reduction.
//------------------------------------------------------------------------------

module p1305_dsp_merge (
    input  wire         i_clk,
    input  wire         i_rst_n,
    input  wire         i_clear,
    input  wire         i_init,

    input  wire [129:0] i_term,
    input  wire         i_term_valid,

    input  wire         i_canon_lo,
    input  wire         i_canon_hi,
    output reg  [129:0] o_canon
);

    // 2-half pipelined 133-bit merge accumulator (max 8*(2^130-1) < 2^133).
    reg [64:0] r_msum_lo;
    reg        r_msum_c;
    reg [64:0] r_msum_hi_in;
    reg        r_msum_hi_vld;
    reg [67:0] r_msum_hi;

    // 2-cycle 65-bit canonicalizer registers.
    reg [64:0] r_u0_lo;
    reg [64:0] r_u1_lo;
    reg        r_u0_c;
    reg        r_u1_c;

    // Canonicalizer combinational logic.
    wire [ 2:0] w_q     = r_msum_hi[67:65];
    wire [ 5:0] w_5q    = {1'b0, w_q, 2'b00} + {3'b000, w_q};
    wire [65:0] w_u0_lo = {1'b0, r_msum_lo} + {60'd0, w_5q};
    wire [65:0] w_u1_lo = {1'b0, r_msum_lo} + {60'd0, w_5q} + 66'd5;
    wire [65:0] w_u0_hi = {1'b0, r_msum_hi[64:0]} + {65'd0, r_u0_c};
    wire [65:0] w_u1_hi = {1'b0, r_msum_hi[64:0]} + {65'd0, r_u1_c};
    wire [129:0] w_canon_next = w_u1_hi[65] ? {w_u1_hi[64:0], r_u1_lo} : {w_u0_hi[64:0], r_u0_lo};

    always @(posedge i_clk) begin
        if (!i_rst_n || i_clear) begin
            r_msum_hi_vld <= 1'b0;
        end
        else if (i_init) begin
            r_msum_lo     <= 65'd0;
            r_msum_c      <= 1'b0;
            r_msum_hi_vld <= 1'b0;
            r_msum_hi     <= 68'd0;
        end
        else begin
            r_msum_hi_vld <= i_term_valid;
            if (i_term_valid) begin
                {r_msum_c, r_msum_lo} <= {1'b0, r_msum_lo} + {1'b0, i_term[64:0]};
                r_msum_hi_in          <= i_term[129:65];
            end
            if (r_msum_hi_vld) begin
                r_msum_hi <= r_msum_hi + {3'b000, r_msum_hi_in} + {67'd0, r_msum_c};
            end
            if (i_canon_lo) begin
                r_u0_lo <= w_u0_lo[64:0];
                r_u0_c  <= w_u0_lo[65];
                r_u1_lo <= w_u1_lo[64:0];
                r_u1_c  <= w_u1_lo[65];
            end
            if (i_canon_hi) begin
                o_canon <= w_canon_next;
            end
        end
    end

endmodule

`default_nettype wire
