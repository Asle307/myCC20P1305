`default_nettype none

module p1305_dsp_lane (
    input  wire               i_clk,
    input  wire signed [21:0] i_key,
    input  wire signed [17:0] i_x,
    output reg  signed [47:0] o_product
);
    reg signed [21:0] r_a;
    reg signed [17:0] r_b;
    (* use_dsp = "yes" *) reg signed [39:0] r_m;
    always @(posedge i_clk) begin
        r_a <= i_key;
        r_b <= i_x;
        r_m <= r_a * r_b;
        o_product <= r_m + 48'sd0;
    end
endmodule

(* use_dsp = "no" *)
module p1305_dsp_mac (
    input  wire         i_clk,
    input  wire         i_rst_n,
    input  wire         i_valid,
    input  wire [143:0] i_x,
    input  wire [129:0] i_key,
    input  wire [129:0] i_key5_low,
    input  wire [ 23:0] i_key5_high,
    input  wire [128:0] i_block,
    output wire [311:0] o_columns,
    output wire         o_columns_valid,
    output wire [143:0] o_x,
    output wire         o_valid
);
    function integer f_offset;
        input integer n;
        begin
            case (n)
                0: f_offset = 0;
                1: f_offset = 17;
                2: f_offset = 33;
                3: f_offset = 49;
                4: f_offset = 65;
                5: f_offset = 82;
                6: f_offset = 98;
                7: f_offset = 114;
                default: f_offset = 130;
            endcase
        end
    endfunction

    reg [8:0] r_valid;
    reg [128:0] r_block [0:6];
    wire [129:0] w_block = {1'b0, r_block[6]};
    wire signed [38:0] w_columns [0:7];
    wire signed [22:0] w_hi [0:7];
    reg signed [22:0] r_u [0:7];
    reg signed [22:0] r_z [0:7];
    wire signed [7:0] w_center [0:7];
    reg signed [17:0] r_x [0:7];
    integer j;
    genvar col, row;

    generate
        for (col = 0; col < 8; col = col + 1) begin : g_col
            localparam integer WIDTH = f_offset(col+1)-f_offset(col);
            localparam integer PREV = (col+7)%8;
            localparam integer PREV_WIDTH = f_offset(PREV+1)-f_offset(PREV);
            wire signed [47:0] w_prod [0:7];
            reg signed [38:0] r_tree1 [0:3];
            reg signed [38:0] r_tree2 [0:1];
            reg signed [38:0] r_tree3;
            for (row = 0; row < 8; row = row + 1) begin : g_row
                localparam integer K = (col-row+8)%8;
                localparam integer WRAP = (row+K)/8;
                localparam integer DOUBLE = f_offset(row)+f_offset(K)-f_offset(col)-130*WRAP;
                localparam integer KW = f_offset(K+1)-f_offset(K);
                wire [KW+2:0] w_five = {i_key5_high[K*3 +: 3], i_key5_low[f_offset(K) +: KW]};
                wire [21:0] w_raw = WRAP ? w_five : i_key[f_offset(K) +: KW];
                wire signed [21:0] w_key = w_raw << DOUBLE;
                p1305_dsp_lane u_lane (
                    .i_clk (i_clk), .i_key (w_key),
                    .i_x (i_x[row*18 +: 18]), .o_product (w_prod[row])
                );
            end
            always @(posedge i_clk) begin
                r_tree1[0] <= w_prod[0] + w_prod[1];
                r_tree1[1] <= w_prod[2] + w_prod[3];
                r_tree1[2] <= w_prod[4] + w_prod[5];
                r_tree1[3] <= w_prod[6] + w_prod[7];
                r_tree2[0] <= r_tree1[0] + r_tree1[1];
                r_tree2[1] <= r_tree1[2] + r_tree1[3];
                r_tree3 <= r_tree2[0] + r_tree2[1];
                r_u[col] <= $signed({1'b0, w_columns[col][WIDTH-1:0]}) +
                            ((col == 0) ? (w_hi[col] + (w_hi[col] <<< 2)) : w_hi[col]);
                r_z[col] <= r_u[col] + $signed({1'b0, w_block[f_offset(col) +: WIDTH]});
                r_x[col] <= $signed(r_z[col][WIDTH-1:0]) +
                            ((col == 0) ? (w_center[PREV] + (w_center[PREV] <<< 2)) : w_center[PREV]);
            end
            assign w_columns[col] = r_tree3;
            assign w_hi[col] = w_columns[PREV] >>> PREV_WIDTH;
            assign w_center[col] = (r_z[col] >>> WIDTH) + $signed({1'b0, r_z[col][WIDTH-1]});
            assign o_columns[col*39 +: 39] = w_columns[col];
            assign o_x[col*18 +: 18] = r_x[col];
        end
    endgenerate

    always @(posedge i_clk) begin
        if (!i_rst_n) begin
            r_valid <= 0;
        end
        else begin
            r_valid <= {r_valid[7:0], i_valid};
        end
        r_block[0] <= i_block;
        for (j = 1; j < 7; j = j + 1) begin
            r_block[j] <= r_block[j-1];
        end
    end
    assign o_columns_valid = r_valid[5];
    assign o_valid = r_valid[8];
endmodule

`default_nettype wire
