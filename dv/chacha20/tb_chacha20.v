`timescale 1ns / 1ps

//------------------------------------------------------------------------------
// File name   : tb_chacha20.v
// Author      : Asle307
// Project     : myCC20P1305
// Description : Unit testbench for the shared ChaCha20 core and RFC 8439 §2.8.2.
//------------------------------------------------------------------------------
`default_nettype none

module tb_chacha20;
    localparam [255:0] LP_KEY = 256'h9f9e9d9c_9b9a9998_97969594_93929190_8f8e8d8c_8b8a8988_87868584_83828180;
    localparam [95:0] LP_NONCE = 96'h47464544_43424140_00000007;
    // RFC 8439 2.8.2 OTK (counter=0) and counter=1 first 4 beats
    localparam [255:0] LP_EXP_OTK = 256'hff53d53e_7875932a_ebd97510_73d6e10a_8455e9a4_557ab609_af47b42d_252bac7b;
    localparam [511:0] LP_EXP_BLK1 = 512'h591bb811_cf85a460_4f6d69be_6eb20475_e852dbfa_0fb2dab8_2b5e8eac_38cb9e4e_a5038255_87d08add_de6e0109_3f88c0c1_ae0a8136_fb8fe215_ba40fd01_5de97b9f;

    reg             r_clk;
    reg             r_rst_n;
    reg             r_core_flush;
    reg             r_core_start;
    reg             r_core_reserve_ready;
    wire            w_core_otk_r_valid;
    wire            w_core_otk_s_valid;
    wire            w_core_reserve;
    wire    [127:0] w_core_ks;
    wire            w_core_write;

    integer         r_errors;
    integer         r_idx;
    reg     [511:0] r_got_blk;

    cc20_core u_dut (
        .i_clk          (r_clk),
        .i_rst_n        (r_rst_n),
        .i_flush        (r_core_flush),
        .i_key          (LP_KEY),
        .i_nonce        (LP_NONCE),
        .i_start        (r_core_start),
        .o_otk_r_valid  (w_core_otk_r_valid),
        .o_otk_s_valid  (w_core_otk_s_valid),
        .i_reserve_ready(r_core_reserve_ready),
        .o_reserve      (w_core_reserve),
        .o_ks_data      (w_core_ks),
        .o_ks_write     (w_core_write)
    );

    initial begin
        r_clk = 1'b0;
        forever #5 r_clk = ~r_clk;
    end

    task check_core;
        input [31:0] target_blocks;
        reg otk_seen;
        integer cyc;
        integer reserve_count;
        begin
            r_core_reserve_ready = 1'b0;
            @(negedge r_clk);
            r_core_start = 1'b1;
            @(posedge r_clk);
            @(negedge r_clk);
            r_core_start = 1'b0;

            // Hold the core before accepting payload block reservations.
            repeat (3) begin
                @(posedge r_clk);
                if (w_core_reserve !== 1'b0 || w_core_write !== 1'b0) begin
                    $display("FAIL core ignored reserve backpressure");
                    r_errors = r_errors + 1;
                end
            end
            @(negedge r_clk);
            r_core_reserve_ready = 1'b1;

            otk_seen = 1'b0;
            r_idx = 0;
            reserve_count = 0;
            r_got_blk = 512'd0;
            for (
                cyc = 0;
                cyc < 500 && (reserve_count < target_blocks || r_idx < target_blocks * 4 || !otk_seen);
                cyc = cyc + 1
            ) begin
                @(posedge r_clk);
                if (w_core_reserve && r_core_reserve_ready) begin
                    reserve_count = reserve_count + 1;
                    if (reserve_count == target_blocks) begin
                        @(negedge r_clk);
                        r_core_reserve_ready = 1'b0;
                    end
                end
                // OTK r and s arrive on o_ks_data in consecutive cycles, never as FIFO writes.
                if (w_core_otk_r_valid) begin
                    if (w_core_ks !== LP_EXP_OTK[127:0] || w_core_write) begin
                        $display("FAIL core OTK r mismatch: got=%032h exp=%032h write=%b",
                                 w_core_ks, LP_EXP_OTK[127:0], w_core_write);
                        r_errors = r_errors + 1;
                    end
                end
                if (w_core_otk_s_valid) begin
                    otk_seen = 1'b1;
                    if (w_core_ks !== LP_EXP_OTK[255:128] || w_core_write) begin
                        $display("FAIL core OTK s mismatch: got=%032h exp=%032h write=%b",
                                 w_core_ks, LP_EXP_OTK[255:128], w_core_write);
                        r_errors = r_errors + 1;
                    end
                end
                if (w_core_write) begin
                    if (r_idx < 4) begin
                        r_got_blk[r_idx*128+:128] = w_core_ks;
                    end
                    r_idx = r_idx + 1;
                end
            end
            if (!otk_seen) begin
                $display("FAIL core OTK never arrived");
                r_errors = r_errors + 1;
            end
            if (reserve_count !== target_blocks) begin
                $display("FAIL core reservation count: got=%0d exp=%0d", reserve_count,
                         target_blocks);
                r_errors = r_errors + 1;
            end
            if (r_got_blk !== LP_EXP_BLK1) begin
                $display("FAIL core BLK1 mismatch: got=%0128h exp=%0128h", r_got_blk, LP_EXP_BLK1);
                r_errors = r_errors + 1;
            end
            if (r_idx !== target_blocks * 4) begin
                $display("FAIL core beat count: got=%0d exp=%0d", r_idx, target_blocks * 4);
                r_errors = r_errors + 1;
            end
        end
    endtask

    initial begin
        r_rst_n              = 1'b0;
        r_core_flush         = 1'b0;
        r_core_start         = 1'b0;
        r_core_reserve_ready = 1'b0;
        r_errors             = 0;

        repeat (4) @(posedge r_clk);
        r_rst_n = 1'b1;
        repeat (2) @(posedge r_clk);

        // RFC 8439 §2.8.2: OTK + counter=1 key stream blocks.
        check_core(32'd2);

        // Flush pending work, then verify a clean restart.
        @(negedge r_clk);
        r_core_flush = 1'b1;
        repeat (2) @(posedge r_clk);
        @(negedge r_clk);
        r_core_flush = 1'b0;
        repeat (16) begin
            @(posedge r_clk);
            if (w_core_otk_r_valid || w_core_otk_s_valid || w_core_reserve || w_core_write) begin
                $display("FAIL core flush left stale output or reservation");
                r_errors = r_errors + 1;
            end
        end
        check_core(32'd1);

        if (r_errors == 0) begin
            $display("TB_CHACHA20_PASS");
        end else begin
            $display("TB_CHACHA20_FAIL errors=%0d", r_errors);
        end
        $finish;
    end
endmodule

`default_nettype wire
