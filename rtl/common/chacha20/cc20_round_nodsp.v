`default_nettype none

//------------------------------------------------------------------------------
// File name   : cc20_round_nodsp.v
// Author      : Asle307
// Project     : myCC20P1305
// Description : ChaCha20 round for the no-DSP variant: two quarter rounds,
//               one half of the state per clock.
//------------------------------------------------------------------------------

module cc20_round_nodsp (
    input  wire         i_clk,
    input  wire         i_rst_n,

    input  wire [511:0] i_state_in,
    input  wire         i_valid,
    input  wire         i_half,

    output wire [511:0] o_state_out,
    output wire         o_valid
);

    reg [1:0] r_valid_p;
    reg [1:0] r_half_p;

    reg [255:0] r_half0;

    wire [255:0] w_half_in;
    wire [255:0] w_half_out;

    wire [31:0] w_qr_in  [0:7];
    wire [31:0] w_qr_out [0:7];

    always @(posedge i_clk) begin
        if (!i_rst_n) begin
            r_valid_p <= 2'd0;
            r_half_p  <= 2'd0;
        end
        else begin
            r_valid_p <= {r_valid_p[0], i_valid};
            r_half_p  <= {r_half_p[0],  i_half};
            if (r_valid_p[1] && !r_half_p[1]) begin
                r_half0 <= w_half_out;
            end
        end
    end

    assign w_half_in = i_half ? i_state_in[511:256] : i_state_in[255:0];

    genvar i;
    generate
        for (i = 0; i < 8; i = i + 1) begin : g_unpack
            assign w_qr_in[i] = w_half_in[i * 32 +: 32];
        end
    endgenerate

    generate
        for (i = 0; i < 2; i = i + 1) begin : g_qr
            cc20_qr_pipe2 u_qr (
                .i_clk   (i_clk),

                .i_a     (w_qr_in [i * 4 + 0]),
                .i_b     (w_qr_in [i * 4 + 1]),
                .i_c     (w_qr_in [i * 4 + 2]),
                .i_d     (w_qr_in [i * 4 + 3]),

                .o_a     (w_qr_out[i * 4 + 0]),
                .o_b     (w_qr_out[i * 4 + 1]),
                .o_c     (w_qr_out[i * 4 + 2]),
                .o_d     (w_qr_out[i * 4 + 3])
            );
        end
    endgenerate

    generate
        for (i = 0; i < 8; i = i + 1) begin : g_pack
            assign w_half_out[i * 32 +: 32] = w_qr_out[i];
        end
    endgenerate

    assign o_state_out = {w_half_out, r_half0};

    assign o_valid = r_valid_p[1] && r_half_p[1];

endmodule

`default_nettype wire
