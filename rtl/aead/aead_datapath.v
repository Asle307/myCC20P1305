`default_nettype none
`timescale 1ns/1ps
module aead_datapath (
    input  wire         i_clk,
    input  wire         i_rst_n,

    input  wire [127:0] i_stream,
    input  wire [127:0] i_data,
    input  wire [ 15:0] i_keep,
    input  wire         i_last,
    input  wire         i_decrypt,
    input  wire         i_payload,
    input  wire         i_push,

    input  wire [127:0] i_lengths,
    output wire [127:0] o_mac_block,
    input  wire         i_send_lengths,

    output reg  [127:0] o_data,
    output reg  [ 15:0] o_keep,
    output reg          o_last,
    output reg          o_valid,
    input  wire         i_ready
);
    wire [127:0] w_xor, w_padded;
    reg  [127:0] r_mask;
    integer      byte_index;

    always @(*) begin
        for (byte_index = 0; byte_index < 16; byte_index = byte_index + 1) begin
            r_mask[byte_index * 8 +: 8] = {8{i_keep[byte_index]}};
        end
    end

    // Khi giải mã, MAC nhận bản mã đầu vào, không nhận bản rõ tạm ở đầu ra.
    assign w_xor       = i_data ^ i_stream;
    assign w_padded    = ((i_payload && !i_decrypt) ? w_xor : i_data) & r_mask;
    assign o_mac_block = i_send_lengths ? i_lengths : w_padded;

    always @(posedge i_clk) begin
        if (i_push) begin
            o_data <= w_xor & r_mask;
            o_keep <= i_keep;
            o_last <= i_last;
        end
    end

    always @(posedge i_clk) begin
        if (!i_rst_n) begin
            o_valid <= 1'b0;
        end
        else begin
            if (i_push) begin
                o_valid <= 1'b1;
            end
            else if (i_ready) begin
                o_valid <= 1'b0;
            end
        end
    end
endmodule
`default_nettype wire
