`default_nettype none

//------------------------------------------------------------------------------
// File name   : p1305_dsp_mac.v
// Author      : Asle307
// Project     : myCC20P1305
// Description : Adaptive 8-lane Poly1305 MAC using 40-DSP multiply-fold
//               (4x2-DSP, II=1) with parallel head power-gen, 0-drain merge,
//               and 2-cycle 65-bit canonicalization.
//------------------------------------------------------------------------------

module p1305_dsp_mac (
    input  wire         i_clk,
    input  wire         i_rst_n,
    input  wire         i_clear,

    input  wire [127:0] i_otk_r,
    input  wire         i_otk_r_vld,

    input  wire [127:0] i_blk_data,
    input  wire         i_blk_vld,
    input  wire         i_blk_last,
    output wire         o_blk_rdy,

    output wire [129:0] o_canon,
    output reg          o_done
);

    localparam [127:0] LP_CLAMP = 128'h0ffffffc_0ffffffc_0ffffffc_0fffffff;

    localparam [1:0] LP_OP_NONE   = 2'd0,
                     LP_OP_POW    = 2'd1,
                     LP_OP_STREAM = 2'd2,
                     LP_OP_MERGE  = 2'd3;

    localparam [2:0] ST_P_IDLE      = 3'd0,
                     ST_P_HEAD_POW = 3'd1,
                     ST_P_STREAM   = 3'd2,
                     ST_P_MERGE    = 3'd3,
                     ST_P_CANON_LO  = 3'd4,
                     ST_P_CANON_HI  = 3'd5;

    reg [2:0] r_state;

    // 1R1W Distributed RAM / MLAB stores for 8 accumulator lanes and r^1..r^8.
    // The seven-cycle stream writeback does not collide with the eight-lane read.
    (* ram_style = "distributed", ramstyle = "MLAB, no_rw_check" *) reg [129:0] r_acc [0:7];
    (* ram_style = "distributed", ramstyle = "MLAB, no_rw_check" *) reg [129:0] r_pow [0:7];

    // Holds operand A (r, r^2, r^3, r^4) during power generation so r_pow
    // needs only one read port.
    reg [129:0] r_pow_a;
    reg [  7:0] r_pow_vld;
    reg [  2:0] r_pow_step;
    reg [  2:0] r_pow_ra;

    reg       r_in_head;
    reg [3:0] r_head_cnt;
    reg       r_head_done;
    reg [2:0] r_lane;

    reg [3:0] r_merge_len;
    reg [3:0] r_merge_k;
    reg [3:0] r_merge_rcvd;
    reg       r_merge_last_d1;

    // Multiplier-fold wires.
    wire [129:0] w_mul_y_c;
    wire         w_mul_vld_c;
    wire [  1:0] w_mul_op_c;
    wire [  3:0] w_mul_idx_c;

    wire [129:0] w_mul_y;
    wire         w_mul_vld;
    wire [  1:0] w_mul_op;
    wire [  3:0] w_mul_idx;

    wire [127:0] w_clamped_r = i_otk_r & LP_CLAMP;
    wire         w_blk_fire  = i_blk_vld && o_blk_rdy;

    // Head-phase exit conditions.
    wire [2:0] w_need_pow_idx     = r_head_cnt[2:0] - 3'd1;
    wire       w_head_fast_last   = w_blk_fire && i_blk_last && r_pow_vld[r_head_cnt[2:0]];
    wire       w_head_fast_stream = w_blk_fire && !i_blk_last && (r_head_cnt == 4'd7) && r_pow_vld[7];
    wire       w_head_wait_last   = r_head_done && r_pow_vld[w_need_pow_idx];
    wire       w_head_wait_stream = !r_head_done && (r_head_cnt == 4'd8) && r_pow_vld[7];
    wire       w_exit_head_pow    = (r_state == ST_P_HEAD_POW) &&
                                    (w_head_fast_last || w_head_fast_stream ||
                                     w_head_wait_last || w_head_wait_stream);

    // Power generation schedule inside ST_P_HEAD_POW.
    reg       w_pow_issue;
    reg [2:0] w_pow_target;

    always @(*) begin
        w_pow_issue  = 1'b0;
        w_pow_target = 3'd1;
        if ((r_state == ST_P_HEAD_POW) && !w_exit_head_pow) begin
            case (r_pow_step)
                3'd0: begin
                    w_pow_issue  = 1'b1;
                    w_pow_target = 3'd1;
                end
                3'd1: begin
                    w_pow_issue  = r_pow_vld[1];
                    w_pow_target = 3'd2;
                end
                3'd2: begin
                    w_pow_issue  = 1'b1;
                    w_pow_target = 3'd3;
                end
                3'd3: begin
                    w_pow_issue  = r_pow_vld[2] && !(r_head_done && (r_head_cnt <= 4'd4));
                    w_pow_target = 3'd4;
                end
                3'd4: begin
                    w_pow_issue  = r_pow_vld[3];
                    w_pow_target = 3'd5;
                end
                3'd5: begin
                    w_pow_issue  = 1'b1;
                    w_pow_target = 3'd6;
                end
                3'd6: begin
                    w_pow_issue  = 1'b1;
                    w_pow_target = 3'd7;
                end
                default: begin
                    w_pow_issue = 1'b0;
                end
            endcase
        end
    end

    // RAM write enables, addresses, and read addresses.
    wire         w_head_acc_we   = (r_state == ST_P_HEAD_POW) && w_blk_fire;
    wire         w_stream_acc_we = w_mul_vld_c && (w_mul_op_c == LP_OP_STREAM);
    wire         w_acc_we        = w_head_acc_we || w_stream_acc_we;
    wire [  2:0] w_acc_wa        = w_head_acc_we ? r_head_cnt[2:0] : w_mul_idx_c[2:0];
    wire [129:0] w_acc_wd        = w_head_acc_we ? {1'b0, 1'b1, i_blk_data} : w_mul_y_c;

    wire [  2:0] w_acc_ra        = r_lane;
    wire [129:0] w_acc_rdata     = r_acc[w_acc_ra];

    wire         w_pow_we        = i_otk_r_vld ||
                                   ((r_state == ST_P_HEAD_POW) && w_mul_vld && (w_mul_op == LP_OP_POW));
    wire [  2:0] w_pow_wa        = i_otk_r_vld ? 3'd0 : w_mul_idx[2:0];
    wire [129:0] w_pow_wd        = i_otk_r_vld ? {2'b00, w_clamped_r} : w_mul_y;

    wire [129:0] w_pow_rdata     = r_pow[r_pow_ra];

    // Multiplier-fold input mux.
    wire         w_stream_issue  = (r_state == ST_P_STREAM) && w_blk_fire;
    wire         w_merge_issue   = (r_state == ST_P_MERGE) && (r_merge_k < r_merge_len);
    wire         w_mul_i_vld     = w_pow_issue || w_stream_issue || w_merge_issue;
    wire [  1:0] w_mul_i_op      = (r_state == ST_P_HEAD_POW) ? LP_OP_POW :
                                   ((r_state == ST_P_STREAM) ? LP_OP_STREAM : LP_OP_MERGE);
    wire [  3:0] w_mul_i_idx     = (r_state == ST_P_HEAD_POW) ? {1'b0, w_pow_target} :
                                   ((r_state == ST_P_STREAM) ? {1'b0, r_lane} : r_merge_k);
    wire [129:0] w_mul_i_a       = r_in_head ? r_pow_a : w_acc_rdata;
    wire [129:0] w_mul_i_b       = w_pow_rdata;
    wire [128:0] w_mul_i_c       = (r_state == ST_P_STREAM) ? {1'b1, i_blk_data} : 129'd0;

    assign o_blk_rdy = (r_state == ST_P_HEAD_POW)
                     ? (!r_head_done && (r_head_cnt < 4'd8))
                     : (r_state == ST_P_STREAM);

    p1305_dsp_merge u_merge (
        .i_clk   (i_clk),
        .i_rst_n (i_rst_n),
        .i_clear (i_clear),
        .i_init  (i_otk_r_vld),

        .i_term       (w_mul_y),
        .i_term_valid (w_mul_vld && (w_mul_op == LP_OP_MERGE)),

        .i_canon_lo (r_state == ST_P_CANON_LO),
        .i_canon_hi (r_state == ST_P_CANON_HI),
        .o_canon    (o_canon)
    );

    p1305_dsp_mul_fold u_mul (
        .i_clk      (i_clk),
        .i_rst_n    (i_rst_n),
        .i_clear    (i_clear || i_otk_r_vld),

        .i_a        (w_mul_i_a),
        .i_b        (w_mul_i_b),
        .i_c        (w_mul_i_c),
        .i_idx      (w_mul_i_idx),
        .i_op       (w_mul_i_op),
        .i_vld      (w_mul_i_vld),

        .o_y_comb   (w_mul_y_c),
        .o_idx_comb (w_mul_idx_c),
        .o_op_comb  (w_mul_op_c),
        .o_vld_comb (w_mul_vld_c),

        .o_y        (w_mul_y),
        .o_idx      (w_mul_idx),
        .o_op       (w_mul_op),
        .o_vld      (w_mul_vld)
    );

    always @(posedge i_clk) begin
        if (w_acc_we) begin
            r_acc[w_acc_wa] <= w_acc_wd;
        end
        if (w_pow_we) begin
            r_pow[w_pow_wa] <= w_pow_wd;
        end
    end

    always @(posedge i_clk) begin
        if (!i_rst_n || i_clear) begin
            r_state         <= ST_P_IDLE;
            r_pow_vld       <= 8'd0;
            r_pow_step      <= 3'd0;
            r_pow_ra        <= 3'd0;
            r_in_head       <= 1'b0;
            r_head_cnt      <= 4'd0;
            r_head_done     <= 1'b0;
            r_lane          <= 3'd0;
            r_merge_len     <= 4'd0;
            r_merge_k       <= 4'd0;
            r_merge_rcvd    <= 4'd0;
            r_merge_last_d1 <= 1'b0;
            o_done          <= 1'b0;
        end
        else begin
            o_done <= 1'b0;

            if (i_otk_r_vld) begin
                r_pow_a         <= {2'b00, w_clamped_r};
                r_pow_vld       <= 8'b0000_0001;
                r_pow_step      <= 3'd0;
                r_pow_ra        <= 3'd0;
                r_in_head       <= 1'b1;
                r_head_cnt      <= 4'd0;
                r_head_done     <= 1'b0;
                r_lane          <= 3'd0;
                r_merge_rcvd    <= 4'd0;
                r_merge_last_d1 <= 1'b0;
                r_state         <= ST_P_HEAD_POW;
            end
            else begin
                // Capture completed OP_POW results only while still in ST_P_HEAD_POW.
                if ((r_state == ST_P_HEAD_POW) && w_mul_vld && (w_mul_op == LP_OP_POW)) begin
                    r_pow_vld[w_mul_idx[2:0]] <= 1'b1;
                    if (w_mul_idx[2:0] <= 3'd3) begin
                        r_pow_a <= w_mul_y;
                    end
                end

                // The last product reaches the high-half adder one cycle after it is counted.
                if (w_mul_vld && (w_mul_op == LP_OP_MERGE)) begin
                    r_merge_rcvd          <= r_merge_rcvd + 4'd1;
                    r_merge_last_d1       <= (r_merge_rcvd + 4'd1 == r_merge_len);
                end
                else begin
                    r_merge_last_d1 <= 1'b0;
                end

                case (r_state)
                    ST_P_IDLE: begin
                    end

                    ST_P_HEAD_POW: begin
                        if (w_exit_head_pow) begin
                            r_in_head <= 1'b0;
                        end

                        // Preload the next address to keep control logic off the RAM read path.
                        if (w_head_fast_last) begin
                            r_pow_ra <= r_head_cnt[2:0];
                        end
                        else if (w_head_wait_last) begin
                            r_pow_ra <= w_need_pow_idx;
                        end
                        else if (w_head_fast_stream || w_head_wait_stream) begin
                            r_pow_ra <= 3'd7;
                        end
                        else if (w_pow_issue) begin
                            case (r_pow_step)
                                3'd0: r_pow_ra <= 3'd0;
                                3'd1, 3'd2, 3'd3: r_pow_ra <= 3'd1;
                                3'd4: r_pow_ra <= 3'd2;
                                3'd5: r_pow_ra <= 3'd3;
                                default: r_pow_ra <= 3'd7;
                            endcase
                        end

                        if (w_pow_issue) begin
                            r_pow_step <= r_pow_step + 3'd1;
                        end
                        if (w_blk_fire) begin
                            r_head_cnt <= r_head_cnt + 4'd1;
                            if (i_blk_last) begin
                                r_head_done <= 1'b1;
                            end
                        end

                        if (w_head_fast_last) begin
                            r_lane      <= 3'd0;
                            r_merge_len <= {1'b0, r_head_cnt[2:0]} + 4'd1;
                            r_merge_k   <= 4'd0;
                            r_state     <= ST_P_MERGE;
                        end
                        else if (w_head_fast_stream) begin
                            r_lane  <= 3'd0;
                            r_state <= ST_P_STREAM;
                        end
                        else if (w_head_wait_last) begin
                            r_lane      <= 3'd0;
                            r_merge_len <= r_head_cnt;
                            r_merge_k   <= 4'd0;
                            r_state     <= ST_P_MERGE;
                        end
                        else if (w_head_wait_stream) begin
                            r_lane  <= 3'd0;
                            r_state <= ST_P_STREAM;
                        end
                    end

                    ST_P_STREAM: begin
                        if (w_blk_fire) begin
                            r_lane <= r_lane + 3'd1;
                            if (i_blk_last) begin
                                r_merge_len <= 4'd8;
                                r_merge_k   <= 4'd0;
                                r_state     <= ST_P_MERGE;
                            end
                        end
                    end

                    ST_P_MERGE: begin
                        if (w_merge_issue) begin
                            r_merge_k <= r_merge_k + 4'd1;
                            r_lane    <= r_lane + 3'd1;
                            r_pow_ra  <= r_pow_ra - 3'd1;
                        end
                        if (r_merge_last_d1) begin
                            r_state <= ST_P_CANON_LO;
                        end
                    end

                    ST_P_CANON_LO: begin
                        r_state <= ST_P_CANON_HI;
                    end

                    ST_P_CANON_HI: begin
                        o_done  <= 1'b1;
                        r_state <= ST_P_IDLE;
                    end

                    default: begin
                        r_state <= ST_P_IDLE;
                    end
                endcase
            end
        end
    end

endmodule

`default_nettype wire
