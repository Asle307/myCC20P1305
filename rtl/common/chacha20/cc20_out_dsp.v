`default_nettype none

//------------------------------------------------------------------------------
// File name   : cc20_out_dsp.v
// Author      : Asle307
// Project     : myCC20P1305
// Description : Output stage of the DSP ChaCha20 core: adds the initial state,
//               splits the one-time key and writes keystream words.
//------------------------------------------------------------------------------

module cc20_out_dsp (
    input  wire         i_clk,
    input  wire         i_rst_n,
    input  wire         i_flush,

    input  wire [255:0] i_key,
    input  wire [ 95:0] i_nonce,

    input  wire [511:0] i_block,
    input  wire         i_valid,

    output wire         o_otk_r_valid,
    output wire         o_otk_s_valid,

    output reg  [127:0] o_ks_data,
    output wire         o_ks_write
);

    localparam [127:0] LP_CONSTANT = 128'h6b206574_79622d32_3320646e_61707865;

    reg [511:0] r_result;
    reg [ 31:0] r_out_counter;
    reg [  1:0] r_quarter;
    reg         r_format;
    reg         r_otk_block;

    wire [511:0] w_res_init = {i_nonce, r_out_counter, i_key, LP_CONSTANT};

    assign o_ks_write    = r_format && !r_otk_block;
    assign o_otk_r_valid = r_format && r_otk_block && (r_quarter == 2'd0);
    assign o_otk_s_valid = r_format && r_otk_block && (r_quarter == 2'd1);

    integer k;
    always @(*) begin
        o_ks_data = 128'd0;
        for (k = 0; k < 4; k = k + 1) begin
            o_ks_data[k * 32 +: 32] = r_result[(r_quarter * 4 + k) * 32 +: 32] + w_res_init[(r_quarter * 4 + k) * 32 +: 32];
        end
    end

    always @(posedge i_clk) begin
        if (!i_rst_n || i_flush) begin
            r_out_counter <= 32'd0;
            r_format      <= 1'b0;
            r_quarter     <= 2'd0;
            r_otk_block   <= 1'b0;
        end
        else begin
            if (r_format) begin
                if (r_quarter == 2'd3) begin
                    r_format      <= 1'b0;
                    r_quarter     <= 2'd0;
                    r_out_counter <= r_out_counter + 1'b1;
                end
                else begin
                    r_quarter <= r_quarter + 1'b1;
                end
            end

            if (i_valid) begin
                r_result    <= i_block;
                r_quarter   <= 2'd0;
                r_format    <= 1'b1;
                r_otk_block <= (r_out_counter == 32'd0) && !r_format;
            end
        end
    end

endmodule

`default_nettype wire
