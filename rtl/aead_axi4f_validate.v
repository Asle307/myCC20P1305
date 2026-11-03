`default_nettype none

// Validate the full software-visible 64-bit ranges before narrowing to AXI.
module aead_axi4f_validate (
    input  wire [63:0] i_aad_addr,
    input  wire [63:0] i_src_addr,
    input  wire [63:0] i_dst_addr,
    input  wire [63:0] i_aad_len,
    input  wire [63:0] i_payload_len,
    output wire        o_valid
);
    wire [64:0] w_aad_padded, w_payload_padded;
    wire [64:0] w_aad_end, w_src_end, w_dst_end;
    wire        w_aad_nonempty, w_payload_nonempty;
    wire        w_aad_low, w_aad_high;
    wire        w_src_low, w_src_high;
    wire        w_dst_low, w_dst_high;
    wire        w_aad_range, w_src_range, w_dst_range;
    wire        w_aad_src_overlap, w_aad_dst_overlap, w_src_dst_overlap;

    assign w_aad_padded = ({1'b0, i_aad_len} + 65'd3) & ~65'd3;
    assign w_payload_padded = ({1'b0, i_payload_len} + 65'd3) & ~65'd3;
    assign w_aad_end = {1'b0, i_aad_addr} + w_aad_padded;
    assign w_src_end = {1'b0, i_src_addr} + w_payload_padded;
    assign w_dst_end = {1'b0, i_dst_addr} + w_payload_padded;
    assign w_aad_nonempty = (i_aad_len != 0);
    assign w_payload_nonempty = (i_payload_len != 0);

    // Exclusive end may equal 2^40. Empty ranges are not accessed.
    // KV260 Address Editor DDR apertures from the saved ZynqMP PS BD:
    // DDR_LOW [0x0000000000,0x0080000000), DDR_HIGH [0x0800000000,0x0880000000).
    assign w_aad_low = (i_aad_addr < 64'h0000000080000000) &&
                       (w_aad_end <= 65'h00000000080000000);
    assign w_aad_high = (i_aad_addr >= 64'h0000000800000000) &&
                        (w_aad_end <= 65'h00000000880000000);
    assign w_src_low = (i_src_addr < 64'h0000000080000000) &&
                       (w_src_end <= 65'h00000000080000000);
    assign w_src_high = (i_src_addr >= 64'h0000000800000000) &&
                        (w_src_end <= 65'h00000000880000000);
    assign w_dst_low = (i_dst_addr < 64'h0000000080000000) &&
                       (w_dst_end <= 65'h00000000080000000);
    assign w_dst_high = (i_dst_addr >= 64'h0000000800000000) &&
                        (w_dst_end <= 65'h00000000880000000);
    assign w_aad_range = !w_aad_nonempty ||
                         ((i_aad_addr[63:40] == 0) && (i_aad_addr[1:0] == 0) &&
                          (w_aad_low || w_aad_high));
    assign w_src_range = !w_payload_nonempty ||
                         ((i_src_addr[63:40] == 0) && (i_src_addr[1:0] == 0) &&
                          (w_src_low || w_src_high));
    assign w_dst_range = !w_payload_nonempty ||
                         ((i_dst_addr[63:40] == 0) && (i_dst_addr[1:0] == 0) &&
                          (w_dst_low || w_dst_high));

    assign w_aad_src_overlap = w_aad_nonempty && w_payload_nonempty &&
                               ({1'b0, i_aad_addr} < w_src_end) &&
                               ({1'b0, i_src_addr} < w_aad_end);
    assign w_aad_dst_overlap = w_aad_nonempty && w_payload_nonempty &&
                               ({1'b0, i_aad_addr} < w_dst_end) &&
                               ({1'b0, i_dst_addr} < w_aad_end);
    assign w_src_dst_overlap = w_payload_nonempty &&
                               ({1'b0, i_src_addr} < w_dst_end) &&
                               ({1'b0, i_dst_addr} < w_src_end);

    assign o_valid = (i_aad_len <= 64'h01000000) &&
                     (i_payload_len <= 64'h01000000) &&
                     w_aad_range && w_src_range && w_dst_range &&
                     !w_aad_src_overlap && !w_aad_dst_overlap && !w_src_dst_overlap;
endmodule

`default_nettype wire
