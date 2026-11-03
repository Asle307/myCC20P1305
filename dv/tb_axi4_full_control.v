`timescale 1ns / 1ps

module tb_axi4_full_control;
    reg clk = 0;
    reg rst_n = 0;
    always #2.5 clk = ~clk;

    reg [15:0] awaddr = 0, araddr = 0;
    reg [3:0] awid = 0, arid = 0;
    reg [7:0] awlen = 0, arlen = 0;
    reg [2:0] awsize = 2, arsize = 2;
    reg [1:0] awburst = 1, arburst = 1;
    reg awlock = 0, awvalid = 0, arlock = 0, arvalid = 0;
    wire awready, arready;
    reg [31:0] wdata = 0;
    reg [3:0] wstrb = 0;
    reg wlast = 0, wvalid = 0;
    wire wready;
    wire [3:0] bid, rid;
    wire [1:0] bresp, rresp;
    wire bvalid, rvalid, rlast;
    reg bready = 0, rready = 0;
    wire [31:0] rdata;

    wire [255:0] key;
    wire [127:0] tag_in;
    wire [95:0] nonce;
    wire [63:0] aad_addr, src_addr, dst_addr, aad_len, payload_len;
    wire mode, start, abort_req, irq;
    reg [127:0] job_tag = 0;
    reg [63:0] job_cycles = 0;
    reg [7:0] job_error = 0, job_live_error = 0;
    reg job_fault = 0;
    reg job_ready = 1, job_done = 0, job_auth = 0;
    integer starts = 0, aborts = 0, checks = 0;
    reg b_stalled = 0, r_stalled = 0;
    reg [5:0] b_hold;
    reg [38:0] r_hold;
    reg [31:0] value;
    reg test_lock = 0;

    axi4_full_control #(.C_AXI_ID_WIDTH(4)) dut (
        .i_clk(clk), .i_rst_n(rst_n),
        .s_axi_awaddr(awaddr), .s_axi_awid(awid), .s_axi_awlen(awlen),
        .s_axi_awsize(awsize), .s_axi_awburst(awburst), .s_axi_awlock(awlock),
        .s_axi_awuser(16'd0),
        .s_axi_awvalid(awvalid), .s_axi_awready(awready),
        .s_axi_wdata(wdata), .s_axi_wstrb(wstrb), .s_axi_wlast(wlast),
        .s_axi_wvalid(wvalid), .s_axi_wready(wready),
        .s_axi_bid(bid), .s_axi_bresp(bresp), .s_axi_bvalid(bvalid), .s_axi_bready(bready),
        .s_axi_araddr(araddr), .s_axi_arid(arid), .s_axi_arlen(arlen),
        .s_axi_arsize(arsize), .s_axi_arburst(arburst), .s_axi_arlock(arlock),
        .s_axi_aruser(16'd0),
        .s_axi_arvalid(arvalid), .s_axi_arready(arready),
        .s_axi_rdata(rdata), .s_axi_rid(rid), .s_axi_rresp(rresp),
        .s_axi_rlast(rlast), .s_axi_rvalid(rvalid), .s_axi_rready(rready),
        .o_key(key), .o_tag_in(tag_in), .o_nonce(nonce),
        .o_aad_addr(aad_addr), .o_src_addr(src_addr), .o_dst_addr(dst_addr),
        .o_aad_len(aad_len), .o_payload_len(payload_len),
        .o_mode_encrypt(mode), .o_start(start), .o_abort(abort_req), .o_irq(irq),
        .i_job_tag(job_tag), .i_job_cycles(job_cycles), .i_job_error(job_error),
        .i_metric_input_starved(32'd101), .i_metric_output_stalled(32'd202),
        .i_metric_axi_read_beats(32'd303), .i_metric_axi_write_beats(32'd404),
        .i_metric_axi_read_bursts(32'd505), .i_metric_axi_write_bursts(32'd606),
        .i_metric_axi_stall_cycles(32'd707), .i_metric_error_count(32'd808),
        .i_job_live_error(job_live_error), .i_job_fault(job_fault),
        .i_job_ready(job_ready), .i_job_done(job_done), .i_job_auth_ok(job_auth)
    );

    task check;
        input condition;
        input [1023:0] message;
        begin
            checks = checks + 1;
            if (condition !== 1'b1) begin
                $display("FAIL control: %0s at %0t", message, $time);
                $finish;
            end
        end
    endtask

    always @(posedge clk) begin
        if (!rst_n) begin
            b_stalled = 0;
            r_stalled = 0;
        end
        else begin
            if (b_stalled) begin
                check(bvalid && {bid,bresp} === b_hold, "B changed under stall");
            end
            if (r_stalled) begin
                check(rvalid && {rid,rresp,rlast,rdata} === r_hold, "R changed under stall");
            end
            b_stalled = bvalid && !bready;
            r_stalled = rvalid && !rready;
            b_hold = {bid,bresp};
            r_hold = {rid,rresp,rlast,rdata};
            if (start) starts = starts + 1;
            if (abort_req) aborts = aborts + 1;
        end
    end

    task automatic send_aw;
        input [15:0] addr;
        input [3:0] id;
        input [7:0] len;
        input [2:0] size;
        begin
            @(negedge clk);
            awaddr = addr; awid = id; awlen = len; awsize = size;
            awburst = 1; awlock = test_lock; awvalid = 1;
            @(posedge clk);
            while (!awready) @(posedge clk);
            @(negedge clk); awvalid = 0;
        end
    endtask

    task automatic send_w;
        input [31:0] data;
        input [3:0] strb;
        input last;
        begin
            @(negedge clk);
            wdata = data; wstrb = strb; wlast = last; wvalid = 1;
            @(posedge clk);
            while (!wready) @(posedge clk);
            @(negedge clk); wvalid = 0;
        end
    endtask

    task automatic get_b;
        input [3:0] id;
        input [1:0] response;
        begin
            wait (bvalid);
            check(bid === id && bresp === response, "B ID or response");
            repeat (4) @(negedge clk);
            bready = 1;
            @(negedge clk); bready = 0;
        end
    endtask

    // order -1: W before AW; +1: AW before W; 0: simultaneous.
    task automatic write_one;
        input [15:0] addr;
        input [31:0] data;
        input [3:0] strb;
        input integer order;
        input [1:0] response;
        begin
            fork
                begin
                    if (order < 0) repeat (4) @(negedge clk);
                    send_aw(addr, 4'ha, 0, 2);
                end
                begin
                    if (order > 0) repeat (4) @(negedge clk);
                    send_w(data, strb, 1);
                end
            join
            get_b(4'ha, response);
        end
    endtask

    task automatic read_one;
        input [15:0] addr;
        input [1:0] response;
        output [31:0] data;
        begin
            @(negedge clk);
            araddr = addr; arid = 4'h6; arlen = 0; arsize = 2;
            arburst = 1; arlock = test_lock; arvalid = 1;
            @(posedge clk);
            while (!arready) @(posedge clk);
            @(negedge clk); arvalid = 0;
            wait (rvalid);
            data = rdata;
            check(rid === 4'h6 && rresp === response && rlast, "read ID/response/LAST");
            repeat (5) @(negedge clk);
            rready = 1;
            @(negedge clk); rready = 0;
        end
    endtask

    initial begin
        repeat (25000) @(posedge clk);
        $display("FAIL control: timeout");
        $finish;
    end

    initial begin
        repeat (4) @(negedge clk);
        rst_n = 1;
        read_one(16'h80, 0, value);
        check(value == 32'h01022010, "version");
        read_one(16'h04, 0, value);
        check(value == 1, "initial READY");
        read_one(16'h84, 0, value); check(value == 101, "input-starved metric");
        read_one(16'h88, 0, value); check(value == 202, "output-stalled metric");
        read_one(16'h8c, 0, value); check(value == 303, "read-beat metric");
        read_one(16'h90, 0, value); check(value == 404, "write-beat metric");
        read_one(16'h94, 0, value); check(value == 505, "read-burst metric");
        read_one(16'h98, 0, value); check(value == 606, "write-burst metric");
        read_one(16'h9c, 0, value); check(value == 707, "AXI stall metric");
        read_one(16'ha0, 0, value); check(value == 808, "error-count metric");
        write_one(16'h84, 32'hffffffff, 4'hf, 0, 2);
        read_one(16'h84, 0, value); check(value == 101, "metric is read-only");

        write_one(16'h28, 32'h11223344, 4'hf, -1, 0);
        write_one(16'h28, 32'haabbccdd, 4'b0101, 1, 0);
        read_one(16'h28, 0, value);
        check(value == 32'h11bb33dd && nonce[31:0] == value, "byte lane merge");
        write_one(16'h08, 32'hdeadbeef, 4'hf, 0, 0);
        read_one(16'h08, 0, value);
        check(value == 0 && key[31:0] == 32'hdeadbeef, "key write-only");
        write_one(16'h28, 0, 0, 0, 0);
        check(nonce[31:0] == 32'h11bb33dd, "zero strobe no-op");
        write_one(16'h04, 0, 0, 0, 2);
        write_one(16'h29, 32'h12345678, 4'hf, 0, 2);
        read_one(16'h29, 2, value);
        read_one(16'ha4, 2, value);

        // Unsupported burst consumes every promised beat and has no side effects.
        send_aw(16'h28, 4'hd, 3, 2);
        send_w(32'h11111111, 4'hf, 0);
        send_w(32'h22222222, 4'hf, 0);
        send_w(32'h33333333, 4'hf, 0);
        send_w(32'h44444444, 4'hf, 1);
        get_b(4'hd, 2);
        check(nonce[31:0] == 32'h11bb33dd, "burst caused register side effect");

        fork
            send_aw(16'h28, 4'h7, 0, 2);
            send_w(32'h55555555, 4'hf, 0);
        join
        get_b(4'h7, 2);
        check(nonce[31:0] == 32'h11bb33dd, "bad WLAST caused side effect");

        // Unsupported read burst returns exactly four error beats, retaining ID.
        @(negedge clk);
        araddr = 16'h28; arid = 4'h9; arlen = 3; arsize = 2; arvalid = 1;
        @(posedge clk); while (!arready) @(posedge clk);
        @(negedge clk); arvalid = 0;
        begin : drain_read
            integer beat;
            for (beat = 0; beat < 4; beat = beat + 1) begin
                wait (rvalid);
                check(rid == 4'h9 && rresp == 2 && rdata == 0 &&
                      rlast == (beat == 3), "unsupported read beat");
                repeat (2) @(negedge clk);
                rready = 1;
                @(negedge clk); rready = 0;
            end
        end

        // Exclusive monitoring is unsupported; the access still operates
        // normally and returns OKAY, never EXOKAY.
        test_lock = 1;
        write_one(16'h2c, 32'h1234abcd, 4'hf, 0, 0);
        read_one(16'h2c, 0, value);
        check(value == 32'h1234abcd, "exclusive access behaves normally");
        read_one(16'ha4, 2, value);
        test_lock = 0;

        write_one(16'h70, 3, 4'hf, 0, 0);
        write_one(16'h00, 3, 4'hf, 0, 0);
        repeat (3) @(negedge clk);
        check(starts == 1 && mode && !irq, "START or mode");
        write_one(16'h28, 32'hffffffff, 4'hf, 0, 2);
        write_one(16'h00, 3, 4'hf, 0, 2);
        check(nonce[31:0] == 32'h11bb33dd, "busy configuration changed");
        job_tag = 128'hffeeddccbbaa99887766554433221100;
        job_cycles = 64'h1234567887654321;
        job_auth = 1; // Even a faulty asserted input must not authenticate encrypt.
        @(negedge clk); job_done = 1;
        @(negedge clk); job_done = 0;
        read_one(16'h04, 0, value);
        check(value[2] && !value[1] && !value[3] && !value[4] && irq, "job completion");
        read_one(16'h5c, 0, value);
        check(value == 32'h33221100, "tag low word");
        read_one(16'h68, 0, value);
        check(value == 32'hffeeddcc, "tag high word");
        read_one(16'h78, 0, value);
        check(value == 32'h87654321, "cycles low");
        read_one(16'h7c, 0, value);
        check(value == 32'h12345678, "cycles high");
        write_one(16'h6c, 3, 4'hf, 0, 0);
        check(!irq, "IRQ clear");

        write_one(16'h00, 1, 4'hf, 0, 0);
        job_live_error = 2;
        @(negedge clk); job_fault = 1;
        @(negedge clk); job_fault = 0;
        read_one(16'h04, 0, value);
        check(value[1] && value[4] && !value[2] && !value[3],
              "fatal error visible while BUSY");
        read_one(16'h74, 0, value);
        check(value == 2, "live error code");
        write_one(16'h00, 16, 4'hf, 0, 2);
        job_error = 2; job_auth = 1;
        @(negedge clk); job_done = 1;
        @(negedge clk); job_done = 0;
        read_one(16'h04, 0, value);
        check(value[2] && value[4] && !value[3], "failed job result");
        write_one(16'h00, 16, 4'hf, 0, 0);
        read_one(16'h04, 0, value);
        check(!value[2] && !value[3] && !value[4], "error clear invalidates result");
        job_live_error = 0; job_error = 0; job_auth = 0;

        write_one(16'h00, 1, 4'hf, 0, 0);
        write_one(16'h00, 8, 4'hf, 0, 0);
        repeat (3) @(negedge clk);
        check(aborts == 1, "ABORT pulse");
        write_one(16'h00, 8, 4'hf, 0, 2);
        job_error = 7;
        @(negedge clk); job_done = 1;
        @(negedge clk); job_done = 0;
        read_one(16'h74, 0, value);
        check(value == 7 && irq, "abort completion error");
        read_one(16'h04, 0, value);
        check(!value[3] && value[4], "error cannot report authentication success");
        read_one(16'h5c, 0, value);
        check(value == 0, "tag disclosed after decrypt/error");
        write_one(16'h00, 16, 4'hf, 0, 0);
        read_one(16'h04, 0, value);
        check(!value[4] && !value[3] && !value[2],
              "clearing error must invalidate the failed result");
        // AXI reset must suppress stalled response VALID immediately.
        fork
            send_aw(16'h28, 4'h3, 0, 2);
            send_w(32'habcdef01, 4'hf, 1);
        join
        wait (bvalid);
        @(negedge clk);
        araddr = 16'h80; arid = 4'h4; arlen = 0; arsize = 2;
        arburst = 1; arlock = 0; arvalid = 1;
        @(posedge clk); while (!arready) @(posedge clk);
        @(negedge clk); arvalid = 0;
        wait (rvalid);
        @(negedge clk); #1 rst_n = 0;
        #1 check(!bvalid && !rvalid, "reset must immediately suppress AXI VALID");
        repeat (3) @(negedge clk);
        rst_n = 1;
        @(negedge clk);
        check(!bvalid && !rvalid, "reset left stale responses");
        read_one(16'h80, 0, value);
        check(value == 32'h01022010, "register recovery after reset");
        $display("PASS AXI4-Full control: %0d checks", checks);
        $finish;
    end
endmodule
