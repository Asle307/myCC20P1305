`default_nettype none
`timescale 1ns/1ps
module tb_axi_wrapper;
    reg          clk;
    reg          rst_n;

    reg  [ 31:0] s_axi_wdata;
    wire [ 31:0] s_axi_rdata;
    reg  [ 11:0] s_axi_awaddr;
    reg  [ 11:0] s_axi_araddr;
    reg  [  3:0] s_axi_wstrb;
    wire [  1:0] s_axi_bresp;
    wire [  1:0] s_axi_rresp;
    reg          s_axi_awvalid;
    wire         s_axi_awready;
    reg          s_axi_wvalid;
    wire         s_axi_wready;
    wire         s_axi_bvalid;
    reg          s_axi_bready;
    reg          s_axi_arvalid;
    wire         s_axi_arready;
    wire         s_axi_rvalid;
    reg          s_axi_rready;

    wire [ 63:0] m_axi_araddr;
    wire [  7:0] m_axi_arlen;
    wire [  2:0] m_axi_arsize;
    wire [  1:0] m_axi_arburst;
    wire [  3:0] m_axi_arcache;
    wire [  2:0] m_axi_arprot;
    wire         m_axi_arvalid;
    reg          m_axi_arready;

    reg  [127:0] m_axi_rdata;
    reg  [  1:0] m_axi_rresp;
    reg          m_axi_rlast;
    reg          m_axi_rvalid;
    wire         m_axi_rready;

    wire [ 63:0] m_axi_awaddr;
    wire [  7:0] m_axi_awlen;
    wire [  2:0] m_axi_awsize;
    wire [  1:0] m_axi_awburst;
    wire [  3:0] m_axi_awcache;
    wire [  2:0] m_axi_awprot;
    wire         m_axi_awvalid;
    reg          m_axi_awready;

    wire [127:0] m_axi_wdata;
    wire [ 15:0] m_axi_wstrb;
    wire         m_axi_wlast;
    wire         m_axi_wvalid;
    reg          m_axi_wready;

    reg  [  1:0] m_axi_bresp;
    reg          m_axi_bvalid;
    wire         m_axi_bready;

    wire         w_dma_start;

    aead_axi_wrapper dut (
        .i_clk           (clk),
        .i_rst_n         (rst_n),
        .i_s_axi_wdata   (s_axi_wdata),
        .o_s_axi_rdata   (s_axi_rdata),
        .i_s_axi_awaddr  (s_axi_awaddr),
        .i_s_axi_araddr  (s_axi_araddr),
        .i_s_axi_wstrb   (s_axi_wstrb),
        .i_s_axi_awprot  (3'b000),
        .i_s_axi_arprot  (3'b000),
        .o_s_axi_bresp   (s_axi_bresp),
        .o_s_axi_rresp   (s_axi_rresp),
        .i_s_axi_awvalid (s_axi_awvalid),
        .o_s_axi_awready (s_axi_awready),
        .i_s_axi_wvalid  (s_axi_wvalid),
        .o_s_axi_wready  (s_axi_wready),
        .o_s_axi_bvalid  (s_axi_bvalid),
        .i_s_axi_bready  (s_axi_bready),
        .i_s_axi_arvalid (s_axi_arvalid),
        .o_s_axi_arready (s_axi_arready),
        .o_s_axi_rvalid  (s_axi_rvalid),
        .i_s_axi_rready  (s_axi_rready),

        .o_m_axi_araddr  (m_axi_araddr),
        .o_m_axi_arlen   (m_axi_arlen),
        .o_m_axi_arsize  (m_axi_arsize),
        .o_m_axi_arburst (m_axi_arburst),
        .o_m_axi_arcache (m_axi_arcache),
        .o_m_axi_arprot  (m_axi_arprot),
        .o_m_axi_arvalid (m_axi_arvalid),
        .i_m_axi_arready (m_axi_arready),
        .i_m_axi_rdata   (m_axi_rdata),
        .i_m_axi_rresp   (m_axi_rresp),
        .i_m_axi_rlast   (m_axi_rlast),
        .i_m_axi_rvalid  (m_axi_rvalid),
        .o_m_axi_rready  (m_axi_rready),
        .o_m_axi_awaddr  (m_axi_awaddr),
        .o_m_axi_awlen   (m_axi_awlen),
        .o_m_axi_awsize  (m_axi_awsize),
        .o_m_axi_awburst (m_axi_awburst),
        .o_m_axi_awcache (m_axi_awcache),
        .o_m_axi_awprot  (m_axi_awprot),
        .o_m_axi_awvalid (m_axi_awvalid),
        .i_m_axi_awready (m_axi_awready),
        .o_m_axi_wdata   (m_axi_wdata),
        .o_m_axi_wstrb   (m_axi_wstrb),
        .o_m_axi_wlast   (m_axi_wlast),
        .o_m_axi_wvalid  (m_axi_wvalid),
        .i_m_axi_wready  (m_axi_wready),
        .i_m_axi_bresp   (m_axi_bresp),
        .i_m_axi_bvalid  (m_axi_bvalid),
        .o_m_axi_bready  (m_axi_bready),

        .o_dma_start     (w_dma_start),
        .o_dma_done      (),
        .o_dma_auth_ok   (),
        .o_dma_err       ()
    );

    initial clk = 1'b0;
    always #2 clk = ~clk;

    localparam [63:0] LP_BASE = 64'h00000008_00000000;
    localparam integer LP_SRC = 256, LP_DST = 65536;
    localparam integer LP_LENGTH = 1, LP_DESC_RESP = 2, LP_DESC_LAST = 3,
                       LP_DATA_RESP = 4, LP_DATA_LAST = 5, LP_WR_RESP = 6, LP_ABORT = 7;
    reg [127:0] ddr [0:131071];
    integer rd_left, wr_left, cmd_count;
    reg [63:0] next_ar, next_aw;
    reg expect_desc;
    reg         rd_active;
    reg [16:0]  rd_idx;
    reg [7:0]   rd_rem;
    reg         wr_active;
    reg [16:0]  wr_idx;
    reg [7:0]   wr_rem;
`ifdef AMD_CHECKER
    wire [159:0] full_status, lite_status;
    wire         full_asserted, lite_asserted;

    pc_full u_pc_full (
        .pc_status          (full_status),
        .pc_asserted        (full_asserted),
        .aclk               (clk),
        .aresetn            (rst_n),
        .pc_axi_awaddr      (m_axi_awaddr),
        .pc_axi_awlen       (m_axi_awlen),
        .pc_axi_awsize      (m_axi_awsize),
        .pc_axi_awburst     (m_axi_awburst),
        .pc_axi_awlock      (1'b0),
        .pc_axi_awcache     (m_axi_awcache),
        .pc_axi_awprot      (m_axi_awprot),
        .pc_axi_awqos       (4'd0),
        .pc_axi_awregion    (4'd0),
        .pc_axi_awvalid     (m_axi_awvalid),
        .pc_axi_awready     (m_axi_awready),
        .pc_axi_wlast       (m_axi_wlast),
        .pc_axi_wdata       (m_axi_wdata),
        .pc_axi_wstrb       (m_axi_wstrb),
        .pc_axi_wvalid      (m_axi_wvalid),
        .pc_axi_wready      (m_axi_wready),
        .pc_axi_bresp       (m_axi_bresp),
        .pc_axi_bvalid      (m_axi_bvalid),
        .pc_axi_bready      (m_axi_bready),
        .pc_axi_araddr      (m_axi_araddr),
        .pc_axi_arlen       (m_axi_arlen),
        .pc_axi_arsize      (m_axi_arsize),
        .pc_axi_arburst     (m_axi_arburst),
        .pc_axi_arlock      (1'b0),
        .pc_axi_arcache     (m_axi_arcache),
        .pc_axi_arprot      (m_axi_arprot),
        .pc_axi_arqos       (4'd0),
        .pc_axi_arregion    (4'd0),
        .pc_axi_arvalid     (m_axi_arvalid),
        .pc_axi_arready     (m_axi_arready),
        .pc_axi_rlast       (m_axi_rlast),
        .pc_axi_rdata       (m_axi_rdata),
        .pc_axi_rresp       (m_axi_rresp),
        .pc_axi_rvalid      (m_axi_rvalid),
        .pc_axi_rready      (m_axi_rready)
    );

    pc_lite u_pc_lite (
        .pc_status          (lite_status),
        .pc_asserted        (lite_asserted),
        .aclk               (clk),
        .aresetn            (rst_n),
        .pc_axi_awaddr      (s_axi_awaddr),
        .pc_axi_awprot      (3'd0),
        .pc_axi_awvalid     (s_axi_awvalid),
        .pc_axi_awready     (s_axi_awready),
        .pc_axi_wdata       (s_axi_wdata),
        .pc_axi_wstrb       (s_axi_wstrb),
        .pc_axi_wvalid      (s_axi_wvalid),
        .pc_axi_wready      (s_axi_wready),
        .pc_axi_bresp       (s_axi_bresp),
        .pc_axi_bvalid      (s_axi_bvalid),
        .pc_axi_bready      (s_axi_bready),
        .pc_axi_araddr      (s_axi_araddr),
        .pc_axi_arprot      (3'd0),
        .pc_axi_arvalid     (s_axi_arvalid),
        .pc_axi_arready     (s_axi_arready),
        .pc_axi_rdata       (s_axi_rdata),
        .pc_axi_rresp       (s_axi_rresp),
        .pc_axi_rvalid      (s_axi_rvalid),
        .pc_axi_rready      (s_axi_rready)
    );

    always @(posedge clk) begin
        if (rst_n && (full_asserted || lite_asserted)) begin
            $display("FAIL AMD AXI checker full=%h lite=%h", full_status, lite_status);
            $finish;
        end
    end
`endif

    reg         passed, b_pending, hold_wr;
    reg [31:0]  rng;
    integer     seed, k, fault;
    integer     ar_stall, r_gap, aw_stall, w_stall, b_gap;
    integer     ar_count, aw_count, zero_writes;
    reg [71:0]  prev_ar, prev_aw;
    reg [144:0] prev_w;
    reg         hold_ar, hold_aw, hold_w;

    initial begin
        if (!$value$plusargs("seed=%d", seed)) seed = 12345;
        if ($test$plusargs("wave")) begin
            $dumpfile("dma.vcd");
            $dumpvars(1, tb_axi_wrapper);
            $dumpvars(1, dut);
        end
    end

    always @(posedge clk) begin
        if (!rst_n) begin
            hold_ar     <= 1'b0;
            hold_aw     <= 1'b0;
            hold_w      <= 1'b0;
            ar_count    <= 0;
            aw_count    <= 0;
            zero_writes <= 0;
            cmd_count   <= 0;
            ar_stall    <= 0;
            r_gap       <= 0;
            aw_stall    <= 0;
            w_stall     <= 0;
            b_gap       <= 0;
        end else begin
            if ((hold_ar && {m_axi_arvalid, m_axi_araddr, m_axi_arlen} !== {1'b1, prev_ar}) ||
                (hold_aw && {m_axi_awvalid, m_axi_awaddr, m_axi_awlen} !== {1'b1, prev_aw}) ||
                (hold_w && {m_axi_wvalid, m_axi_wdata, m_axi_wstrb, m_axi_wlast} !== {1'b1, prev_w})) begin
                $display("FAIL unstable AXI request");
                $finish;
            end
            hold_ar <= m_axi_arvalid && !m_axi_arready;
            hold_aw <= m_axi_awvalid && !m_axi_awready;
            hold_w  <= m_axi_wvalid && !m_axi_wready;
            if (dut.w_cmd_valid && dut.w_cmd_ready) begin
                cmd_count <= cmd_count + 1;
            end
            prev_ar <= {m_axi_araddr, m_axi_arlen};
            prev_aw <= {m_axi_awaddr, m_axi_awlen};
            prev_w  <= {m_axi_wdata, m_axi_wstrb, m_axi_wlast};
            if (m_axi_arvalid && m_axi_arready) ar_count <= ar_count + 1;
            if (m_axi_awvalid && m_axi_awready) aw_count <= aw_count + 1;
            if (m_axi_wvalid && m_axi_wready && !m_axi_wstrb) zero_writes <= zero_writes + 1;
            if (m_axi_arvalid && !m_axi_arready) ar_stall <= ar_stall + 1;
            if (rd_active && !m_axi_rvalid && !rng[1]) r_gap <= r_gap + 1;
            if (m_axi_awvalid && !m_axi_awready) aw_stall <= aw_stall + 1;
            if (m_axi_wvalid && !m_axi_wready && wr_active && !hold_wr) w_stall <= w_stall + 1;
            if (b_pending && !rng[4]) b_gap <= b_gap + 1;
        end
    end

    // Thay đổi độ trễ phản hồi nhưng không rút VALID đã phát.
    always @(posedge clk) begin
        if (!rst_n) begin
            rng           <= seed;
            expect_desc <= 1'b0;
            rd_active     <= 1'b0;
            wr_active     <= 1'b0;
            b_pending     <= 1'b0;
            m_axi_arready <= 1'b0;
            m_axi_rvalid  <= 1'b0;
            m_axi_rlast   <= 1'b0;
            m_axi_rresp   <= 2'b00;
            m_axi_rdata   <= 128'd0;
            m_axi_awready <= 1'b0;
            m_axi_wready  <= 1'b0;
            m_axi_bvalid  <= 1'b0;
            m_axi_bresp   <= 2'b00;
        end else begin
            if (w_dma_start) begin
                expect_desc <= 1'b1;
            end
            rng <= {rng[30:0], rng[31] ^ rng[21] ^ rng[1] ^ rng[0]};
            m_axi_arready <= !rd_active && rng[0];
            if (m_axi_arvalid && m_axi_arready) begin
                if (m_axi_arsize !== 3'd4 || m_axi_arburst !== 2'b01) begin
                    $display("FAIL AR size/burst");
                    $finish;
                end
                if (expect_desc) begin
                    if (m_axi_araddr !== LP_BASE || m_axi_arlen !== 8'd2) begin
                        $display("FAIL descriptor AR %h len=%h", m_axi_araddr, m_axi_arlen);
                        $finish;
                    end
                    expect_desc <= 1'b0;
                    next_ar <= LP_BASE + 64'h1000;
                    next_aw <= LP_BASE + 64'h100000;
                    rd_left <= (ddr[0][31:0] + 64'd15)/16 + (ddr[0][63:32] + 64'd15)/16;
                    wr_left <= (ddr[0][63:32] + 64'd15)/16;
                end
                else begin
                    if (m_axi_araddr !== next_ar || next_ar >= LP_BASE + 64'h100000 ||
                        rd_left <= 0 || m_axi_arlen !== (rd_left > 256 ? 255 : rd_left - 1)) begin
                        $display("FAIL payload AR %h len=%h left=%d", m_axi_araddr, m_axi_arlen, rd_left);
                        $finish;
                    end
                    next_ar <= next_ar + 4096;
                    rd_left <= rd_left - m_axi_arlen - 1;
                end
                m_axi_arready <= 1'b0;
                rd_active <= 1'b1;
                rd_idx    <= m_axi_araddr[20:4];
                rd_rem    <= m_axi_arlen;
            end
            if (rd_active && !m_axi_rvalid && rng[1]) begin
                m_axi_rvalid <= 1'b1;
                m_axi_rdata  <= ddr[rd_idx];
                m_axi_rresp  <= ((fault == LP_DESC_RESP && rd_idx == 1) ||
                                 (fault == LP_DATA_RESP && rd_idx == LP_SRC + 1)) ? 2'b10 : 2'b00;
                m_axi_rlast  <= rd_rem == 0 || (fault == LP_DESC_LAST && rd_idx == 1) ||
                                (fault == LP_DATA_LAST && rd_idx == LP_SRC + 1);
            end
            if (m_axi_rvalid && m_axi_rready) begin
                m_axi_rvalid <= 1'b0;
                rd_active    <= !m_axi_rlast;
                rd_idx       <= rd_idx + 1'b1;
                rd_rem       <= rd_rem - 1'b1;
            end

            // Phía nhận được phép đợi WVALID rồi mới nhận AW.
            m_axi_awready <= !wr_active && m_axi_wvalid && rng[2];
            m_axi_wready  <= wr_active && !hold_wr && rng[3];
            if (m_axi_awvalid && m_axi_awready) begin
                if (m_axi_awaddr !== next_aw || next_aw >= LP_BASE + 64'h200000 ||
                    m_axi_awsize !== 3'd4 || m_axi_awburst !== 2'b01 || wr_left <= 0 ||
                    m_axi_awlen !== (wr_left > 256 ? 255 : wr_left - 1)) begin
                    $display("FAIL AW %h len=%h left=%d", m_axi_awaddr, m_axi_awlen, wr_left);
                    $finish;
                end
                next_aw <= next_aw + 4096;
                wr_left <= wr_left - m_axi_awlen - 1;
                m_axi_awready <= 1'b0;
                wr_active <= 1'b1;
                wr_idx    <= m_axi_awaddr[20:4];
                wr_rem    <= m_axi_awlen;
            end
            if (m_axi_wvalid && m_axi_wready) begin
                if (m_axi_wlast !== (wr_rem == 0)) begin
                    $display("FAIL WLAST");
                    $finish;
                end
                for (k = 0; k < 16; k = k + 1)
                    if (m_axi_wstrb[k]) ddr[wr_idx][k*8 +: 8] <= m_axi_wdata[k*8 +: 8];
                wr_idx <= wr_idx + 1'b1;
                wr_rem <= wr_rem - 1'b1;
                if (m_axi_wlast) begin
                    wr_active    <= 1'b0;
                    m_axi_wready <= 1'b0;
                    b_pending    <= 1'b1;
                end
            end
            if (b_pending && rng[4]) begin
                b_pending    <= 1'b0;
                m_axi_bvalid <= 1'b1;
                m_axi_bresp  <= fault == LP_WR_RESP ? 2'b11 : 2'b00;
            end
            if (m_axi_bvalid && m_axi_bready) m_axi_bvalid <= 1'b0;
        end
    end

    task write_bytes;
        input [3:0] mask;
        input [11:0] addr;
        input [31:0] data;
        begin
            fork
                begin
                    repeat (1 + rng[8:7]) @(negedge clk);
                    s_axi_awaddr  = addr;
                    s_axi_awvalid = 1'b1;
                    @(posedge clk);
                    while (!s_axi_awready) @(posedge clk);
                    @(negedge clk);
                    s_axi_awvalid = 1'b0;
                end
                begin
                    repeat (1 + rng[10:9]) @(negedge clk);
                    s_axi_wdata  = data;
                    s_axi_wstrb  = mask;
                    s_axi_wvalid = 1'b1;
                    @(posedge clk);
                    while (!s_axi_wready) @(posedge clk);
                    @(negedge clk);
                    s_axi_wvalid = 1'b0;
                end
            join
            repeat (rng[6:5]) @(negedge clk);
            s_axi_bready = 1'b1;
            @(posedge clk);
            while (!s_axi_bvalid) @(posedge clk);
            @(negedge clk);
            s_axi_bready = 1'b0;
        end
    endtask

    task axi_write;
        input [11:0] addr;
        input [31:0] data;
        begin
            write_bytes(4'hf, addr, data);
        end
    endtask

    task axi_read;
        input  [11:0] addr;
        output [31:0] data;
        begin
            @(negedge clk);
            s_axi_araddr  = addr;
            s_axi_arvalid = 1'b1;
            @(posedge clk);
            while (!s_axi_arready) @(posedge clk);
            @(negedge clk);
            s_axi_arvalid = 1'b0;
            repeat (rng[12:11]) @(negedge clk);
            s_axi_rready = 1'b1;
            @(posedge clk);
            while (!s_axi_rvalid) @(posedge clk);
            data = s_axi_rdata;
            @(negedge clk);
            s_axi_rready = 1'b0;
        end
    endtask

    task wait_done;
        output [31:0] status;
        begin
            status = 32'd0;
            while (!status[1]) axi_read(12'h004, status);
            if (rd_active || wr_active || b_pending || m_axi_bvalid || m_axi_awvalid ||
                m_axi_arvalid || m_axi_wvalid || expect_desc || (!status[3] && (rd_left || wr_left))) begin
                $display("FAIL premature completion %h", status);
                $finish;
            end
        end
    endtask

    `include "rfc8439.vh"

    integer i, pass_cnt;
    integer full_reads, full_writes;
    initial begin
        full_reads = 0;
        full_writes = 0;
        #4000000;
        $display("FAIL timeout");
        $finish;
    end
    always @(posedge clk) begin
        if (m_axi_arvalid && m_axi_arready && m_axi_arlen == 255)
            full_reads <= full_reads + 1;
        if (m_axi_awvalid && m_axi_awready && m_axi_awlen == 255)
            full_writes <= full_writes + 1;
    end
    reg [31:0] st, tag_w;
    reg [127:0] got_tag;

    initial begin
        passed = 0;
        fault = 0;
        hold_wr = 0;
        rst_n         = 1'b0;
        s_axi_awvalid = 1'b0;
        s_axi_wvalid  = 1'b0;
        s_axi_bready  = 1'b0;
        s_axi_arvalid = 1'b0;
        s_axi_rready  = 1'b0;
        pass_cnt      = 0;

        repeat (20) @(negedge clk);
        rst_n = 1'b1;
        repeat (2) @(posedge clk);

        // Nạp khóa theo RFC 8439, mục 2.8.2.
        for (i = 0; i < 8; i = i + 1)
            axi_write(12'h010 + i*4, LP_282_KEY[i*32 +: 32]);

        write_bytes(4'h5, 12'h010, ~LP_282_KEY[31:0]);
        if (dut.w_key[31:0] !== (LP_282_KEY[31:0] ^ 32'h00ff00ff)) begin
            $display("FAIL KEY byte enables");
            $finish;
        end
        write_bytes(4'h5, 12'h010, LP_282_KEY[31:0]);
        axi_write(12'h008, 32'hffffffff);
        axi_write(12'h00c, 32'hffffffff);
        for (i = 8; i <= 12; i = i + 4) begin
            axi_read(i, st);
            if (st !== 0) begin
                $display("FAIL unused offset %h", i);
                $finish;
            end
        end
        load_rfc;
        axi_write(12'h000, 32'd1);
        wait_done(st);
        for (i = 0; i < 4; i = i + 1) begin
            axi_read(12'h050 + i*4, tag_w);
            got_tag[i*32 +: 32] = tag_w;
        end
        if (st !== 32'h6 || got_tag !== LP_282_TAG) begin
            $display("FAIL Case 1 encrypt: st=%h tag=%h", st, got_tag);
            $finish;
        end
        for (i = 0; i < 7; i = i + 1)
            if (ddr[LP_DST + i] !== LP_282_CIPHERTEXT[i*128 +: 128]) begin
                $display("FAIL Case 1 ct[%0d]", i);
                $finish;
            end
        if (ddr[LP_DST+7] !== {112'hffffffffffffffffffffffffffff, LP_282_CIPHERTEXT[7*128 +: 16]}) begin
            $display("FAIL Case 1 ct[7]");
            $finish;
        end
        pass_cnt = pass_cnt + 1;

        ddr[0][64] = 1'b1;
        ddr[2] = LP_282_TAG;
        for (i = 0; i < 8; i = i + 1) begin
            ddr[LP_SRC+1+i] = ddr[LP_DST+i];
            ddr[LP_DST+i] = 128'd0;
        end
        axi_write(12'h000, 32'd1);
        wait_done(st);
        if (st !== 32'h6) begin
            $display("FAIL Case 2 decrypt: st=%h", st);
            $finish;
        end
        for (i = 0; i < 7; i = i + 1)
            if (ddr[LP_DST + i] !== LP_282_PLAINTEXT[i*128 +: 128]) begin
                $display("FAIL Case 2 pt[%0d]", i);
                $finish;
            end
        if (ddr[LP_DST+7] !== {112'd0, LP_282_PLAINTEXT[7*128 +: 16]} || dut.w_tag !== 0) begin
            $display("FAIL decrypt tail or tag");
            $finish;
        end
        pass_cnt = pass_cnt + 1;

        // Đảo một bit của thẻ để kiểm tra trường hợp từ chối.
        ddr[2] = LP_282_TAG ^ 128'd1;
        axi_write(12'h000, 32'd1);
        wait_done(st);
        if (st !== 32'h2) begin
            $display("FAIL Case 3 tamper: st=%h", st);
            $finish;
        end
        pass_cnt = pass_cnt + 1;

        // Cả AAD và phần tải đều rỗng.
        ddr[0] = 128'd0;
        ddr[2] = 128'd0;
        axi_write(12'h000, 32'd1);
        wait_done(st);
        if (st !== 32'h6) begin
            $display("FAIL Case 4 zero-len: st=%h", st);
            $finish;
        end
        pass_cnt = pass_cnt + 1;

        // Một trang đầy và một byte lẻ. Giữ nguyên 15 byte cao ở đích.
        ddr[0] = {64'd0, 32'd4097, 32'd0};
        ddr[1] = 128'd1;
        for (i = 0; i < 257; i = i + 1) begin
            ddr[LP_SRC+i] = {4{i}};
        end
        ddr[LP_DST+256] = {128{1'b1}};
        axi_write(0, 1);
        wait_done(st);
        if (st !== 6 || ddr[LP_DST+256][127:8] !== {120{1'b1}}) begin
            $display("FAIL page encryption or WSTRB");
            $finish;
        end
        for (i = 0; i < 4; i = i + 1) begin
            axi_read(12'h050 + i*4, tag_w);
            ddr[2][i*32 +: 32] = tag_w;
        end
        for (i = 0; i < 257; i = i + 1) begin
            ddr[LP_SRC+i] = ddr[LP_DST+i];
            ddr[LP_DST+i] = {128{1'b1}};
        end
        ddr[0][64] = 1'b1;
        axi_write(0, 1);
        wait_done(st);
        if (st !== 6 || full_reads !== 2 || full_writes !== 2 ||
            ddr[LP_DST+256] !== {{120{1'b1}}, 8'd0}) begin
            $display("FAIL full bursts R=%d W=%d status=%h", full_reads, full_writes, st);
            $finish;
        end
        for (i = 0; i < 256; i = i + 1)
            if (ddr[LP_DST+i] !== {4{i}}) begin
                $display("FAIL round trip beat %d", i);
                $finish;
            end
        pass_cnt = pass_cnt + 2;

        if ($test$plusargs("maxlen")) begin
            ddr[0] = {64'd0, 32'hff000, 32'd0};
            for (i = 0; i < 65280; i = i + 1) begin
                ddr[LP_SRC+i] = {4{i}};
            end
            axi_write(0, 1);
            wait_done(st);
            if (st !== 6 || full_reads !== 257 || full_writes !== 257) begin
                $display("FAIL maximum length %h R=%d W=%d", st, full_reads, full_writes);
                $finish;
            end
            $display("PASS maxlen bytes=1044480 pages=255");
            pass_cnt = pass_cnt + 1;
        end
        check_fault(LP_LENGTH, 32'hffffffff, 0);
        check_fault(LP_LENGTH, 0, 32'h100000);
        check_fault(LP_LENGTH, 0, 32'hfffff);
        check_fault(LP_LENGTH, 0, 32'hff001);
        check_fault(LP_LENGTH, 1, 32'hfeff1);
        check_fault(LP_LENGTH, 32'h80000, 32'h80000);
        check_fault(LP_DESC_RESP, 0, 512);
        check_fault(LP_DATA_RESP, 0, 512);
        check_fault(LP_WR_RESP, 0, 512);
        check_fault(LP_ABORT, 0, 512);
`ifndef AMD_CHECKER
        check_fault(LP_DESC_LAST, 0, 512);
        check_fault(LP_DATA_LAST, 0, 512);
`else
        if ($test$plusargs("badlast")) begin
            check_fault(LP_DESC_LAST, 0, 512);
        end
`endif
        repeat (16) @(posedge clk);
        $display("seed=%0d AR stalls=%0d R gaps=%0d AW stalls=%0d W stalls=%0d B gaps=%0d",
                 seed, ar_stall, r_gap, aw_stall, w_stall, b_gap);
        if (!ar_stall || !r_gap || !aw_stall || !w_stall || !b_gap || !zero_writes) begin
            $display("FAIL missing stall or abort coverage");
            $finish;
        end
`ifdef AMD_CHECKER
        if ({full_asserted, lite_asserted, full_status, lite_status} !== 322'd0) begin
            $display("FAIL AMD checker status full=%h lite=%h", full_status, lite_status);
            $finish;
        end
        $display("PASS AMD AXI4 and AXI4-Lite checkers");
`endif
        passed = 1'b1;
        $display("PASS tb_axi_wrapper cases=%0d", pass_cnt);
        $finish;
    end

    task load_rfc;
        integer j;
        begin
            // Bit dự phòng và byte thừa khác 0 không được làm thay đổi thẻ.
            ddr[0] = {{63{1'b1}}, 1'b0, 32'd114, 32'd12};
            ddr[1] = {32'hffffffff, LP_282_NONCE};
            ddr[2] = 128'd0;
            ddr[LP_SRC] = {32'ha5a5a5a5, LP_282_AAD[95:0]};
            for (j = 0; j < 8; j = j + 1) begin
                ddr[LP_SRC+1+j] = LP_282_PLAINTEXT[j*128 +: 128];
                ddr[LP_DST+j] = {128{1'b1}};
            end
            ddr[LP_SRC+8][127:16] = {14{8'h5a}};
        end
    endtask

    task check_fault;
        input integer kind;
        input [31:0] aad, msg;
        integer reads, writes, cmds;
        begin
            reads = ar_count;
            writes = aw_count;
            cmds = cmd_count;
            fault = kind;
            ddr[0] = {64'd0, msg, aad};
            ddr[1] = 128'd1;
            ddr[2] = 128'd0;
            hold_wr = kind == LP_ABORT;
            axi_write(0, 1);
            if (kind == LP_ABORT) begin
                wait (wr_active && m_axi_wvalid);
                axi_write(0, 2);
                axi_read(4, st);
                if (st !== 32'h00000009) begin
                    $display("FAIL premature abort completion %h", st);
                    $finish;
                end
                hold_wr = 1'b0;
            end
            wait_done(st);
            if (st !== 32'ha || dut.w_tag !== 0 ||
                (kind <= LP_DESC_LAST && (aw_count != writes || ar_count != reads + 1 || cmd_count != cmds))) begin
                $display("FAIL fault=%d status=%h", kind, st);
                $finish;
            end
            $display("fault=%0d aad=%0d msg=%0d status=%h AR=%0d AW=%0d", kind, aad, msg,
                     st, ar_count-reads, aw_count-writes);
            fault = 0;
            axi_write(0, 2);
            axi_read(4, st);
            if (st !== 0 || dut.w_tag !== 0) begin
                $display("FAIL clear %h", st);
                $finish;
            end
            load_rfc;
            axi_write(0, 1);
            wait_done(st);
            if (st !== 6 || dut.w_tag !== LP_282_TAG || ddr[LP_DST] !== LP_282_CIPHERTEXT[127:0]) begin
                $display("FAIL recovery kind=%0d status=%h", kind, st);
                $finish;
            end
            pass_cnt = pass_cnt + 2;
        end
    endtask
endmodule
`default_nettype wire
