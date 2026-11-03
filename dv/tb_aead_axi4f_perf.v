`timescale 1ns / 1ps

module tb_aead_axi4f_perf;
    reg i_clk = 0, i_rst_n = 0;
    reg i_start = 0, i_done = 0, i_error = 0;
    reg i_input_starved = 0, i_output_stalled = 0;
    reg i_axi_read_beat = 0, i_axi_write_beat = 0;
    reg i_axi_read_burst = 0, i_axi_write_burst = 0, i_axi_stall = 0;
    wire [31:0] o_input_starved_cycles, o_output_stalled_cycles;
    wire [31:0] o_axi_read_beats, o_axi_write_beats;
    wire [31:0] o_axi_read_bursts, o_axi_write_bursts;
    wire [31:0] o_axi_stall_cycles, o_error_count;
    integer checks = 0;

    always #2.5 i_clk = ~i_clk;

    aead_axi4f_perf dut (
        .i_clk(i_clk), .i_rst_n(i_rst_n),
        .i_start(i_start), .i_done(i_done), .i_error(i_error),
        .i_input_starved(i_input_starved), .i_output_stalled(i_output_stalled),
        .i_axi_read_beat(i_axi_read_beat), .i_axi_write_beat(i_axi_write_beat),
        .i_axi_read_burst(i_axi_read_burst), .i_axi_write_burst(i_axi_write_burst),
        .i_axi_stall(i_axi_stall),
        .o_input_starved_cycles(o_input_starved_cycles),
        .o_output_stalled_cycles(o_output_stalled_cycles),
        .o_axi_read_beats(o_axi_read_beats), .o_axi_write_beats(o_axi_write_beats),
        .o_axi_read_bursts(o_axi_read_bursts), .o_axi_write_bursts(o_axi_write_bursts),
        .o_axi_stall_cycles(o_axi_stall_cycles), .o_error_count(o_error_count)
    );

    task check;
        input condition;
        input [1023:0] message;
        begin
            checks = checks + 1;
            if (condition !== 1'b1) begin
                $display("FAIL performance counters: %0s at %0t", message, $time);
                $finish;
            end
        end
    endtask

    task step;
        begin
            @(posedge i_clk);
            #1;
        end
    endtask

    initial begin
        repeat (2) step;
        @(negedge i_clk); i_rst_n = 1;
        @(negedge i_clk); i_start = 1;
        step;
        check(o_input_starved_cycles == 0 && o_output_stalled_cycles == 0 &&
              o_axi_read_beats == 0 && o_axi_write_beats == 0 &&
              o_axi_read_bursts == 0 && o_axi_write_bursts == 0 &&
              o_axi_stall_cycles == 0 && o_error_count == 0,
              "start clears per-job counters");

        @(negedge i_clk);
        i_start = 0;
        i_input_starved = 1;
        i_output_stalled = 0;
        i_axi_read_beat = 1;
        i_axi_read_burst = 1;
        i_axi_stall = 1;
        step;
        @(negedge i_clk);
        i_input_starved = 0;
        i_axi_read_beat = 0;
        i_axi_read_burst = 0;
        i_output_stalled = 1;
        i_axi_write_beat = 1;
        i_axi_write_burst = 1;
        step;
        @(negedge i_clk);
        i_input_starved = 1;
        i_output_stalled = 0;
        i_axi_stall = 0;
        i_axi_read_beat = 1;
        i_axi_read_burst = 1;
        i_axi_write_beat = 1;
        i_axi_write_burst = 1;
        step;
        @(negedge i_clk);
        i_input_starved = 0;
        i_output_stalled = 0;
        i_axi_read_beat = 0;
        i_axi_write_beat = 0;
        i_axi_read_burst = 0;
        i_axi_write_burst = 0;
        i_axi_stall = 1;
        i_done = 1;
        step;
        check(o_input_starved_cycles == 2 && o_output_stalled_cycles == 1,
              "core stall cycle definitions");
        check(o_axi_read_beats == 2 && o_axi_write_beats == 2 &&
              o_axi_read_bursts == 2 && o_axi_write_bursts == 2,
              "AXI handshake and burst counts");
        check(o_axi_stall_cycles == 3 && o_error_count == 0,
              "combined stall-cycle count");

        @(negedge i_clk);
        i_done = 0;
        i_axi_stall = 0;
        i_axi_write_beat = 1;
        i_axi_write_burst = 1;
        step;
        check(o_axi_write_beats == 2 && o_axi_write_bursts == 2,
              "completed job counters freeze");

        @(negedge i_clk);
        i_axi_write_beat = 0;
        i_axi_write_burst = 0;
        i_start = 1;
        step;
        @(negedge i_clk);
        i_start = 0;
        i_done = 1;
        i_error = 1;
        step;
        check(o_input_starved_cycles == 0 && o_output_stalled_cycles == 0 &&
              o_axi_read_beats == 0 && o_axi_write_beats == 0 &&
              o_axi_read_bursts == 0 && o_axi_write_bursts == 0 &&
              o_axi_stall_cycles == 0 && o_error_count == 1,
              "new job reset and cumulative first error");

        @(negedge i_clk);
        i_done = 0;
        i_error = 0;
        i_start = 1;
        step;
        @(negedge i_clk);
        i_start = 0;
        i_done = 1;
        i_error = 1;
        step;
        check(o_error_count == 2, "error count accumulates across jobs");

        @(negedge i_clk); i_rst_n = 0;
        step;
        check(o_error_count == 0 && o_axi_stall_cycles == 0,
              "hardware reset clears cumulative and per-job counters");
        $display("PASS performance counters: %0d checks", checks);
        $finish;
    end

    initial begin
        repeat (100) @(posedge i_clk);
        $display("FAIL performance counters: timeout");
        $finish;
    end
endmodule
