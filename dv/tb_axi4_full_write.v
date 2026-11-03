`timescale 1ns / 1ps

module tb_axi4_full_write;
    reg clk = 0, rst_n = 0;
    always #2.5 clk = ~clk;
    reg [39:0] req_addr = 0;
    reg [31:0] req_bytes = 0;
    reg req_valid = 0, abort_req = 0;
    wire req_ready, busy, done, fatal;
    wire [2:0] error;
    reg [31:0] data = 0;
    reg data_valid = 0;
    wire data_ready;
    wire [39:0] awaddr;
    wire [3:0] awid;
    wire [7:0] awlen;
    wire [2:0] awsize, awprot;
    wire [1:0] awburst;
    wire [3:0] awcache;
    wire awlock, awvalid;
    reg awready = 0;
    wire [31:0] wdata;
    wire [3:0] wstrb;
    wire wlast, wvalid;
    reg wready = 0;
    reg [3:0] bid = 0;
    reg [1:0] bresp = 0;
    reg bvalid = 0;
    wire bready;
    reg aw_stalled = 0, w_stalled = 0;
    reg [64:0] aw_hold;
    reg [36:0] w_hold;
    integer checks = 0;

    axi4_full_write #(.C_AXI_ID_WIDTH(4), .C_AXI_ADDR_WIDTH(40)) dut (
        .i_clk(clk), .i_rst_n(rst_n), .i_clear_error(1'b0),
        .i_request_addr(req_addr), .i_request_bytes(req_bytes),
        .i_request_valid(req_valid), .o_request_ready(req_ready), .i_abort(abort_req),
        .i_data(data), .i_data_valid(data_valid), .o_data_ready(data_ready),
        .o_error(error), .o_busy(busy), .o_done(done), .o_fatal(fatal),
        .m_axi_awaddr(awaddr), .m_axi_awid(awid), .m_axi_awlen(awlen),
        .m_axi_awsize(awsize), .m_axi_awburst(awburst), .m_axi_awcache(awcache),
        .m_axi_awprot(awprot), .m_axi_awlock(awlock),
        .m_axi_awvalid(awvalid), .m_axi_awready(awready),
        .m_axi_wdata(wdata), .m_axi_wstrb(wstrb), .m_axi_wlast(wlast),
        .m_axi_wvalid(wvalid), .m_axi_wready(wready),
        .m_axi_bid(bid), .m_axi_bresp(bresp), .m_axi_bvalid(bvalid),
        .m_axi_bready(bready)
    );

    task check;
        input condition;
        input [1023:0] message;
        begin
            checks = checks + 1;
            if (condition !== 1'b1) begin
                $display("FAIL write: %0s at %0t", message, $time);
                $finish;
            end
        end
    endtask

    always @(posedge clk) begin
        if (!rst_n) begin
            aw_stalled = 0;
            w_stalled = 0;
        end
        else begin
            if (aw_stalled) begin
                check(awvalid && {awaddr,awid,awlen,awsize,awburst,awcache,awprot,awlock}
                      === aw_hold, "AW changed under stall");
            end
            if (w_stalled) begin
                check(wvalid && {wdata,wstrb,wlast} === w_hold, "W changed under stall");
            end
            aw_stalled = awvalid && !awready;
            aw_hold = {awaddr,awid,awlen,awsize,awburst,awcache,awprot,awlock};
            w_stalled = wvalid && !wready;
            w_hold = {wdata,wstrb,wlast};
        end
    end

    task automatic request;
        input [39:0] address;
        input [31:0] bytes;
        begin
            @(negedge clk);
            req_addr = address; req_bytes = bytes; req_valid = 1;
            @(posedge clk); while (!req_ready) @(posedge clk);
            @(negedge clk); req_valid = 0;
        end
    endtask

    task automatic feed;
        input [31:0] word;
        begin
            @(negedge clk); data = word; data_valid = 1;
            @(posedge clk); while (!data_ready) @(posedge clk);
            @(negedge clk); data_valid = 0;
        end
    endtask

    task automatic accept_aw;
        input [39:0] address;
        input [7:0] len;
        begin
            wait (awvalid);
            check(awaddr == address && awlen == len && awsize == 2 &&
                  awburst == 1 && awid == 0 && !awlock, "AW burst attributes");
            check(({1'b0, awaddr[11:0]} + (({5'd0, awlen} + 1) << 2)) <= 4096,
                  "AW crossed 4 KiB");
            repeat (3) @(negedge clk);
            awready = 1;
            @(negedge clk); awready = 0;
        end
    endtask

    task automatic accept_w;
        input [31:0] expected_data;
        input [3:0] expected_strb;
        input expected_last;
        begin
            wait (wvalid);
            check(wdata == expected_data && wstrb == expected_strb &&
                  wlast == expected_last, "W data/strobes/LAST");
            repeat (2) @(negedge clk);
            wready = 1;
            @(negedge clk); wready = 0;
        end
    endtask

    task automatic send_b;
        input [3:0] response_id;
        input [1:0] response;
        begin
            wait (bready);
            repeat (4) begin
                @(negedge clk);
                check(!done, "completed before B response");
            end
            bid = response_id; bresp = response; bvalid = 1;
            @(posedge clk); while (!bready) @(posedge clk);
            @(negedge clk); bvalid = 0;
        end
    endtask

    task automatic wait_done;
        input [2:0] expected_error;
        begin
            wait (done);
            check(error == expected_error && !fatal, "completion/error");
            @(negedge clk);
        end
    endtask

    task automatic reset_engine;
        begin
            @(negedge clk); rst_n = 0; req_valid = 0; abort_req = 0;
            data_valid = 0; awready = 0; wready = 0; bvalid = 0;
            repeat (3) @(negedge clk);
            rst_n = 1;
            repeat (2) @(negedge clk);
        end
    endtask

    initial begin
        repeat (20000) @(posedge clk);
        $display("FAIL write: timeout");
        $finish;
    end

    initial begin : test
        integer beat;
        reset_engine();
        request(40'h0000000ff8, 99);
        fork
            begin
                for (beat = 0; beat < 25; beat = beat + 1)
                    feed(32'hca000000 + beat);
            end
            begin : responder
                integer word_index;
                integer index;
                word_index = 0;
                accept_aw(40'h0000000ff8, 1);
                for (index = 0; index < 2; index = index + 1) begin
                    accept_w(32'hca000000 + word_index, 4'hf, index == 1);
                    word_index = word_index + 1;
                end
                send_b(0, 0);
                accept_aw(40'h0000001000, 15);
                for (index = 0; index < 16; index = index + 1) begin
                    accept_w(32'hca000000 + word_index, 4'hf, index == 15);
                    word_index = word_index + 1;
                end
                send_b(0, 0);
                accept_aw(40'h0000001040, 6);
                for (index = 0; index < 7; index = index + 1) begin
                    accept_w(32'hca000000 + word_index, index == 6 ? 4'h7 : 4'hf,
                             index == 6);
                    word_index = word_index + 1;
                end
                send_b(0, 0);
            end
        join
        wait_done(0);

        request(40'h0000002000, 0);
        wait_done(0);
        check(!awvalid, "empty write emitted AW");
        request(40'h0000002001, 4);
        wait_done(4);
        request(40'hfffffffffc, 8);
        wait_done(4);
        check(!awvalid, "invalid write emitted AW");

        // Abort while collecting: no write address has been asserted.
        request(40'h0000002000, 64);
        feed(1); feed(2);
        @(negedge clk); abort_req = 1;
        wait_done(3);
        abort_req = 0;
        check(!awvalid, "partial burst launched after abort");

        // Abort after AWVALID: complete all promised W beats and await B.
        request(40'h0000000ffc, 4);
        feed(32'h12345678);
        wait (awvalid);
        @(negedge clk); abort_req = 1;
        repeat (3) @(negedge clk);
        check(awvalid && awaddr == 40'h0000000ffc, "abort withdrew AWVALID");
        accept_aw(40'h0000000ffc, 0);
        accept_w(32'h12345678, 4'hf, 1);
        send_b(0, 3);
        wait_done(3); // Later DECERR does not replace the abort.
        abort_req = 0;

        request(40'h0000003000, 2);
        feed(32'hcafebabe);
        accept_aw(40'h0000003000, 0);
        accept_w(32'hcafebabe, 4'h3, 1);
        send_b(0, 2);
        wait_done(1);

        request(40'h0000003100, 1);
        feed(32'h11223344);
        accept_aw(40'h0000003100, 0);
        accept_w(32'h11223344, 4'h1, 1);
        send_b(0, 0);
        wait_done(0);

        request(40'h0000004000, 4);
        feed(32'h87654321);
        accept_aw(40'h0000004000, 0);
        accept_w(32'h87654321, 4'hf, 1);
        send_b(4'h1, 0);
        repeat (3) @(negedge clk);
        check(fatal && busy && !done && error == 2, "BID fault not quarantined");
        reset_engine();

        // Coordinated reset: a stalled WVALID is suppressed immediately.
        request(40'h0000005000, 4);
        feed(32'h1234abcd);
        accept_aw(40'h0000005000, 0);
        wait (wvalid);
        @(negedge clk); #1 rst_n = 0;
        #1 check(!wvalid && !awvalid, "reset did not suppress VALID");
        repeat (3) @(negedge clk);
        rst_n = 1;
        repeat (2) @(negedge clk);
        check(req_ready && !fatal && !busy, "reset recovery");
        $display("PASS AXI4-Full write: %0d checks", checks);
        $finish;
    end
endmodule
