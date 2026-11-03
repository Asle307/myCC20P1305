`timescale 1ns / 1ps

module tb_aead_axi4f_top;
    reg i_clk = 0, i_rst_n = 0;
    always #2.5 i_clk = ~i_clk;
    reg [15:0] s00_axi_awaddr = 0;
    reg [4-1:0] s00_axi_awid = 0;
    reg [7:0] s00_axi_awlen = 0;
    reg [2:0] s00_axi_awsize = 0;
    reg [1:0] s00_axi_awburst = 0;
    reg  s00_axi_awlock = 0;
    reg [15:0] s00_axi_awuser = 0;
    reg  s00_axi_awvalid = 0;
    wire  s00_axi_awready;
    reg [31:0] s00_axi_wdata = 0;
    reg [3:0] s00_axi_wstrb = 0;
    reg  s00_axi_wlast = 0;
    reg  s00_axi_wvalid = 0;
    wire  s00_axi_wready;
    wire [4-1:0] s00_axi_bid;
    wire [1:0] s00_axi_bresp;
    wire  s00_axi_bvalid;
    reg  s00_axi_bready = 0;
    reg [15:0] s00_axi_araddr = 0;
    reg [4-1:0] s00_axi_arid = 0;
    reg [7:0] s00_axi_arlen = 0;
    reg [2:0] s00_axi_arsize = 0;
    reg [1:0] s00_axi_arburst = 0;
    reg  s00_axi_arlock = 0;
    reg [15:0] s00_axi_aruser = 0;
    reg  s00_axi_arvalid = 0;
    wire  s00_axi_arready;
    wire [31:0] s00_axi_rdata;
    wire [4-1:0] s00_axi_rid;
    wire [1:0] s00_axi_rresp;
    wire  s00_axi_rlast;
    wire  s00_axi_rvalid;
    reg  s00_axi_rready = 0;
    wire [39:0] m00_axi_awaddr;
    wire [4-1:0] m00_axi_awid;
    wire [7:0] m00_axi_awlen;
    wire [2:0] m00_axi_awsize;
    wire [1:0] m00_axi_awburst;
    wire [3:0] m00_axi_awcache;
    wire [2:0] m00_axi_awprot;
    wire  m00_axi_awlock;
    wire m00_axi_awuser;
    wire  m00_axi_awvalid;
    reg  m00_axi_awready = 0;
    wire [31:0] m00_axi_wdata;
    wire [3:0] m00_axi_wstrb;
    wire  m00_axi_wlast;
    wire  m00_axi_wvalid;
    reg  m00_axi_wready = 0;
    reg [4-1:0] m00_axi_bid = 0;
    reg [1:0] m00_axi_bresp = 0;
    reg  m00_axi_bvalid = 0;
    wire  m00_axi_bready;
    wire [39:0] m00_axi_araddr;
    wire [4-1:0] m00_axi_arid;
    wire [7:0] m00_axi_arlen;
    wire [2:0] m00_axi_arsize;
    wire [1:0] m00_axi_arburst;
    wire [3:0] m00_axi_arcache;
    wire [2:0] m00_axi_arprot;
    wire  m00_axi_arlock;
    wire m00_axi_aruser;
    wire  m00_axi_arvalid;
    reg  m00_axi_arready = 0;
    reg [31:0] m00_axi_rdata = 0;
    reg [4-1:0] m00_axi_rid = 0;
    reg [1:0] m00_axi_rresp = 0;
    reg  m00_axi_rlast = 0;
    reg  m00_axi_rvalid = 0;
    wire  m00_axi_rready;
    wire  o_irq;

    aead_axi4f_v1_0 #(.C_S00_AXI_ID_WIDTH(4), .C_M00_AXI_ID_WIDTH(4)) dut (
        .s00_axi_aclk(i_clk),
        .s00_axi_aresetn(i_rst_n),
        .s00_axi_awaddr(s00_axi_awaddr),
        .s00_axi_awid(s00_axi_awid),
        .s00_axi_awlen(s00_axi_awlen),
        .s00_axi_awsize(s00_axi_awsize),
        .s00_axi_awburst(s00_axi_awburst),
        .s00_axi_awlock(s00_axi_awlock),
        .s00_axi_awuser(s00_axi_awuser),
        .s00_axi_awvalid(s00_axi_awvalid),
        .s00_axi_awready(s00_axi_awready),
        .s00_axi_wdata(s00_axi_wdata),
        .s00_axi_wstrb(s00_axi_wstrb),
        .s00_axi_wlast(s00_axi_wlast),
        .s00_axi_wvalid(s00_axi_wvalid),
        .s00_axi_wready(s00_axi_wready),
        .s00_axi_bid(s00_axi_bid),
        .s00_axi_bresp(s00_axi_bresp),
        .s00_axi_bvalid(s00_axi_bvalid),
        .s00_axi_bready(s00_axi_bready),
        .s00_axi_araddr(s00_axi_araddr),
        .s00_axi_arid(s00_axi_arid),
        .s00_axi_arlen(s00_axi_arlen),
        .s00_axi_arsize(s00_axi_arsize),
        .s00_axi_arburst(s00_axi_arburst),
        .s00_axi_arlock(s00_axi_arlock),
        .s00_axi_aruser(s00_axi_aruser),
        .s00_axi_arvalid(s00_axi_arvalid),
        .s00_axi_arready(s00_axi_arready),
        .s00_axi_rdata(s00_axi_rdata),
        .s00_axi_rid(s00_axi_rid),
        .s00_axi_rresp(s00_axi_rresp),
        .s00_axi_rlast(s00_axi_rlast),
        .s00_axi_rvalid(s00_axi_rvalid),
        .s00_axi_rready(s00_axi_rready),
        .m00_axi_awaddr(m00_axi_awaddr),
        .m00_axi_awid(m00_axi_awid),
        .m00_axi_awlen(m00_axi_awlen),
        .m00_axi_awsize(m00_axi_awsize),
        .m00_axi_awburst(m00_axi_awburst),
        .m00_axi_awcache(m00_axi_awcache),
        .m00_axi_awprot(m00_axi_awprot),
        .m00_axi_awlock(m00_axi_awlock),
        .m00_axi_awuser(m00_axi_awuser),
        .m00_axi_awvalid(m00_axi_awvalid),
        .m00_axi_awready(m00_axi_awready),
        .m00_axi_wdata(m00_axi_wdata),
        .m00_axi_wstrb(m00_axi_wstrb),
        .m00_axi_wlast(m00_axi_wlast),
        .m00_axi_wvalid(m00_axi_wvalid),
        .m00_axi_wready(m00_axi_wready),
        .m00_axi_bid(m00_axi_bid),
        .m00_axi_bresp(m00_axi_bresp),
        .m00_axi_bvalid(m00_axi_bvalid),
        .m00_axi_bready(m00_axi_bready),
        .m00_axi_araddr(m00_axi_araddr),
        .m00_axi_arid(m00_axi_arid),
        .m00_axi_arlen(m00_axi_arlen),
        .m00_axi_arsize(m00_axi_arsize),
        .m00_axi_arburst(m00_axi_arburst),
        .m00_axi_arcache(m00_axi_arcache),
        .m00_axi_arprot(m00_axi_arprot),
        .m00_axi_arlock(m00_axi_arlock),
        .m00_axi_aruser(m00_axi_aruser),
        .m00_axi_arvalid(m00_axi_arvalid),
        .m00_axi_arready(m00_axi_arready),
        .m00_axi_rdata(m00_axi_rdata),
        .m00_axi_rid(m00_axi_rid),
        .m00_axi_rresp(m00_axi_rresp),
        .m00_axi_rlast(m00_axi_rlast),
        .m00_axi_rvalid(m00_axi_rvalid),
        .m00_axi_rready(m00_axi_rready),
        .o_irq(o_irq)
    );

    aead_case_reader #(.FILE_NAME("suite_cases.txt")) fixture ();
    localparam [39:0] LP_AAD = 40'h0000000ff8;
    localparam [39:0] LP_SRC = 40'h0000020ffc;
    localparam [39:0] LP_DST = 40'h0000040ffc;
    reg [7:0] memory [0:524287];
    reg [15:0] random_state = 16'hb7d3;
    reg read_active = 0, write_active = 0, response_pending = 0;
    reg [39:0] read_address, write_address;
    integer read_left, write_left, response_delay;
    integer cycle = 0, deadline, cases = 0, read_bursts = 0, write_bursts = 0;
    integer read_beat_count = 0, write_beat_count = 0;
    reg [3:0] response_id;
    reg inject_read_error = 0, inject_write_error = 0;
    reg inject_bad_rid = 0, inject_bad_bid = 0;
    reg perf_monitor_clear = 0;
    integer perf_read_beats = 0, perf_write_beats = 0;
    integer perf_read_bursts = 0, perf_write_bursts = 0, perf_stall_cycles = 0;
    reg [31:0] value;
    reg [127:0] received_tag;
    integer source_offset, output_words, byte_index, word_index;

    task check;
        input condition;
        input [1023:0] message;
        begin
            if (condition !== 1'b1) begin
                $display("FAIL integrated case=%0d cycle=%0d: %0s", cases, cycle, message);
                $finish;
            end
        end
    endtask

    task automatic reg_write;
        input [15:0] address;
        input [31:0] data;
        begin
            fork
                begin
                    @(negedge i_clk);
                    s00_axi_awaddr = address; s00_axi_awid = 4'h2;
                    s00_axi_awlen = 0; s00_axi_awsize = 2; s00_axi_awburst = 1;
                    s00_axi_awvalid = 1;
                    @(posedge i_clk); while (!s00_axi_awready) @(posedge i_clk);
                    @(negedge i_clk); s00_axi_awvalid = 0;
                end
                begin
                    @(negedge i_clk);
                    s00_axi_wdata = data; s00_axi_wstrb = 15;
                    s00_axi_wlast = 1; s00_axi_wvalid = 1;
                    @(posedge i_clk); while (!s00_axi_wready) @(posedge i_clk);
                    @(negedge i_clk); s00_axi_wvalid = 0;
                end
            join
            wait (s00_axi_bvalid);
            if (!(s00_axi_bresp == 0 && s00_axi_bid == 2))
            check(s00_axi_bresp == 0 && s00_axi_bid == 2, "register write response");
            @(negedge i_clk); s00_axi_bready = 1;
            @(negedge i_clk); s00_axi_bready = 0;
        end
    endtask

    task automatic reg_read;
        input [15:0] address;
        output [31:0] data;
        begin
            @(negedge i_clk);
            s00_axi_araddr = address; s00_axi_arid = 4'h3;
            s00_axi_arlen = 0; s00_axi_arsize = 2; s00_axi_arburst = 1;
            s00_axi_arvalid = 1;
            @(posedge i_clk); while (!s00_axi_arready) @(posedge i_clk);
            @(negedge i_clk); s00_axi_arvalid = 0;
            wait (s00_axi_rvalid);
            check(s00_axi_rresp == 0 && s00_axi_rid == 3 && s00_axi_rlast, "register read response");
            data = s00_axi_rdata;
            @(negedge i_clk); s00_axi_rready = 1;
            @(negedge i_clk); s00_axi_rready = 0;
        end
    endtask

    // AXI memory model has independent randomized AR/R/AW/B stalls.
    always @(negedge i_clk) begin
        if (i_rst_n) begin
            m00_axi_arready = !read_active && (random_state[0] || random_state[3]);
            m00_axi_awready = !write_active && !response_pending && (random_state[2] || random_state[5]);
            m00_axi_wready = write_active && (random_state[4] || random_state[8]);
        end
        else begin
            m00_axi_arready = 0;
            m00_axi_awready = 0;
            m00_axi_wready = 0;
        end
    end

    always @(posedge i_clk) begin : memory_model
        integer lane;
        cycle = cycle + 1;
        random_state <= {random_state[14:0], random_state[15] ^ random_state[13] ^
                         random_state[12] ^ random_state[10]};
        if (i_rst_n) begin
            check(deadline == 0 || cycle < deadline, "global timeout");
            if (perf_monitor_clear) begin
                perf_read_beats = 0;
                perf_write_beats = 0;
                perf_read_bursts = 0;
                perf_write_bursts = 0;
                perf_stall_cycles = 0;
            end
            else begin
                if (m00_axi_rvalid && m00_axi_rready) perf_read_beats = perf_read_beats + 1;
                if (m00_axi_wvalid && m00_axi_wready) perf_write_beats = perf_write_beats + 1;
                if (m00_axi_arvalid && m00_axi_arready) perf_read_bursts = perf_read_bursts + 1;
                if (m00_axi_awvalid && m00_axi_awready) perf_write_bursts = perf_write_bursts + 1;
                if ((m00_axi_arvalid && !m00_axi_arready) ||
                    (m00_axi_rvalid && !m00_axi_rready) ||
                    (m00_axi_awvalid && !m00_axi_awready) ||
                    (m00_axi_wvalid && !m00_axi_wready) ||
                    (m00_axi_bvalid && !m00_axi_bready))
                    perf_stall_cycles = perf_stall_cycles + 1;
            end
            if (m00_axi_arvalid && m00_axi_arready) begin
                check(!read_active && m00_axi_arid == 0 && m00_axi_arsize == 2 &&
                      m00_axi_arburst == 1 && m00_axi_arlen <= 15, "invalid AR");
                check(({1'b0, m00_axi_araddr[11:0]} + (({5'd0, m00_axi_arlen} + 1) << 2)) <= 4096,
                      "AR crosses 4 KiB");
                check(m00_axi_araddr >= LP_AAD && m00_axi_araddr < 40'h0000080000, "AR range");
                read_address <= m00_axi_araddr;
                read_left <= m00_axi_arlen + 1;
                read_active <= 1;
                read_bursts = read_bursts + 1;
            end
            if (m00_axi_rvalid && m00_axi_rready) begin
                m00_axi_rvalid <= 0;
                read_address <= read_address + 4;
                read_left <= read_left - 1;
                read_beat_count = read_beat_count + 1;
                if (read_left == 1) read_active <= 0;
            end
            if (read_active && (!m00_axi_rvalid || m00_axi_rready) && random_state[1]) begin
                // Do not load the next word until the previous address update.
                if (!m00_axi_rvalid) begin
                    m00_axi_rdata <= {memory[read_address+3], memory[read_address+2],
                                    memory[read_address+1], memory[read_address]};
                    m00_axi_rid <= inject_bad_rid ? 1 : 0;
                    m00_axi_rresp <= inject_read_error ? 2 : 0;
                    inject_bad_rid <= 0;
                    inject_read_error <= 0;
                    m00_axi_rlast <= (read_left == 1);
                    m00_axi_rvalid <= 1;
                end
            end
            if (m00_axi_awvalid && m00_axi_awready) begin
                check(!write_active && !response_pending && m00_axi_awid == 0 &&
                      m00_axi_awsize == 2 && m00_axi_awburst == 1 && m00_axi_awlen <= 15,
                      "invalid AW");
                check(({1'b0, m00_axi_awaddr[11:0]} + (({5'd0, m00_axi_awlen} + 1) << 2)) <= 4096,
                      "AW crosses 4 KiB");
                check(m00_axi_awaddr >= LP_DST && m00_axi_awaddr < 40'h0000080000, "AW range");
                write_address <= m00_axi_awaddr;
                write_left <= m00_axi_awlen + 1;
                write_active <= 1;
                response_id <= m00_axi_awid;
                write_bursts = write_bursts + 1;
            end
            if (m00_axi_wvalid && m00_axi_wready) begin
                check(write_active && m00_axi_wlast == (write_left == 1), "invalid WLAST");
                for (lane = 0; lane < 4; lane = lane + 1) begin
                    if (m00_axi_wstrb[lane]) memory[write_address + lane] <= m00_axi_wdata[lane*8 +: 8];
                end
                write_address <= write_address + 4;
                write_left <= write_left - 1;
                write_beat_count = write_beat_count + 1;
                if (write_left == 1) begin
                    write_active <= 0;
                    response_pending <= 1;
                    response_delay <= 5;
                end
            end
            if (response_pending && !m00_axi_bvalid) begin
                if (response_delay != 0) response_delay <= response_delay - 1;
                else if (random_state[6]) begin
                    m00_axi_bid <= inject_bad_bid ? 1 : response_id;
                    m00_axi_bresp <= inject_write_error ? 2 : 0;
                    inject_bad_bid <= 0;
                    inject_write_error <= 0;
                    m00_axi_bvalid <= 1;
                end
            end
            if (m00_axi_bvalid && m00_axi_bready) begin
                m00_axi_bvalid <= 0;
                response_pending <= 0;
            end
        end
    end

    task wait_start_ready;
        reg [31:0] ready_status;
        begin
            ready_status = 0;
            while (!ready_status[0]) reg_read(16'h04, ready_status);
        end
    endtask

    task run_fault_cases;
        reg [31:0] status;
        integer bursts_before;
        begin
            deadline = cycle + 100000;
            // The input and destination regions remain disjoint and valid.
            reg_write(16'h34, LP_AAD[31:0]); reg_write(16'h38, 0);
            reg_write(16'h3c, LP_SRC[31:0]); reg_write(16'h40, 0);
            reg_write(16'h44, LP_DST[31:0]); reg_write(16'h48, 0);
            reg_write(16'h4c, 12); reg_write(16'h50, 0);
            reg_write(16'h54, 128); reg_write(16'h58, 0);

            // Adjacent zero-length sessions must not collide with the core
            // synchronous reset from the preceding job.
            reg_write(16'h4c, 0); reg_write(16'h54, 0);
            repeat (3) begin
                wait_start_ready();
                reg_write(16'h00, 3);
                status = 0;
                while (!status[2]) reg_read(16'h04, status);
                check(!status[4], "zero-length repeated job error");
            end
            reg_write(16'h4c, 12); reg_write(16'h54, 128);
            inject_read_error = 1;
            wait_start_ready();
            reg_write(16'h00, 3);
            status = 0;
            while (!status[2]) reg_read(16'h04, status);
            reg_read(16'h74, status);
            check(status == 2 && !read_active && !write_active && !response_pending,
                  "read error not safely drained");

            inject_write_error = 1;
            wait_start_ready();
            reg_write(16'h00, 3);
            status = 0;
            while (!status[2]) reg_read(16'h04, status);
            reg_read(16'h74, status);
            check(status == 3 && !read_active && !write_active && !response_pending,
                  "write error not safely drained");

            // Abort after a read address has been accepted; completion means
            // both memory directions have drained their accepted transactions.
            wait_start_ready();
            reg_write(16'h00, 3);
            wait (read_active);
            reg_write(16'h00, 8);
            status = 0;
            while (!status[2]) reg_read(16'h04, status);
            reg_read(16'h74, status);
            check(status == 7 && !read_active && !write_active && !response_pending,
                  "abort did not safely drain");

            // Invalid high address must fail before any DDR access.
            reg_write(16'h38, 32'h00000100);
            bursts_before = read_bursts + write_bursts;
            wait_start_ready();
            reg_write(16'h00, 3);
            status = 0;
            while (!status[2]) reg_read(16'h04, status);
            reg_read(16'h74, status);
            check(status == 1 && bursts_before == read_bursts + write_bursts,
                  "invalid range reached DDR");
            reg_write(16'h38, 0);

            // A bad RID is an unrecoverable quarantine, not a completed job.
            inject_bad_rid = 1;
            wait_start_ready();
            reg_write(16'h00, 3);
            wait (dut.aead_axi4f_core_inst.w_read_fatal);
            repeat (100) @(negedge i_clk);
            reg_read(16'h04, status);
            check(status[1] && !status[2], "fatal protocol fault falsely completed");
            // Fabric-coordinated reset is modeled only after all peer traffic.
            wait (!read_active && !write_active && !response_pending);
            @(negedge i_clk); i_rst_n = 0;
            repeat (4) @(negedge i_clk);
            i_rst_n = 1;
            repeat (4) @(negedge i_clk);
            reg_read(16'h04, status);
            check(status[0] && !status[1], "coordinated reset recovery");
        end
    endtask

    initial begin : run_cases
        integer index, offset, lane;
        deadline = 0;
        repeat (4) @(negedge i_clk);
        i_rst_n = 1;
        if ($test$plusargs("FAULT_ONLY")) begin
            cases = 484;
            for (index = 0; index < 64; index = index + 1) begin
                memory[LP_AAD + index] = 0;
                memory[LP_SRC + index] = index;
            end
        end
        fixture.f_open();
        fixture.f_next();
        if (!$test$plusargs("FAULT_ONLY")) begin
        while (fixture.r_available) begin
            deadline = cycle + 20000 + 400 * (fixture.r_aad_bytes + fixture.r_payload_bytes);
            source_offset = (fixture.r_aad_bytes == 0) ? 1 : (fixture.r_aad_bytes + 3) / 4;
            output_words = (fixture.r_payload_bytes + 3) / 4;
            received_tag = 0;
            if (!fixture.r_encrypt) begin
                received_tag = {fixture.r_input[fixture.r_input_words-1],
                                fixture.r_input[fixture.r_input_words-2],
                                fixture.r_input[fixture.r_input_words-3],
                                fixture.r_input[fixture.r_input_words-4]};
            end
            for (index = 0; index < fixture.r_aad_bytes; index = index + 1)
                memory[LP_AAD + index] = fixture.r_input[index/4][(index%4)*8 +: 8];
            for (index = 0; index < fixture.r_payload_bytes; index = index + 1)
                memory[LP_SRC + index] = fixture.r_input[source_offset + index/4][(index%4)*8 +: 8];
            // Read padding belongs to each allocated input; output guard checks WSTRB.
            for (index = fixture.r_aad_bytes; index < ((fixture.r_aad_bytes + 3) & ~3); index = index + 1)
                memory[LP_AAD + index] = 0;
            for (index = fixture.r_payload_bytes; index < ((fixture.r_payload_bytes + 3) & ~3); index = index + 1)
                memory[LP_SRC + index] = 0;
            for (index = 0; index < fixture.r_payload_bytes + 4; index = index + 1)
                memory[LP_DST + index] = 8'ha5;

            for (index = 0; index < 8; index = index + 1)
                reg_write(16'h08 + index*4, fixture.r_key[index*32 +: 32]);
            for (index = 0; index < 3; index = index + 1)
                reg_write(16'h28 + index*4, fixture.r_nonce[index*32 +: 32]);
            reg_write(16'h34, LP_AAD[31:0]); reg_write(16'h38, 0);
            reg_write(16'h3c, LP_SRC[31:0]); reg_write(16'h40, 0);
            reg_write(16'h44, LP_DST[31:0]); reg_write(16'h48, 0);
            reg_write(16'h4c, fixture.r_aad_bytes); reg_write(16'h50, 0);
            reg_write(16'h54, fixture.r_payload_bytes); reg_write(16'h58, 0);
            if (!fixture.r_encrypt)
                for (index = 0; index < 4; index = index + 1)
                    reg_write(16'h5c + index*4, received_tag[index*32 +: 32]);
            @(negedge i_clk); perf_monitor_clear = 1;
            @(negedge i_clk); perf_monitor_clear = 0;
            reg_write(16'h00, 1 | (fixture.r_encrypt << 1));
            value = 0;
            while (!value[2]) reg_read(16'h04, value);
            check(!value[4] && value[3] == fixture.r_auth_ok, "job status/auth");
            check(!read_active && !write_active && !response_pending && !m00_axi_bvalid,
                  "DONE before memory transactions completed");
            for (index = 0; index < fixture.r_payload_bytes; index = index + 1)
                check(memory[LP_DST+index] === fixture.r_expected[index/4][(index%4)*8 +: 8],
                      "destination payload mismatch");
            for (index = fixture.r_payload_bytes; index < fixture.r_payload_bytes + 4; index = index + 1)
                check(memory[LP_DST+index] == 8'ha5, "destination guard changed");
            if (fixture.r_encrypt) begin
                for (index = 0; index < 4; index = index + 1) begin
                    reg_read(16'h5c + index*4, value);
                    check(value === fixture.r_tag[index*32 +: 32], "tag mismatch");
                end
            end
            cases = cases + 1;
            fixture.f_next();
        end
        check(cases == 484 && read_bursts > 0 && write_bursts > 0, "suite/AXI coverage");
        if (!$test$plusargs("FAULT_ONLY")) begin
            reg_read(16'h8c, value); check(value == perf_read_beats, "read-beat metric integration");
            reg_read(16'h90, value); check(value == perf_write_beats, "write-beat metric integration");
            reg_read(16'h94, value); check(value == perf_read_bursts, "read-burst metric integration");
            reg_read(16'h98, value); check(value == perf_write_bursts, "write-burst metric integration");
            reg_read(16'h9c, value); check(value == perf_stall_cycles, "AXI-stall metric integration");
            reg_read(16'ha0, value); check(value == 0, "success/auth rejection does not increment errors");
        end
        end
        run_fault_cases();
        $display("PASS AXI4-Full integrated: %0d operations, %0d read bursts, %0d write bursts",
                 cases, read_bursts, write_bursts);
        $finish;
    end
endmodule
