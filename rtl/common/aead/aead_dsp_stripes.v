`default_nettype none

//------------------------------------------------------------------------------
// File name   : aead_dsp_stripes.v
// Author      : Asle307
// Project     : myCC20P1305
// Description : Eight-stripe power and key store for the DSP Poly1305 MAC;
//               issues r^k per stripe and merges stripe results.
//------------------------------------------------------------------------------

module aead_dsp_stripes (
    input wire         i_clk,
    input wire         i_rst_n,

    input wire [129:0] i_power,
    input wire [127:0] i_otk_r,
    input wire [  3:0] i_power_idx,
    input wire         i_load_power,
    input wire         i_load_otk,

    input wire [134:0] i_mac_x,
    input wire [  3:0] i_stripe_idx,
    input wire [  3:0] i_merge_idx,
    input wire         i_power_mode,
    input wire         i_merge_mode,
    input wire         i_stream_issue,
    input wire         i_mac_x_valid,
    input wire         i_new_frame,

    output reg  [134:0] o_mac_x,
    output reg  [129:0] o_mac_key,
    output wire         o_stream_idle
);

    localparam [127:0] LP_CLAMP = 128'h0ffffffc_0ffffffc_0ffffffc_0fffffff;

    function [134:0] f_center_5x26;
        input [129:0] value;
        reg signed [27:0] digit;
        reg        [25:0] limb;
        reg        [25:0] prev_limb;
        integer t, prev;
        begin
            f_center_5x26 = 135'd0;
            for (t = 0; t < 5; t = t + 1) begin
                prev      = (t + 4) % 5;
                limb      = value[t * 26 +: 26];
                prev_limb = value[prev * 26 +: 26];
                digit     = {2'b00, limb};
                if (limb[25]) begin
                    digit = digit - 28'sd67108864;
                end
                if (prev_limb[25]) begin
                    if (t == 0) begin
                        digit = digit + 28'sd5;
                    end
                    else begin
                        digit = digit + 28'sd1;
                    end
                end
                f_center_5x26[t * 27 +: 27] = digit[26:0];
            end
        end
    endfunction

    (* ram_style = "distributed", ramstyle = "MLAB, no_rw_check" *) reg [129:0] r_power  [0:15];
    (* ram_style = "distributed", ramstyle = "MLAB, no_rw_check" *) reg [134:0] r_stripe [0:15];

    reg [127:0] r_otk;
    reg [  3:0] r_owner [0:8];
    reg [  8:0] r_stream_valid;
    reg [ 15:0] r_stripe_ready;

    wire [  3:0] w_merge_key   = i_stripe_idx - 1'b1 - i_merge_idx;
    wire [  3:0] w_power_rd    = i_power_mode ? i_power_idx - 1'b1 : (i_merge_mode ? w_merge_key : 4'd15);
    wire [129:0] w_power       = (w_power_rd == 4'd0) ? {2'b00, r_otk} : r_power[w_power_rd];
    wire [  3:0] w_stripe_rd   = i_merge_mode ? i_merge_idx : i_stripe_idx;
    wire [134:0] w_stripe      = r_stripe_ready[w_stripe_rd] ? r_stripe[w_stripe_rd] : 135'd0;
    wire         w_stripe_wr   = i_rst_n && !i_new_frame && i_mac_x_valid && r_stream_valid[8];

    assign o_stream_idle = (r_stream_valid == 9'd0);

    always @(*) begin
        o_mac_key = i_power_mode ? {2'b00, r_otk} : w_power;
        o_mac_x   = i_power_mode ? f_center_5x26(w_power) : w_stripe;
    end

    always @(posedge i_clk) begin
        if (w_stripe_wr) begin
            r_stripe[r_owner[8]] <= i_mac_x;
        end
        if (i_rst_n && i_load_power) begin
            r_power[i_power_idx] <= i_power;
        end
        if (i_rst_n && i_load_otk) begin
            r_otk <= i_otk_r & LP_CLAMP;
        end
    end

    integer j;
    always @(posedge i_clk) begin
        if (!i_rst_n || i_new_frame) begin
            r_stream_valid <= 9'd0;
            r_stripe_ready <= 16'd0;
        end
        else begin
            r_stream_valid <= {r_stream_valid[7:0], i_stream_issue};
            r_owner[0] <= i_stripe_idx;
            for (j = 1; j < 9; j = j + 1) begin
                r_owner[j] <= r_owner[j - 1];
            end
            if (w_stripe_wr) begin
                r_stripe_ready[r_owner[8]] <= 1'b1;
            end
        end
    end

endmodule

`default_nettype wire
