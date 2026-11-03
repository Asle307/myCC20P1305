`timescale 1ns / 1ps

module tb_aead_axi4f_scheduler;
    reg clk = 0, rst_n = 0, clear = 0, sched_start = 0, core_start = 0;
    always #2.5 clk = ~clk;
    wire [31:0] core_in, core_out, write_data;
    wire [2:0] in_count, out_count;
    wire in_aad, in_last, in_valid, in_ready;
    wire out_tag, out_last, out_valid, out_ready;
    wire write_valid, sched_busy, sched_error, core_ready, core_done, auth_ok;
    wire [127:0] tag_out;
    reg [127:0] received_tag;
    reg [31:0] read_data = 0;
    reg read_valid = 0, write_ready = 0;
    wire read_ready;
    integer source_index, source_words, payload_words;
    integer output_index, cases = 0, cycle = 0, deadline;
    reg active = 0;

    aead_case_reader #(.FILE_NAME("suite_cases.txt")) fixture ();

    aead_axi4f_scheduler scheduler (
        .i_clk(clk), .i_rst_n(rst_n), .i_clear(clear), .i_flush(1'b0),
        .i_aad_bytes(fixture.r_aad_bytes), .i_payload_bytes(fixture.r_payload_bytes),
        .i_tag_in(received_tag), .i_mode_encrypt(fixture.r_encrypt),
        .i_start(sched_start), .o_busy(sched_busy),
        .i_read_data(read_data), .i_read_valid(read_valid), .o_read_ready(read_ready),
        .o_write_data(write_data), .o_write_valid(write_valid), .i_write_ready(write_ready),
        .o_core_data(core_in), .o_core_count(in_count), .o_core_aad(in_aad),
        .o_core_last(in_last), .o_core_valid(in_valid), .i_core_ready(in_ready),
        .i_core_data(core_out), .i_core_count(out_count), .i_core_tag(out_tag),
        .i_core_last(out_last), .i_core_valid(out_valid), .i_core_done(core_done),
        .o_core_ready(out_ready), .o_tag_out(tag_out), .o_error(sched_error)
    );
    aead_cc20_p1305 core (
        .i_clk(clk), .i_rst_n(rst_n),
        .i_key(fixture.r_key), .i_nonce(fixture.r_nonce), .i_start(core_start),
        .i_mode(fixture.r_encrypt), .o_start_ready(core_ready),
        .i_data(core_in), .i_data_byte_count(in_count), .i_is_aad(in_aad),
        .i_data_valid(in_valid), .o_data_ready(in_ready), .i_data_last(in_last),
        .o_data(core_out), .o_data_byte_count(out_count), .o_is_tag(out_tag),
        .o_data_last(out_last), .o_data_valid(out_valid), .i_data_ready(out_ready),
        .o_done(core_done), .o_auth_ok(auth_ok)
    );

    task check;
        input condition;
        input [1023:0] message;
        begin
            if (condition !== 1'b1) begin
                $display("FAIL scheduler case=%0d cycle=%0d: %0s", cases, cycle, message);
                $finish;
            end
        end
    endtask

    always @(negedge clk) begin
        write_ready = rst_n && (cycle % 7 >= 2);
        if (active) begin
            while (source_index < fixture.r_input_words &&
                   fixture.r_input_control[source_index][2:0] == 0)
                source_index = source_index + 1;
            if (source_index < source_words) begin
                read_data = fixture.r_input[source_index];
                read_valid = 1;
            end
            else begin
                read_valid = 0;
            end
        end
    end

    always @(posedge clk) begin
        cycle = cycle + 1;
        if (rst_n && active) begin
            check(cycle < deadline, "timeout");
            if (read_valid && read_ready) source_index = source_index + 1;
            if (write_valid && write_ready) begin
                check(output_index < payload_words, "extra payload output");
                check(write_data === fixture.r_expected[output_index], "payload mismatch");
                output_index = output_index + 1;
            end
        end
    end

    initial begin
        repeat (4) @(negedge clk);
        rst_n = 1;
        fixture.f_open();
        fixture.f_next();
        while (fixture.r_available) begin
            source_index = 0;
            output_index = 0;
            source_words = fixture.r_input_words - (fixture.r_encrypt ? 0 : 4);
            payload_words = (fixture.r_payload_bytes + 3) / 4;
            received_tag = 0;
            if (!fixture.r_encrypt) begin
                received_tag = {fixture.r_input[fixture.r_input_words-1],
                                fixture.r_input[fixture.r_input_words-2],
                                fixture.r_input[fixture.r_input_words-3],
                                fixture.r_input[fixture.r_input_words-4]};
            end
            deadline = cycle + 10000 + 200 * (fixture.r_aad_bytes + fixture.r_payload_bytes);
            @(negedge clk);
            check(core_ready, "core not ready");
            sched_start = 1;
            core_start = 1;
            active = 1;
            @(negedge clk);
            sched_start = 0;
            core_start = 0;
            wait (core_done);
            @(posedge clk);
            @(negedge clk);
            check(!sched_error && !sched_busy, "scheduler error or busy after done");
            check(output_index == payload_words, "missing payload output");
            check(auth_ok === fixture.r_auth_ok, "authentication mismatch");
            if (fixture.r_encrypt) begin
                check(tag_out === fixture.r_tag, "tag mismatch");
            end
            active = 0;
            cases = cases + 1;
            fixture.f_next();
        end
        check(cases == 484, "fixture count");
        $display("PASS AEAD scheduler: %0d independent fixture operations", cases);
        $finish;
    end
endmodule
