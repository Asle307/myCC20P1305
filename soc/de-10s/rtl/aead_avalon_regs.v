`default_nettype none
`timescale 1ns/1ps
module aead_avalon_regs (
    input  wire         i_clk,
    input  wire         i_rst_n,

    input  wire [ 31:0] i_avs_writedata,
    output reg  [ 31:0] o_avs_readdata,
    input  wire [ 11:0] i_avs_addr,
    input  wire [  3:0] i_avs_byteenable,
    input  wire         i_avs_write,
    input  wire         i_avs_read,
    output wire         o_avs_waitrequest,

    output reg  [255:0] o_key,
    output reg          o_start,
    output reg          o_clear,

    input  wire [127:0] i_tag,
    input  wire         i_busy,
    input  wire         i_done,
    input  wire         i_auth_ok,
    input  wire         i_err
);
    localparam [9:0] LP_REG_CTRL   = 10'h00;
    localparam [9:0] LP_REG_STATUS = 10'h01;
    localparam [9:0] LP_REG_KEY0   = 10'h04;
    localparam [9:0] LP_REG_TAG0   = 10'h14;

    wire [9:0] w_word = i_avs_addr[11:2];

    assign o_avs_waitrequest = 1'b0;

    integer word_idx, lane;

    always @(posedge i_clk) begin
        if (!i_rst_n) begin
            o_avs_readdata <= 32'd0;
            o_key          <= 256'd0;
            o_start        <= 1'b0;
            o_clear        <= 1'b0;
        end
        else begin
            o_start <= 1'b0;
            o_clear <= 1'b0;

            if (i_avs_write) begin
                if ((w_word == LP_REG_CTRL) && i_avs_byteenable[0] && i_avs_writedata[1]) begin
                    o_clear <= 1'b1;
                end
                else if (!i_busy) begin
                    if ((w_word == LP_REG_CTRL) && i_avs_byteenable[0] && i_avs_writedata[0]) begin
                        o_start <= 1'b1;
                    end
                    for (word_idx = 0; word_idx < 8; word_idx = word_idx + 1) begin
                        if (w_word == LP_REG_KEY0 + word_idx[9:0]) begin
                            for (lane = 0; lane < 4; lane = lane + 1) begin
                                if (i_avs_byteenable[lane]) begin
                                    o_key[32*word_idx + 8*lane +: 8] <= i_avs_writedata[8*lane +: 8];
                                end
                            end
                        end
                    end
                end
            end

            if (i_avs_read) begin
                case (w_word)
                    LP_REG_STATUS:       o_avs_readdata <= {28'd0, i_err, i_auth_ok, i_done, i_busy};
                    LP_REG_TAG0 + 10'd0: o_avs_readdata <= i_tag[ 31:  0];
                    LP_REG_TAG0 + 10'd1: o_avs_readdata <= i_tag[ 63: 32];
                    LP_REG_TAG0 + 10'd2: o_avs_readdata <= i_tag[ 95: 64];
                    LP_REG_TAG0 + 10'd3: o_avs_readdata <= i_tag[127: 96];
                    default:             o_avs_readdata <= 32'd0;
                endcase
            end
        end
    end
endmodule
`default_nettype wire
