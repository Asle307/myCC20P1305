`timescale 1ns / 1ps
// Independently authored randomized writer/memory scoreboard.
module tb_axi4_full_write_random;
    reg clk = 0, rst = 0, req_valid = 0, abort_req = 0, data_valid = 0;
    reg [39:0] req_addr = 0;
    reg [31:0] req_bytes = 0, data = 0;
    wire req_ready, data_ready, busy, done, fatal;
    wire [ 2:0] error;
    wire [39:0] awaddr;
    wire [ 5:0] awid;
    wire [ 7:0] awlen;
    wire [2:0] awsize, awprot;
    wire [1:0] awburst;
    wire [3:0] awcache;
    wire awlock, awvalid;
    reg awready = 0;
    wire [31:0] wdata;
    wire [3:0] wstrb;
    wire wlast, wvalid;
    reg wready = 0;
    reg [5:0] bid = 0;
    reg [1:0] bresp = 0;
    reg bvalid = 0;
    wire bready;

    axi4_full_write dut (
        .i_clk(clk),
        .i_rst_n(rst),
        .i_request_addr(req_addr),
        .i_request_bytes(req_bytes),
        .i_request_valid(req_valid),
        .o_request_ready(req_ready),
        .i_abort(abort_req),
        .i_data(data),
        .i_data_valid(data_valid),
        .o_data_ready(data_ready),
        .o_error(error),
        .o_busy(busy),
        .o_done(done),
        .o_fatal(fatal),
        .m_axi_awaddr(awaddr),
        .m_axi_awid(awid),
        .m_axi_awlen(awlen),
        .m_axi_awsize(awsize),
        .m_axi_awburst(awburst),
        .m_axi_awcache(awcache),
        .m_axi_awprot(awprot),
        .m_axi_awlock(awlock),
        .m_axi_awvalid(awvalid),
        .m_axi_awready(awready),
        .m_axi_wdata(wdata),
        .m_axi_wstrb(wstrb),
        .m_axi_wlast(wlast),
        .m_axi_wvalid(wvalid),
        .m_axi_wready(wready),
        .m_axi_bid(bid),
        .m_axi_bresp(bresp),
        .m_axi_bvalid(bvalid),
        .m_axi_bready(bready)
    );
    always #5 clk = ~clk;
    integer seed = 32'h61ac, rv, test_case, expected_words, produced, written;
    integer burst_len, burst_word, n, completed_bursts, aw_bursts;
    reg active = 0, need_b = 0, data_accepted = 0, b_accepted = 0;
    reg [39:0] start_addr, bus_addr;
    reg aw_was_stalled = 0, w_was_stalled = 0;
    reg [47:0] last_aw;
    reg [36:0] last_w;
    reg [ 3:0] expected_strobe;

    always @(posedge clk) begin
        if (rst) begin
            data_accepted = data_valid && data_ready;
            b_accepted = bvalid && bready;
            if (aw_was_stalled && (!awvalid || {awaddr, awlen} !== last_aw)) begin
                $display("FAIL AW stable");
                $finish;
            end
            if (w_was_stalled && (!wvalid || {wdata, wstrb, wlast} !== last_w)) begin
                $display("FAIL W stable");
                $finish;
            end
            aw_was_stalled = awvalid && !awready;
            last_aw = {awaddr, awlen};
            w_was_stalled = wvalid && !wready;
            last_w = {wdata, wstrb, wlast};
            if (data_valid && data_ready) produced = produced + 1;
            if (awvalid && awready) begin
                if (active || need_b) begin
                    $display("FAIL outstanding AW");
                    $finish;
                end
                if(awaddr !== bus_addr || awid!==0 || awsize!=2 || awburst!=1 || awlen>15 ||
       ({1'b0,awaddr[11:0]} + ((awlen+1)*4) > 4096)) begin
                    $display("FAIL AW case=%0d addr=%h expect=%h len=%0d", test_case, awaddr,
                             bus_addr, awlen);
                    $finish;
                end
                active = 1;
                burst_len = awlen + 1;
                burst_word = 0;
                bus_addr = bus_addr + burst_len * 4;
                aw_bursts = aw_bursts + 1;
            end
            if (wvalid && wready) begin
                if (!active) begin
                    $display("FAIL W without AW");
                    $finish;
                end
                if (written == expected_words - 1 && (n % 4) != 0)
                    expected_strobe = (1 << (n % 4)) - 1;
                else expected_strobe = 4'hf;
                if(wdata !== (32'h75aa0b19 ^ written) || wstrb !== expected_strobe ||
      wlast !== (burst_word==burst_len-1)) begin
                    $display("FAIL W case=%0d word=%0d data=%h strb=%h expstrb=%h last=%d",
                             test_case, written, wdata, wstrb, expected_strobe, wlast);
                    $finish;
                end
                written = written + 1;
                burst_word = burst_word + 1;
                if (burst_word == burst_len) begin
                    active = 0;
                    need_b = 1;
                end
            end
            if (bvalid && bready) begin
                if (!need_b) begin
                    $display("FAIL unsolicited B");
                    $finish;
                end
                need_b = 0;
                completed_bursts = completed_bursts + 1;
            end
        end
    end

    always @(negedge clk) begin
        if (rst) begin
            rv = $random(seed);
            awready = (rv & 3) != 0;
            rv = $random(seed);
            wready = (rv & 3) != 0;
            if (!data_valid || data_accepted) begin
                rv = $random(seed);
                if (produced < expected_words && (rv & 3) != 0) begin
                    data_valid = 1;
                    data = 32'h75aa0b19 ^ produced;
                end else data_valid = 0;
            end
            if (!bvalid || b_accepted) begin
                rv = $random(seed);
                if (need_b && (rv & 3) != 0) begin
                    bvalid = 1;
                    bid = 0;
                    bresp = 0;
                end else bvalid = 0;
            end
        end
    end

    initial begin
        expected_words = 0;
        repeat (2) @(negedge clk);
        rst = 1;
        for (test_case = 0; test_case < 150; test_case = test_case + 1) begin
            rv = $random(seed);
            n  = (rv & 255);
            case (test_case % 4)
                0: start_addr = 40'h0000000ff8;
                1: start_addr = 40'h0000000ffc;
                2: start_addr = 40'h0000001000;
                3: start_addr = 40'h0000001ffc;
            endcase
            expected_words = (n + 3) / 4;
            produced = 0;
            written = 0;
            bus_addr = start_addr;
            aw_bursts = 0;
            completed_bursts = 0;
            @(negedge clk);
            req_addr  = start_addr;
            req_bytes = n;
            req_valid = 1;
            @(posedge clk);
            while (!req_ready) @(posedge clk);
            @(negedge clk);
            req_valid = 0;
            wait (done);
            @(negedge clk);
            if(error || fatal || busy || need_b || active || produced!=expected_words ||
     written!=expected_words || aw_bursts!=completed_bursts) begin
                $display(
                    "FAIL result case=%0d err=%d fat=%d busy=%d need_b=%d produced=%0d written=%0d expected=%0d AW=%0d B=%0d",
                    test_case, error, fatal, busy, need_b, produced, written, expected_words,
                    aw_bursts, completed_bursts);
                $finish;
            end
        end
        $display("PASS independent write: 150 randomized lengths/backpressure cases");
        $finish;
    end
    initial begin
        repeat (500000) @(posedge clk);
        $display("FAIL timeout case=%0d", test_case);
        $finish;
    end
endmodule
