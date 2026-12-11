`timescale 1ns / 1ps

//------------------------------------------------------------------------------
// File name   : tb_aead_dma.v
// Author      : Asle307
// Project     : myCC20P1305
// Description : System testbench of aead_dma over AXI4-Lite and AXI4-Stream;
//               checks data, tags, cadence and handshakes.
//------------------------------------------------------------------------------
`default_nettype none

module tb_aead_dma #(
    parameter USE_DSP = 1,
    parameter FAULT_STALL_MODE = 0
);
    localparam integer LP_CLK_PERIOD       = 10;
    localparam integer LP_MAX_BEATS        = 2048;
    localparam integer LP_CASE_WATCHDOG    = 200000;
    localparam [5:0]   LP_CTRL             = 6'h00;
    localparam [5:0]   LP_STAT             = 6'h04;
    localparam [5:0]   LP_AAD_LEN          = 6'h08;
    localparam [5:0]   LP_PL_LEN           = 6'h0c;
    localparam [5:0]   LP_KEY0             = 6'h10;
    localparam [5:0]   LP_NONCE0           = 6'h30;

    reg          r_clk;
    reg          r_rst_n;
    reg  [ 31:0] r_s_axi_wdata;
    reg  [  5:0] r_s_axi_awaddr;
    reg  [  5:0] r_s_axi_araddr;
    reg  [  3:0] r_s_axi_wstrb;
    reg          r_s_axi_awvalid;
    wire         w_s_axi_awready;
    reg          r_s_axi_wvalid;
    wire         w_s_axi_wready;
    wire [  1:0] w_s_axi_bresp;
    wire         w_s_axi_bvalid;
    reg          r_s_axi_bready;
    reg          r_s_axi_arvalid;
    wire         w_s_axi_arready;
    wire [ 31:0] w_s_axi_rdata;
    wire [  1:0] w_s_axi_rresp;
    wire         w_s_axi_rvalid;
    reg          r_s_axi_rready;

    reg  [127:0] r_s_axis_tdata;
    reg  [ 15:0] r_s_axis_tkeep;
    reg          r_s_axis_tvalid;
    wire         w_s_axis_tready;
    reg          r_s_axis_tlast;
    wire [127:0] w_m_axis_tdata;
    wire [ 15:0] w_m_axis_tkeep;
    wire         w_m_axis_tvalid;
    reg          r_m_axis_tready;
    wire         w_m_axis_tlast;
    wire         w_mon_tvalid;
    wire [127:0] w_mon_tdata;
    wire [15:0]  w_mon_tkeep;
    wire         w_mon_tlast;
    wire         w_inject_fault;

    reg  [127:0] r_in_data [0:LP_MAX_BEATS-1];
    reg  [ 15:0] r_in_keep [0:LP_MAX_BEATS-1];
    reg          r_in_last [0:LP_MAX_BEATS-1];
    reg  [127:0] r_exp_data [0:LP_MAX_BEATS-1];
    reg  [ 15:0] r_exp_keep [0:LP_MAX_BEATS-1];
    reg          r_exp_last [0:LP_MAX_BEATS-1];
    reg  [ 31:0] r_key_word [0:7];
    reg  [ 31:0] r_nonce_word [0:2];

    reg  [8*128-1:0] r_case_name;
    reg  [8*512-1:0] r_case_file;
    reg  [127:0] r_prev_data;
    reg  [ 15:0] r_prev_keep;
    reg          r_prev_last;
    reg          r_prev_stalled;
    reg [8*128-1:0] r_only_case;
    reg          r_fault_injected;
    reg  [ 31:0] r_prng;

    integer fd;
    integer rc;
    integer r_mode;
    integer r_aad_len;
    integer r_pl_len;
    integer r_exp_auth_ok;
    integer r_exp_err_frame;
    integer r_bp_mode;
    integer r_do_soft_rst;
    integer r_in_count;
    integer r_out_count;
    integer r_in_idx;
    integer r_out_idx;
    integer r_cycles;
    integer r_case_errors;
    integer r_total_errors;
    integer r_case_count;
    integer r_stall_checks;
    integer r_cycle_total;
    integer r_case_start_cycle;
    integer r_stream_start_cycle;
    integer r_stream_end_cycle;
    integer r_watchdog;
    integer i;
    integer r_stat;
    integer r_status_polls;
    integer r_stream_started;
    real    r_cyc_per_16b;

    aead_dma #(
        .USE_DSP (USE_DSP)
    ) u_dut (
        .i_clk           (r_clk),
        .i_rst_n         (r_rst_n),
        .s_axi_wdata     (r_s_axi_wdata),
        .s_axi_awaddr    (r_s_axi_awaddr),
        .s_axi_araddr    (r_s_axi_araddr),
        .s_axi_wstrb      (r_s_axi_wstrb),
        .s_axi_awvalid   (r_s_axi_awvalid),
        .s_axi_awready   (w_s_axi_awready),
        .s_axi_wvalid    (r_s_axi_wvalid),
        .s_axi_wready    (w_s_axi_wready),
        .s_axi_bresp     (w_s_axi_bresp),
        .s_axi_bvalid    (w_s_axi_bvalid),
        .s_axi_bready    (r_s_axi_bready),
        .s_axi_arvalid   (r_s_axi_arvalid),
        .s_axi_arready   (w_s_axi_arready),
        .s_axi_rdata     (w_s_axi_rdata),
        .s_axi_rresp     (w_s_axi_rresp),
        .s_axi_rvalid    (w_s_axi_rvalid),
        .s_axi_rready    (r_s_axi_rready),
        .s_axis_tdata    (r_s_axis_tdata),
        .s_axis_tkeep    (r_s_axis_tkeep),
        .s_axis_tvalid   (r_s_axis_tvalid),
        .s_axis_tready   (w_s_axis_tready),
        .s_axis_tlast    (r_s_axis_tlast),
        .m_axis_tdata    (w_m_axis_tdata),
        .m_axis_tkeep    (w_m_axis_tkeep),
        .m_axis_tvalid   (w_m_axis_tvalid),
        .m_axis_tready   (r_m_axis_tready),
        .m_axis_tlast    (w_m_axis_tlast)
    );

    assign w_inject_fault = (FAULT_STALL_MODE != 0) && r_prev_stalled && !r_fault_injected;
    assign w_mon_tvalid = (w_inject_fault && FAULT_STALL_MODE == 3) ? 1'b0 : w_m_axis_tvalid;
    assign w_mon_tdata = (w_inject_fault && FAULT_STALL_MODE == 1) ?
                         (w_m_axis_tdata ^ 128'd1) : w_m_axis_tdata;
    assign w_mon_tkeep = (w_inject_fault && FAULT_STALL_MODE == 4) ?
                         (w_m_axis_tkeep ^ 16'd1) : w_m_axis_tkeep;
    assign w_mon_tlast = (w_inject_fault && FAULT_STALL_MODE == 2) ? ~w_m_axis_tlast : w_m_axis_tlast;

    initial begin
        r_clk = 1'b0;
        forever #(LP_CLK_PERIOD / 2) r_clk = ~r_clk;
    end

    always @(posedge r_clk) begin
        r_cycle_total = r_cycle_total + 1;
    end

    task axi_write;
        input [5:0] addr;
        input [31:0] data;
        begin
            r_s_axi_wstrb = 4'hf;
            r_s_axi_bready = 1'b1;
            if (addr[2]) begin
                @(negedge r_clk);
                r_s_axi_wdata = data;
                r_s_axi_wvalid = 1'b1;
                while (!w_s_axi_wready) @(posedge r_clk);
                @(posedge r_clk);
                @(negedge r_clk);
                r_s_axi_wvalid = 1'b0;
                repeat (2) @(negedge r_clk);
                r_s_axi_awaddr = addr;
                r_s_axi_awvalid = 1'b1;
                while (!w_s_axi_awready) @(posedge r_clk);
                @(posedge r_clk);
                @(negedge r_clk);
                r_s_axi_awvalid = 1'b0;
            end
            else begin
                @(negedge r_clk);
                r_s_axi_awaddr = addr;
                r_s_axi_awvalid = 1'b1;
                while (!w_s_axi_awready) @(posedge r_clk);
                @(posedge r_clk);
                @(negedge r_clk);
                r_s_axi_awvalid = 1'b0;
                repeat (2) @(negedge r_clk);
                r_s_axi_wdata = data;
                r_s_axi_wvalid = 1'b1;
                while (!w_s_axi_wready) @(posedge r_clk);
                @(posedge r_clk);
                @(negedge r_clk);
                r_s_axi_wvalid = 1'b0;
            end
            r_watchdog = 0;
            while (!w_s_axi_bvalid && r_watchdog < 100) begin
                @(posedge r_clk);
                r_watchdog = r_watchdog + 1;
            end
            if (!w_s_axi_bvalid) begin
                $display("FAIL %0s: AXI write response timeout", r_case_name);
                r_case_errors = r_case_errors + 1;
            end
            else if (w_s_axi_bresp !== 2'b00) begin
                $display("FAIL %0s: AXI BRESP=%b", r_case_name, w_s_axi_bresp);
                r_case_errors = r_case_errors + 1;
            end
            @(posedge r_clk);
        end
    endtask

    task axi_read;
        input [5:0] addr;
        output [31:0] value;
        begin
            value = 32'd0;
            r_s_axi_rready = 1'b1;
            @(negedge r_clk);
            r_s_axi_araddr = addr;
            r_s_axi_arvalid = 1'b1;
            r_watchdog = 0;
            while (!w_s_axi_arready && r_watchdog < 100) begin
                @(posedge r_clk);
                r_watchdog = r_watchdog + 1;
            end
            if (!w_s_axi_arready) begin
                $display("FAIL %0s: AXI read address timeout", r_case_name);
                r_case_errors = r_case_errors + 1;
            end
            @(posedge r_clk);
            @(negedge r_clk);
            r_s_axi_arvalid = 1'b0;
            r_watchdog = 0;
            while (!w_s_axi_rvalid && r_watchdog < 100) begin
                @(posedge r_clk);
                r_watchdog = r_watchdog + 1;
            end
            if (!w_s_axi_rvalid) begin
                $display("FAIL %0s: AXI read response timeout", r_case_name);
                r_case_errors = r_case_errors + 1;
            end
            else begin
                value = w_s_axi_rdata;
                if (w_s_axi_rresp !== 2'b00) begin
                    $display("FAIL %0s: AXI RRESP=%b", r_case_name, w_s_axi_rresp);
                    r_case_errors = r_case_errors + 1;
                end
            end
            @(posedge r_clk);
        end
    endtask

    task load_case;
        begin
            rc = $fscanf(fd, "%s %d %d %d %d %d %d %d %d %d\n",
                         r_case_name, r_mode, r_aad_len, r_pl_len,
                         r_exp_auth_ok, r_exp_err_frame, r_bp_mode, r_do_soft_rst,
                         r_in_count, r_out_count);
            if (rc == 10) begin
                rc = $fscanf(fd, "%h %h %h %h %h %h %h %h\n",
                    r_key_word[0], r_key_word[1], r_key_word[2], r_key_word[3],
                    r_key_word[4], r_key_word[5], r_key_word[6], r_key_word[7]);
                if (rc != 8) begin
                    $display("FAIL: malformed key record for %0s", r_case_name);
                    r_total_errors = r_total_errors + 1;
                    r_in_count = 0;
                    r_out_count = 0;
                end
                rc = $fscanf(fd, "%h %h %h\n", r_nonce_word[0], r_nonce_word[1], r_nonce_word[2]);
                if (rc != 3) begin
                    $display("FAIL: malformed nonce record for %0s", r_case_name);
                    r_total_errors = r_total_errors + 1;
                    r_in_count = 0;
                    r_out_count = 0;
                end
                if (r_in_count < 0 || r_in_count > LP_MAX_BEATS ||
                    r_out_count < 0 || r_out_count > LP_MAX_BEATS) begin
                    $display("FAIL: beat count exceeds limit in %0s", r_case_name);
                    r_total_errors = r_total_errors + 1;
                    r_in_count = 0;
                    r_out_count = 0;
                end
                for (i = 0; i < r_in_count; i = i + 1) begin
                    rc = $fscanf(fd, "%h %h %d\n", r_in_data[i], r_in_keep[i], r_in_last[i]);
                    if (rc != 3) begin
                        $display("FAIL: malformed input beat %0d in %0s", i, r_case_name);
                        r_total_errors = r_total_errors + 1;
                    end
                end
                for (i = 0; i < r_out_count; i = i + 1) begin
                    rc = $fscanf(fd, "%h %h %d\n", r_exp_data[i], r_exp_keep[i], r_exp_last[i]);
                    if (rc != 3) begin
                        $display("FAIL: malformed expected beat %0d in %0s", i, r_case_name);
                        r_total_errors = r_total_errors + 1;
                    end
                end
                rc = 10;
            end
        end
    endtask

    task configure_case;
        begin
            axi_write(LP_AAD_LEN, r_aad_len);
            axi_write(LP_PL_LEN, r_pl_len);
            for (i = 0; i < 8; i = i + 1) begin
                axi_write(LP_KEY0 + i * 4, r_key_word[i]);
            end
            for (i = 0; i < 3; i = i + 1) begin
                axi_write(LP_NONCE0 + i * 4, r_nonce_word[i]);
            end
            axi_write(LP_CTRL, (r_mode << 1) | 1);
        end
    endtask

    task run_stream;
        begin
            r_in_idx = 0;
            r_out_idx = 0;
            r_cycles = 0;
            r_stream_started = 0;
            r_stream_start_cycle = -1;
            r_stream_end_cycle = -1;
            r_prev_stalled = 1'b0;
            r_s_axis_tvalid = 1'b0;
            r_s_axis_tdata = 128'd0;
            r_s_axis_tkeep = 16'd0;
            r_s_axis_tlast = 1'b0;
            r_m_axis_tready = 1'b1;
            r_prng = 32'h9e3779b9 ^ r_pl_len ^ (r_aad_len << 8) ^ r_mode;
            r_watchdog = 0;
            while ((r_in_idx < r_in_count || r_out_idx < r_out_count) &&
                   r_watchdog < LP_CASE_WATCHDOG) begin
                @(negedge r_clk);
                r_prng = {r_prng[30:0], r_prng[31] ^ r_prng[21] ^ r_prng[1] ^ r_prng[0]};
                if (!r_s_axis_tvalid && r_in_idx < r_in_count) begin
                    if (r_bp_mode != 1 || r_prng[1:0] != 2'b00) begin
                        r_s_axis_tdata = r_in_data[r_in_idx];
                        r_s_axis_tkeep = r_in_keep[r_in_idx];
                        r_s_axis_tlast = r_in_last[r_in_idx];
                        r_s_axis_tvalid = 1'b1;
                    end
                end
                if (FAULT_STALL_MODE != 0 && !r_fault_injected && w_m_axis_tvalid) begin
                    r_m_axis_tready = 1'b0;
                end
                else if (r_bp_mode == 1) begin
                    r_m_axis_tready = r_prng[4:2] != 3'b000;
                end
                else if (r_bp_mode == 2) begin
                    r_m_axis_tready = (r_watchdog % 13) == 0;
                end
                else begin
                    r_m_axis_tready = 1'b1;
                end
                @(posedge r_clk);
                r_cycles = r_cycles + 1;
                r_watchdog = r_watchdog + 1;

                if (r_prev_stalled) begin
                    r_stall_checks = r_stall_checks + 1;
                end
                if (r_prev_stalled &&
                    (w_mon_tvalid !== 1'b1 || w_mon_tdata !== r_prev_data ||
                     w_mon_tkeep !== r_prev_keep || w_mon_tlast !== r_prev_last)) begin
                    $display("FAIL %0s: output changed while stalled", r_case_name);
                    r_case_errors = r_case_errors + 1;
                end
                if (w_inject_fault) begin
                    r_fault_injected = 1'b1;
                end
                r_prev_stalled = w_m_axis_tvalid && !r_m_axis_tready;
                if (r_prev_stalled) begin
                    r_prev_data = w_m_axis_tdata;
                    r_prev_keep = w_m_axis_tkeep;
                    r_prev_last = w_m_axis_tlast;
                end

                if (r_s_axis_tvalid && w_s_axis_tready) begin
                    if (!r_stream_started) begin
                        r_stream_started = 1;
                        r_stream_start_cycle = r_cycle_total;
                    end
                    r_in_idx = r_in_idx + 1;
                    r_s_axis_tvalid = 1'b0;
                end
                if (w_m_axis_tvalid && r_m_axis_tready) begin
                    if (!r_stream_started) begin
                        r_stream_started = 1;
                        r_stream_start_cycle = r_cycle_total;
                    end
                    if (r_out_idx >= r_out_count) begin
                        $display("FAIL %0s: unexpected output beat %0d", r_case_name, r_out_idx);
                        r_case_errors = r_case_errors + 1;
                    end
                    else if (w_m_axis_tdata !== r_exp_data[r_out_idx] ||
                             w_m_axis_tkeep !== r_exp_keep[r_out_idx] ||
                             w_m_axis_tlast !== r_exp_last[r_out_idx]) begin
                        $display("FAIL %0s beat %0d: got data=%032h keep=%04h last=%b; expected data=%032h keep=%04h last=%b",
                                 r_case_name, r_out_idx, w_m_axis_tdata, w_m_axis_tkeep, w_m_axis_tlast,
                                 r_exp_data[r_out_idx], r_exp_keep[r_out_idx], r_exp_last[r_out_idx]);
                        r_case_errors = r_case_errors + 1;
                    end
                    r_out_idx = r_out_idx + 1;
                    if (r_out_idx == r_out_count) r_stream_end_cycle = r_cycle_total;
                end
            end
            @(negedge r_clk);
            r_s_axis_tvalid = 1'b0;
            r_m_axis_tready = 1'b1;
            if (r_in_idx != r_in_count || r_out_idx != r_out_count) begin
                $display("FAIL %0s: stream timeout in=%0d/%0d out=%0d/%0d",
                         r_case_name, r_in_idx, r_in_count, r_out_idx, r_out_count);
                r_case_errors = r_case_errors + 1;
            end
        end
    endtask

    task wait_done;
        begin
            r_status_polls = 0;
            r_stat = 0;
            while ((r_stat[1] !== 1'b1) && r_status_polls < 2000) begin
                axi_read(LP_STAT, r_stat);
                r_status_polls = r_status_polls + 1;
            end
            if (!r_stat[1]) begin
                $display("FAIL %0s: STAT.DONE timeout, STAT=%08h", r_case_name, r_stat);
                r_case_errors = r_case_errors + 1;
            end
        end
    endtask

    task wait_busy;
        begin
            r_status_polls = 0;
            r_stat = 0;
            while ((r_stat[0] !== 1'b1) && r_status_polls < 2000) begin
                axi_read(LP_STAT, r_stat);
                r_status_polls = r_status_polls + 1;
            end
            if (!r_stat[0]) begin
                $display("FAIL %0s: STAT.BUSY timeout, STAT=%08h", r_case_name, r_stat);
                r_case_errors = r_case_errors + 1;
            end
            else if (r_stat[1] || r_stat[2] || r_stat[3]) begin
                $display("FAIL %0s: START did not clear sticky STAT flags: %08h", r_case_name, r_stat);
                r_case_errors = r_case_errors + 1;
            end
        end
    endtask

    task run_case;
        begin
            r_case_errors = 0;
            if (r_do_soft_rst != 0) begin
                axi_write(LP_CTRL, 32'h00000004);
                repeat (3) @(posedge r_clk);
            end
            axi_read(LP_STAT, r_stat);
            if (r_stat[0]) begin
                $display("FAIL %0s: peripheral still busy before START: %08h", r_case_name, r_stat);
                r_case_errors = r_case_errors + 1;
            end
            configure_case;
            wait_busy;
            r_case_start_cycle = r_cycle_total;
            run_stream;
            repeat (8) begin
                @(posedge r_clk);
                if (w_m_axis_tvalid && r_m_axis_tready) begin
                    $display("FAIL %0s: trailing output beat after expected count", r_case_name);
                    r_case_errors = r_case_errors + 1;
                end
            end
            wait_done;
            if (r_stat[0] !== 1'b0 || r_stat[1] !== 1'b1 ||
                r_stat[2] !== r_exp_auth_ok[0] || r_stat[3] !== r_exp_err_frame[0]) begin
                $display("FAIL %0s: STAT=%08h expected BUSY=0 DONE=1 AUTH_OK=%0d ERR_FRAME=%0d",
                         r_case_name, r_stat, r_exp_auth_ok, r_exp_err_frame);
                r_case_errors = r_case_errors + 1;
            end
            if (r_pl_len > 0) begin
                r_cyc_per_16b = (r_cycle_total - r_case_start_cycle) / ((r_pl_len + 15) / 16.0);
            end
            else begin
                r_cyc_per_16b = 0.0;
            end
            $display("CASE %0s total_cycles=%0d stream_cycles=%0d cyc_per_16b=%0.3f auth_ok=%0d err_frame=%0d errors=%0d",
                     r_case_name, r_cycle_total - r_case_start_cycle,
                     (r_stream_end_cycle >= r_stream_start_cycle && r_stream_start_cycle >= 0) ?
                     r_stream_end_cycle - r_stream_start_cycle + 1 : 0,
                     r_cyc_per_16b, r_stat[2], r_stat[3], r_case_errors);
            r_total_errors = r_total_errors + r_case_errors;
            r_case_count = r_case_count + 1;
        end
    endtask

    task check_active_reset;
        integer cycles;
        begin
            axi_write(LP_AAD_LEN, 32'd32);
            axi_write(LP_CTRL, 32'h00000003);
            wait_busy;

            @(negedge r_clk);
            r_s_axis_tdata = 128'd1;
            r_s_axis_tkeep = 16'hffff;
            r_s_axis_tvalid = 1'b1;
            @(posedge r_clk);
            cycles = 0;
            while (!w_s_axis_tready && cycles < 500) begin
                @(posedge r_clk);
                cycles = cycles + 1;
            end
            if (w_s_axis_tready !== 1'b1) begin
                $display("FAIL: first AAD beat timed out before active reset");
                r_case_errors = r_case_errors + 1;
            end
            @(negedge r_clk);
            r_s_axis_tvalid = 1'b0;

            axi_read(LP_STAT, r_stat);
            if (r_stat[3:0] !== 4'b0001) begin
                $display("FAIL: expected BUSY before active reset, STAT=%08h", r_stat);
                r_case_errors = r_case_errors + 1;
            end
            axi_write(LP_CTRL, 32'h00000004);
            axi_read(LP_STAT, r_stat);
            if (r_stat[3:0] !== 4'b0000 || w_m_axis_tvalid !== 1'b0) begin
                $display("FAIL: expected idle engine after active reset, STAT=%08h", r_stat);
                r_case_errors = r_case_errors + 1;
            end
            r_total_errors = r_total_errors + r_case_errors;
        end
    endtask

    initial begin
        r_rst_n = 1'b0;
        r_s_axi_wdata = 32'd0;
        r_s_axi_awaddr = 6'd0;
        r_s_axi_araddr = 6'd0;
        r_s_axi_wstrb = 4'hf;
        r_s_axi_awvalid = 1'b0;
        r_s_axi_wvalid = 1'b0;
        r_s_axi_bready = 1'b0;
        r_s_axi_arvalid = 1'b0;
        r_s_axi_rready = 1'b0;
        r_s_axis_tdata = 128'd0;
        r_s_axis_tkeep = 16'd0;
        r_s_axis_tvalid = 1'b0;
        r_s_axis_tlast = 1'b0;
        r_m_axis_tready = 1'b0;
        r_cycle_total = 0;
        r_total_errors = 0;
        r_case_count = 0;
        r_stall_checks = 0;
        r_fault_injected = 1'b0;
        r_only_case = 0;
        if (!$value$plusargs("ONLY_CASE=%s", r_only_case)) begin
            // Run all cases by default.
        end
        r_case_errors = 0;
        r_prev_stalled = 1'b0;
        r_watchdog = 0;
        r_case_file = "dv/vectors/dma_suite/dma_cases.txt";
        if (!$value$plusargs("CASE_FILE=%s", r_case_file)) begin
            // Use the default manifest path.
        end
        repeat (5) @(posedge r_clk);
        r_rst_n = 1'b1;
        repeat (3) @(posedge r_clk);
        if (r_only_case == 0 && FAULT_STALL_MODE == 0) begin
            check_active_reset;
        end

        fd = $fopen(r_case_file, "r");
        if (fd == 0) begin
            $display("FAIL: cannot open case manifest %0s", r_case_file);
            $finish;
        end
        load_case;
        while (rc == 10) begin
            if (r_in_count > LP_MAX_BEATS || r_out_count > LP_MAX_BEATS) begin
                $display("FAIL %0s: fixture exceeds 2048-beat storage", r_case_name);
                r_total_errors = r_total_errors + 1;
            end
            else begin
                if (r_only_case == 0 || r_case_name == r_only_case) begin
                    run_case;
                end
            end
            load_case;
        end
        $fclose(fd);
        if (r_case_count == 0) begin
            $display("FAIL: empty case manifest");
            r_total_errors = r_total_errors + 1;
        end
        if (r_total_errors == 0) begin
            $display("ALL_TESTS_PASS: %0d cases, USE_DSP=%0d, stall_checks=%0d", r_case_count, USE_DSP, r_stall_checks);
        end
        else begin
            $display("TESTS_FAILED: %0d errors across %0d cases", r_total_errors, r_case_count);
        end
        $finish;
    end

    initial begin
        repeat (50000000) @(posedge r_clk);
        $display("FAIL: global watchdog timeout");
        $finish;
    end
endmodule

`default_nettype wire
