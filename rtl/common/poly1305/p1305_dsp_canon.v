`default_nettype none

(* use_dsp = "no", multstyle = "logic" *)
module p1305_dsp_canon (
    input  wire         i_clk,
    input  wire         i_rst_n,

    input  wire [239:0] i_columns,
    input  wire         i_clear,
    input  wire         i_load,
    input  wire         i_acc,
    input  wire         i_start,

    output reg  [129:0] o_canonical,
    output reg          o_done
);
    localparam [2:0] ST_IDLE       = 3'd0,
                     ST_SWEEP      = 3'd1,
                     ST_FOLD_PREP  = 3'd2,
                     ST_FOLD_LO    = 3'd3,
                     ST_FOLD_HI    = 3'd4,
                     ST_CORRECT_LO = 3'd5,
                     ST_CORRECT_HI = 3'd6;

    reg [2:0] r_state;
    reg [2:0] r_sweep_idx;
    reg signed [50:0] r_sum [0:4];
    reg signed [27:0] r_carry;
    reg        [129:0] r_digits;
    reg               r_fold_c0, r_under, r_over, r_near_p;

    wire signed [51:0] w_sweep = $signed({r_sum[r_sweep_idx][50], r_sum[r_sweep_idx]})
                               + $signed({{24{r_carry[27]}}, r_carry});
    // A radix-2^26 sweep of signed 51-bit columns leaves |carry| <= 2^24 + 1.
    // Hence 5*carry fits in signed 28 bits and fits entirely in the low fold.
    wire [32:0] w_fold_lo = {1'b0, r_digits[31:0]} + {{5{r_carry[27]}}, r_carry};
    wire        w_dec     = r_fold_c0 && r_carry[27];
    wire        w_inc     = r_fold_c0 && !r_carry[27];
    wire [97:0] w_fold_hi;
    wire        w_at_p    = (&r_digits[129:3]) && (r_digits[2:0] >= 3'd3);
    wire [31:0] w_correct = r_digits[31:0] + (r_under ? -32'd5 : 32'd5);

    genvar g;
    generate
        for (g = 0; g < 4; g = g + 1) begin : g_fold
            localparam integer LP_LO = 32 + g * 25;
            localparam integer LP_W  = (g == 3) ? 23 : 25;
            wire w_borrow, w_carry;
            if (g == 0) begin : g_low
                assign w_borrow = w_dec;
                assign w_carry  = w_inc;
            end
            else begin : g_upper
                assign w_borrow = w_dec && !(|r_digits[LP_LO-1:32]);
                assign w_carry  = w_inc && (&r_digits[LP_LO-1:32]);
            end
            assign w_fold_hi[LP_LO-32 +: LP_W] = r_digits[LP_LO +: LP_W]
                + {{(LP_W-1){w_borrow}}, (w_borrow || w_carry)};
        end
    endgenerate

    // Consumers sample the result only after o_done. Reuse this bank for the
    // sweep digits, the fold and the canonical result.
    always @(*) begin
        o_canonical = r_digits;
    end

    integer j;

    always @(posedge i_clk) begin
        if (!i_rst_n) begin
            r_state     <= ST_IDLE;
            r_sweep_idx <= 3'd0;
            r_digits    <= 130'd0;
            o_done      <= 1'b0;
            for (j = 0; j < 5; j = j + 1) begin
                r_sum[j] <= 51'sd0;
            end
        end
        else begin
            o_done <= 1'b0;

            if (i_clear) begin
                for (j = 0; j < 5; j = j + 1) begin
                    r_sum[j] <= 51'sd0;
                end
            end
            else if (i_load) begin
                for (j = 0; j < 5; j = j + 1) begin
                    r_sum[j] <= {{3{i_columns[j * 48 + 47]}}, i_columns[j * 48 +: 48]};
                end
            end
            else if (i_acc) begin
                for (j = 0; j < 5; j = j + 1) begin
                    r_sum[j] <= r_sum[j] + $signed({{3{i_columns[j * 48 + 47]}}, i_columns[j * 48 +: 48]});
                end
            end

            if (i_start) begin
                r_sweep_idx <= 3'd0;
                r_carry     <= 28'sd0;
                r_state     <= ST_SWEEP;
            end
            else begin
                case (r_state)
                    ST_IDLE: begin end

                    ST_SWEEP: begin
                        r_digits <= {w_sweep[25:0], r_digits[129:26]};
                        r_carry <= {{2{w_sweep[51]}}, w_sweep[51:26]};
                        if (r_sweep_idx == 3'd4) begin
                            r_state <= ST_FOLD_PREP;
                        end
                        else begin
                            r_sweep_idx <= r_sweep_idx + 1'b1;
                        end
                    end

                    ST_FOLD_PREP: begin
                        r_carry <= r_carry + $signed({r_carry[25:0], 2'b00});
                        r_state <= ST_FOLD_LO;
                    end

                    ST_FOLD_LO: begin
                        r_fold_c0      <= w_fold_lo[32];
                        r_digits[31:0] <= w_fold_lo[31:0];
                        r_state        <= ST_FOLD_HI;
                    end

                    ST_FOLD_HI: begin
                        r_under          <= w_dec && !(|r_digits[129:32]);
                        r_over           <= w_inc && (&r_digits[129:32]);
                        r_digits[129:32] <= w_fold_hi;
                        r_state          <= ST_CORRECT_LO;
                    end

                    ST_CORRECT_LO: begin
                        r_near_p <= !r_under && !r_over && w_at_p;
                        r_state  <= ST_CORRECT_HI;
                    end

                    ST_CORRECT_HI: begin
                        // p = 2^130-5. On underflow/overflow the result is near
                        // the endpoint, so the +/-5 does not cross bit 32.
                        // For p <= fold < 2^130 the upper bits all wrap to 0.
                        if (r_under || r_over || r_near_p) begin
                            r_digits[31:0] <= w_correct;
                        end
                        if (r_near_p) begin
                            r_digits[129:32] <= 98'd0;
                        end
                        o_done  <= 1'b1;
                        r_state <= ST_IDLE;
                    end

                    default: r_state <= ST_IDLE;
                endcase
            end
        end
    end
endmodule

`default_nettype wire
