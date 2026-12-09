`default_nettype none

//------------------------------------------------------------------------------
// File name   : cc20_round_map.v
// Author      : Asle307
// Project     : myCC20P1305
// Description : Word map between the 4x4 ChaCha20 state and quarter round
//               inputs and outputs, column or diagonal.
//------------------------------------------------------------------------------

module cc20_round_map #(
    parameter P_INVERSE = 0,
    parameter P_WIDTH   = 32
) (
    input  wire [16 * P_WIDTH - 1:0] i_qr_in,
    input  wire                      i_diagonal,

    output wire [16 * P_WIDTH - 1:0] o_qr_out
);

    wire [P_WIDTH - 1:0] w_in  [0:15];
    reg  [P_WIDTH - 1:0] w_out [0:15];

    genvar i;
    generate
        for (i = 0; i < 16; i = i + 1) begin : g_unpack
            assign w_in[i] = i_qr_in[i * P_WIDTH +: P_WIDTH];
        end
    endgenerate

    generate
        if (P_INVERSE == 0) begin : g_fwd
            always @(*) begin
                if (!i_diagonal) begin
                    {w_out[ 0], w_out[ 1], w_out[ 2], w_out[ 3]} = {w_in[ 0], w_in[ 4], w_in[ 8], w_in[12]};
                    {w_out[ 4], w_out[ 5], w_out[ 6], w_out[ 7]} = {w_in[ 1], w_in[ 5], w_in[ 9], w_in[13]};
                    {w_out[ 8], w_out[ 9], w_out[10], w_out[11]} = {w_in[ 2], w_in[ 6], w_in[10], w_in[14]};
                    {w_out[12], w_out[13], w_out[14], w_out[15]} = {w_in[ 3], w_in[ 7], w_in[11], w_in[15]};
                end
                else begin
                    {w_out[ 0], w_out[ 1], w_out[ 2], w_out[ 3]} = {w_in[ 0], w_in[ 5], w_in[10], w_in[15]};
                    {w_out[ 4], w_out[ 5], w_out[ 6], w_out[ 7]} = {w_in[ 1], w_in[ 6], w_in[11], w_in[12]};
                    {w_out[ 8], w_out[ 9], w_out[10], w_out[11]} = {w_in[ 2], w_in[ 7], w_in[ 8], w_in[13]};
                    {w_out[12], w_out[13], w_out[14], w_out[15]} = {w_in[ 3], w_in[ 4], w_in[ 9], w_in[14]};
                end
            end
        end
        else begin : g_inv
            always @(*) begin
                if (!i_diagonal) begin
                    {w_out[ 0], w_out[ 1], w_out[ 2], w_out[ 3]} = {w_in[ 0], w_in[ 4], w_in[ 8], w_in[12]};
                    {w_out[ 4], w_out[ 5], w_out[ 6], w_out[ 7]} = {w_in[ 1], w_in[ 5], w_in[ 9], w_in[13]};
                    {w_out[ 8], w_out[ 9], w_out[10], w_out[11]} = {w_in[ 2], w_in[ 6], w_in[10], w_in[14]};
                    {w_out[12], w_out[13], w_out[14], w_out[15]} = {w_in[ 3], w_in[ 7], w_in[11], w_in[15]};
                end
                else begin
                    {w_out[ 0], w_out[ 1], w_out[ 2], w_out[ 3]} = {w_in[ 0], w_in[ 4], w_in[ 8], w_in[12]};
                    {w_out[ 4], w_out[ 5], w_out[ 6], w_out[ 7]} = {w_in[13], w_in[ 1], w_in[ 5], w_in[ 9]};
                    {w_out[ 8], w_out[ 9], w_out[10], w_out[11]} = {w_in[10], w_in[14], w_in[ 2], w_in[ 6]};
                    {w_out[12], w_out[13], w_out[14], w_out[15]} = {w_in[ 7], w_in[11], w_in[15], w_in[ 3]};
                end
            end
        end
    endgenerate

    generate
        for (i = 0; i < 16; i = i + 1) begin : g_pack
            assign o_qr_out[i * P_WIDTH +: P_WIDTH] = w_out[i];
        end
    endgenerate

endmodule

`default_nettype wire
