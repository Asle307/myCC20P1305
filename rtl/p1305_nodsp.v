`default_nettype none

(* use_dsp = "no" *)
module p1305_nodsp #(
    parameter USE_BRAM = 1
) (
    input  wire         i_clk,
    input  wire         i_rst_n,

    input  wire [255:0] i_otk,
    input  wire         i_start,

    input  wire [127:0] i_block,
    input  wire         i_block_valid,
    input  wire         i_last,
    output wire         o_block_ready,

    output wire [127:0] o_tag,
    output wire         o_tag_valid,
    input  wire         i_tag_ready
);
    localparam [127:0] LP_MASK = 128'h0ffffffc0ffffffc0ffffffc0fffffff;
    localparam [3:0] ST_IDLE = 0, ST_FILL = 1, ST_READY = 2,
                     ST_LOW = 3, ST_HIGH = 4, ST_FIRST = 5,
                     ST_DIGIT = 6, ST_FINAL_START = 7,
                     ST_FINAL_LOW = 8, ST_FINAL_HIGH = 9,
                     ST_FOLD = 10, ST_REDUCE = 11,
                     ST_TAG = 12, ST_HOLD = 13;
    reg [3:0] r_state;
    reg [129:0] r_r, r_multiple;
    reg [127:0] r_pad, r_tag;
    reg [7:0] r_fill;
    reg [2:0] r_digit;
    reg r_last;
    reg [131:0] r_row0, r_row1;
    reg [143:0] r_shift;
    reg [130:0] r_fold;
    reg [129:0] r_h;
    wire [130:0] w_fill_sum = {1'b0, r_multiple} + {1'b0, r_r};
    wire [130:0] w_fill_plus5 = w_fill_sum + 131'd5;
    wire [129:0] w_fill_next = w_fill_plus5[130] ? w_fill_plus5[129:0] : w_fill_sum[129:0];
    wire w_accept = (r_state == ST_READY) && i_block_valid;
    wire [131:0] w_boundary;
    wire [131:0] w_heap0, w_heap1;
    wire w_boundary_start = w_accept || (r_state == ST_FINAL_START);
    wire w_boundary_low = (r_state == ST_LOW) || (r_state == ST_FINAL_LOW);
    wire w_boundary_high = (r_state == ST_HIGH) || (r_state == ST_FINAL_HIGH);
    wire [128:0] w_n = w_accept ? {1'b1, i_block} : 129'd0;
    wire [130:0] w_correction = {1'b0, w_boundary[129:0]} +
                                  {128'd0, w_boundary[131:130]} +
                                  {126'd0, w_boundary[131:130], 2'b00};
    wire [130:0] w_reduced5 = {1'b0, r_fold[129:0]} + 131'd5;

    p1305_boundary u_boundary (
        .clk (i_clk), .start (w_boundary_start),
        .lo_en (w_boundary_low), .hi_en (w_boundary_high),
        .s (r_row0), .c (r_row1), .n (w_n), .x (w_boundary)
    );

    generate
        if (USE_BRAM != 0) begin : g_bram
            wire [23:0] w_addr = (r_state == ST_FIRST) ? {12'd0, w_boundary[131:120]} : r_shift[143:120];
            wire [389:0] w_table;
            p1305_b3_table u_table (
                .clk (i_clk), .fill (r_state == ST_FILL), .wa (r_fill),
                .wd (r_multiple), .addr (w_addr), .q (w_table)
            );
            p1305_heap_8_3 u_heap (
                .u0 (r_row0), .u1 (r_row1), .u2 (w_table[129:0]),
                .u3 (w_table[259:130]), .u4 (w_table[389:260]),
                .v0 (w_heap0), .v1 (w_heap1)
            );
        end
        else begin : g_lutram
            wire [19:0] w_addr = (r_state == ST_FIRST) ? {8'd0, w_boundary[131:120]} : r_shift[143:124];
            wire [519:0] w_table;
            p1305_ram32m_table4 u_table (
                .clk (i_clk), .fill (r_state == ST_FILL), .wa (r_fill[4:0]),
                .wd (r_multiple), .addr (w_addr), .q (w_table)
            );
            p1305_heap_5_4 u_heap (
                .u0 ((r_state == ST_FIRST) ? 132'd0 : r_row0),
                .u1 ((r_state == ST_FIRST) ? 132'd0 : r_row1),
                .u2 (w_table[129:0]), .u3 (w_table[259:130]),
                .u4 (w_table[389:260]), .u5 (w_table[519:390]),
                .v0 (w_heap0), .v1 (w_heap1)
            );
        end
    endgenerate

    assign o_block_ready = (r_state == ST_READY);
    assign o_tag = r_tag;
    assign o_tag_valid = (r_state == ST_HOLD);

    always @(posedge i_clk) begin
        if (!i_rst_n) begin
            r_state <= ST_IDLE;
        end
        else begin
            case (r_state)
                ST_IDLE: begin
                    if (i_start) begin
                        r_r <= {2'b00, (i_otk[127:0] & LP_MASK)};
                        r_pad <= i_otk[255:128];
                        r_multiple <= 130'd0;
                        r_fill <= 8'd0;
                        r_row0 <= 132'd0;
                        r_row1 <= 132'd0;
                        r_state <= ST_FILL;
                    end
                end
                ST_FILL: begin
                    r_multiple <= (USE_BRAM != 0) ? w_fill_next : w_fill_sum[129:0];
                    r_fill <= r_fill + 1'b1;
                    if ((USE_BRAM != 0 && r_fill == 8'd255) ||
                        (USE_BRAM == 0 && r_fill == 8'd31)) begin
                        r_state <= ST_READY;
                    end
                end
                ST_READY: begin
                    if (w_accept) begin
                        r_last <= i_last;
                        r_state <= ST_LOW;
                    end
                end
                ST_LOW: r_state <= ST_HIGH;
                ST_HIGH: r_state <= ST_FIRST;
                ST_FIRST: begin
                    r_row0 <= (USE_BRAM != 0) ? 132'd0 : w_heap0;
                    r_row1 <= (USE_BRAM != 0) ? 132'd0 : w_heap1;
                    r_shift <= {w_boundary[119:0], 24'd0};
                    r_digit <= 3'd6;
                    r_state <= ST_DIGIT;
                end
                ST_DIGIT: begin
                    r_row0 <= w_heap0;
                    r_row1 <= w_heap1;
                    r_shift <= (USE_BRAM != 0) ? (r_shift << 24) : (r_shift << 20);
                    r_digit <= r_digit - 1'b1;
                    if (r_digit == 3'd1) begin
                        r_state <= r_last ? ST_FINAL_START : ST_READY;
                    end
                end
                ST_FINAL_START: r_state <= ST_FINAL_LOW;
                ST_FINAL_LOW: r_state <= ST_FINAL_HIGH;
                ST_FINAL_HIGH: r_state <= ST_FOLD;
                ST_FOLD: begin
                    r_fold <= w_correction;
                    r_state <= ST_REDUCE;
                end
                ST_REDUCE: begin
                    r_h <= (r_fold[130] || w_reduced5[130]) ? w_reduced5[129:0] : r_fold[129:0];
                    r_state <= ST_TAG;
                end
                ST_TAG: begin
                    r_tag <= r_h[127:0] + r_pad;
                    r_state <= ST_HOLD;
                end
                ST_HOLD: begin
                    if (i_tag_ready) begin
                        r_state <= ST_IDLE;
                    end
                end
                default: r_state <= ST_IDLE;
            endcase
        end
    end
endmodule

`default_nettype wire
