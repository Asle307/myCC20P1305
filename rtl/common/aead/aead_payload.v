`default_nettype none

//------------------------------------------------------------------------------
// File name   : aead_payload.v
// Author      : Asle307
// Project     : myCC20P1305
// Description : Input beat checks, byte padding and keystream XOR for AEAD.
//------------------------------------------------------------------------------

module aead_payload (
    input  wire [127:0] i_data,
    input  wire [ 15:0] i_keep,
    input  wire         i_last,

    input  wire [127:0] i_keystream,
    input  wire [ 15:0] i_byte_mask,
    input  wire         i_tag,
    input  wire         i_expected_last,

    output wire [127:0] o_masked_in,
    output wire [127:0] o_masked_xor,
    output wire         o_frame_ok
);

    wire w_keep_ok = (i_keep == 16'hffff) || (!i_tag && (i_keep == i_byte_mask));

    assign o_frame_ok = w_keep_ok && (i_last == i_expected_last);

    genvar g;
    generate
        for (g = 0; g < 16; g = g + 1) begin : g_mask
            assign o_masked_in[g * 8 +: 8] = i_byte_mask[g] ? i_data[g * 8 +: 8] : 8'd0;
            assign o_masked_xor[g * 8 +: 8] = i_byte_mask[g] ?
                                              (i_data[g * 8 +: 8] ^ i_keystream[g * 8 +: 8]) : 8'd0;
        end
    endgenerate

endmodule

`default_nettype wire
