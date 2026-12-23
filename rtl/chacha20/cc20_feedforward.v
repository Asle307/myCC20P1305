`default_nettype none
`timescale 1ns/1ps
module cc20_feedforward (
    input  wire         i_clk,
    input  wire         i_rst_n,

    input  wire [511:0] i_seed,
    input  wire [127:0] i_words,
    input  wire [  1:0] i_lane,
    input  wire         i_flush,
    input  wire         i_valid,
    output wire         o_ready,

    output reg  [127:0] o_data,
    output reg          o_valid,
    input  wire         i_ready
);
    wire w_beat_fire;
    assign o_ready     = !o_valid || i_ready;
    assign w_beat_fire = i_valid && o_ready;

    always @(posedge i_clk) begin
        if (!i_rst_n) begin
            o_valid <= 1'b0;
        end
        else begin
            if (i_flush) begin
                o_valid <= 1'b0;
            end
            else if (o_ready) begin
                o_valid <= i_valid;
            end
        end
    end

    wire [127:0] w_seed = i_seed[i_lane * 128 +: 128];

    genvar j;
    generate
        for (j = 0; j < 4; j = j + 1) begin : g_word
            always @(posedge i_clk) begin
                if (w_beat_fire) begin
                    o_data[32*j +: 32] <= i_words[32*j +: 32] + w_seed[32*j +: 32];
                end
            end
        end
    endgenerate
endmodule
`default_nettype wire
