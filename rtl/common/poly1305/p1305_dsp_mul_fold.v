`default_nettype none

//------------------------------------------------------------------------------
// File name   : p1305_dsp_mul_fold.v
// Author      : Asle307
// Project     : myCC20P1305
// Description : Pipelined 130x130+129 mod (2^130-5) multiply-add-fold unit
//               on 40 DSPs with parallel tag pipeline and II=1 throughput.
//------------------------------------------------------------------------------

module p1305_dsp_mul_fold (
    input  wire         i_clk,
    input  wire         i_rst_n,
    input  wire         i_clear,

    input  wire [129:0] i_a,
    input  wire [129:0] i_b,
    input  wire [128:0] i_c,
    input  wire [  3:0] i_idx,
    input  wire [  1:0] i_op,
    input  wire         i_vld,

    output wire [129:0] o_y_comb,
    output wire [  3:0] o_idx_comb,
    output wire [  1:0] o_op_comb,
    output wire         o_vld_comb,

    output reg  [129:0] o_y,
    output reg  [  3:0] o_idx,
    output reg  [  1:0] o_op,
    output reg          o_vld
);

    localparam integer LP_DSP_LAT = 4;
    localparam integer LP_MUL_LAT = LP_DSP_LAT + 3;

    wire [1199:0] w_q_flat;

    (* altera_attribute = "-name AUTO_SHIFT_REGISTER_RECOGNITION OFF" *) reg [128:0] r_c_d [0:LP_DSP_LAT - 1];
    reg          r_vld_p [0:LP_MUL_LAT - 2];
    reg  [  1:0] r_op_p  [0:LP_MUL_LAT - 2];
    reg  [  3:0] r_idx_p [0:LP_MUL_LAT - 2];

    p1305_dsp_pairs u_dsp40 (
        .i_clk    (i_clk),

        .i_a      (i_a),
        .i_b      (i_b),

        .o_q_flat (w_q_flat)
    );

    p1305_dsp_fold_5x26 u_fold (
        .i_clk    (i_clk),

        .i_q_flat (w_q_flat),
        .i_c      (r_c_d[LP_DSP_LAT - 1]),

        .o_y_comb (o_y_comb)
    );

    assign o_vld_comb = r_vld_p[LP_MUL_LAT - 2];
    assign o_op_comb  = r_op_p[LP_MUL_LAT - 2];
    assign o_idx_comb = r_idx_p[LP_MUL_LAT - 2];

    integer j, k;

    always @(posedge i_clk) begin
        if (!i_rst_n || i_clear) begin
            for (k = 0; k < LP_MUL_LAT - 1; k = k + 1) begin
                r_vld_p[k] <= 1'b0;
            end
            o_vld <= 1'b0;
        end
        else begin
            r_vld_p[0] <= i_vld;
            for (k = 1; k < LP_MUL_LAT - 1; k = k + 1) begin
                r_vld_p[k] <= r_vld_p[k - 1];
            end
            o_vld <= o_vld_comb;
        end
    end

    always @(posedge i_clk) begin
        r_c_d[0] <= i_c;
        for (j = 1; j < LP_DSP_LAT; j = j + 1) begin
            r_c_d[j] <= r_c_d[j - 1];
        end

        r_op_p[0]  <= i_op;
        r_idx_p[0] <= i_idx;
        for (j = 1; j < LP_MUL_LAT - 1; j = j + 1) begin
            r_op_p[j]  <= r_op_p[j - 1];
            r_idx_p[j] <= r_idx_p[j - 1];
        end

        o_op  <= o_op_comb;
        o_idx <= o_idx_comb;
        o_y   <= o_y_comb;
    end

endmodule

`default_nettype wire
