`default_nettype none

//------------------------------------------------------------------------------
// File name   : p1305_nodsp_mac.v
// Author      : Asle307
// Project     : myCC20P1305
// Description : Eight-lane Poly1305 MAC using KCM tables without DSP blocks.
//------------------------------------------------------------------------------

(* use_dsp = "no", multstyle = "logic" *)
module p1305_nodsp_mac (
    input  wire         i_clk,
    input  wire         i_rst_n,
    input  wire         i_clear,

    input  wire [127:0] i_otk_r,
    input  wire         i_otk_r_vld,
    input  wire         i_init,
    output wire         o_init_done,

    input  wire [127:0] i_blk_data,
    input  wire         i_blk_active,
    input  wire         i_blk_vld,
    input  wire         i_blk_last,

    output reg  [129:0] o_canon,
    output reg          o_done
);

    localparam [127:0] LP_CLAMP = 128'h0ffffffc_0ffffffc_0ffffffc_0fffffff;
    localparam [3:0] ST_IDLE        = 4'd0,
                     ST_FILL_R      = 4'd2,
                     ST_POWER_ISSUE = 4'd3,
                     ST_POWER_WAIT  = 4'd4,
                     ST_FILL_R8     = 4'd5,
                     ST_STREAM      = 4'd6,
                     ST_DRAIN       = 4'd10,
                     ST_REFILL_R    = 4'd11,
                     ST_MERGE_ISSUE = 4'd12,
                     ST_MERGE_WAIT  = 4'd13;

    reg [3:0] r_state;

    reg [129:0] r_r, r_acc, r_fill_base;
    reg [  4:0] r_fill_idx;
    reg [  2:0] r_pow_cnt;
    reg         r_table_fill;

    (* ram_style = "distributed", ramstyle = "MLAB, no_rw_check" *)
    reg [129:0] r_stripe [0:7];
    reg [2:0] r_stripe_idx, r_stripe_rd;
    reg [2:0] r_owner [0:6];
    reg [6:0] r_stream_valid, r_kcm_pipe;
    (* altera_attribute = "-name AUTO_SHIFT_REGISTER_RECOGNITION OFF" *)
    reg [129:0] r_blk_d [0:3];

    reg [3:0] r_merge_step;
    reg       r_use_acc, r_is_merge, r_merge_lt8;

    wire [129:0] w_fill_mult, w_fold_x;
    wire [3379:0] w_terms;
    wire [135:0] w_row0, w_row1;

    wire w_fill_done  = (r_fill_idx == 5'd31);
    wire w_power_done = (r_state == ST_POWER_WAIT) && r_kcm_pipe[6] && (r_pow_cnt == 3'd6);
    wire w_drain_done = (r_state == ST_DRAIN) && (r_stream_valid == 7'd0);
    wire w_fill_clear = i_clear || i_init || w_power_done || w_drain_done;
    wire w_fill_step  = (r_state == ST_FILL_R) || (r_state == ST_FILL_R8) || (r_state == ST_REFILL_R);

    wire         w_stripe_zero    = (r_state == ST_FILL_R8) && (r_fill_idx[4:3] == 2'b00);
    wire [  2:0] w_stripe_wa      = w_stripe_zero ? r_fill_idx[2:0] : r_owner[6];
    wire [129:0] w_stripe_rd_data = r_stripe[r_stripe_rd];

    wire         w_kcm_issue = (r_state == ST_POWER_ISSUE) || (r_state == ST_MERGE_ISSUE) || i_blk_vld;
    wire [129:0] w_kcm_x     = r_use_acc ? r_acc : w_stripe_rd_data;
    wire [129:0] w_kcm_blk   = r_is_merge ? (r_merge_lt8 ? w_stripe_rd_data : 130'd0) :
                                          (i_blk_active ? {1'b0, 1'b1, i_blk_data} : 130'd0);
    wire [130:0] w_sub       = {1'b0, w_fold_x} + 131'd5;
    wire [129:0] w_canonical = w_sub[130] ? w_sub[129:0] : w_fold_x;

    assign o_init_done = (r_state == ST_FILL_R8) && w_fill_done;

    p1305_nodsp_fill u_fill (
        .i_clk   (i_clk),
        .i_rst_n (i_rst_n),
        .i_clear (w_fill_clear),

        .i_base (r_fill_base),
        .i_step (w_fill_step),
        .o_mult (w_fill_mult)
    );

    p1305_nodsp_table32 u_table (
        .i_clk (i_clk),

        .i_wd   (w_fill_mult),
        .i_wa   (r_fill_idx),
        .i_fill (r_table_fill),

        .i_x     (w_kcm_x),
        .o_terms (w_terms)
    );

    p1305_nodsp_tree26 u_tree (
        .i_clk (i_clk),

        .i_terms (w_terms),
        .o_row0  (w_row0),
        .o_row1  (w_row1)
    );

    p1305_nodsp_fold u_fold (
        .i_clk (i_clk),

        .i_row0 (w_row0),
        .i_row1 (w_row1),
        .i_blk  (r_blk_d[3]),
        .o_x    (w_fold_x)
    );

    integer j;
    always @(posedge i_clk) begin
        r_blk_d[0] <= w_kcm_blk;
        r_blk_d[1] <= r_blk_d[0];
        r_blk_d[2] <= r_blk_d[1];
        r_blk_d[3] <= r_blk_d[2];

        if (!i_rst_n || i_clear) begin
            r_kcm_pipe     <= 7'd0;
            r_stream_valid <= 7'd0;
        end
        else begin
            r_kcm_pipe     <= {r_kcm_pipe[5:0], w_kcm_issue};
            r_stream_valid <= {r_stream_valid[5:0], i_blk_vld};
        end

        r_owner[0] <= r_stripe_idx;
        for (j = 1; j < 7; j = j + 1) begin
            r_owner[j] <= r_owner[j - 1];
        end

        // The bank is single-write: zeroing takes priority over writeback.
        if (w_stripe_zero) begin
            r_stripe[w_stripe_wa] <= 130'd0;
        end
        else if (r_stream_valid[6]) begin
            r_stripe[w_stripe_wa] <= w_fold_x;
        end
    end

    always @(posedge i_clk) begin
        if (!i_rst_n || i_clear) begin
            r_state      <= ST_IDLE;
            r_stripe_idx <= 3'd0;
            r_stripe_rd  <= 3'd0;
            r_table_fill <= 1'b0;
            r_use_acc    <= 1'b0;
            r_is_merge   <= 1'b0;
            r_merge_lt8  <= 1'b0;
            o_done       <= 1'b0;
        end
        else begin
            o_done <= 1'b0;
            if (i_otk_r_vld) begin
                r_r <= {2'b00, (i_otk_r & LP_CLAMP)};
            end
            if (i_blk_vld) begin
                r_stripe_idx <= r_stripe_idx + 3'd1;
                r_stripe_rd  <= r_stripe_rd + 3'd1;
            end
            if (w_fill_step) begin
                r_fill_idx <= r_fill_idx + 5'd1;
            end

            case (r_state)
                ST_IDLE: begin
                    if (i_init) begin
                        r_fill_base  <= r_r;
                        r_fill_idx   <= 5'd0;
                        r_table_fill <= 1'b1;
                        r_state      <= ST_FILL_R;
                    end
                end

                ST_FILL_R: begin
                    if (w_fill_done) begin
                        r_acc        <= r_r;
                        r_pow_cnt    <= 3'd0;
                        r_table_fill <= 1'b0;
                        r_use_acc    <= 1'b1;
                        r_state      <= ST_POWER_ISSUE;
                    end
                end

                ST_POWER_ISSUE: begin
                    r_state <= ST_POWER_WAIT;
                end

                ST_POWER_WAIT: begin
                    if (w_power_done) begin
                        r_fill_base  <= w_canonical;
                        r_fill_idx   <= 5'd0;
                        r_use_acc    <= 1'b0;
                        r_table_fill <= 1'b1;
                        r_state      <= ST_FILL_R8;
                    end
                    else if (r_kcm_pipe[6]) begin
                        r_acc     <= w_fold_x;
                        r_pow_cnt <= r_pow_cnt + 3'd1;
                        r_state   <= ST_POWER_ISSUE;
                    end
                end

                ST_FILL_R8: begin
                    if (w_fill_done) begin
                        r_table_fill <= 1'b0;
                        r_use_acc    <= 1'b0;
                        r_state      <= ST_STREAM;
                    end
                end

                ST_STREAM: begin
                    if (i_blk_vld && i_blk_last) begin
                        r_state <= ST_DRAIN;
                    end
                end

                ST_DRAIN: begin
                    if (w_drain_done) begin
                        r_fill_base  <= r_r;
                        r_fill_idx   <= 5'd0;
                        r_table_fill <= 1'b1;
                        r_state      <= ST_REFILL_R;
                    end
                end

                ST_REFILL_R: begin
                    if (w_fill_done) begin
                        r_acc        <= 130'd0;
                        r_merge_step <= 4'd0;
                        r_table_fill <= 1'b0;
                        r_use_acc    <= 1'b1;
                        r_is_merge   <= 1'b1;
                        r_merge_lt8  <= 1'b1;
                        r_stripe_rd  <= r_stripe_idx;
                        r_state      <= ST_MERGE_ISSUE;
                    end
                end

                ST_MERGE_ISSUE: begin
                    r_state <= ST_MERGE_WAIT;
                end

                ST_MERGE_WAIT: begin
                    if (r_kcm_pipe[6]) begin
                        r_merge_lt8 <= (r_merge_step < 4'd7);
                        if (r_merge_step == 4'd8) begin
                            o_canon    <= w_canonical;
                            o_done     <= 1'b1;
                            r_use_acc  <= 1'b0;
                            r_is_merge <= 1'b0;
                            r_state    <= ST_IDLE;
                        end
                        else begin
                            r_acc        <= w_fold_x;
                            r_merge_step <= r_merge_step + 4'd1;
                            r_stripe_rd  <= r_stripe_rd + 3'd1;
                            r_state      <= ST_MERGE_ISSUE;
                        end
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
