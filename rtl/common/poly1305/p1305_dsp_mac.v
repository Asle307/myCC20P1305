`default_nettype none

//------------------------------------------------------------------------------
// File name   : p1305_dsp_mac.v
// Author      : Asle307
// Project     : myCC20P1305
// Description : Poly1305 multiply-accumulate array of 40 DSP48E2 lanes (5 x 8)
//               with column reduction.
//------------------------------------------------------------------------------

(* use_dsp = "no", multstyle = "logic" *)
module p1305_dsp_mac (
    input  wire         i_clk,
    input  wire         i_rst_n,

    input  wire [134:0] i_x,
    input  wire [129:0] i_key,
    input  wire [128:0] i_block,
    input  wire         i_valid,

    output wire [239:0] o_columns,
    output wire [134:0] o_x,
    output wire         o_columns_valid,
    output wire         o_valid
);
    function signed [47:0] f_sum4;
        input signed [47:0] a;
        input signed [47:0] b;
        input signed [47:0] c;
        input signed [47:0] d;
        reg [47:0] ua, ub, uc, s1, c1;
        begin
            ua = a;
            ub = b;
            uc = c;
            s1 = ua ^ ub ^ uc;
            c1 = {(ua & ub) | (ub & uc) | (ua & uc), 1'b0};
            f_sum4 = $signed(s1) + $signed(c1) + d;
        end
    endfunction

    reg  [  8:0] r_valid;
    (* altera_attribute = "-name AUTO_SHIFT_REGISTER_RECOGNITION OFF" *) reg [128:0] r_block [0:6];

    (* max_fanout = 4 *) reg signed [26:0] r_in_x_lo [0:4];
    (* max_fanout = 4 *) reg signed [26:0] r_in_x_hi [0:4];
    (* max_fanout = 5 *) reg signed [17:0] r_in_k    [0:7];

    wire signed [47:0] w_prod   [0:39];
    reg  signed [47:0] r_t1_x1  [0:4][0:3];
    reg  signed [47:0] r_t1_x5  [0:4][0:3];
    reg  signed [47:0] r_sum_x1 [0:4];
    reg  signed [47:0] r_sum_x5 [0:4];
    reg  signed [47:0] r_col    [0:4];

    genvar r, c, m;
    generate
        for (r = 0; r < 5; r = r + 1) begin : g_row
            for (c = 0; c < 8; c = c + 1) begin : g_col
                wire signed [26:0] w_x_op = (c < 4) ? r_in_x_lo[r] : r_in_x_hi[r];
                p1305_dsp_lane u_lane (
                    .i_clk     (i_clk),

                    .i_x       (w_x_op),
                    .i_key     (r_in_k[c]),

                    .o_product (w_prod[r * 8 + c])
                );
            end
        end

        for (m = 0; m < 5; m = m + 1) begin : g_pack_col
            assign o_columns[m * 48 +: 48] = r_col[m];
        end
    endgenerate

    wire [1919:0] w_products;
    wire [3839:0] w_aligned_x1;
    wire [3839:0] w_aligned_x5;
    wire signed [47:0] w_x1 [0:4][0:15];
    wire signed [47:0] w_x5 [0:4][0:15];

    genvar a, b;
    generate
        for (a = 0; a < 40; a = a + 1) begin : g_product_pack
            assign w_products[a * 48 +: 48] = w_prod[a];
        end
        for (a = 0; a < 5; a = a + 1) begin : g_align_row
            for (b = 0; b < 16; b = b + 1) begin : g_align_col
                assign w_x1[a][b] = w_aligned_x1[(a * 16 + b) * 48 +: 48];
                assign w_x5[a][b] = w_aligned_x5[(a * 16 + b) * 48 +: 48];
            end
        end
    endgenerate

    p1305_dsp_align u_align (
        .i_products (w_products),

        .o_x1       (w_aligned_x1),
        .o_x5       (w_aligned_x5)
    );

    integer j, k;

    always @(posedge i_clk) begin
        for (j = 0; j < 5; j = j + 1) begin
            for (k = 0; k < 4; k = k + 1) begin
                r_t1_x1[j][k] <= f_sum4(w_x1[j][k * 4], w_x1[j][k * 4 + 1],
                                        w_x1[j][k * 4 + 2], w_x1[j][k * 4 + 3]);
                r_t1_x5[j][k] <= f_sum4(w_x5[j][k * 4], w_x5[j][k * 4 + 1],
                                        w_x5[j][k * 4 + 2], w_x5[j][k * 4 + 3]);
            end
            r_sum_x1[j] <= f_sum4(r_t1_x1[j][0], r_t1_x1[j][1], r_t1_x1[j][2], r_t1_x1[j][3]);
            r_sum_x5[j] <= f_sum4(r_t1_x5[j][0], r_t1_x5[j][1], r_t1_x5[j][2], r_t1_x5[j][3]);
            r_col[j]    <= r_sum_x1[j] + r_sum_x5[j] + $signed({r_sum_x5[j][45:0], 2'b00});
        end
    end

    p1305_dsp_reduce u_reduce (
        .i_clk     (i_clk),

        .i_columns (o_columns),
        .i_block   (r_block[6]),

        .o_x       (o_x)
    );

    always @(posedge i_clk) begin
        if (!i_rst_n) begin
            r_valid <= 9'd0;
        end
        else begin
            r_valid <= {r_valid[7:0], i_valid};
        end

        for (j = 0; j < 5; j = j + 1) begin
            r_in_x_lo[j] <= $signed(i_x[j * 27 +: 27]);
            r_in_x_hi[j] <= $signed(i_x[j * 27 +: 27]);
        end
        for (j = 0; j < 7; j = j + 1) begin
            r_in_k[j] <= $signed({1'b0, i_key[j * 17 +: 17]});
        end
        r_in_k[7] <= $signed({7'd0, i_key[129:119]});

        r_block[0] <= i_block;
        for (j = 1; j < 7; j = j + 1) begin
            r_block[j] <= r_block[j - 1];
        end
    end

    assign o_columns_valid = r_valid[6];
    assign o_valid         = r_valid[8];
endmodule

`default_nettype wire
