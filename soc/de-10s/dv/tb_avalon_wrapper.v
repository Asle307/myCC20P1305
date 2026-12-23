`default_nettype none
`timescale 1ns/1ps
module tb_avalon_wrapper;
    reg          clk;
    reg          rst_n;

    reg  [ 31:0] avs_writedata;
    wire [ 31:0] avs_readdata;
    reg  [ 11:0] avs_addr;
    reg  [  3:0] avs_byteenable;
    reg          avs_write;
    reg          avs_read;
    wire         avs_waitrequest;

    wire [ 31:0] avm_rd_addr;
    wire [  4:0] avm_rd_burstcount;
    wire         avm_rd_read;
    reg          avm_rd_waitrequest;
    reg  [127:0] avm_rd_readdata;
    reg  [  1:0] avm_rd_response;
    reg          avm_rd_readdatavalid;

    wire [ 31:0] avm_wr_addr;
    wire [127:0] avm_wr_writedata;
    wire [ 15:0] avm_wr_byteenable;
    wire [  4:0] avm_wr_burstcount;
    wire         avm_wr_write;
    reg          avm_wr_waitrequest;
    reg  [  1:0] avm_wr_response;
    reg          avm_wr_writeresponsevalid;

    aead_avalon_wrapper dut (
        .i_clk                          (clk),
        .i_rst_n                        (rst_n),

        .i_avs_writedata                (avs_writedata),
        .o_avs_readdata                 (avs_readdata),
        .i_avs_addr                     (avs_addr),
        .i_avs_byteenable               (avs_byteenable),
        .i_avs_write                    (avs_write),
        .i_avs_read                     (avs_read),
        .o_avs_waitrequest              (avs_waitrequest),

        .o_avm_rd_addr                  (avm_rd_addr),
        .o_avm_rd_burstcount            (avm_rd_burstcount),
        .o_avm_rd_read                  (avm_rd_read),
        .i_avm_rd_waitrequest           (avm_rd_waitrequest),
        .i_avm_rd_readdata              (avm_rd_readdata),
        .i_avm_rd_response              (avm_rd_response),
        .i_avm_rd_readdatavalid         (avm_rd_readdatavalid),

        .o_avm_wr_addr                  (avm_wr_addr),
        .o_avm_wr_writedata             (avm_wr_writedata),
        .o_avm_wr_byteenable            (avm_wr_byteenable),
        .o_avm_wr_burstcount            (avm_wr_burstcount),
        .o_avm_wr_write                 (avm_wr_write),
        .i_avm_wr_waitrequest           (avm_wr_waitrequest),
        .i_avm_wr_response              (avm_wr_response),
        .i_avm_wr_writeresponsevalid    (avm_wr_writeresponsevalid)
    );

    initial clk = 1'b0;
    always #5 clk = ~clk;

    localparam [31:0] LP_BASE = 32'h3fe0_0000;
    localparam integer LP_SRC = 256, LP_DST = 65536;
    localparam integer LP_LENGTH = 1, LP_DESC_RESP = 2, LP_DATA_RESP = 3,
                       LP_WR_RESP = 4, LP_ABORT = 5;

    reg [127:0] ddr [0:131071];
    integer rd_left, wr_left, cmd_count;
    reg [ 31:0] next_rd, next_wr;
    reg         expect_desc;
    reg         rd_active;
    reg [ 16:0] rd_idx;
    reg [  4:0] rd_rem;
    reg         wr_active;
    reg [ 16:0] wr_idx;
    reg [  4:0] wr_rem;
    reg         b_pending, hold_wr;
    reg [ 31:0] rng;
    integer     seed, k, fault;
    integer     rd_stall, r_gap, wr_stall, b_gap;
    integer     rd_count, wr_count, zero_writes;
    integer     full_reads, full_writes;
    reg [ 36:0] prev_rd;
    reg [180:0] prev_wr;
    reg         hold_rd, hold_wr_req;

    initial begin
        if (!$value$plusargs("seed=%d", seed)) seed = 12345;
    end

    always @(posedge clk) begin
        if (!rst_n) begin
            hold_rd     <= 1'b0;
            hold_wr_req <= 1'b0;
            rd_count    <= 0;
            wr_count    <= 0;
            zero_writes <= 0;
            cmd_count   <= 0;
            rd_stall    <= 0;
            r_gap       <= 0;
            wr_stall    <= 0;
            b_gap       <= 0;
            full_reads  <= 0;
            full_writes <= 0;
        end
        else begin
            if (hold_rd && {avm_rd_read, avm_rd_addr, avm_rd_burstcount} !== {1'b1, prev_rd}) begin
                $display("FAIL unstable Avalon read request");
                $finish;
            end
            if (hold_wr_req && {avm_wr_write, avm_wr_addr, avm_wr_burstcount, avm_wr_writedata, avm_wr_byteenable} !== {1'b1, prev_wr}) begin
                $display("FAIL unstable Avalon write request");
                $finish;
            end
            hold_rd     <= avm_rd_read && avm_rd_waitrequest;
            hold_wr_req <= avm_wr_write && avm_wr_waitrequest;
            prev_rd     <= {avm_rd_addr, avm_rd_burstcount};
            prev_wr     <= {avm_wr_addr, avm_wr_burstcount, avm_wr_writedata, avm_wr_byteenable};

            if (dut.w_cmd_valid && dut.w_cmd_ready) begin
                cmd_count <= cmd_count + 1;
            end
            if (avm_rd_read && !avm_rd_waitrequest) begin
                rd_count <= rd_count + 1;
                if (avm_rd_burstcount == 5'd16) begin
                    full_reads <= full_reads + 1;
                end
            end
            if (avm_wr_write && !avm_wr_waitrequest && !wr_active) begin
                wr_count <= wr_count + 1;
                if (avm_wr_burstcount == 5'd16) begin
                    full_writes <= full_writes + 1;
                end
            end
            if (avm_wr_write && !avm_wr_waitrequest && !avm_wr_byteenable) begin
                zero_writes <= zero_writes + 1;
            end
            if (avm_rd_read && avm_rd_waitrequest) rd_stall <= rd_stall + 1;
            if (rd_active && !rng[1]) r_gap <= r_gap + 1;
            if (avm_wr_write && avm_wr_waitrequest && !hold_wr) wr_stall <= wr_stall + 1;
            if (b_pending && !rng[4]) b_gap <= b_gap + 1;
        end
    end

    // Mô hình bộ nhớ Avalon-MM hỗ trợ burst 1..16, waitrequest ngẫu nhiên và response.
    always @(posedge clk) begin
        if (!rst_n) begin
            rng                       <= seed;
            expect_desc               <= 1'b0;
            rd_active                 <= 1'b0;
            wr_active                 <= 1'b0;
            b_pending                 <= 1'b0;
            avm_rd_waitrequest        <= 1'b1;
            avm_rd_readdatavalid      <= 1'b0;
            avm_rd_response           <= 2'b00;
            avm_rd_readdata           <= 128'd0;
            avm_wr_waitrequest        <= 1'b1;
            avm_wr_writeresponsevalid <= 1'b0;
            avm_wr_response           <= 2'b00;
        end
        else begin
            if (dut.w_start) begin
                expect_desc <= 1'b1;
            end
            rng <= {rng[30:0], rng[31] ^ rng[21] ^ rng[1] ^ rng[0]};

            // Kênh đọc Avalon-MM
            avm_rd_waitrequest   <= rd_active || !rng[0];
            avm_rd_readdatavalid <= 1'b0;
            if (avm_rd_read && !avm_rd_waitrequest) begin
                if (expect_desc) begin
                    if (avm_rd_addr !== LP_BASE || avm_rd_burstcount !== 5'd3) begin
                        $display("FAIL descriptor read %h burst=%0d", avm_rd_addr, avm_rd_burstcount);
                        $finish;
                    end
                    expect_desc <= 1'b0;
                    next_rd     <= LP_BASE + 32'h0000_1000;
                    next_wr     <= LP_BASE + 32'h0010_0000;
                    rd_left     <= (ddr[0][31:0] + 32'd15) / 16 + (ddr[0][63:32] + 32'd15) / 16;
                    wr_left     <= (ddr[0][63:32] + 32'd15) / 16;
                end
                else begin
                    if (avm_rd_addr !== next_rd || next_rd >= LP_BASE + 32'h0010_0000 ||
                        rd_left <= 0 || avm_rd_burstcount !== (rd_left > 16 ? 5'd16 : rd_left[4:0])) begin
                        $display("FAIL payload read %h burst=%0d left=%0d", avm_rd_addr, avm_rd_burstcount, rd_left);
                        $finish;
                    end
                    next_rd <= next_rd + ({27'd0, avm_rd_burstcount} << 4);
                    rd_left <= rd_left - avm_rd_burstcount;
                end
                avm_rd_waitrequest <= 1'b1;
                rd_active          <= 1'b1;
                rd_idx             <= avm_rd_addr[20:4];
                rd_rem             <= avm_rd_burstcount;
            end
            else if (rd_active && rng[1]) begin
                avm_rd_readdatavalid <= 1'b1;
                avm_rd_readdata      <= ddr[rd_idx];
                avm_rd_response      <= ((fault == LP_DESC_RESP && rd_idx == 17'd1) ||
                                         (fault == LP_DATA_RESP && rd_idx == LP_SRC + 1)) ? 2'b10 : 2'b00;
                rd_idx               <= rd_idx + 17'd1;
                rd_rem               <= rd_rem - 5'd1;
                if (rd_rem == 5'd1) begin
                    rd_active <= 1'b0;
                end
            end

            // Kênh ghi Avalon-MM
            avm_wr_waitrequest        <= b_pending || hold_wr || !rng[3];
            avm_wr_writeresponsevalid <= 1'b0;
            if (avm_wr_write && !avm_wr_waitrequest) begin
                if (!wr_active) begin
                    if (avm_wr_addr !== next_wr || next_wr >= LP_BASE + 32'h0020_0000 ||
                        wr_left <= 0 || avm_wr_burstcount !== (wr_left > 16 ? 5'd16 : wr_left[4:0])) begin
                        $display("FAIL write burst %h burst=%0d left=%0d", avm_wr_addr, avm_wr_burstcount, wr_left);
                        $finish;
                    end
                    next_wr <= next_wr + ({27'd0, avm_wr_burstcount} << 4);
                    wr_left <= wr_left - avm_wr_burstcount;
                    for (k = 0; k < 16; k = k + 1) begin
                        if (avm_wr_byteenable[k]) begin
                            ddr[avm_wr_addr[20:4]][k*8 +: 8] <= avm_wr_writedata[k*8 +: 8];
                        end
                    end
                    if (avm_wr_burstcount == 5'd1) begin
                        b_pending          <= 1'b1;
                        avm_wr_waitrequest <= 1'b1;
                    end
                    else begin
                        wr_active <= 1'b1;
                        wr_idx    <= avm_wr_addr[20:4] + 17'd1;
                        wr_rem    <= avm_wr_burstcount - 5'd1;
                    end
                end
                else begin
                    for (k = 0; k < 16; k = k + 1) begin
                        if (avm_wr_byteenable[k]) begin
                            ddr[wr_idx][k*8 +: 8] <= avm_wr_writedata[k*8 +: 8];
                        end
                    end
                    wr_idx <= wr_idx + 17'd1;
                    wr_rem <= wr_rem - 5'd1;
                    if (wr_rem == 5'd1) begin
                        wr_active          <= 1'b0;
                        b_pending          <= 1'b1;
                        avm_wr_waitrequest <= 1'b1;
                    end
                end
            end
            if (b_pending && rng[4]) begin
                b_pending                 <= 1'b0;
                avm_wr_writeresponsevalid <= 1'b1;
                avm_wr_response           <= (fault == LP_WR_RESP) ? 2'b11 : 2'b00;
            end
        end
    end

    task avs_write_bytes;
        input [ 3:0] mask;
        input [11:0] addr;
        input [31:0] data;
        begin
            @(negedge clk);
            avs_addr       = addr;
            avs_writedata  = data;
            avs_byteenable = mask;
            avs_write      = 1'b1;
            @(posedge clk);
            while (avs_waitrequest) @(posedge clk);
            @(negedge clk);
            avs_write      = 1'b0;
        end
    endtask

    task avs_write_word;
        input [11:0] addr;
        input [31:0] data;
        begin
            avs_write_bytes(4'hf, addr, data);
        end
    endtask

    task avs_read_word;
        input  [11:0] addr;
        output [31:0] data;
        begin
            @(negedge clk);
            avs_addr = addr;
            avs_read = 1'b1;
            @(posedge clk);
            while (avs_waitrequest) @(posedge clk);
            @(negedge clk);
            avs_read = 1'b0;
            data     = avs_readdata;
        end
    endtask

    task wait_done;
        output [31:0] status;
        begin
            status = 32'd0;
            while (!status[1]) avs_read_word(12'h004, status);
            if (rd_active || wr_active || b_pending || avm_wr_writeresponsevalid ||
                avm_rd_read || avm_wr_write || expect_desc || (!status[3] && (rd_left || wr_left))) begin
                $display("FAIL premature completion %h", status);
                $finish;
            end
        end
    endtask

    `include "rfc8439.vh"

    integer i, pass_cnt;
    reg [ 31:0] st, tag_w;
    reg [127:0] got_tag;

    initial begin
        #40000000;
        $display("FAIL timeout");
        $finish;
    end

    initial begin
        fault          = 0;
        hold_wr        = 1'b0;
        rst_n          = 1'b0;
        avs_addr       = 12'd0;
        avs_writedata  = 32'd0;
        avs_byteenable = 4'hf;
        avs_write      = 1'b0;
        avs_read       = 1'b0;
        pass_cnt       = 0;

        repeat (20) @(negedge clk);
        rst_n = 1'b1;
        repeat (2) @(posedge clk);

        for (i = 0; i < 8; i = i + 1) begin
            avs_write_word(12'h010 + i*4, LP_282_KEY[i*32 +: 32]);
        end

        avs_write_bytes(4'h5, 12'h010, ~LP_282_KEY[31:0]);
        if (dut.w_key[31:0] !== (LP_282_KEY[31:0] ^ 32'h00ff_00ff)) begin
            $display("FAIL KEY byte enables");
            $finish;
        end
        avs_write_bytes(4'h5, 12'h010, LP_282_KEY[31:0]);

        avs_write_word(12'h008, 32'hffff_ffff);
        avs_write_word(12'h00c, 32'hffff_ffff);
        for (i = 8; i <= 12; i = i + 4) begin
            avs_read_word(i, st);
            if (st !== 32'd0) begin
                $display("FAIL unused offset %h", i);
                $finish;
            end
        end

        // Trường hợp 1: Mã hóa RFC 8439 §2.8.2
        load_rfc;
        avs_write_word(12'h000, 32'd1);
        wait_done(st);
        for (i = 0; i < 4; i = i + 1) begin
            avs_read_word(12'h050 + i*4, tag_w);
            got_tag[i*32 +: 32] = tag_w;
        end
        if (st !== 32'h6 || got_tag !== LP_282_TAG) begin
            $display("FAIL Case 1 encrypt: st=%h tag=%h", st, got_tag);
            $finish;
        end
        for (i = 0; i < 7; i = i + 1) begin
            if (ddr[LP_DST + i] !== LP_282_CIPHERTEXT[i*128 +: 128]) begin
                $display("FAIL Case 1 ct[%0d]", i);
                $finish;
            end
        end
        if (ddr[LP_DST + 7] !== {112'hffff_ffff_ffff_ffff_ffff_ffff_ffff, LP_282_CIPHERTEXT[7*128 +: 16]}) begin
            $display("FAIL Case 1 ct[7] %h", ddr[LP_DST + 7]);
            $finish;
        end
        pass_cnt = pass_cnt + 1;

        // Trường hợp 2: Giải mã RFC 8439 §2.8.2
        ddr[0][64] = 1'b1;
        ddr[2]     = LP_282_TAG;
        for (i = 0; i < 8; i = i + 1) begin
            ddr[LP_SRC + 1 + i] = ddr[LP_DST + i];
            ddr[LP_DST + i]     = 128'd0;
        end
        avs_write_word(12'h000, 32'd1);
        wait_done(st);
        if (st !== 32'h6) begin
            $display("FAIL Case 2 decrypt: st=%h", st);
            $finish;
        end
        for (i = 0; i < 7; i = i + 1) begin
            if (ddr[LP_DST + i] !== LP_282_PLAINTEXT[i*128 +: 128]) begin
                $display("FAIL Case 2 pt[%0d]", i);
                $finish;
            end
        end
        if (ddr[LP_DST + 7] !== {112'd0, LP_282_PLAINTEXT[7*128 +: 16]} || dut.w_tag !== 128'd0) begin
            $display("FAIL decrypt tail or tag");
            $finish;
        end
        pass_cnt = pass_cnt + 1;

        // Trường hợp 3: Lỗi xác thực thẻ
        ddr[2] = LP_282_TAG ^ 128'd1;
        avs_write_word(12'h000, 32'd1);
        wait_done(st);
        if (st !== 32'h2) begin
            $display("FAIL Case 3 tamper: st=%h", st);
            $finish;
        end
        pass_cnt = pass_cnt + 1;

        // Trường hợp 4: AAD và tải đều rỗng
        ddr[0] = 128'd0;
        ddr[2] = 128'd0;
        avs_write_word(12'h000, 32'd1);
        wait_done(st);
        if (st !== 32'h6) begin
            $display("FAIL Case 4 zero-len: st=%h", st);
            $finish;
        end
        pass_cnt = pass_cnt + 1;

        // Trường hợp 5: Đa burst 4097 byte + kiểm tra byteenable byte lẻ
        ddr[0] = {64'd0, 32'd4097, 32'd0};
        ddr[1] = 128'd1;
        for (i = 0; i < 257; i = i + 1) begin
            ddr[LP_SRC + i] = {4{i}};
        end
        ddr[LP_DST + 256] = {128{1'b1}};
        avs_write_word(12'h000, 32'd1);
        wait_done(st);
        if (st !== 32'h6 || ddr[LP_DST + 256][127:8] !== {120{1'b1}}) begin
            $display("FAIL page encryption or byteenable");
            $finish;
        end
        for (i = 0; i < 4; i = i + 1) begin
            avs_read_word(12'h050 + i*4, tag_w);
            ddr[2][i*32 +: 32] = tag_w;
        end
        for (i = 0; i < 257; i = i + 1) begin
            ddr[LP_SRC + i] = ddr[LP_DST + i];
            ddr[LP_DST + i] = {128{1'b1}};
        end
        ddr[0][64] = 1'b1;
        avs_write_word(12'h000, 32'd1);
        wait_done(st);
        if (st !== 32'h6 || full_reads < 32 || full_writes < 32 ||
            ddr[LP_DST + 256] !== {{120{1'b1}}, 8'd0}) begin
            $display("FAIL full bursts R=%0d W=%0d status=%h", full_reads, full_writes, st);
            $finish;
        end
        for (i = 0; i < 256; i = i + 1) begin
            if (ddr[LP_DST + i] !== {4{i}}) begin
                $display("FAIL round trip beat %0d", i);
                $finish;
            end
        end
        pass_cnt = pass_cnt + 2;

        // Trường hợp lỗi độ dài, lỗi phản hồi và hủy lệnh giữa burst
        check_fault(LP_LENGTH, 32'hffff_ffff, 32'd0);
        check_fault(LP_LENGTH, 32'd0, 32'h0010_0000);
        check_fault(LP_LENGTH, 32'd0, 32'h000f_f001);
        check_fault(LP_LENGTH, 32'd1, 32'h000f_eff1);
        check_fault(LP_DESC_RESP, 32'd0, 32'd512);
        check_fault(LP_DATA_RESP, 32'd0, 32'd512);
        check_fault(LP_WR_RESP, 32'd0, 32'd512);
        check_fault(LP_ABORT, 32'd0, 32'd512);

        repeat (16) @(posedge clk);
        $display("seed=%0d RD stalls=%0d R gaps=%0d WR stalls=%0d B gaps=%0d zero_wr=%0d",
                 seed, rd_stall, r_gap, wr_stall, b_gap, zero_writes);
        if (!rd_stall || !r_gap || !wr_stall || !b_gap || !zero_writes) begin
            $display("FAIL missing stall or abort coverage");
            $finish;
        end
        $display("PASS tb_avalon_wrapper cases=%0d", pass_cnt);
        $finish;
    end

    task load_rfc;
        integer j;
        begin
            ddr[0]      = {{63{1'b1}}, 1'b0, 32'd114, 32'd12};
            ddr[1]      = {32'hffff_ffff, LP_282_NONCE};
            ddr[2]      = 128'd0;
            ddr[LP_SRC] = {32'ha5a5_a5a5, LP_282_AAD[95:0]};
            for (j = 0; j < 8; j = j + 1) begin
                ddr[LP_SRC + 1 + j] = LP_282_PLAINTEXT[j*128 +: 128];
                ddr[LP_DST + j]     = {128{1'b1}};
            end
            ddr[LP_SRC + 8][127:16] = {14{8'h5a}};
        end
    endtask

    task check_fault;
        input integer kind;
        input [31:0] aad, msg;
        integer reads, writes, cmds;
        begin
            reads  = rd_count;
            writes = wr_count;
            cmds   = cmd_count;
            fault  = kind;
            ddr[0] = {64'd0, msg, aad};
            ddr[1] = 128'd1;
            ddr[2] = 128'd0;
            hold_wr = (kind == LP_ABORT);
            avs_write_word(12'h000, 32'd1);
            if (kind == LP_ABORT) begin
                wait (avm_wr_write);
                avs_write_word(12'h000, 32'd2);
                avs_read_word(12'h004, st);
                if (st !== 32'h0000_0009) begin
                    $display("FAIL premature abort completion %h", st);
                    $finish;
                end
                hold_wr = 1'b0;
            end
            wait_done(st);
            if (st !== 32'ha || dut.w_tag !== 128'd0 ||
                (kind <= LP_DESC_RESP && (wr_count != writes || rd_count != reads + 1 || cmd_count != cmds))) begin
                $display("FAIL fault=%0d status=%h", kind, st);
                $finish;
            end
            $display("fault=%0d aad=%0d msg=%0d status=%h RD=%0d WR=%0d",
                     kind, aad, msg, st, rd_count - reads, wr_count - writes);
            fault = 0;
            avs_write_word(12'h000, 32'd2);
            avs_read_word(12'h004, st);
            if (st !== 32'd0 || dut.w_tag !== 128'd0) begin
                $display("FAIL clear %h", st);
                $finish;
            end
            load_rfc;
            avs_write_word(12'h000, 32'd1);
            wait_done(st);
            if (st !== 32'h6 || dut.w_tag !== LP_282_TAG || ddr[LP_DST] !== LP_282_CIPHERTEXT[127:0]) begin
                $display("FAIL recovery kind=%0d status=%h", kind, st);
                $finish;
            end
            pass_cnt = pass_cnt + 2;
        end
    endtask
endmodule
`default_nettype wire
