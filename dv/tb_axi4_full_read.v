`timescale 1ns / 1ps

module tb_axi4_full_read;
    reg clk = 0, rst_n = 0;
    always #2.5 clk = ~clk;
    reg [39:0] req_addr = 0;
    reg [31:0] req_bytes = 0;
    reg req_valid = 0, abort_req = 0;
    wire req_ready, busy, done, fatal;
    wire [2:0] error;
    wire [31:0] data;
    wire data_valid;
    reg data_ready = 0, automatic_ready = 1, score_enable = 0;
    wire [39:0] araddr;
    wire [3:0] arid;
    wire [7:0] arlen;
    wire [2:0] arsize, arprot;
    wire [1:0] arburst;
    wire [3:0] arcache;
    wire arlock, arvalid, rready;
    reg arready = 0;
    reg [31:0] rdata = 0;
    reg [3:0] rid = 0;
    reg [1:0] rresp = 0;
    reg rlast = 0, rvalid = 0;
    reg [39:0] expected_addr = 0;
    reg ar_stalled = 0, data_stalled = 0;
    reg [64:0] ar_hold;
    reg [31:0] data_hold;
    integer checks = 0, got_words = 0, cycle = 0;
    reg [15:0] lfsr = 16'hb73d;

    axi4_full_read #(.C_AXI_ID_WIDTH(4), .C_AXI_ADDR_WIDTH(40)) dut (
        .i_clk(clk), .i_rst_n(rst_n), .i_clear_error(1'b0),
        .i_request_addr(req_addr), .i_request_bytes(req_bytes),
        .i_request_valid(req_valid), .o_request_ready(req_ready), .i_abort(abort_req),
        .o_data(data), .o_data_valid(data_valid), .i_data_ready(data_ready),
        .o_error(error), .o_busy(busy), .o_done(done), .o_fatal(fatal),
        .m_axi_araddr(araddr), .m_axi_arid(arid), .m_axi_arlen(arlen),
        .m_axi_arsize(arsize), .m_axi_arburst(arburst), .m_axi_arcache(arcache),
        .m_axi_arprot(arprot), .m_axi_arlock(arlock),
        .m_axi_arvalid(arvalid), .m_axi_arready(arready),
        .m_axi_rdata(rdata), .m_axi_rid(rid), .m_axi_rresp(rresp),
        .m_axi_rlast(rlast), .m_axi_rvalid(rvalid), .m_axi_rready(rready)
    );

    task check;
        input condition;
        input [1023:0] message;
        begin
            checks = checks + 1;
            if (condition !== 1'b1) begin
                $display("FAIL read: %0s at %0t", message, $time);
                $finish;
            end
        end
    endtask

    always @(negedge clk) begin
        if (automatic_ready) begin
            data_ready = lfsr[0] || lfsr[3];
        end
    end

    always @(posedge clk) begin
        cycle = cycle + 1;
        lfsr <= {lfsr[14:0], lfsr[15] ^ lfsr[13] ^ lfsr[12] ^ lfsr[10]};
        if (!rst_n) begin
            ar_stalled = 0;
            data_stalled = 0;
        end
        else begin
            if (ar_stalled) begin
                check(arvalid && {araddr,arid,arlen,arsize,arburst,arcache,arprot,arlock}
                      === ar_hold, "AR changed under stall");
            end
            if (data_stalled) begin
                check(data_valid && data === data_hold, "data changed under stall");
            end
            ar_stalled = arvalid && !arready;
            ar_hold = {araddr,arid,arlen,arsize,arburst,arcache,arprot,arlock};
            data_stalled = data_valid && !data_ready;
            data_hold = data;
            if (score_enable && data_valid && data_ready) begin
                check(data === (expected_addr[31:0] ^ 32'hcafe0000), "read data order");
                expected_addr = expected_addr + 4;
                got_words = got_words + 1;
            end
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

    task automatic accept_ar;
        input [39:0] address;
        input [7:0] len;
        begin
            wait (arvalid);
            check(araddr == address && arlen == len && arsize == 2 &&
                  arburst == 1 && arid == 0 && !arlock, "AR burst attributes");
            check(({1'b0, araddr[11:0]} + (({5'd0, arlen} + 1) << 2)) <= 4096,
                  "AR crossed 4 KiB");
            repeat (3) @(negedge clk);
            arready = 1;
            @(negedge clk); arready = 0;
        end
    endtask

    task automatic send_r;
        input [39:0] address;
        input [3:0] id;
        input [1:0] response;
        input last;
        begin
            @(negedge clk);
            rdata = address[31:0] ^ 32'hcafe0000;
            rid = id; rresp = response; rlast = last; rvalid = 1;
            @(posedge clk); while (!rready) @(posedge clk);
            @(negedge clk); rvalid = 0;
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
            rvalid = 0; arready = 0;
            repeat (3) @(negedge clk);
            rst_n = 1;
            repeat (2) @(negedge clk);
        end
    endtask

    initial begin
        repeat (20000) @(posedge clk);
        $display("FAIL read: timeout");
        $finish;
    end

    initial begin : test
        integer beat;
        reset_engine();
        score_enable = 1;
        expected_addr = 40'h0000000ff8;
        request(expected_addr, 100);
        accept_ar(40'h0000000ff8, 1);
        for (beat = 0; beat < 2; beat = beat + 1)
            send_r(40'h0000000ff8 + beat * 4, 0, 0, beat == 1);
        accept_ar(40'h0000001000, 15);
        for (beat = 0; beat < 16; beat = beat + 1)
            send_r(40'h0000001000 + beat * 4, 0, 0, beat == 15);
        accept_ar(40'h0000001040, 6);
        for (beat = 0; beat < 7; beat = beat + 1)
            send_r(40'h0000001040 + beat * 4, 0, 0, beat == 6);
        wait_done(0);
        check(got_words == 25, "missing or duplicated words");
        score_enable = 0;

        request(40'h0000002000, 0);
        wait_done(0);
        check(!arvalid, "empty read emitted AR");
        request(40'h0000002001, 4);
        wait_done(4);
        check(!arvalid, "unaligned read emitted AR");
        request(40'hfffffffffc, 8);
        wait_done(4);
        check(!arvalid, "out-of-range read emitted AR");

        // Abort with AR already asserted: it must remain until accepted.
        request(40'h0000000ffc, 4);
        wait (arvalid);
        @(negedge clk); abort_req = 1;
        repeat (4) @(negedge clk);
        check(arvalid && araddr == 40'h0000000ffc, "abort withdrew ARVALID");
        accept_ar(40'h0000000ffc, 0);
        send_r(40'h0000000ffc, 0, 3, 1);
        wait_done(3); // Later DECERR must not replace the first abort.
        abort_req = 0;

        // Pending native output must stay stable until consumed across abort.
        @(posedge clk); #1 automatic_ready = 0; data_ready = 0;
        request(40'h0000002000, 16);
        accept_ar(40'h0000002000, 3);
        send_r(40'h0000002000, 0, 0, 0);
        wait (data_valid);
        @(negedge clk); abort_req = 1;
        for (beat = 1; beat < 4; beat = beat + 1)
            send_r(40'h0000002000 + beat * 4, 0, 0, beat == 3);
        repeat (3) @(negedge clk);
        check(!done && data_valid && data == (32'h2000 ^ 32'hcafe0000),
              "abort released held word prematurely");
        data_ready = 1;
        wait_done(3);
        abort_req = 0;
        automatic_ready = 1;

        // RRESP error drains the full accepted burst without forwarding data.
        request(40'h0000003000, 12);
        accept_ar(40'h0000003000, 2);
        send_r(40'h0000003000, 0, 2, 0);
        @(negedge clk); abort_req = 1;
        send_r(40'h0000003004, 0, 0, 0);
        send_r(40'h0000003008, 0, 0, 1);
        wait_done(1);
        abort_req = 0;
        check(!data_valid, "error forwarded invalid data");
        request(40'h0000003100, 4);
        accept_ar(40'h0000003100, 0);
        send_r(40'h0000003100, 0, 3, 1);
        wait_done(1);

        // An ID violation quarantines the engine instead of claiming quiescence.
        request(40'h0000004000, 4);
        accept_ar(40'h0000004000, 0);
        send_r(40'h0000004000, 4'h1, 0, 1);
        repeat (3) @(negedge clk);
        check(fatal && busy && !done && error == 2, "RID fault not quarantined");
        reset_engine();

        request(40'h0000004100, 4);
        accept_ar(40'h0000004100, 0);
        send_r(40'h0000004100, 0, 0, 0);
        repeat (3) @(negedge clk);
        check(fatal && busy && !done && error == 2, "RLAST fault not quarantined");
        reset_engine();

        // Reset assertion suppresses ARVALID without waiting for a clock.
        request(40'h0000005000, 4);
        wait (arvalid);
        @(negedge clk); #1 rst_n = 0;
        #1 check(!arvalid, "reset did not suppress ARVALID");
        repeat (3) @(negedge clk);
        rst_n = 1;
        repeat (2) @(negedge clk);
        check(req_ready && !fatal && !busy, "reset recovery");

        $display("PASS AXI4-Full read: %0d checks", checks);
        $finish;
    end
endmodule
