`default_nettype none

// Converts section lengths and FIFO words into the existing native AEAD
// protocol. DMA reads are requested in AAD/payload order; output is drained
// concurrently. The owner must hold configuration and tag input for a job.
module aead_axi4f_scheduler (
    input  wire         i_clk,
    input  wire         i_rst_n,
    input  wire         i_clear,
    input  wire         i_flush,

    input  wire [31:0]  i_aad_bytes,
    input  wire [31:0]  i_payload_bytes,
    input  wire [127:0] i_tag_in,
    input  wire         i_mode_encrypt,
    input  wire         i_start,
    output wire         o_busy,

    input  wire [31:0]  i_read_data,
    input  wire         i_read_valid,
    output wire         o_read_ready,

    output wire [31:0]  o_write_data,
    output wire         o_write_valid,
    input  wire         i_write_ready,

    output wire [31:0]  o_core_data,
    output wire [2:0]   o_core_count,
    output wire         o_core_aad,
    output wire         o_core_last,
    output wire         o_core_valid,
    input  wire         i_core_ready,

    input  wire [31:0]  i_core_data,
    input  wire [2:0]   i_core_count,
    input  wire         i_core_tag,
    input  wire         i_core_last,
    input  wire         i_core_valid,
    input  wire         i_core_done,
    output wire         o_core_ready,

    output wire [127:0] o_tag_out,
    output reg          o_error
);
    localparam [1:0] ST_IDLE    = 2'd0;
    localparam [1:0] ST_AAD     = 2'd1;
    localparam [1:0] ST_PAYLOAD = 2'd2;
    localparam [1:0] ST_TAG     = 2'd3;

    reg [1:0] r_state;
    reg [31:0] r_input_remaining, r_output_remaining;
    reg [1:0] r_input_tag_word;
    reg [2:0] r_output_tag_words;
    reg [127:0] r_tag_out;
    reg r_mode;
    reg r_active;

    wire w_input_transfer, w_output_transfer;
    wire [2:0] w_input_count, w_expected_output_count;
    wire w_input_last, w_expected_payload_last, w_expected_tag_last;

    assign o_busy = r_active;
    assign o_tag_out = r_tag_out;
    assign w_input_count = (r_input_remaining >= 4) ? 3'd4 : r_input_remaining[2:0];
    assign w_input_last = (r_input_remaining <= 4);

    assign o_core_data = (r_state == ST_TAG) ?
                         i_tag_in[r_input_tag_word * 32 +: 32] :
                         ((r_input_remaining == 0) ? 32'd0 : i_read_data);
    assign o_core_count = (r_state == ST_TAG) ? 3'd4 : w_input_count;
    assign o_core_aad = (r_state == ST_AAD);
    assign o_core_last = (r_state == ST_TAG) ? (r_input_tag_word == 2'd3) : w_input_last;
    assign o_core_valid = r_active && !i_flush && ((r_state == ST_TAG) ||
                          (((r_state == ST_AAD) || (r_state == ST_PAYLOAD)) &&
                           ((r_input_remaining == 0) || i_read_valid)));
    assign o_read_ready = r_active && ((r_state == ST_AAD) || (r_state == ST_PAYLOAD)) &&
                          (r_input_remaining != 0) && i_core_ready;
    assign w_input_transfer = o_core_valid && i_core_ready;

    assign w_expected_output_count = (r_output_remaining >= 4) ?
                                     3'd4 : r_output_remaining[2:0];
    assign w_expected_payload_last = (r_output_remaining <= 4);
    assign w_expected_tag_last = (r_output_tag_words == 3'd3);
    // Unexpected output is consumed and reported so that an error handler can
    // abort; expected payload is allowed through only while space exists.
    assign o_write_data = i_core_data;
    assign o_write_valid = r_active && i_core_valid && !i_core_tag &&
                           (r_output_remaining != 0);
    assign o_core_ready = r_active && (i_core_tag || (r_output_remaining == 0) ||
                           i_write_ready);
    assign w_output_transfer = i_core_valid && o_core_ready;

    always @(posedge i_clk) begin
        if (!i_rst_n || i_clear) begin
            r_state <= ST_IDLE;
            r_input_remaining <= 0;
            r_output_remaining <= 0;
            r_input_tag_word <= 0;
            r_output_tag_words <= 0;
            r_tag_out <= 0;
            r_mode <= 1'b0;
            r_active <= 1'b0;
            o_error <= 1'b0;
        end
        else begin
            if (i_start) begin
                r_state <= ST_AAD;
                r_input_remaining <= i_aad_bytes;
                r_output_remaining <= i_payload_bytes;
                r_input_tag_word <= 0;
                r_output_tag_words <= 0;
                r_tag_out <= 0;
                r_mode <= i_mode_encrypt;
                r_active <= 1'b1;
                o_error <= 1'b0;
            end
            else begin
                if (w_input_transfer) begin
                    case (r_state)
                        ST_AAD: begin
                            if (w_input_last) begin
                                r_state <= ST_PAYLOAD;
                                r_input_remaining <= i_payload_bytes;
                            end
                            else begin
                                r_input_remaining <= r_input_remaining - 4;
                            end
                        end
                        ST_PAYLOAD: begin
                            if (w_input_last) begin
                                if (r_mode) begin
                                    r_state <= ST_IDLE;
                                end
                                else begin
                                    r_state <= ST_TAG;
                                    r_input_tag_word <= 0;
                                end
                            end
                            else begin
                                r_input_remaining <= r_input_remaining - 4;
                            end
                        end
                        ST_TAG: begin
                            if (r_input_tag_word == 2'd3) begin
                                r_state <= ST_IDLE;
                            end
                            else begin
                                r_input_tag_word <= r_input_tag_word + 1'b1;
                            end
                        end
                        default: begin
                            o_error <= 1'b1;
                        end
                    endcase
                end

                if (i_core_done && r_active) begin
                    r_active <= 1'b0;
                    if ((r_state != ST_IDLE) || (r_output_remaining != 0) ||
                        (r_mode && r_output_tag_words != 4)) begin
                        o_error <= 1'b1;
                    end
                end
                if (w_output_transfer) begin
                    if (i_core_tag) begin
                        if (!r_mode || (r_output_remaining != 0) ||
                            (r_output_tag_words >= 4) || (i_core_count != 4) ||
                            (i_core_last != w_expected_tag_last)) begin
                            o_error <= 1'b1;
                        end
                        else begin
                            r_tag_out[r_output_tag_words[1:0] * 32 +: 32] <= i_core_data;
                            r_output_tag_words <= r_output_tag_words + 1'b1;
                        end
                    end
                    else begin
                        if ((r_output_remaining == 0) ||
                            (i_core_count != w_expected_output_count) ||
                            (i_core_last != w_expected_payload_last)) begin
                            o_error <= 1'b1;
                        end
                        else if (r_output_remaining > 4) begin
                            r_output_remaining <= r_output_remaining - 4;
                        end
                        else begin
                            r_output_remaining <= 0;
                        end
                    end
                end
            end
        end
    end
endmodule

`default_nettype wire
