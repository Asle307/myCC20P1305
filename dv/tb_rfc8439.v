`default_nettype none
//------------------------------------------------------------------------------
// File name   : tb_rfc8439.v
// Author      : Asle307
// Project     : myCC20P1305
// Description : Common AEAD stream scoreboard, protocol checks and cycle counters.
//------------------------------------------------------------------------------
`timescale 1ns/1ps
module tb_rfc8439;
    reg          r_clk;
    reg          r_rst_n;

    reg  [255:0] r_key;
    reg  [127:0] r_tag_in;
    reg  [ 95:0] r_nonce;
    reg  [ 31:0] r_aad_len, r_msg_len;
    reg          r_decrypt, r_cmd_valid;
    wire         w_cmd_ready;

    reg  [127:0] r_data;
    reg          r_valid;
    wire         w_ready;

    wire [127:0] w_data;
    wire [ 15:0] w_keep;
    wire         w_last, w_valid;
    reg          r_ready;

    wire [127:0] w_tag;
    wire         w_auth_ok, w_tag_valid;
    reg          r_tag_ready;

    reg [127:0] r_input [0:1039];
    reg [127:0] r_expected [0:1023];
    reg [127:0] r_expected_tag;
    reg         r_expected_ok, r_stress, r_measure;

    integer fd, count, test_id, index, fields;
    integer aad_beats, beats, sent, received, cycle, start_at, middle_at;
    integer data_stalls, tag_stalls, gaps;
    real cadence, overhead;
    reg [144:0] r_held_data;
    reg [128:0] r_held_tag;
    reg         r_wait_data, r_wait_tag, r_done;

    wire [15:0] w_tail_mask;
    assign w_tail_mask = (r_msg_len[3:0] == 4'd0) ? 16'hffff :
                         (16'h0001 << r_msg_len[3:0]) - 16'h0001;

`ifdef TB_SELFTEST
    // Replay only: no cipher or DUT. Known spacing exercises the metric math.
    reg [127:0] r_replay;
    reg         r_offer, r_result;
    assign w_cmd_ready = r_cmd_valid;
    assign w_ready     = !r_stress || (cycle % 3 != 0);
    assign w_data      = r_replay;
    assign w_keep      = (received == beats - 1) ? w_tail_mask : 16'hffff;
    assign w_last      = (received == beats - 1);
    assign w_valid     = r_offer;
    assign w_tag       = r_expected_tag ^ $test$plusargs("tag") ^
                         ($test$plusargs("hold_result") && r_wait_tag);
    assign w_auth_ok   = r_expected_ok ^ $test$plusargs("auth");
    assign w_tag_valid = r_result;
`else
    aead_top u_dut (
        .i_clk       (r_clk),
        .i_rst_n     (r_rst_n),

        .i_key       (r_key),
        .i_tag       (r_tag_in),
        .i_nonce     (r_nonce),
        .i_aad_len   (r_aad_len),
        .i_msg_len   (r_msg_len),
        .i_decrypt   (r_decrypt),
        .i_cmd_valid (r_cmd_valid),
        .o_cmd_ready (w_cmd_ready),

        .i_data      (r_data),
        .i_valid     (r_valid),
        .o_ready     (w_ready),

        .o_data      (w_data),
        .o_keep      (w_keep),
        .o_last      (w_last),
        .o_valid     (w_valid),
        .i_ready     (r_ready),

        .o_tag       (w_tag),
        .o_auth_ok   (w_auth_ok),
        .o_tag_valid (w_tag_valid),
        .i_tag_ready (r_tag_ready)
    );
`endif

    always #5 r_clk = ~r_clk;

    task fail;
        input [159:0] reason;
        begin
            $display("FAIL %0s case=%0d cycle=%0d in=%0d out=%0d", reason, test_id, cycle, sent, received);
            $finish;
        end
    endtask

    task read_case;
        begin
            fields = $fscanf(fd, "%d %d %d %d %d %d", r_decrypt, r_expected_ok,
                             r_stress, r_measure, r_aad_len, r_msg_len);
            if (fields != 6 || r_aad_len > 256 || r_msg_len > 16384) begin
                fail("length");
            end
            fields = $fscanf(fd, "%h %h %h %h", r_key, r_nonce, r_tag_in, r_expected_tag);
            if (fields != 4) begin
                fail("metadata");
            end
            aad_beats = (r_aad_len + 15) / 16;
            beats     = (r_msg_len + 15) / 16;
            for (index = 0; index < aad_beats + beats; index = index + 1) begin
                if ($fscanf(fd, "%h", r_input[index]) != 1) begin
                    fail("input_vector");
                end
            end
            for (index = 0; index < beats; index = index + 1) begin
                if ($fscanf(fd, "%h", r_expected[index]) != 1) begin
                    fail("output_vector");
                end
            end
        end
    endtask

    // Drive only on falling edges. Never retract a pending input offer.
    task drive;
        begin
            if (!r_valid && sent < aad_beats + beats) begin
                if (r_stress && (gaps == 0 || (cycle + test_id) % 5 < 2)) begin
                    gaps = gaps + 1;
                end
                else begin
                    r_data  = r_input[sent];
                    r_valid = 1'b1;
                end
            end
            r_ready     = !r_stress || (data_stalls >= 2 && cycle % 7 >= 3);
            r_tag_ready = !r_stress || tag_stalls >= 2;
`ifdef TB_SELFTEST
            r_offer = (sent > aad_beats + received && cycle >= 7 + 4 * received);
            r_result = (sent == aad_beats + beats && received == beats);
            if ($test$plusargs("timeout")) begin
                r_result = 1'b0;
            end
            if (r_offer) begin
                r_replay = r_expected[received];
                if ($test$plusargs("data") || ($test$plusargs("stall") && r_wait_data)) begin
                    r_replay = ~r_replay;
                end
            end
`endif
        end
    endtask

    task sample;
        begin
            if ((^{w_valid, w_tag_valid, w_ready, w_cmd_ready}) === 1'bx) begin
                fail("unknown_control");
            end
            if (w_cmd_ready) begin
                fail("busy_ready");
            end
            if (r_wait_data && (!w_valid || {w_data, w_keep, w_last} !== r_held_data)) begin
                fail("stall");
            end
            if (r_wait_tag && (!w_tag_valid || {w_tag, w_auth_ok} !== r_held_tag)) begin
                fail("tag_stall");
            end
            r_wait_data = w_valid && !r_ready;
            r_wait_tag  = w_tag_valid && !r_tag_ready;
            if (r_wait_data) begin
                r_held_data = {w_data, w_keep, w_last};
                data_stalls = data_stalls + 1;
            end
            if (r_wait_tag) begin
                r_held_tag = {w_tag, w_auth_ok};
                tag_stalls = tag_stalls + 1;
            end
            if (w_tag_valid) begin
                if (sent != aad_beats + beats || received != beats || w_valid) begin
                    fail("early_tag");
                end
                if (w_auth_ok !== r_expected_ok) begin
                    fail("auth");
                end
                if (w_tag !== r_expected_tag) begin
                    fail("tag");
                end
                r_done = r_tag_ready;
            end
            if (r_valid && w_ready) begin
                sent = sent + 1;
                r_valid <= 1'b0;
            end
            if (w_valid) begin
                if (received >= beats || sent <= aad_beats + received) begin
                    fail("extra_output");
                end
                if (w_last !== (received == beats - 1) ||
                    w_keep !== (received == beats - 1 ? w_tail_mask : 16'hffff)) begin
                    fail("framing");
                end
                if (w_data !== r_expected[received]) begin
                    fail("data");
                end
                if (r_ready) begin
                    // Same phase in two 64-byte bursts, excluding warmup and drain.
                    if (r_measure && received == beats / 4) begin
                        middle_at = cycle;
                    end
                    if (r_measure && received == 3 * beats / 4) begin
                        cadence = (cycle - middle_at) * 2.0 / beats;
                    end
                    received = received + 1;
                end
            end
        end
    endtask

    task run_case;
        begin
            sent = 0;
            received = 0;
            cycle = 0;
            data_stalls = 0;
            tag_stalls = 0;
            gaps = 0;
            r_wait_data = 1'b0;
            r_wait_tag = 1'b0;
            r_done = 1'b0;
            r_cmd_valid = 1'b1;
            r_ready = !r_stress;
            r_tag_ready = !r_stress;
            @(posedge r_clk);
            while (w_cmd_ready !== 1'b1) begin
                if (cycle > 1024 || w_valid !== 1'b0 || w_tag_valid !== 1'b0) begin
                    fail("command");
                end
                cycle = cycle + 1;
                @(posedge r_clk);
            end
            if (w_valid !== 1'b0 || w_tag_valid !== 1'b0) begin
                fail("idle_output");
            end
            start_at = cycle;
            @(negedge r_clk);
            r_cmd_valid = 1'b0;
            // A core sampling a key or tag after the command must fail.
            r_key = ~r_key;
            r_nonce = ~r_nonce;
            r_tag_in = ~r_tag_in;
            while (!r_done) begin
                cycle = cycle + 1;
                if (cycle - start_at > 2048 + 128 * (aad_beats + beats)) begin
                    fail("timeout");
                end
                drive;
                @(posedge r_clk);
                sample;
                @(negedge r_clk);
            end
            if (r_stress && (tag_stalls < 2 || (beats != 0 && data_stalls < 2))) begin
                fail("coverage");
            end
            if (r_stress && aad_beats + beats > 16 && gaps == 0) begin
                fail("input_gaps");
            end
            if (r_measure) begin
                overhead = (cycle - start_at) - beats * cadence;
                $display("METRIC %0d %0d %0d %0.6f %0.6f", r_msg_len, r_decrypt,
                         cycle - start_at, cadence, overhead);
            end
`ifdef TB_SELFTEST
            r_result = 1'b0;
`endif
        end
    endtask

    initial begin
        r_clk = 1'b0;
        r_rst_n = 1'b0;
        r_valid = 1'b0;
        r_cmd_valid = 1'b0;
        r_ready = 1'b0;
        r_tag_ready = 1'b0;
`ifdef TB_SELFTEST
        r_offer  = 1'b0;
        r_result = 1'b0;
`endif
        fd = $fopen("vectors.txt", "r");
        if (!fd || $fscanf(fd, "%d", count) != 1 || count < 1) begin
            fail("vectors");
        end
        repeat (3) @(negedge r_clk);
        r_rst_n = 1'b1;
        for (test_id = 0; test_id < count; test_id = test_id + 1) begin
            read_case;
            run_case;
        end
        repeat (4) begin
            @(posedge r_clk);
            if (w_valid !== 1'b0 || w_tag_valid !== 1'b0) begin
                fail("trailing_output");
            end
        end
        $fclose(fd);
`ifdef TB_SELFTEST
        $display("TB_SELFTEST_OK cases=%0d", count);
`else
        $display("AEAD_PASS cases=%0d", count);
`endif
        $finish;
    end
endmodule
`default_nettype wire
