`default_nettype none

module aead_engine_dsp (
    input wire i_clk,
    input wire i_rst_n,

    input  wire [255:0] i_key,
    input  wire [ 95:0] i_nonce,
    input  wire [ 31:0] i_aad_len,
    input  wire [ 31:0] i_pl_len,
    input  wire         i_mode,
    input  wire         i_start,

    output wire o_busy,
    output reg  o_done_pulse,
    output reg  o_auth_ok,
    output reg  o_err_frame,

    input  wire [127:0] s_axis_tdata,
    input  wire [ 15:0] s_axis_tkeep,
    input  wire         s_axis_tvalid,
    output wire         s_axis_tready,
    input  wire         s_axis_tlast,

    output reg  [127:0] m_axis_tdata,
    output wire [ 15:0] m_axis_tkeep,
    output reg          m_axis_tvalid,
    input  wire         m_axis_tready,
    output reg          m_axis_tlast
);

    localparam [3:0] ST_IDLE       = 4'd0,
                     ST_OTK        = 4'd1,
                     ST_POWER      = 4'd2,
                     ST_POWER_WAIT = 4'd3,
                     ST_REDUCE     = 4'd4,
                     ST_AAD        = 4'd5,
                     ST_PAY        = 4'd6,
                     ST_INPUT_TAG  = 4'd7,
                     ST_LENGTH     = 4'd8,
                     ST_DRAIN      = 4'd9,
                     ST_MERGE      = 4'd10,
                     ST_MERGE_WAIT = 4'd11,
                     ST_TAG_LO     = 4'd12,
                     ST_TAG_HI     = 4'd13,
                     ST_OUTPUT_TAG = 4'd14,
                     ST_FINISH     = 4'd15;

    reg [  3:0] r_state;
    reg [ 31:0] r_aad_len, r_pl_len, r_aad_left, r_pl_left;
    reg [ 15:0] r_aad_tail_keep, r_pl_tail_keep;
    reg         r_aad_final, r_pl_final, r_pl_zero;
    reg         r_mode;

    reg [2:0] r_power_idx, r_stripe_idx, r_phase;
    reg [3:0] r_merge_issue, r_merge_received;
    reg       r_setup_reduction;

    reg [127:0] r_s, r_received_tag;
    reg         r_tag_c0;

    wire [255:0] w_otk;
    wire [127:0] w_ks_write_data, w_ks_data;
    wire         w_otk_valid, w_reserve_ready, w_reserve, w_ks_write, w_ks_valid;

    wire [239:0] w_columns;
    wire [134:0] w_mac_x, w_x;
    wire [129:0] w_mac_key, w_canonical;
    wire         w_columns_valid, w_x_valid, w_canon_done, w_stream_idle;

    wire w_new_frame    = (r_state == ST_IDLE) && i_start;
    wire w_flush        = (r_state == ST_IDLE) && !i_start;
    wire w_output_space = !m_axis_tvalid || m_axis_tready;
    wire w_stream_slot  = (r_phase != 3'd4);
    wire w_input        = s_axis_tvalid && s_axis_tready;

    wire [15:0] w_byte_mask = (r_state == ST_AAD) ?
                              (r_aad_final ? r_aad_tail_keep : 16'hffff) :
                              (r_pl_final  ? r_pl_tail_keep  : 16'hffff);

    wire w_expected_last = (r_state == ST_INPUT_TAG) ||
                           (r_mode && ((r_state == ST_PAY && r_pl_final) ||
                            (r_state == ST_AAD && r_aad_final && r_pl_zero)));
    wire w_keep_ok       = (s_axis_tkeep == 16'hffff) ||
                           ((r_state != ST_INPUT_TAG) && (s_axis_tkeep == w_byte_mask));
    wire w_frame_ok      = w_keep_ok && (s_axis_tlast == w_expected_last);

    // A malformed payload beat aborts the frame, so its keystream word is disposable.
    wire w_ks_ready   = (r_state == ST_PAY) && w_stream_slot && w_output_space && s_axis_tvalid;
    wire w_mac_stream = (w_input && w_frame_ok && ((r_state == ST_AAD) || (r_state == ST_PAY))) ||
                        ((r_state == ST_LENGTH) && w_stream_slot);
    wire w_mac_issue  = (r_state == ST_POWER) || ((r_state == ST_MERGE) && (r_merge_issue < 4'd8)) || w_mac_stream;

    wire [127:0] w_masked_in, w_masked_xor;
    wire [127:0] w_mac_block = (r_state == ST_LENGTH) ? {32'd0, r_pl_len, 32'd0, r_aad_len} :
                               ((r_state == ST_AAD || !r_mode) ? w_masked_in : w_masked_xor);

    wire w_canon_clear = (r_state == ST_DRAIN) && w_stream_idle;
    wire w_canon_load  = (r_state == ST_POWER_WAIT) && w_columns_valid;
    wire w_canon_acc   = ((r_state == ST_MERGE) || (r_state == ST_MERGE_WAIT)) && w_columns_valid;
    wire w_canon_start = w_canon_load || (w_canon_acc && (r_merge_received == 4'd7));

    wire [64:0] w_tag_lo = {1'b0, w_canonical[63:0]} + {1'b0, r_s[63:0]};

    genvar g;
    generate
        for (g = 0; g < 16; g = g + 1) begin : g_mask
            assign w_masked_in[g * 8 +: 8]  = w_byte_mask[g] ? s_axis_tdata[g * 8 +: 8] : 8'd0;
            assign w_masked_xor[g * 8 +: 8] = w_byte_mask[g] ?
                                              (s_axis_tdata[g * 8 +: 8] ^ w_ks_data[g * 8 +: 8]) : 8'd0;
        end
    endgenerate

    assign o_busy        = (r_state != ST_IDLE);
    assign m_axis_tkeep  = 16'hffff;
    assign s_axis_tready = ((r_state == ST_AAD) && w_stream_slot) ||
                           ((r_state == ST_PAY) && w_stream_slot && w_ks_valid && w_output_space) ||
                           (r_state == ST_INPUT_TAG);

    cc20_core_dsp u_chacha (
        .i_clk   (i_clk),
        .i_rst_n (i_rst_n),
        .i_flush (w_flush),

        .i_key           (i_key),
        .i_nonce         (i_nonce),
        .i_start         (w_new_frame),
        .i_reserve_ready (w_reserve_ready),

        .o_otk       (w_otk),
        .o_otk_valid (w_otk_valid),

        .o_ks_data  (w_ks_write_data),
        .o_reserve  (w_reserve),
        .o_ks_write (w_ks_write)
    );

    // Discard unused words even when the next frame starts on the first idle cycle.
    aead_ks_fifo u_fifo (
        .i_clk   (i_clk),
        .i_rst_n (i_rst_n),
        .i_flush (r_state == ST_IDLE),

        .i_data    (w_ks_write_data),
        .i_write   (w_ks_write),
        .i_reserve (w_reserve),
        .i_ready   (w_ks_ready),

        .o_data          (w_ks_data),
        .o_reserve_ready (w_reserve_ready),
        .o_valid         (w_ks_valid)
    );

    aead_dsp_stripes u_stripes (
        .i_clk   (i_clk),
        .i_rst_n (i_rst_n),

        .i_power      (w_canonical),
        .i_otk_r      (w_otk[127:0]),
        .i_power_idx  (r_power_idx),
        .i_load_power ((r_state == ST_REDUCE) && w_canon_done && r_setup_reduction),
        .i_load_otk   ((r_state == ST_OTK) && w_otk_valid),

        .i_mac_x        (w_x),
        .i_stripe_idx   (r_stripe_idx),
        .i_merge_idx    (r_merge_issue[2:0]),
        .i_power_mode   (r_state == ST_POWER),
        .i_merge_mode   (r_state == ST_MERGE),
        .i_stream_issue (w_mac_stream),
        .i_mac_x_valid  (w_x_valid),
        .i_new_frame    (w_new_frame),

        .o_mac_x       (w_mac_x),
        .o_mac_key     (w_mac_key),
        .o_stream_idle (w_stream_idle)
    );

    p1305_dsp_mac u_mac (
        .i_clk   (i_clk),
        .i_rst_n (i_rst_n && !w_flush),

        .i_x     (w_mac_x),
        .i_key   (w_mac_key),
        .i_block ({1'b1, w_mac_block}),
        .i_valid (w_mac_issue),

        .o_columns       (w_columns),
        .o_x             (w_x),
        .o_columns_valid (w_columns_valid),
        .o_valid         (w_x_valid)
    );

    p1305_dsp_canon u_canon (
        .i_clk   (i_clk),
        .i_rst_n (i_rst_n),

        .i_columns (w_columns),
        .i_clear   (w_canon_clear),
        .i_load    (w_canon_load),
        .i_acc     (w_canon_acc),
        .i_start   (w_canon_start),

        .o_canonical (w_canonical),
        .o_done      (w_canon_done)
    );

    always @(posedge i_clk) begin
        if (!i_rst_n) begin
            r_state       <= ST_IDLE;
            o_done_pulse  <= 1'b0;
            o_auth_ok     <= 1'b0;
            o_err_frame   <= 1'b0;
            m_axis_tvalid <= 1'b0;
            m_axis_tlast  <= 1'b0;
            m_axis_tdata  <= 128'd0;
            r_phase       <= 3'd0;
            r_stripe_idx  <= 3'd0;
        end
        else begin
            o_done_pulse <= 1'b0;
            if (m_axis_tvalid && m_axis_tready) begin
                m_axis_tvalid <= 1'b0;
            end

            // 4-of-5 pacing slot so 9-cycle MAC latency never collides on the same stripe.
            if (r_state == ST_AAD || r_state == ST_PAY || r_state == ST_INPUT_TAG || r_state == ST_LENGTH) begin
                if (r_phase == 3'd4) begin
                    r_phase <= 3'd0;
                end
                else begin
                    r_phase <= r_phase + 1'b1;
                end
            end
            if (w_mac_stream) begin
                r_stripe_idx <= r_stripe_idx + 1'b1;
            end

            case (r_state)
                ST_IDLE: begin
                    if (i_start) begin
                        r_aad_len       <= i_aad_len;
                        r_pl_len        <= i_pl_len;
                        r_aad_left      <= i_aad_len;
                        r_pl_left       <= i_pl_len;
                        r_mode          <= i_mode;
                        r_aad_final     <= (i_aad_len <= 32'd16);
                        r_pl_final      <= (i_pl_len  <= 32'd16);
                        r_pl_zero       <= (i_pl_len  == 32'd0);
                        r_aad_tail_keep <= (i_aad_len[3:0] == 4'd0) ? 16'hffff :
                                           (16'hffff >> (5'd16 - {1'b0, i_aad_len[3:0]}));
                        r_pl_tail_keep  <= (i_pl_len[3:0]  == 4'd0) ? 16'hffff :
                                           (16'hffff >> (5'd16 - {1'b0, i_pl_len[3:0]}));
                        r_phase         <= 3'd0;
                        r_stripe_idx    <= 3'd0;
                        o_auth_ok       <= 1'b0;
                        o_err_frame     <= 1'b0;
                        m_axis_tvalid   <= 1'b0;
                        r_state         <= ST_OTK;
                    end
                end

                ST_OTK: begin
                    if (w_otk_valid) begin
                        r_s         <= w_otk[255:128];
                        r_power_idx <= 3'd1;
                        r_state     <= ST_POWER;
                    end
                end

                ST_POWER: begin
                    r_state <= ST_POWER_WAIT;
                end

                ST_POWER_WAIT: begin
                    if (w_columns_valid) begin
                        r_setup_reduction <= 1'b1;
                        r_state           <= ST_REDUCE;
                    end
                end

                ST_REDUCE: begin
                    if (w_canon_done) begin
                        if (r_setup_reduction) begin
                            if (r_power_idx == 3'd7) begin
                                if (r_aad_len != 32'd0) begin
                                    r_state <= ST_AAD;
                                end
                                else if (r_pl_len != 32'd0) begin
                                    r_state <= ST_PAY;
                                end
                                else if (!r_mode) begin
                                    r_state <= ST_INPUT_TAG;
                                end
                                else begin
                                    r_state <= ST_LENGTH;
                                end
                            end
                            else begin
                                r_power_idx <= r_power_idx + 1'b1;
                                r_state     <= ST_POWER;
                            end
                        end
                        else begin
                            r_state <= ST_TAG_LO;
                        end
                    end
                end

                ST_AAD: begin
                    if (w_input) begin
                        if (!w_frame_ok) begin
                            o_err_frame <= 1'b1;
                            r_state     <= ST_FINISH;
                        end
                        else if (r_aad_final) begin
                            r_aad_left  <= 32'd0;
                            r_aad_final <= 1'b1;
                            if (!r_pl_zero) begin
                                r_state <= ST_PAY;
                            end
                            else if (!r_mode) begin
                                r_state <= ST_INPUT_TAG;
                            end
                            else begin
                                r_state <= ST_LENGTH;
                            end
                        end
                        else begin
                            r_aad_left  <= r_aad_left - 32'd16;
                            r_aad_final <= (r_aad_left <= 32'd32);
                        end
                    end
                end

                ST_PAY: begin
                    if (w_input) begin
                        if (!w_frame_ok) begin
                            o_err_frame <= 1'b1;
                            r_state     <= ST_FINISH;
                        end
                        else begin
                            m_axis_tdata  <= w_masked_xor;
                            m_axis_tvalid <= 1'b1;
                            m_axis_tlast  <= !r_mode && r_pl_final;
                            if (r_pl_final) begin
                                r_pl_left  <= 32'd0;
                                r_pl_final <= 1'b1;
                                if (r_mode) begin
                                    r_state <= ST_LENGTH;
                                end
                                else begin
                                    r_state <= ST_INPUT_TAG;
                                end
                            end
                            else begin
                                r_pl_left  <= r_pl_left - 32'd16;
                                r_pl_final <= (r_pl_left <= 32'd32);
                            end
                        end
                    end
                end

                ST_INPUT_TAG: begin
                    if (w_input) begin
                        if (!w_frame_ok) begin
                            o_err_frame <= 1'b1;
                            r_state     <= ST_FINISH;
                        end
                        else begin
                            r_received_tag <= s_axis_tdata;
                            r_state        <= ST_LENGTH;
                        end
                    end
                end

                ST_LENGTH: begin
                    if (w_stream_slot) begin
                        r_state <= ST_DRAIN;
                    end
                end

                ST_DRAIN: begin
                    if (w_stream_idle) begin
                        r_merge_issue    <= 4'd0;
                        r_merge_received <= 4'd0;
                        r_state          <= ST_MERGE;
                    end
                end

                ST_MERGE: begin
                    if (r_merge_issue < 4'd8) begin
                        r_merge_issue <= r_merge_issue + 1'b1;
                    end
                    if (r_merge_issue == 4'd7) begin
                        r_state <= ST_MERGE_WAIT;
                    end
                end

                ST_MERGE_WAIT: begin
                end

                // Each OTK half is dead once its corresponding tag half is computed.
                ST_TAG_LO: begin
                    r_tag_c0    <= w_tag_lo[64];
                    r_s[63:0] <= w_tag_lo[63:0];
                    r_state     <= ST_TAG_HI;
                end

                ST_TAG_HI: begin
                    r_s[127:64] <= w_canonical[127:64] + r_s[127:64] + {63'd0, r_tag_c0};
                    if (r_mode) begin
                        r_state <= ST_OUTPUT_TAG;
                    end
                    else begin
                        r_state <= ST_FINISH;
                    end
                end

                ST_OUTPUT_TAG: begin
                    if (w_output_space) begin
                        m_axis_tdata  <= r_s;
                        m_axis_tlast  <= 1'b1;
                        m_axis_tvalid <= 1'b1;
                        r_state       <= ST_FINISH;
                    end
                end

                ST_FINISH: begin
                    if (!m_axis_tvalid || m_axis_tready) begin
                        o_auth_ok    <= !r_mode && (r_received_tag == r_s) && !o_err_frame;
                        o_done_pulse <= 1'b1;
                        r_state      <= ST_IDLE;
                    end
                end

                default: begin
                    r_state <= ST_IDLE;
                end
            endcase

            if (w_canon_acc) begin
                r_merge_received <= r_merge_received + 1'b1;
                if (r_merge_received == 4'd7) begin
                    r_setup_reduction <= 1'b0;
                    r_state           <= ST_REDUCE;
                end
            end
        end
    end

endmodule

`default_nettype wire
