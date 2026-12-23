`default_nettype none
`timescale 1ns/1ps
module cc20_round_map (
    input  wire [511:0] i_matrix,
    input  wire [511:0] i_qr,
    input  wire         i_first,
    input  wire         i_diagonal,

    output wire [511:0] o_qr
);
    wire [31:0] w_matrix [0:15];
    wire [31:0] w_qr     [0:15];
    wire [31:0] w_seed   [0:15];
    wire [31:0] w_col    [0:15];
    wire [31:0] w_diag   [0:15];

    genvar i;
    generate
        for (i = 0; i < 16; i = i + 1) begin : g_unpack
            assign w_matrix[i] = i_matrix[i * 32 +: 32];
            assign w_qr[i]     = i_qr    [i * 32 +: 32];
        end
    endgenerate

    // Ma trận khởi tạo cho vòng cột đầu tiên.
    assign {w_seed[ 0], w_seed[ 1], w_seed[ 2], w_seed[ 3]} = {w_matrix[ 0], w_matrix[ 4], w_matrix[ 8], w_matrix[12]};
    assign {w_seed[ 4], w_seed[ 5], w_seed[ 6], w_seed[ 7]} = {w_matrix[ 1], w_matrix[ 5], w_matrix[ 9], w_matrix[13]};
    assign {w_seed[ 8], w_seed[ 9], w_seed[10], w_seed[11]} = {w_matrix[ 2], w_matrix[ 6], w_matrix[10], w_matrix[14]};
    assign {w_seed[12], w_seed[13], w_seed[14], w_seed[15]} = {w_matrix[ 3], w_matrix[ 7], w_matrix[11], w_matrix[15]};

    // Từ kết quả vòng chéo sang vòng cột.
    assign {w_col[ 0], w_col[ 1], w_col[ 2], w_col[ 3]} = {w_qr[ 0], w_qr[13], w_qr[10], w_qr[ 7]};
    assign {w_col[ 4], w_col[ 5], w_col[ 6], w_col[ 7]} = {w_qr[ 4], w_qr[ 1], w_qr[14], w_qr[11]};
    assign {w_col[ 8], w_col[ 9], w_col[10], w_col[11]} = {w_qr[ 8], w_qr[ 5], w_qr[ 2], w_qr[15]};
    assign {w_col[12], w_col[13], w_col[14], w_col[15]} = {w_qr[12], w_qr[ 9], w_qr[ 6], w_qr[ 3]};

    // Từ kết quả vòng cột sang vòng chéo.
    assign {w_diag[ 0], w_diag[ 1], w_diag[ 2], w_diag[ 3]} = {w_qr[ 0], w_qr[ 5], w_qr[10], w_qr[15]};
    assign {w_diag[ 4], w_diag[ 5], w_diag[ 6], w_diag[ 7]} = {w_qr[ 4], w_qr[ 9], w_qr[14], w_qr[ 3]};
    assign {w_diag[ 8], w_diag[ 9], w_diag[10], w_diag[11]} = {w_qr[ 8], w_qr[13], w_qr[ 2], w_qr[ 7]};
    assign {w_diag[12], w_diag[13], w_diag[14], w_diag[15]} = {w_qr[12], w_qr[ 1], w_qr[ 6], w_qr[11]};

    generate
        for (i = 0; i < 16; i = i + 1) begin : g_sel
            assign o_qr[i * 32 +: 32] = i_first    ? w_seed[i] :
                                        i_diagonal ? w_diag[i] :
                                                     w_col[i];
        end
    endgenerate
endmodule
`default_nettype wire
