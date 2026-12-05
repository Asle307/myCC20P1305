`default_nettype none

module cc20_d4 (
    input  wire         i_clk,
    input  wire         i_rst_n,
    input  wire         i_flush,
    input  wire [255:0] i_key,
    input  wire [ 95:0] i_nonce,
    input  wire [ 31:0] i_pl_len,
    input  wire         i_start,

    output reg  [255:0] o_otk,
    output reg          o_otk_valid,
    input  wire         i_reserve_ready,
    output wire         o_reserve,
    output reg  [127:0] o_ks_data,
    output wire         o_ks_write
);
    reg  [255:0] r_key;
    reg  [ 95:0] r_nonce;
    reg  [ 26:0] r_payload_blocks;
    reg  [ 31:0] r_counter;
    reg  [  2:0] r_phase;
    reg          r_active;
    reg  [ 15:0] r_valid;
    reg  [  2:0] r_pass [0:15];
    reg  [ 31:0] r_token_counter [0:15];
    (* max_fanout = 16 *) reg r_fb_sel;
    reg  [511:0] r_result;
    reg  [ 31:0] r_result_counter;
    reg  [  1:0] r_quarter;
    reg          r_format;
    wire [511:0] w_initial;
    wire [511:0] w_result_initial;
    wire [511:0] w_input;
    wire [511:0] w_round [0:3];
    wire [  3:0] w_round_valid;
    wire         w_feedback = r_fb_sel;
    wire         w_launch = r_active && (r_phase == 3'd0) &&
                            ((r_counter == 32'd0) ||
                             ((r_counter <= {5'd0, r_payload_blocks}) && i_reserve_ready));
    wire         w_issue = w_feedback || w_launch;
    integer j;
    integer k;
    genvar g;

    assign w_initial = {r_nonce, r_counter, r_key,
                        32'h6b206574, 32'h79622d32, 32'h3320646e, 32'h61707865};
    assign w_result_initial = {r_nonce, r_result_counter, r_key,
                               32'h6b206574, 32'h79622d32, 32'h3320646e, 32'h61707865};
    assign w_input = w_feedback ? w_round[3] : w_initial;
    assign o_reserve = w_launch && (r_counter != 32'd0);
    assign o_ks_write = r_format;

    generate
        for (g = 0; g < 4; g = g + 1) begin : g_round
            if (g == 0) begin : g_first
                cc20_round u_round (
                    .i_clk (i_clk), .i_rst_n (i_rst_n && !i_flush),
                    .i_state (w_input), .i_valid (w_issue), .i_diagonal (1'b0),
                    .o_state (w_round[g]), .o_valid (w_round_valid[g])
                );
            end
            else begin : g_later
                cc20_round u_round (
                    .i_clk (i_clk), .i_rst_n (i_rst_n && !i_flush),
                    .i_state (w_round[g-1]), .i_valid (w_round_valid[g-1]),
                    .i_diagonal ((g % 2) != 0),
                    .o_state (w_round[g]), .o_valid (w_round_valid[g])
                );
            end
        end
    endgenerate

    always @(*) begin
        o_ks_data = 128'd0;
        for (k = 0; k < 4; k = k + 1) begin
            o_ks_data[k*32 +: 32] = r_result[(r_quarter*4+k)*32 +: 32] +
                                    w_result_initial[(r_quarter*4+k)*32 +: 32];
        end
    end

    always @(posedge i_clk) begin
        if (!i_rst_n || i_flush) begin
            r_active <= 1'b0;
            r_phase <= 3'd0;
            r_counter <= 32'd0;
            r_valid <= 16'd0;
            r_fb_sel <= 1'b0;
            r_format <= 1'b0;
            r_quarter <= 2'd0;
            o_otk_valid <= 1'b0;
            o_otk <= 256'd0;
        end
        else begin
            o_otk_valid <= 1'b0;
            if (i_start) begin
                r_key <= i_key;
                r_nonce <= i_nonce;
                r_payload_blocks <= ({1'b0, i_pl_len} + 33'd63) >> 6;
                r_counter <= 32'd0;
                r_phase <= 3'd0;
                r_active <= 1'b1;
                r_valid <= 16'd0;
                r_fb_sel <= 1'b0;
                r_format <= 1'b0;
            end
            else begin
                if (r_active) begin
                    if (r_phase == 3'd4) begin
                        r_phase <= 3'd0;
                    end
                    else begin
                        r_phase <= r_phase + 1'b1;
                    end
                end
                if (w_launch) begin
                    r_counter <= r_counter + 1'b1;
                    if ((r_counter != 32'd0) && (r_counter == {5'd0, r_payload_blocks})) begin
                        r_active <= 1'b0;
                    end
                    if ((r_counter == 32'd0) && (r_payload_blocks == 27'd0)) begin
                        r_active <= 1'b0;
                    end
                end
                r_valid <= {r_valid[14:0], w_issue};
                r_fb_sel <= r_valid[14] && (r_pass[14] != 3'd4);
                r_pass[0] <= w_feedback ? (r_pass[15] + 1'b1) : 3'd0;
                r_token_counter[0] <= w_feedback ? r_token_counter[15] : r_counter;
                for (j = 1; j < 16; j = j + 1) begin
                    r_pass[j] <= r_pass[j-1];
                    r_token_counter[j] <= r_token_counter[j-1];
                end
                if (r_format) begin
                    if (r_quarter == 2'd3) begin
                        r_format <= 1'b0;
                        r_quarter <= 2'd0;
                    end
                    else begin
                        r_quarter <= r_quarter + 1'b1;
                    end
                end
                if (r_valid[15] && (r_pass[15] == 3'd4)) begin
                    if (r_token_counter[15] == 32'd0) begin
                        for (j = 0; j < 8; j = j + 1) begin
                            o_otk[j*32 +: 32] <= w_round[3][j*32 +: 32] + w_initial[j*32 +: 32];
                        end
                        o_otk_valid <= 1'b1;
                    end
                    else begin
                        r_result <= w_round[3];
                        r_result_counter <= r_token_counter[15];
                        r_quarter <= 2'd0;
                        r_format <= 1'b1;
                    end
                end
            end
        end
    end
endmodule

`default_nettype wire
