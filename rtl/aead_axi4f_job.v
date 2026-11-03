`default_nettype none

// Session controller. It owns abort/drain coordination and only reports DONE
// after both memory engines are idle and all native output is accounted for.
module aead_axi4f_job (
    input  wire         i_clk,
    input  wire         i_rst_n,

    input  wire [255:0] i_key,
    input  wire [127:0] i_tag_in,
    input  wire [95:0]  i_nonce,
    input  wire [63:0]  i_aad_addr,
    input  wire [63:0]  i_src_addr,
    input  wire [63:0]  i_dst_addr,
    input  wire [63:0]  i_aad_len,
    input  wire [63:0]  i_payload_len,
    input  wire         i_mode_encrypt,
    input  wire         i_start,
    input  wire         i_abort,

    output wire         o_clear_engines,
    output wire         o_job_ready,
    output reg          o_job_done,
    output reg          o_job_auth,
    output reg  [7:0]   o_job_error,
    output wire [7:0]   o_job_live_error,
    output wire         o_job_fault,
    output reg  [63:0]  o_job_cycles,
    output wire [127:0] o_job_tag,
    output wire         o_perf_input_starved,
    output wire         o_perf_output_stalled,

    output wire [39:0]  o_read_addr,
    output wire [31:0]  o_read_bytes,
    output wire         o_read_request,
    input  wire         i_read_ready,
    output wire         o_read_abort,
    input  wire [2:0]   i_read_error,
    input  wire         i_read_busy,
    input  wire         i_read_done,
    input  wire         i_read_fatal,

    output wire [39:0]  o_write_addr,
    output wire [31:0]  o_write_bytes,
    output wire         o_write_request,
    input  wire         i_write_ready,
    output wire         o_write_abort,
    input  wire [2:0]   i_write_error,
    input  wire         i_write_busy,
    input  wire         i_write_done,
    input  wire         i_write_fatal,

    input  wire [31:0]  i_read_data,
    input  wire         i_read_valid,
    output wire         o_read_data_ready,
    output wire [31:0]  o_write_data,
    output wire         o_write_data_valid,
    input  wire         i_write_data_ready
);
    localparam [2:0] ST_IDLE   = 3'd0;
    localparam [2:0] ST_LAUNCH = 3'd1;
    localparam [2:0] ST_RUN    = 3'd2;
    localparam [2:0] ST_ABORT  = 3'd3;
    localparam [2:0] ST_REPORT = 3'd4;

    reg [2:0] r_state;
    reg r_sched_start, r_core_start, r_clear;
    reg r_read_aad_started, r_read_aad_done, r_read_src_started, r_read_src_done;
    reg r_aad_retired;
    reg r_write_started, r_write_done, r_core_done, r_core_auth;
    reg [7:0] r_error;
    reg r_abort_pending;
    reg [31:0] r_write_words_consumed;

    wire w_config_valid, w_sched_busy, w_sched_error, w_core_start_ready;
    wire [31:0] w_core_in, w_core_out;
    wire [2:0] w_core_in_count, w_core_out_count;
    wire w_core_in_aad, w_core_in_last, w_core_in_valid, w_core_in_ready;
    wire w_core_out_tag, w_core_out_last, w_core_out_valid, w_core_out_ready;
    wire w_core_done, w_core_auth;
    wire [127:0] w_scheduler_tag;
    wire [31:0] w_input_fifo_data, w_output_fifo_data;
    reg [127:0] r_tag;
    assign o_job_tag = r_tag;
    wire w_input_fifo_valid, w_input_fifo_ready, w_sched_read_ready;
    wire w_output_fifo_valid, w_output_fifo_ready, w_sched_write_valid;
    wire [31:0] w_sched_write_data;
    wire [4:0] w_input_count, w_output_count;
    wire w_abort_request, w_new_fault, w_all_complete;
    wire [31:0] w_write_words_expected;
    reg [7:0] w_new_error;

    aead_axi4f_validate u_validate (
        .i_aad_addr(i_aad_addr), .i_src_addr(i_src_addr), .i_dst_addr(i_dst_addr),
        .i_aad_len(i_aad_len), .i_payload_len(i_payload_len), .o_valid(w_config_valid)
    );

    assign o_clear_engines = r_clear;
    assign o_job_ready = (r_state == ST_IDLE) && !r_clear && w_core_start_ready;
    assign o_perf_input_starved = (r_state == ST_RUN) &&
                                  w_core_in_ready && !w_core_in_valid;
    assign o_perf_output_stalled = (r_state == ST_RUN) &&
                                   w_core_out_valid && !w_core_out_ready;
    assign o_read_addr = r_read_aad_done ? i_src_addr[39:0] : i_aad_addr[39:0];
    assign o_read_bytes = r_read_aad_done ? i_payload_len[31:0] : i_aad_len[31:0];
    assign o_read_request = (r_state == ST_RUN) && !i_abort && !r_abort_pending && (r_error == 0) &&
                            ((!r_read_aad_done && !r_read_aad_started) ||
                             (r_read_aad_done && r_aad_retired && !r_read_src_done && !r_read_src_started));
    assign o_write_addr = i_dst_addr[39:0];
    assign o_write_bytes = i_payload_len[31:0];
    assign o_write_request = (r_state == ST_RUN) && !i_abort && !r_abort_pending && (r_error == 0) &&
                             (i_payload_len != 0) && !r_write_started;
    // Abort/reset the private crypto/FIFO interfaces and drain AXI obligations.
    assign w_abort_request = (r_state == ST_ABORT) || r_abort_pending;
    assign o_read_abort = w_abort_request;
    assign o_write_abort = w_abort_request;

    aead_axi4f_fifo u_input_fifo (
        .i_clk(i_clk), .i_rst_n(i_rst_n), .i_clear(r_clear || w_abort_request),
        .i_data(i_read_data), .i_valid(i_read_valid && !w_abort_request),
        .o_ready(w_input_fifo_ready),
        .o_data(w_input_fifo_data), .o_valid(w_input_fifo_valid),
        .i_ready(w_abort_request ? 1'b1 : w_sched_read_ready), .o_count(w_input_count)
    );
    assign o_read_data_ready = w_abort_request ? 1'b1 : w_input_fifo_ready;

    aead_axi4f_fifo u_output_fifo (
        .i_clk(i_clk), .i_rst_n(i_rst_n),
        .i_clear(r_clear || (w_abort_request && !i_write_busy)),
        .i_data(w_sched_write_data), .i_valid(w_sched_write_valid && !w_abort_request),
        .o_ready(w_output_fifo_ready),
        .o_data(w_output_fifo_data), .o_valid(w_output_fifo_valid),
        .i_ready((w_abort_request && !i_write_busy) ? 1'b1 : i_write_data_ready),
        .o_count(w_output_count)
    );
    assign o_write_data = w_output_fifo_data;
    assign w_write_words_expected = (i_payload_len[31:0] + 32'd3) >> 2;
    assign o_write_data_valid = w_output_fifo_valid &&
                                (r_write_words_consumed < w_write_words_expected);

    aead_axi4f_scheduler u_scheduler (
        .i_clk(i_clk), .i_rst_n(i_rst_n), .i_clear(r_clear || w_abort_request),
        .i_flush(w_abort_request), .i_aad_bytes(i_aad_len[31:0]), .i_payload_bytes(i_payload_len[31:0]),
        .i_tag_in(i_tag_in), .i_mode_encrypt(i_mode_encrypt),
        .i_start(r_sched_start), .o_busy(w_sched_busy),
        .i_read_data(w_input_fifo_data), .i_read_valid(w_input_fifo_valid),
        .o_read_ready(w_sched_read_ready),
        .o_write_data(w_sched_write_data), .o_write_valid(w_sched_write_valid),
        .i_write_ready(w_output_fifo_ready),
        .o_core_data(w_core_in), .o_core_count(w_core_in_count), .o_core_aad(w_core_in_aad),
        .o_core_last(w_core_in_last), .o_core_valid(w_core_in_valid), .i_core_ready(w_core_in_ready),
        .i_core_data(w_core_out), .i_core_count(w_core_out_count), .i_core_tag(w_core_out_tag),
        .i_core_last(w_core_out_last), .i_core_valid(w_core_out_valid), .i_core_done(w_core_done),
        .o_core_ready(w_core_out_ready), .o_tag_out(w_scheduler_tag), .o_error(w_sched_error)
    );

    aead_cc20_p1305 u_core (
        .i_clk(i_clk), .i_rst_n(i_rst_n && !r_clear && !w_abort_request),
        .i_key(i_key), .i_nonce(i_nonce), .i_start(r_core_start),
        .i_mode(i_mode_encrypt), .o_start_ready(w_core_start_ready),
        .i_data(w_core_in), .i_data_byte_count(w_core_in_count), .i_is_aad(w_core_in_aad),
        .i_data_valid(w_core_in_valid), .o_data_ready(w_core_in_ready), .i_data_last(w_core_in_last),
        .o_data(w_core_out), .o_data_byte_count(w_core_out_count), .o_is_tag(w_core_out_tag),
        .o_data_last(w_core_out_last), .o_data_valid(w_core_out_valid),
        .i_data_ready(w_core_out_ready), .o_done(w_core_done), .o_auth_ok(w_core_auth)
    );

    always @(*) begin
        w_new_error = 0;
        if (i_read_fatal) begin
            w_new_error = 8'd4;
        end
        else if (i_write_fatal) begin
            w_new_error = 8'd5;
        end
        else if (i_read_error != 0 && i_read_error != 3) begin
            w_new_error = (i_read_error == 1) ? 8'd2 : 8'd4;
        end
        else if (i_write_error != 0 && i_write_error != 3) begin
            w_new_error = (i_write_error == 1) ? 8'd3 : 8'd5;
        end
        else if (w_sched_error) begin
            w_new_error = 8'd6;
        end
        else if (i_abort) begin
            w_new_error = 8'd7;
        end
    end
    assign w_new_fault = (w_new_error != 0);
    assign o_job_fault = r_abort_pending || w_new_fault;
    assign o_job_live_error = (r_error != 0) ? r_error : w_new_error;
    assign w_all_complete = r_read_aad_done && r_read_src_done && r_write_done &&
                            r_core_done && !i_read_busy && !i_write_busy &&
                            (w_input_count == 0) && (w_output_count == 0) && !w_sched_busy;

    always @(posedge i_clk) begin
        if (!i_rst_n) begin
            r_state <= ST_IDLE;
            r_sched_start <= 0;
            r_core_start <= 0;
            r_clear <= 0;
            r_read_aad_started <= 0;
            r_read_aad_done <= 0;
            r_aad_retired <= 0;
            r_read_src_started <= 0;
            r_read_src_done <= 0;
            r_write_started <= 0;
            r_write_done <= 0;
            r_core_done <= 0;
            r_core_auth <= 0;
            r_tag <= 0;
            r_error <= 0;
            r_abort_pending <= 0;
            r_write_words_consumed <= 0;
            o_job_done <= 0;
            o_job_auth <= 0;
            o_job_error <= 0;
            o_job_cycles <= 0;
        end
        else begin
            r_sched_start <= 0;
            r_core_start <= 0;
            r_clear <= 0;
            o_job_done <= 0;
            if (o_write_data_valid && i_write_data_ready) begin
                r_write_words_consumed <= r_write_words_consumed + 1'b1;
            end
            if (r_state != ST_IDLE && r_state != ST_REPORT) begin
                o_job_cycles <= o_job_cycles + 1'b1;
            end
            case (r_state)
                ST_IDLE: begin
                    if (i_start && o_job_ready) begin
                        o_job_cycles <= 0;
                        o_job_auth <= 0;
                        o_job_error <= 0;
                        r_error <= 0;
                        r_abort_pending <= 0;
                        r_write_words_consumed <= 0;
                        r_clear <= 1'b1;
                        r_read_aad_started <= 0;
                        r_read_aad_done <= (i_aad_len == 0);
                        r_aad_retired <= 0;
                        r_read_src_started <= 0;
                        r_read_src_done <= (i_payload_len == 0);
                        r_write_started <= 0;
                        r_write_done <= (i_payload_len == 0);
                        r_core_done <= 0;
                        r_core_auth <= 0;
                        r_tag <= 0;
                        if (!w_config_valid) begin
                            r_error <= 8'd1;
                            r_state <= ST_REPORT;
                        end
                        else begin
                            r_state <= ST_LAUNCH;
                        end
                    end
                end
                ST_LAUNCH: begin
                    if (r_clear) begin
                        // Clear per-engine sticky error latches before observing
                        // a new job's read/write result.
                    end
                    else if (w_new_fault) begin
                        r_error <= w_new_error;
                        r_abort_pending <= 1'b1;
                        r_state <= ST_ABORT;
                    end
                    else if (w_core_start_ready) begin
                        r_sched_start <= 1'b1;
                        r_core_start <= 1'b1;
                        r_state <= ST_RUN;
                    end
                end
                ST_RUN: begin
                    if (w_core_in_valid && w_core_in_ready && w_core_in_aad && w_core_in_last)
                        r_aad_retired <= 1'b1;
                    if (o_read_request && i_read_ready) begin
                        if (!r_read_aad_done) r_read_aad_started <= 1'b1;
                        else r_read_src_started <= 1'b1;
                    end
                    if (i_read_done) begin
                        if (r_read_aad_started && !r_read_aad_done) r_read_aad_done <= 1'b1;
                        else if (r_read_src_started && !r_read_src_done) r_read_src_done <= 1'b1;
                    end
                    if (o_write_request && i_write_ready) r_write_started <= 1'b1;
                    if (i_write_done) r_write_done <= 1'b1;
                    if (w_core_done) begin
                        r_core_done <= 1'b1;
                        r_core_auth <= w_core_auth;
                        r_tag <= w_scheduler_tag;
                    end
                    if (w_new_fault && !r_abort_pending) begin
                        r_error <= w_new_error;
                        r_abort_pending <= 1'b1;
                    end
                    if (r_abort_pending || w_new_fault) begin
                        r_state <= ST_ABORT;
                    end
                    else if (w_all_complete) begin
                        r_state <= ST_REPORT;
                    end
                end
                ST_ABORT: begin
                    // ABORT can arrive on the edge following the core's
                    // one-cycle DONE pulse; retain its already-produced tag.
                    if (w_core_done) begin
                        r_core_done <= 1'b1;
                        r_core_auth <= w_core_auth;
                        r_tag <= w_scheduler_tag;
                    end
                    // Engines remain asserted ABORT until their committed bus
                    // traffic finishes. Fatal quarantine deliberately cannot
                    // reach this condition without coordinated fabric reset.
                    if (!i_read_busy && !i_write_busy) begin
                        r_abort_pending <= 1'b0;
                        r_clear <= 1'b1;
                        r_state <= ST_REPORT;
                    end
                end
                ST_REPORT: begin
                    o_job_error <= r_error;
                    o_job_auth <= (r_error == 0) && r_core_auth;
                    o_job_done <= 1'b1;
                    r_state <= ST_IDLE;
                end
                default: begin
                    r_error <= 8'd6;
                    r_state <= ST_ABORT;
                end
            endcase
        end
    end
endmodule

`default_nettype wire
