`timescale 1ns / 1ps
// Independently authored randomized reader/memory scoreboard.
module tb_axi4_full_read_random;
    reg clk = 0, rst = 0, req_valid = 0, abort_req = 0, out_ready = 0;
    reg [39:0] req_addr = 0;
    reg [31:0] req_bytes = 0;
    wire req_ready, out_valid, busy, done, fatal;
    wire [31:0] out_data;
    wire [ 2:0] error;
    wire [39:0] araddr;
    wire [ 5:0] arid;
    wire [ 7:0] arlen;
    wire [2:0] arsize, arprot;
    wire [1:0] arburst;
    wire [3:0] arcache;
    wire arlock, arvalid, rready;
    reg arready = 0;
    reg [31:0] rdata = 0;
    reg [5:0] rid = 0;
    reg [1:0] rresp = 0;
    reg rlast = 0, rvalid = 0;

    axi4_full_read dut (
        .i_clk(clk),
        .i_rst_n(rst),
        .i_request_addr(req_addr),
        .i_request_bytes(req_bytes),
        .i_request_valid(req_valid),
        .o_request_ready(req_ready),
        .i_abort(abort_req),
        .o_data(out_data),
        .o_data_valid(out_valid),
        .i_data_ready(out_ready),
        .o_error(error),
        .o_busy(busy),
        .o_done(done),
        .o_fatal(fatal),
        .m_axi_araddr(araddr),
        .m_axi_arid(arid),
        .m_axi_arlen(arlen),
        .m_axi_arsize(arsize),
        .m_axi_arburst(arburst),
        .m_axi_arcache(arcache),
        .m_axi_arprot(arprot),
        .m_axi_arlock(arlock),
        .m_axi_arvalid(arvalid),
        .m_axi_arready(arready),
        .m_axi_rdata(rdata),
        .m_axi_rid(rid),
        .m_axi_rresp(rresp),
        .m_axi_rlast(rlast),
        .m_axi_rvalid(rvalid),
        .m_axi_rready(rready)
    );
    always #5 clk = ~clk;
    integer seed = 32'h1275, random_value, test_case, accepted, produced, expected_words;
    integer bus_words, burst_len, burst_word, n;
    reg active = 0, r_accepted = 0;
    reg [39:0] start_addr, expect_addr, bus_addr, burst_addr;
    reg out_was_stalled = 0, ar_was_stalled = 0;
    reg [31:0] last_out;
    reg [47:0] last_ar;

    always @(posedge clk) begin
        if (rst) begin
            r_accepted = rvalid && rready;
            if (ar_was_stalled && (!arvalid || {araddr, arlen} !== last_ar)) begin
                $display("FAIL AR stable");
                $finish;
            end
            if (out_was_stalled && (!out_valid || out_data !== last_out)) begin
                $display("FAIL OUT stable");
                $finish;
            end
            ar_was_stalled = arvalid && !arready;
            last_ar = {araddr, arlen};
            out_was_stalled = out_valid && !out_ready;
            last_out = out_data;
            if (arvalid && arready) begin
                if (active) begin
                    $display("FAIL overlapping read");
                    $finish;
                end
                if (araddr !== bus_addr || arid!==0 || arsize!=2 || arburst!=1 || arlen>15 ||
       ({1'b0,araddr[11:0]} + ((arlen+1)*4) > 4096)) begin
                    $display("FAIL AR addr=%h expect=%h len=%0d", araddr, bus_addr, arlen);
                    $finish;
                end
                active = 1;
                burst_addr = araddr;
                burst_len = arlen + 1;
                burst_word = 0;
                bus_addr = bus_addr + burst_len * 4;
                bus_words = bus_words + burst_len;
            end
            if (rvalid && rready) begin
                if (!active) begin
                    $display("FAIL R without request");
                    $finish;
                end
                burst_word = burst_word + 1;
                if (burst_word == burst_len) active = 0;
            end
            if (out_valid && out_ready) begin
                if (out_data !== (expect_addr[31:0] ^ 32'hb14c9def)) begin
                    $display("FAIL data case=%0d index=%0d got=%h exp=%h", test_case, produced,
                             out_data, (expect_addr[31:0] ^ 32'hb14c9def));
                    $finish;
                end
                produced = produced + 1;
                expect_addr = expect_addr + 4;
            end
        end
    end

    always @(negedge clk) begin
        if (rst) begin
            random_value = $random(seed);
            arready = (random_value & 3) != 0;
            random_value = $random(seed);
            out_ready = (random_value & 3) != 0;
            if (!rvalid || r_accepted) begin
                random_value = $random(seed);
                if (active && (random_value & 3) != 0) begin
                    rvalid = 1;
                    rdata = (burst_addr + burst_word * 4) ^ 32'hb14c9def;
                    rid = 0;
                    rresp = 0;
                    rlast = (burst_word == burst_len - 1);
                end else begin
                    rvalid = 0;
                    rlast  = 0;
                end
            end
        end
    end

    initial begin
        repeat (2) @(negedge clk);
        rst = 1;
        for (test_case = 0; test_case < 120; test_case = test_case + 1) begin
            random_value = $random(seed);
            n = (random_value & 255);
            case (test_case % 4)
                0: start_addr = 40'h0000000ff8;
                1: start_addr = 40'h0000000ffc;
                2: start_addr = 40'h0000001000;
                3: start_addr = 40'h0000001ffc;
            endcase
            expected_words = (n + 3) / 4;
            produced = 0;
            bus_words = 0;
            expect_addr = start_addr;
            bus_addr = start_addr;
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
            if(error || fatal || busy || produced!=expected_words || bus_words!=expected_words) begin
                $display(
                    "FAIL result case=%0d err=%0d fat=%0d busy=%0d out=%0d bus=%0d expected=%0d",
                    test_case, error, fatal, busy, produced, bus_words, expected_words);
                $finish;
            end
        end
        $display("PASS independent read: 120 randomized lengths/backpressure cases");
        $finish;
    end
    initial begin
        repeat (500000) @(posedge clk);
        $display("FAIL timeout case=%0d", test_case);
        $finish;
    end
endmodule
