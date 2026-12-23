`default_nettype none
`timescale 1ns/1ps
module cc20_round (
    input  wire         i_clk,
    input  wire         i_clk_en,

    input  wire [511:0] i_seed,
    input  wire         i_first,
    input  wire         i_diagonal,

    output wire [511:0] o_matrix
);
    wire [511:0] w_qr_inputs;
    wire [511:0] w_feedback;

    wire [31:0] w_qr_in  [0:15];
    wire [31:0] w_qr_out [0:15];

    cc20_round_map u_map (
        .i_matrix   (i_seed),
        .i_qr       (w_feedback),
        .i_first    (i_first),
        .i_diagonal (i_diagonal),

        .o_qr       (w_qr_inputs)
    );

    genvar i;
    generate
        for (i = 0; i < 16; i = i + 1) begin : g_word
            assign w_qr_in[i]               = w_qr_inputs[i * 32 +: 32];
            assign w_feedback[i * 32 +: 32] = w_qr_out[i];
        end

        for (i = 0; i < 4; i = i + 1) begin : g_qr
            cc20_qr_pipe2 u_qr (
                .i_clk  (i_clk),
                .i_ce   (i_clk_en),

                .i_a    (w_qr_in[i * 4 + 0]),
                .i_b    (w_qr_in[i * 4 + 1]),
                .i_c    (w_qr_in[i * 4 + 2]),
                .i_d    (w_qr_in[i * 4 + 3]),

                .o_a    (w_qr_out[i * 4 + 0]),
                .o_b    (w_qr_out[i * 4 + 1]),
                .o_c    (w_qr_out[i * 4 + 2]),
                .o_d    (w_qr_out[i * 4 + 3])
            );
        end
    endgenerate

    // Vòng 20 là vòng chéo. Nối lại các từ ở đầu ra QR theo thứ tự hàng.
    assign o_matrix[127:  0] = {w_qr_out[12], w_qr_out[ 8], w_qr_out[ 4], w_qr_out[ 0]};
    assign o_matrix[255:128] = {w_qr_out[ 9], w_qr_out[ 5], w_qr_out[ 1], w_qr_out[13]};
    assign o_matrix[383:256] = {w_qr_out[ 6], w_qr_out[ 2], w_qr_out[14], w_qr_out[10]};
    assign o_matrix[511:384] = {w_qr_out[ 3], w_qr_out[15], w_qr_out[11], w_qr_out[ 7]};
endmodule
`default_nettype wire
