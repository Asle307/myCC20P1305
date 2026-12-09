`default_nettype none

//------------------------------------------------------------------------------
// File name   : aead_engine_nodsp.v
// Author      : Asle307
// Project     : myCC20P1305
// Description : No-DSP AEAD engine: two-context ChaCha20 core, keystream FIFO,
//               LUT-based Poly1305 and tag logic.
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
    localparam [3:0] ST_IDLE       = 0,
                     ST_OTK0       = 1,
                     ST_OTK1       = 2,
                     ST_SKIP0      = 3,
                     ST_SKIP1      = 4,
                     ST_AAD        = 5,
                     ST_PAYLOAD    = 6,
                     ST_LENGTH     = 7,
                     ST_INPUT_TAG  = 8,
                     ST_FINAL      = 9,
                     ST_OUTPUT_TAG = 10,
                     ST_ERROR      = 11;

    function [15:0] f_exact_keep;
        input [31:0] len;
        begin
            f_exact_keep = ((len <= 32'd16) && (len[3:0] != 4'd0)) ?
                           ((16'h0001 << len[3:0]) - 16'd1) : 16'hffff;
        end
    endfunction

    reg  [  3:0] r_state;
    reg  [ 31:0] r_aad_len, r_pl_len, r_remaining;
    reg          r_section_final;
    reg  [ 15:0] r_exact_keep;
    reg          r_mode;
    reg  [127:0] r_otk_low, r_received_tag;

    wire [127:0] w_keystream;
    wire         w_keystream_valid;
    wire         w_keystream_ready;
    wire         w_mac_ready, w_mac_tag_valid;
    wire [127:0] w_mac_tag;
    wire         w_output_space = !m_axis_tvalid || m_axis_tready;
    wire [31:0]  w_rem_next = r_remaining - 32'd16;
    wire         w_input_transfer = s_axis_tvalid && s_axis_tready;
    wire         w_expect_last = (r_state == ST_INPUT_TAG) ||
                         (r_mode && r_section_final &&
                          ((r_state == ST_PAYLOAD) ||
                           ((r_state == ST_AAD) && (r_pl_len == 0))));
    wire         w_keep_good = (s_axis_tkeep == 16'hffff) ||
                       ((r_state != ST_INPUT_TAG) && r_section_final &&
                        (s_axis_tkeep == r_exact_keep));
    wire         w_frame_good = w_keep_good && (s_axis_tlast == w_expect_last);
    wire         w_mac_input = w_input_transfer && w_frame_good &&
                       ((r_state == ST_AAD) || (r_state == ST_PAYLOAD));
    wire         w_length_input = (r_state == ST_LENGTH) && w_mac_ready;
    wire         w_payload_transfer = w_input_transfer && w_frame_good && (r_state == ST_PAYLOAD);
    wire         w_mac_start = (r_state == ST_OTK1) && w_keystream_valid;
    wire         w_mac_reset_n = i_rst_n && (r_state != ST_IDLE);
    wire [127:0] w_masked_input;
    wire [127:0] w_masked_xor;
    wire [127:0]  w_mac_block = (r_state == ST_LENGTH) ?
                                {32'd0, r_pl_len, 32'd0, r_aad_len} :
                                ((r_state == ST_AAD || !r_mode) ? w_masked_input : w_masked_xor);
    wire         w_tag_take = (r_state == ST_FINAL) && w_mac_tag_valid &&
                      (r_mode ? w_output_space : !m_axis_tvalid);
    genvar i;
    generate
        for (i = 0; i < 16; i = i + 1) begin : g_mask
            assign w_masked_input[i*8 +: 8] = r_exact_keep[i] ? s_axis_tdata[i*8 +: 8] : 8'd0;
            assign w_masked_xor[i*8 +: 8] = r_exact_keep[i] ? (s_axis_tdata[i*8 +: 8] ^ w_keystream[i*8 +: 8]) : 8'd0;
        end
    endgenerate

    assign o_busy = (r_state != ST_IDLE);
    assign m_axis_tkeep = 16'hffff;
    assign s_axis_tready = ((r_state == ST_AAD) && w_mac_ready) ||
                           ((r_state == ST_PAYLOAD) && w_mac_ready && w_keystream_valid && w_output_space) ||
                           (r_state == ST_INPUT_TAG);
    assign w_keystream_ready = (r_state == ST_OTK0) || (r_state == ST_OTK1) ||
                               (r_state == ST_SKIP0) || (r_state == ST_SKIP1) ||
                               w_payload_transfer;

    cc20_core_nodsp u_cipher (
        .i_clk   (i_clk),
        .i_rst_n (i_rst_n),

        .i_key   (i_key),
        .i_nonce (i_nonce),
        .i_start (i_start && !o_busy),

        .o_data  (w_keystream),
        .o_valid (w_keystream_valid),
        .i_ready (w_keystream_ready)
    );

    p1305_nodsp u_mac (
        .i_clk   (i_clk),
        .i_rst_n (w_mac_reset_n),

        .i_otk   ({w_keystream, r_otk_low}),
        .i_start (w_mac_start),

        .i_block       (w_mac_block),
        .i_block_valid (w_mac_input || w_length_input),
        .i_last        (r_state == ST_LENGTH),
        .o_block_ready (w_mac_ready),

        .o_tag       (w_mac_tag),
        .o_tag_valid (w_mac_tag_valid),
        .i_tag_ready (w_tag_take)
    );

    always @(posedge i_clk) begin
        if (!i_rst_n) begin
            r_state       <= ST_IDLE;
            m_axis_tvalid <= 1'b0;
            m_axis_tlast  <= 1'b0;
            o_done_pulse  <= 1'b0;
            o_auth_ok     <= 1'b0;
            o_err_frame   <= 1'b0;
            r_section_final <= 1'b0;
            r_exact_keep    <= 16'hffff;
        end
        else begin
            o_done_pulse <= 1'b0;
            if (m_axis_tvalid && m_axis_tready) begin
                m_axis_tvalid <= 1'b0;
            end
            case (r_state)
                ST_IDLE: begin
                    if (i_start) begin
                        r_aad_len     <= i_aad_len;
                        r_pl_len      <= i_pl_len;
                        r_mode        <= i_mode;
                        o_auth_ok     <= 1'b0;
                        o_err_frame   <= 1'b0;
                        m_axis_tvalid <= 1'b0;
                        r_state       <= ST_OTK0;
                    end
                end
                ST_OTK0: begin
                    if (w_keystream_valid) begin
                        r_otk_low <= w_keystream;
                        r_state   <= ST_OTK1;
                    end
                end
                ST_OTK1: begin
                    if (w_keystream_valid) begin
                        r_state <= ST_SKIP0;
                    end
                end
                ST_SKIP0: begin
                    if (w_keystream_valid) begin
                        r_state <= ST_SKIP1;
                    end
                end
                ST_SKIP1: begin
                    if (w_keystream_valid) begin
                        if (r_aad_len != 0) begin
                            r_remaining     <= r_aad_len;
                            r_section_final <= (r_aad_len <= 32'd16);
                            r_exact_keep    <= f_exact_keep(r_aad_len);
                            r_state     <= ST_AAD;
                        end
                        else if (r_pl_len != 0) begin
                            r_remaining     <= r_pl_len;
                            r_section_final <= (r_pl_len <= 32'd16);
                            r_exact_keep    <= f_exact_keep(r_pl_len);
                            r_state     <= ST_PAYLOAD;
                        end
                        else begin
                            r_state <= ST_LENGTH;
                        end
                    end
                end
                ST_AAD: begin
                    if (w_input_transfer) begin
                        if (!w_frame_good) begin
                            o_err_frame <= 1'b1;
                            r_state     <= ST_ERROR;
                        end
                        else if (r_section_final) begin
                            if (r_pl_len != 0) begin
                                r_remaining     <= r_pl_len;
                                r_section_final <= (r_pl_len <= 32'd16);
                                r_exact_keep    <= f_exact_keep(r_pl_len);
                                r_state     <= ST_PAYLOAD;
                            end
                            else begin
                                r_state <= ST_LENGTH;
                            end
                        end
                        else begin
                            r_remaining     <= w_rem_next;
                            r_section_final <= (w_rem_next <= 32'd16);
                            r_exact_keep    <= f_exact_keep(w_rem_next);
                        end
                    end
                end
                ST_PAYLOAD: begin
                    if (w_input_transfer) begin
                        if (!w_frame_good) begin
                            o_err_frame <= 1'b1;
                            r_state     <= ST_ERROR;
                        end
                        else begin
                            m_axis_tdata  <= w_masked_xor;
                            m_axis_tvalid <= 1'b1;
                            m_axis_tlast  <= !r_mode && r_section_final;
                            if (r_section_final) begin
                                r_state <= ST_LENGTH;
                            end
                            else begin
                                r_remaining     <= w_rem_next;
                                r_section_final <= (w_rem_next <= 32'd16);
                                r_exact_keep    <= f_exact_keep(w_rem_next);
                            end
                        end
                    end
                end
                ST_LENGTH: begin
                    if (w_length_input) begin
                        r_state <= r_mode ? ST_FINAL : ST_INPUT_TAG;
                    end
                end
                ST_INPUT_TAG: begin
                    if (w_input_transfer) begin
                        if (!w_frame_good) begin
                            o_err_frame <= 1'b1;
                            r_state     <= ST_ERROR;
                        end
                        else begin
                            r_received_tag <= s_axis_tdata;
                            r_state        <= ST_FINAL;
                        end
                    end
                end
                ST_FINAL: begin
                    if (w_tag_take) begin
                        if (r_mode) begin
                            m_axis_tdata  <= w_mac_tag;
                            m_axis_tvalid <= 1'b1;
                            m_axis_tlast  <= 1'b1;
                            r_state       <= ST_OUTPUT_TAG;
                        end
                        else begin
                            o_auth_ok    <= (r_received_tag == w_mac_tag) && !o_err_frame;
                            o_done_pulse <= 1'b1;
                            r_state      <= ST_IDLE;
                        end
                    end
                end
                ST_OUTPUT_TAG: begin
                    if (m_axis_tvalid && m_axis_tready) begin
                        o_done_pulse <= 1'b1;
                        r_state      <= ST_IDLE;
                    end
                end
                ST_ERROR: begin
                    if (!m_axis_tvalid) begin
                        o_auth_ok    <= 1'b0;
                        o_done_pulse <= 1'b1;
                        r_state      <= ST_IDLE;
                    end
                end
                default: r_state <= ST_IDLE;
            endcase
        end
    end
endmodule

`default_nettype wire
