`default_nettype none

(* use_dsp = "no", multstyle = "logic" *)
module p1305_nodsp (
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

    localparam [127:0] LP_MASK = 128'h0ffffffc_0ffffffc_0ffffffc_0fffffff;

    localparam [3:0] ST_IDLE        = 4'd0;
    localparam [3:0] ST_FILL        = 4'd1;
    localparam [3:0] ST_READY       = 4'd2;
    localparam [3:0] ST_LOW         = 4'd3;
    localparam [3:0] ST_HIGH        = 4'd4;
    localparam [3:0] ST_FIRST       = 4'd5;
    localparam [3:0] ST_DIGIT       = 4'd6;
    localparam [3:0] ST_FINAL_START = 4'd7;
    localparam [3:0] ST_FINAL_LOW   = 4'd8;
    localparam [3:0] ST_FINAL_HIGH  = 4'd9;
    localparam [3:0] ST_FOLD        = 4'd10;
    localparam [3:0] ST_REDUCE      = 4'd11;
    localparam [3:0] ST_TAG         = 4'd12;
    localparam [3:0] ST_HOLD        = 4'd13;

    reg [3:0] r_state;
    reg       r_last;

    reg [127:0] r_r;
    reg [128:0] r_multiple;
    reg [127:0] r_pad;
    reg [4:0]   r_fill;

    reg [131:0] r_row0;
    reg [131:0] r_row1;
    reg [2:0]   r_digit;

    reg [131:0] r_work;  // Digit shift register, reused for tag finalization.
    reg [127:0] r_tag;

    wire [128:0] w_n;
    wire [131:0] w_boundary;
    wire [131:0] w_boundary_sum;
    wire [131:0] w_boundary_carry;
    wire         w_accept;
    wire         w_boundary_low;

    wire [519:0] w_table;
    wire [131:0] w_csa_row0;
    wire [131:0] w_csa_row1;
    wire [131:0] w_next_row0;
    wire [131:0] w_next_row1;
    wire [19:0]  w_addr;
    wire         w_first;

    wire [130:0] w_correction;
    wire [130:0] w_reduced5;

    assign w_accept         = o_block_ready && i_block_valid;
    assign w_n              = w_accept ? {1'b1, i_block} : 129'd0;
    assign w_boundary_low   = (r_state == ST_LOW) || (r_state == ST_FINAL_LOW);

    assign w_first    = (r_state == ST_FIRST);
    assign w_addr     = (r_state == ST_HIGH) ? {8'd0, w_boundary[131:120]} : r_work[119:100];
    assign w_csa_row0 = w_first ? 132'd0 : r_row0;
    assign w_csa_row1 = w_first ? 132'd0 : r_row1;

    assign w_correction = {1'b0, r_work[129:0]} + {127'd0, r_work[131:130], r_work[131:130]};
    assign w_reduced5   = {1'b0, r_work[129:0]} + 131'd5;

    p1305_nodsp_boundary u_boundary (
        .i_clk   (i_clk),

        .i_row0  (r_row0),
        .i_row1  (r_row1),
        .i_n     (w_n),
        .i_lo_en (w_boundary_low),

        .o_sum   (w_boundary_sum),
        .o_carry (w_boundary_carry),
        .o_x     (w_boundary)
    );

    p1305_nodsp_table u_table (
        .i_clk  (i_clk),

        .i_wd   (r_multiple),
        .i_addr (w_addr),
        .i_wa   (r_fill),
        .i_fill (r_state == ST_FILL),

        .o_q    (w_table)
    );

    p1305_nodsp_csa6to2 u_csa (
        .i_u0 (w_csa_row0),
        .i_u1 (w_csa_row1),
        .i_u2 (w_table[129:0]),
        .i_u3 (w_table[259:130]),
        .i_u4 (w_table[389:260]),
        .i_u5 (w_table[519:390]),

        .o_v0 (w_next_row0),
        .o_v1 (w_next_row1)
    );

    assign o_block_ready = (r_state == ST_READY);

    assign o_tag       = r_tag;
    assign o_tag_valid = (r_state == ST_HOLD);

    always @(posedge i_clk) begin
        if (!i_rst_n) begin
            r_state <= ST_IDLE;
        end
        else begin
            case (r_state)
                ST_IDLE: begin
                    if (i_start) begin
                        r_r        <= i_otk[127:0] & LP_MASK;
                        r_pad      <= i_otk[255:128];
                        r_multiple <= 129'd0;
                        r_fill     <= 5'd0;
                        r_row0     <= 132'd0;
                        r_row1     <= 132'd0;
                        r_state    <= ST_FILL;
                    end
                end
                ST_FILL: begin
                    // The clamp bounds all table entries below 2^129.
                    r_multiple <= r_multiple + r_r;
                    r_fill     <= r_fill + 5'd1;
                    if (r_fill == 5'd31) begin
                        r_state <= ST_READY;
                    end
                end
                ST_READY: begin
                    if (w_accept) begin
                        // The previous product is no longer needed after adding n.
                        r_row0  <= w_boundary_sum;
                        r_row1  <= w_boundary_carry;
                        r_last  <= i_last;
                        r_state <= ST_LOW;
                    end
                end
                ST_LOW: begin
                    r_state <= ST_HIGH;
                end
                ST_HIGH: begin
                    // Read digit 0 while saving digits 1 through 6 for the next reads.
                    r_work  <= w_boundary;
                    r_state <= ST_FIRST;
                end
                ST_FIRST: begin
                    r_row0  <= w_next_row0;
                    r_row1  <= w_next_row1;
                    r_work  <= {12'd0, r_work[99:0], 20'd0};
                    r_digit <= 3'd6;
                    r_state <= ST_DIGIT;
                end
                ST_DIGIT: begin
                    r_row0  <= w_next_row0;
                    r_row1  <= w_next_row1;
                    r_work  <= {12'd0, r_work[99:0], 20'd0};
                    r_digit <= r_digit - 3'd1;
                    if (r_digit == 3'd1) begin
                        r_state <= r_last ? ST_FINAL_START : ST_READY;
                    end
                end
                ST_FINAL_START: begin
                    r_row0  <= w_boundary_sum;
                    r_row1  <= w_boundary_carry;
                    r_state <= ST_FINAL_LOW;
                end
                ST_FINAL_LOW: begin
                    r_state <= ST_FINAL_HIGH;
                end
                ST_FINAL_HIGH: begin
                    r_work <= w_boundary;
                    r_state <= ST_FOLD;
                end
                ST_FOLD: begin
                    r_work <= {1'b0, w_correction};
                    r_state <= ST_REDUCE;
                end
                ST_REDUCE: begin
                    // After one fold the result is at most 2^130 + 4.
                    r_work <= {2'b00, (r_work[130] || w_reduced5[130]) ?
                                     w_reduced5[129:0] : r_work[129:0]};
                    r_state <= ST_TAG;
                end
                ST_TAG: begin
                    r_tag   <= r_work[127:0] + r_pad;
                    r_state <= ST_HOLD;
                end
                ST_HOLD: begin
                    if (i_tag_ready) begin
                        r_state <= ST_IDLE;
                    end
                end
                default: begin
                    r_state <= ST_IDLE;
                end
            endcase
        end
    end

endmodule

`default_nettype wire
