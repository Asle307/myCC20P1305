`default_nettype none

module aead_engine_dsp #(
    parameter USE_BRAM = 1
) (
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
    localparam [4:0] ST_IDLE=0, ST_OTK=1, ST_POWER=2, ST_POWER_WAIT=3,
        ST_AAD=4, ST_PAY=5, ST_INPUT_TAG=6, ST_LENGTH=7, ST_DRAIN=8,
        ST_MERGE=9, ST_MERGE_WAIT=10, ST_SWEEP=11, ST_FOLD=12,
        ST_CORRECT=13, ST_STORE=14, ST_OUTPUT_TAG=15, ST_FINISH=16,
        ST_ERROR=17;
    localparam [129:0] LP_P = 130'h3fffffffffffffffffffffffffffffffb;
    localparam [127:0] LP_CLAMP = 128'h0ffffffc0ffffffc0ffffffc0fffffff;

    function integer f_offset;
        input integer n;
        begin
            case (n)
                0: f_offset=0; 1: f_offset=17; 2: f_offset=33;
                3: f_offset=49; 4: f_offset=65; 5: f_offset=82;
                6: f_offset=98; 7: f_offset=114; default: f_offset=130;
            endcase
        end
    endfunction

    function [143:0] f_center;
        input [129:0] value;
        reg signed [18:0] digit;
        reg [17:0] mask;
        integer t, width, prev, prevwidth;
        begin
            f_center=0;
            for (t=0;t<8;t=t+1) begin
                width=f_offset(t+1)-f_offset(t);
                prev=(t+7)%8;
                prevwidth=f_offset(prev+1)-f_offset(prev);
                mask=(18'd1 << width)-1;
                digit=(value >> f_offset(t)) & mask;
                if (value[f_offset(t)+width-1]) begin
                    digit=digit-(19'sd1 << width);
                end
                if (value[f_offset(prev)+prevwidth-1]) begin
                    if (t==0) begin digit=digit+5; end
                    else begin digit=digit+1; end
                end
                f_center[t*18 +: 18]=digit[17:0];
            end
        end
    endfunction

    function [153:0] f_fives;
        input [129:0] value;
        reg [129:0] low;
        reg [23:0] high;
        reg [19:0] digit, product;
        reg [129:0] mask;
        integer t, width;
        begin
            low=0; high=0;
            for (t=0;t<8;t=t+1) begin
                width=f_offset(t+1)-f_offset(t);
                mask=(130'd1 << width)-1;
                digit=(value >> f_offset(t)) & mask;
                product=(digit << 2)+digit;
                low=low | (({110'd0, product} & mask) << f_offset(t));
                high[t*3 +: 3]=product >> width;
            end
            f_fives={high,low};
        end
    endfunction

    reg [4:0] r_state;
    reg [31:0] r_aad_len, r_pl_len, r_aad_left, r_pl_left;
    reg r_aad_final, r_pl_final, r_pl_zero;
    reg [15:0] r_aad_tail_keep, r_pl_tail_keep;
    reg r_mode;
    reg [127:0] r_s, r_received_tag, r_tag;
    (* ram_style = "registers" *) reg [129:0] r_power [0:7];
    (* ram_style = "registers" *) reg [153:0] r_fives [0:7];
    (* ram_style = "registers" *) reg [143:0] r_stripe [0:7];
    reg [2:0] r_power_idx, r_stripe_idx, r_phase;
    reg [3:0] r_merge_issue, r_merge_received;
    reg [2:0] r_owner [0:8];
    reg [8:0] r_stream_valid;
    reg signed [41:0] r_sum [0:7];
    reg signed [42:0] r_carry;
    reg [129:0] r_digits, r_canonical;
    reg signed [131:0] r_fold;
    reg [2:0] r_sweep_idx;
    reg r_setup_reduction;
    integer j;

    wire [255:0] w_otk;
    wire w_otk_valid, w_reserve_ready, w_reserve, w_ks_write, w_ks_valid;
    wire [127:0] w_ks_write_data, w_ks_data;
    wire w_flush = (r_state == ST_IDLE) && !i_start;
    wire w_output_space = !m_axis_tvalid || m_axis_tready;
    wire w_final_aad = r_aad_final;
    wire w_final_pl = r_pl_final;
    wire [15:0] w_byte_mask = (r_state == ST_AAD) ?
                              (r_aad_final ? r_aad_tail_keep : 16'hffff) :
                              (r_pl_final  ? r_pl_tail_keep  : 16'hffff);
    wire w_expected_last = (r_state == ST_INPUT_TAG) ||
                           (r_mode && ((r_state == ST_PAY && w_final_pl) ||
                            (r_state == ST_AAD && w_final_aad && r_pl_zero)));
    wire w_keep_ok = (s_axis_tkeep == 16'hffff) ||
                     ((r_state != ST_INPUT_TAG) && (s_axis_tkeep == w_byte_mask));
    wire w_frame_ok = w_keep_ok && (s_axis_tlast == w_expected_last);
    wire w_stream_slot = r_phase != 4;
    wire w_input = s_axis_tvalid && s_axis_tready;
    wire w_payload = w_input && w_frame_ok && (r_state == ST_PAY);
    wire w_mac_stream = (w_input && w_frame_ok &&
                        ((r_state == ST_AAD) || (r_state == ST_PAY))) ||
                        ((r_state == ST_LENGTH) && w_stream_slot);
    wire [127:0] w_masked_in, w_masked_xor;
    wire [127:0] w_mac_block = (r_state == ST_LENGTH) ?
        {32'd0, r_pl_len, 32'd0, r_aad_len} :
        ((r_state == ST_AAD || !r_mode) ? w_masked_in : w_masked_xor);
    wire [2:0] w_merge_key = r_stripe_idx - 1'b1 - r_merge_issue[2:0];
    wire w_mac_issue = (r_state == ST_POWER) || (r_state == ST_MERGE && r_merge_issue < 8) || w_mac_stream;
    wire [143:0] w_mac_x = (r_state == ST_POWER) ? f_center(r_power[r_power_idx-1'b1]) :
                            (r_state == ST_MERGE ? r_stripe[r_merge_issue[2:0]] : r_stripe[r_stripe_idx]);
    wire [2:0] w_key_idx = (r_state == ST_POWER) ? 3'd0 :
                           ((r_state == ST_MERGE) ? w_merge_key : 3'd7);
    wire [311:0] w_columns;
    wire [143:0] w_x;
    wire w_columns_valid, w_x_valid;
    wire signed [42:0] w_sweep = $signed({r_sum[r_sweep_idx][41],r_sum[r_sweep_idx]}) + r_carry;
    wire signed [131:0] w_carry_extended = {{89{r_carry[42]}},r_carry};
    genvar g;
    generate
        for (g=0;g<16;g=g+1) begin : g_mask
            assign w_masked_in[g*8 +: 8] = w_byte_mask[g] ? s_axis_tdata[g*8 +: 8] : 8'd0;
            assign w_masked_xor[g*8 +: 8] = w_byte_mask[g] ?
                (s_axis_tdata[g*8 +: 8] ^ w_ks_data[g*8 +: 8]) : 8'd0;
        end
    endgenerate

    assign o_busy = r_state != ST_IDLE;
    assign m_axis_tkeep = 16'hffff;
    assign s_axis_tready = ((r_state == ST_AAD) && w_stream_slot) ||
                           ((r_state == ST_PAY) && w_stream_slot && w_ks_valid && w_output_space) ||
                           (r_state == ST_INPUT_TAG);

    cc20_d4 u_chacha (
        .i_clk (i_clk), .i_rst_n (i_rst_n), .i_flush (w_flush),
        .i_key (i_key), .i_nonce (i_nonce), .i_pl_len (i_pl_len), .i_start (i_start && !o_busy),
        .o_otk (w_otk), .o_otk_valid (w_otk_valid),
        .i_reserve_ready (w_reserve_ready), .o_reserve (w_reserve),
        .o_ks_data (w_ks_write_data), .o_ks_write (w_ks_write)
    );
    aead_ks_fifo #(.USE_BRAM (USE_BRAM)) u_fifo (
        .i_clk (i_clk), .i_rst_n (i_rst_n), .i_flush (w_flush),
        .i_data (w_ks_write_data), .i_write (w_ks_write),
        .i_reserve (w_reserve), .o_reserve_ready (w_reserve_ready),
        .o_data (w_ks_data), .o_valid (w_ks_valid), .i_ready (w_payload)
    );
    p1305_dsp_mac u_mac (
        .i_clk (i_clk), .i_rst_n (i_rst_n && !w_flush), .i_valid (w_mac_issue),
        .i_x (w_mac_x), .i_key (r_power[w_key_idx]),
        .i_key5_low (r_fives[w_key_idx][129:0]), .i_key5_high (r_fives[w_key_idx][153:130]),
        .i_block ({1'b1,w_mac_block}), .o_columns (w_columns),
        .o_columns_valid (w_columns_valid), .o_x (w_x), .o_valid (w_x_valid)
    );

    always @(posedge i_clk) begin
        if (!i_rst_n) begin
            r_state <= ST_IDLE; o_done_pulse <= 0; o_auth_ok <= 0; o_err_frame <= 0;
            m_axis_tvalid <= 0; m_axis_tlast <= 0; m_axis_tdata <= 0;
            r_stream_valid <= 0; r_phase <= 0; r_stripe_idx <= 0;
        end
        else begin
            o_done_pulse <= 0;
            if (m_axis_tvalid && m_axis_tready) begin m_axis_tvalid <= 0; end
            r_stream_valid <= {r_stream_valid[7:0],w_mac_stream};
            r_owner[0] <= r_stripe_idx;
            for (j=1;j<9;j=j+1) begin r_owner[j] <= r_owner[j-1]; end
            if (w_x_valid && r_stream_valid[8]) begin r_stripe[r_owner[8]] <= w_x; end
            if (r_state == ST_AAD || r_state == ST_PAY || r_state == ST_INPUT_TAG || r_state == ST_LENGTH) begin
                if (r_phase == 4) begin r_phase <= 0; end
                else begin r_phase <= r_phase + 1'b1; end
            end
            if (w_mac_stream) begin r_stripe_idx <= r_stripe_idx + 1'b1; end
            case (r_state)
                ST_IDLE: begin
                    if (i_start) begin
                        r_aad_len <= i_aad_len; r_pl_len <= i_pl_len;
                        r_aad_left <= i_aad_len; r_pl_left <= i_pl_len; r_mode <= i_mode;
                        r_aad_final <= (i_aad_len <= 32'd16);
                        r_pl_final  <= (i_pl_len  <= 32'd16);
                        r_pl_zero   <= (i_pl_len  == 32'd0);
                        r_aad_tail_keep <= (i_aad_len[3:0] == 4'd0) ? 16'hffff :
                                           (16'hffff >> (5'd16 - {1'b0, i_aad_len[3:0]}));
                        r_pl_tail_keep  <= (i_pl_len[3:0]  == 4'd0) ? 16'hffff :
                                           (16'hffff >> (5'd16 - {1'b0, i_pl_len[3:0]}));
                        r_phase <= 0; r_stripe_idx <= 0; r_stream_valid <= 0;
                        o_auth_ok <= 0; o_err_frame <= 0; m_axis_tvalid <= 0;
                        for (j=0;j<8;j=j+1) begin r_stripe[j] <= 0; end
                        r_state <= ST_OTK;
                    end
                end
                ST_OTK: begin
                    if (w_otk_valid) begin
                        r_power[0] <= {2'b0,(w_otk[127:0] & LP_CLAMP)};
                        r_fives[0] <= f_fives({2'b0,(w_otk[127:0] & LP_CLAMP)});
                        r_s <= w_otk[255:128]; r_power_idx <= 1;
                        r_state <= ST_POWER;
                    end
                end
                ST_POWER: begin r_state <= ST_POWER_WAIT; end
                ST_POWER_WAIT: begin
                    if (w_columns_valid) begin
                        for (j=0;j<8;j=j+1) begin
                            r_sum[j] <= {{3{w_columns[j*39+38]}},w_columns[j*39 +: 39]};
                        end
                        r_setup_reduction <= 1; r_sweep_idx <= 0; r_carry <= 0;
                        r_digits <= 0; r_state <= ST_SWEEP;
                    end
                end
                ST_AAD: begin
                    if (w_input) begin
                        if (!w_frame_ok) begin o_err_frame <= 1; r_state <= ST_ERROR; end
                        else if (w_final_aad) begin
                            r_aad_left <= 0;
                            r_aad_final <= 1'b1;
                            if (!r_pl_zero) begin r_state <= ST_PAY; end
                            else if (!r_mode) begin r_state <= ST_INPUT_TAG; end
                            else begin r_state <= ST_LENGTH; end
                        end
                        else begin
                            r_aad_left <= r_aad_left - 32'd16;
                            r_aad_final <= (r_aad_left <= 32'd32);
                        end
                    end
                end
                ST_PAY: begin
                    if (w_input) begin
                        if (!w_frame_ok) begin o_err_frame <= 1; r_state <= ST_ERROR; end
                        else begin
                            m_axis_tdata <= w_masked_xor; m_axis_tvalid <= 1;
                            m_axis_tlast <= !r_mode && w_final_pl;
                            if (w_final_pl) begin
                                r_pl_left <= 0;
                                r_pl_final <= 1'b1;
                                if (r_mode) begin r_state <= ST_LENGTH; end
                                else begin r_state <= ST_INPUT_TAG; end
                            end
                            else begin
                                r_pl_left <= r_pl_left - 32'd16;
                                r_pl_final <= (r_pl_left <= 32'd32);
                            end
                        end
                    end
                end
                ST_INPUT_TAG: begin
                    if (w_input) begin
                        if (!w_frame_ok) begin o_err_frame <= 1; r_state <= ST_ERROR; end
                        else begin r_received_tag <= s_axis_tdata; r_state <= ST_LENGTH; end
                    end
                end
                ST_LENGTH: begin
                    if (w_stream_slot) begin r_state <= ST_DRAIN; end
                end
                ST_DRAIN: begin
                    if (r_stream_valid == 0) begin
                        r_merge_issue <= 0; r_merge_received <= 0;
                        for (j=0;j<8;j=j+1) begin r_sum[j] <= 0; end
                        r_state <= ST_MERGE;
                    end
                end
                ST_MERGE: begin
                    if (r_merge_issue < 8) begin r_merge_issue <= r_merge_issue + 1'b1; end
                    if (r_merge_issue == 7) begin r_state <= ST_MERGE_WAIT; end
                end
                ST_MERGE_WAIT: begin end
                ST_SWEEP: begin
                    case (r_sweep_idx)
                        0: r_digits[0 +: 17] <= w_sweep[16:0];
                        1: r_digits[17 +: 16] <= w_sweep[15:0];
                        2: r_digits[33 +: 16] <= w_sweep[15:0];
                        3: r_digits[49 +: 16] <= w_sweep[15:0];
                        4: r_digits[65 +: 17] <= w_sweep[16:0];
                        5: r_digits[82 +: 16] <= w_sweep[15:0];
                        6: r_digits[98 +: 16] <= w_sweep[15:0];
                        7: r_digits[114 +: 16] <= w_sweep[15:0];
                    endcase
                    if (r_sweep_idx == 0 || r_sweep_idx == 4) begin r_carry <= w_sweep >>> 17; end
                    else begin r_carry <= w_sweep >>> 16; end
                    if (r_sweep_idx == 7) begin r_state <= ST_FOLD; end
                    else begin r_sweep_idx <= r_sweep_idx + 1'b1; end
                end
                ST_FOLD: begin
                    r_fold <= $signed({2'b00,r_digits}) + w_carry_extended + (w_carry_extended <<< 2);
                    r_state <= ST_CORRECT;
                end
                ST_CORRECT: begin
                    if (r_fold < 0) begin r_canonical <= r_fold + $signed({2'b00,LP_P}); end
                    else if (r_fold >= $signed({2'b00,LP_P})) begin r_canonical <= r_fold - $signed({2'b00,LP_P}); end
                    else begin r_canonical <= r_fold[129:0]; end
                    r_state <= ST_STORE;
                end
                ST_STORE: begin
                    if (r_setup_reduction) begin
                        r_power[r_power_idx] <= r_canonical;
                        r_fives[r_power_idx] <= f_fives(r_canonical);
                        if (r_power_idx == 7) begin
                            if (r_aad_len != 0) begin r_state <= ST_AAD; end
                            else if (r_pl_len != 0) begin r_state <= ST_PAY; end
                            else if (!r_mode) begin r_state <= ST_INPUT_TAG; end
                            else begin r_state <= ST_LENGTH; end
                        end
                        else begin r_power_idx <= r_power_idx + 1'b1; r_state <= ST_POWER; end
                    end
                    else begin
                        r_tag <= r_canonical[127:0] + r_s;
                        if (r_mode) begin r_state <= ST_OUTPUT_TAG; end
                        else begin r_state <= ST_FINISH; end
                    end
                end
                ST_OUTPUT_TAG: begin
                    if (w_output_space) begin
                        m_axis_tdata <= r_tag; m_axis_tlast <= 1; m_axis_tvalid <= 1;
                        r_state <= ST_FINISH;
                    end
                end
                ST_FINISH: begin
                    if (!m_axis_tvalid || m_axis_tready) begin
                        o_auth_ok <= !r_mode && (r_received_tag == r_tag) && !o_err_frame;
                        o_done_pulse <= 1; r_state <= ST_IDLE;
                    end
                end
                ST_ERROR: begin
                    if (!m_axis_tvalid || m_axis_tready) begin
                        o_auth_ok <= 0; o_done_pulse <= 1; r_state <= ST_IDLE;
                    end
                end
                default: r_state <= ST_IDLE;
            endcase
            if ((r_state == ST_MERGE || r_state == ST_MERGE_WAIT) && w_columns_valid) begin
                for (j=0;j<8;j=j+1) begin
                    r_sum[j] <= r_sum[j] + $signed({{3{w_columns[j*39+38]}},w_columns[j*39 +: 39]});
                end
                r_merge_received <= r_merge_received + 1'b1;
                if (r_merge_received == 7) begin
                    r_setup_reduction <= 0; r_sweep_idx <= 0; r_carry <= 0;
                    r_digits <= 0; r_state <= ST_SWEEP;
                end
            end
        end
    end
endmodule

`default_nettype wire
