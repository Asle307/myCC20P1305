`default_nettype none

//------------------------------------------------------------------------------
// File name   : aead_engine_nodsp.v
// Author      : Asle307
// Project     : myCC20P1305
// Description : No-DSP AXI4-Stream AEAD engine using striped KCM Poly1305.
//------------------------------------------------------------------------------

(* use_dsp = "no", multstyle = "logic" *)
module aead_engine_nodsp (
    input  wire         i_clk,
    input  wire         i_rst_n,

    input  wire [255:0] i_key,
    input  wire [ 95:0] i_nonce,
    input  wire [ 31:0] i_aad_len,
    input  wire [ 31:0] i_pl_len,
    input  wire         i_mode,
    input  wire         i_start,

    output wire         o_busy,
    output reg          o_done_pulse,
    output reg          o_auth_ok,
    output reg          o_err_frame,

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

    localparam [4:0] ST_IDLE       = 5'd0,
                     ST_OTK        = 5'd1,
                     ST_WAIT_TABLE = 5'd2,
                     ST_AAD        = 5'd6,
                     ST_PAY        = 5'd7,
                     ST_INPUT_TAG  = 5'd8,
                     ST_LENGTH     = 5'd9,
                     ST_WAIT_MAC   = 5'd14,
                     ST_TAG_HI     = 5'd15,
                     ST_OUTPUT_TAG = 5'd16,
                     ST_FINISH     = 5'd17;

    reg [ 4:0] r_state;
    reg [31:0] r_aad_len, r_pl_len, r_aad_left, r_pl_left;
    reg [15:0] r_aad_tail_keep, r_pl_tail_keep;
    reg        r_aad_final, r_pl_final, r_pl_zero;
    reg        r_mode;

    reg [127:0] r_s, r_received_tag;
    reg         r_tag_c0;

    wire [127:0] w_ks_write_data, w_ks_data;
    wire         w_otk_r_valid, w_otk_s_valid, w_reserve_ready, w_reserve, w_ks_write, w_ks_valid;

    wire [129:0] w_p1305_canon;
    wire         w_table_done, w_p1305_done;

    wire w_new_frame    = (r_state == ST_IDLE) && i_start;
    wire w_flush        = (r_state == ST_IDLE) && !i_start;
    wire w_output_space = !m_axis_tvalid || m_axis_tready;
    wire w_input        = s_axis_tvalid && s_axis_tready;

    wire [15:0] w_byte_mask = (r_state == ST_AAD) ?
                              (r_aad_final ? r_aad_tail_keep : 16'hffff) :
                              (r_pl_final  ? r_pl_tail_keep  : 16'hffff);

    wire w_expected_last = (r_state == ST_INPUT_TAG) ||
                           (r_mode && ((r_state == ST_PAY && r_pl_final) ||
                            (r_state == ST_AAD && r_aad_final && r_pl_zero)));
    wire w_frame_ok;

    wire w_ks_ready   = (r_state == ST_PAY) && w_output_space && s_axis_tvalid;
    wire w_mac_last   = (r_state == ST_LENGTH);
    wire w_mac_stream = (w_input && w_frame_ok && ((r_state == ST_AAD) || (r_state == ST_PAY))) ||
                        w_mac_last;

    wire [127:0] w_masked_in, w_masked_xor;
    wire [127:0] w_mac_block = (r_state == ST_LENGTH) ? {32'd0, r_pl_len, 32'd0, r_aad_len} :
                               ((r_state == ST_AAD || !r_mode) ? w_masked_in : w_masked_xor);

    wire [64:0] w_tag_lo = {1'b0, w_p1305_canon[63:0]} + {1'b0, r_s[63:0]};

    assign o_busy        = (r_state != ST_IDLE);
    assign m_axis_tkeep  = 16'hffff;
    assign s_axis_tready = (r_state == ST_AAD) ||
                           ((r_state == ST_PAY) && w_ks_valid && w_output_space) ||
                           (r_state == ST_INPUT_TAG);

    aead_payload u_payload (
        .i_data (s_axis_tdata),
        .i_keep (s_axis_tkeep),
        .i_last (s_axis_tlast),

        .i_keystream     (w_ks_data),
        .i_byte_mask     (w_byte_mask),
        .i_tag           (r_state == ST_INPUT_TAG),
        .i_expected_last (w_expected_last),

        .o_masked_in  (w_masked_in),
        .o_masked_xor (w_masked_xor),
        .o_frame_ok   (w_frame_ok)
    );

    cc20_core u_chacha (
        .i_clk   (i_clk),
        .i_rst_n (i_rst_n),
        .i_flush (w_flush),

        .i_key           (i_key),
        .i_nonce         (i_nonce),
        .i_start         (w_new_frame),
        .i_reserve_ready (w_reserve_ready),

        .o_otk_r_valid (w_otk_r_valid),
        .o_otk_s_valid (w_otk_s_valid),

        .o_ks_data  (w_ks_write_data),
        .o_reserve  (w_reserve),
        .o_ks_write (w_ks_write)
    );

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

    p1305_nodsp_mac u_p1305 (
        .i_clk   (i_clk),
        .i_rst_n (i_rst_n),
        .i_clear (w_new_frame),

        .i_otk_r      (w_ks_write_data),
        .i_otk_r_vld  ((r_state == ST_OTK) && w_otk_r_valid),
        .i_init       ((r_state == ST_OTK) && w_otk_s_valid),
        .o_init_done  (w_table_done),

        .i_blk_data   (w_mac_block),
        .i_blk_active ((r_state == ST_AAD) || (r_state == ST_PAY) ||
                       (r_state == ST_INPUT_TAG) || w_mac_last),
        .i_blk_vld    (w_mac_stream),
        .i_blk_last   (w_mac_last),

        .o_canon (w_p1305_canon),
        .o_done  (w_p1305_done)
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
        end
        else begin
            o_done_pulse <= 1'b0;
            if (m_axis_tvalid && m_axis_tready) begin
                m_axis_tvalid <= 1'b0;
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
                        o_auth_ok       <= 1'b0;
                        o_err_frame     <= 1'b0;
                        m_axis_tvalid   <= 1'b0;
                        r_state         <= ST_OTK;
                    end
                end

                ST_OTK: begin
                    if (w_otk_s_valid) begin
                        r_s     <= w_ks_write_data;
                        r_state <= ST_WAIT_TABLE;
                    end
                end

                ST_WAIT_TABLE: begin
                    if (w_table_done) begin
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
                    r_state <= ST_WAIT_MAC;
                end

                ST_WAIT_MAC: begin
                    if (w_p1305_done) begin
                        r_tag_c0  <= w_tag_lo[64];
                        r_s[63:0] <= w_tag_lo[63:0];
                        r_state   <= ST_TAG_HI;
                    end
                end

                ST_TAG_HI: begin
                    r_s[127:64] <= w_p1305_canon[127:64] + r_s[127:64] + {63'd0, r_tag_c0};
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
        end
    end

endmodule

`default_nettype wire
