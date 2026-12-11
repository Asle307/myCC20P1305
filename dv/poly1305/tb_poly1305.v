`timescale 1ns / 1ps

//------------------------------------------------------------------------------
// File name   : tb_poly1305.v
// Author      : Asle307
// Project     : myCC20P1305
// Description : Poly1305 arithmetic, streaming and KCM verification bench.
//------------------------------------------------------------------------------
`default_nettype none

module tb_poly1305;
    localparam [129:0] LP_P = 130'h3_ffff_ffff_ffff_ffff_ffff_ffff_ffff_fffb;
    localparam [129:0] LP_MAX = 130'h3_ffff_ffff_ffff_ffff_ffff_ffff_ffff_ffff;
    localparam [129:0] LP_K8 = 130'h1_0000_0000_0000_0000_0000_0000_0000_0000;
    localparam [127:0] LP_RFC_TAG = 128'ha927010c_af8b2bc2_c6365130_c11d06a8;

    reg r_clk;
    reg r_rst_n;
    reg r_clear;
    reg [129:0] r_a, r_b;
    reg [128:0] r_c;
    reg r_vld;
    reg [1:0] r_op;
    reg [3:0] r_idx;
    wire [129:0] w_y_comb, w_y;
    wire w_vld_comb, w_vld;
    wire [1:0] w_op_comb, w_op;
    wire [3:0] w_idx_comb, w_idx;

    reg r_otk_vld, r_blk_vld, r_blk_last;
    reg [127:0] r_otk, r_blk;
    wire w_blk_rdy;
    wire [129:0] w_canon;
    wire w_done;

    integer errors, cycles;
    reg kcm_fill;
    reg kcm_fill_clear, kcm_fill_step;
    reg  [129:0] kcm_base;
    wire [129:0] kcm_mult;
    reg  [  4:0] kcm_wa;
    reg [129:0] kcm_wd, kcm_x, kcm_blk;
    wire [3379:0] kcm_terms;
    wire [135:0] kcm_row0, kcm_row1;
    wire [129:0] kcm_result;
    reg  [129:0] exp;
    reg  [255:0] random_state;

    p1305_dsp_mul_fold u_mul (
        .i_clk(r_clk),
        .i_rst_n(r_rst_n),
        .i_clear(r_clear),
        .i_a(r_a),
        .i_b(r_b),
        .i_c(r_c),
        .i_vld(r_vld),
        .i_op(r_op),
        .i_idx(r_idx),
        .o_y_comb(w_y_comb),
        .o_idx_comb(w_idx_comb),
        .o_op_comb(w_op_comb),
        .o_vld_comb(w_vld_comb),
        .o_y(w_y),
        .o_idx(w_idx),
        .o_op(w_op),
        .o_vld(w_vld)
    );

    p1305_dsp_mac u_adapt (
        .i_clk(r_clk),
        .i_rst_n(r_rst_n),
        .i_clear(1'b0),
        .i_otk_r(r_otk),
        .i_otk_r_vld(r_otk_vld),
        .i_blk_data(r_blk),
        .i_blk_vld(r_blk_vld),
        .i_blk_last(r_blk_last),
        .o_blk_rdy(w_blk_rdy),
        .o_canon(w_canon),
        .o_done(w_done)
    );

    always @(posedge r_clk) begin
        if (r_rst_n && u_adapt.w_mul_i_vld) begin
            if (u_adapt.w_acc_we && (u_adapt.w_mul_i_op != u_adapt.LP_OP_POW) &&
                (u_adapt.w_acc_wa == u_adapt.w_acc_ra)) begin
                $display("FAIL p1305_dsp_mac: simultaneous lane read and write at %0d", u_adapt.w_acc_wa);
                $finish;
            end
            if (u_adapt.w_pow_we && (u_adapt.w_pow_wa == u_adapt.r_pow_ra)) begin
                $display("FAIL p1305_dsp_mac: simultaneous power read and write at %0d", u_adapt.w_pow_wa);
                $finish;
            end
        end
    end

    p1305_nodsp_fill u_fill (
        .i_clk  (r_clk),
        .i_rst_n(r_rst_n),
        .i_clear(kcm_fill_clear),
        .i_step (kcm_fill_step),
        .i_base (kcm_base),
        .o_mult (kcm_mult)
    );

    p1305_nodsp_table32 u_table (
        .i_clk(r_clk),
        .i_fill(kcm_fill),
        .i_wa(kcm_wa),
        .i_wd(kcm_wd),
        .i_x(kcm_x),
        .o_terms(kcm_terms)
    );
    p1305_nodsp_tree26 u_tree (
        .i_clk  (r_clk),
        .i_terms(kcm_terms),
        .o_row0 (kcm_row0),
        .o_row1 (kcm_row1)
    );
    p1305_nodsp_fold u_fold (
        .i_clk(r_clk),
        .i_row0(kcm_row0),
        .i_row1(kcm_row1),
        .i_blk(kcm_blk),
        .o_x(kcm_result)
    );

    initial begin
        r_clk = 1'b0;
        forever #5 r_clk = ~r_clk;
    end

    function [129:0] f_ref;
        input [129:0] a;
        input [129:0] b;
        input [128:0] c;
        reg [259:0] t;
        begin
            t = a * b + c;
            f_ref = t % LP_P;
        end
    endfunction

    task drive_mul;
        input [129:0] a;
        input [129:0] b;
        input [128:0] c;
        input [1:0] op;
        input [3:0] idx;
        integer timeout;
        begin
            @(negedge r_clk);
            r_a   = a;
            r_b   = b;
            r_c   = c;
            r_op  = op;
            r_idx = idx;
            r_vld = 1'b1;
            @(posedge r_clk);
            @(negedge r_clk);
            r_vld   = 1'b0;
            timeout = 0;
            while (w_vld !== 1'b1 && timeout < 12) begin
                @(negedge r_clk);
                timeout = timeout + 1;
            end
            #1;
            if (w_vld !== 1'b1 || (w_y % LP_P) !== f_ref(
                    a, b, c
                ) || w_op !== op || w_idx !== idx) begin
                $display("FAIL mul_fold got=%h exp=%h valid=%b", w_y, f_ref(a, b, c), w_vld);
                errors = errors + 1;
            end
            @(posedge r_clk);
        end
    endtask

    task check_kcm;
        input [129:0] base;
        input [129:0] x;
        input [129:0] blk;
        integer addr;
        begin
            @(negedge r_clk);
            kcm_fill_clear = 1'b1;
            kcm_base = base;
            kcm_fill_step = 1'b0;
            @(posedge r_clk);
            @(negedge r_clk);
            kcm_fill_clear = 1'b0;
            for (addr = 0; addr < 32; addr = addr + 1) begin
                kcm_fill = 1'b1;
                kcm_wa = addr;
                kcm_wd = kcm_mult;
                kcm_fill_step = (addr < 31);
                @(posedge r_clk);
                #1;
                @(negedge r_clk);
            end
            kcm_fill = 1'b0;
            kcm_fill_step = 1'b0;
            kcm_x = x;
            kcm_blk = blk;
            cycles = 0;
            repeat (10) begin
                @(posedge r_clk);
                #1;
                cycles = cycles + 1;
            end
            exp = (x * base + blk) % LP_P;
            if (x < 130'd32 && base == 130'd1) begin
                if (kcm_result !== (x + blk) % LP_P) begin
                    $display("FAIL KCM identity got=%h exp=%h", kcm_result, (x + blk) % LP_P);
                    errors = errors + 1;
                end
            end else if (kcm_result !== exp) begin
                $display("FAIL KCM x=%h base=%h got=%h exp=%h", x, base, kcm_result, exp);
                errors = errors + 1;
            end
        end
    endtask

    task send_adapt_block;
        input [127:0] data;
        input last;
        input stall;
        integer wait_cycles;
        begin
            @(negedge r_clk);
            wait_cycles = 0;
            while (w_blk_rdy !== 1'b1 && wait_cycles < 200) begin
                @(negedge r_clk);
                wait_cycles = wait_cycles + 1;
            end
            if (stall) repeat (3) @(negedge r_clk);
            r_blk = data;
            r_blk_last = last;
            r_blk_vld = 1'b1;
            @(posedge r_clk);
            @(negedge r_clk);
            r_blk_vld  = 1'b0;
            r_blk_last = 1'b0;
        end
    endtask

    task start_adapt;
        input [127:0] raw_r;
        begin
            @(negedge r_clk);
            r_otk = raw_r;
            r_otk_vld = 1'b1;
            @(posedge r_clk);
            @(negedge r_clk);
            r_otk_vld = 1'b0;
        end
    endtask

    task finish_adapt;
        input [8*16-1:0] case_name;
        input [129:0] expected_canon;
        input [127:0] s_value;
        input [127:0] expected_tag;
        integer timeout;
        begin
            timeout = 0;
            while (!w_done && timeout < 300) begin
                @(posedge r_clk);
                #1;
                timeout = timeout + 1;
            end
            if (!w_done || w_canon !== expected_canon || (w_canon[127:0]+s_value) !== expected_tag) begin
                $display("FAIL %0s canon/tag got=%h/%h exp=%h/%h", case_name, w_canon,
                         w_canon[127:0] + s_value, expected_canon, expected_tag);
                errors = errors + 1;
            end
            @(posedge r_clk);
        end
    endtask

    task check_adapt_vectors;
        begin
            // RFC Appendix A.3 #1, four all-zero blocks.
            start_adapt(128'd0);
            send_adapt_block(128'd0, 1'b0, 1'b0);
            send_adapt_block(128'd0, 1'b0, 1'b0);
            send_adapt_block(128'd0, 1'b0, 1'b0);
            send_adapt_block(128'd0, 1'b1, 1'b0);
            finish_adapt("rfc_a3_1", 130'd0, 128'd0, 128'd0);

            // RFC Appendix A.3 #5.
            start_adapt(128'd2);
            send_adapt_block(128'hffffffff_ffffffff_ffffffff_ffffffff, 1'b1, 1'b0);
            finish_adapt("rfc_a3_5", 130'd3, 128'd0, 128'd3);

            // RFC Appendix A.3 #6.
            start_adapt(128'd2);
            send_adapt_block(128'h00000000_00000000_00000000_00000002, 1'b1, 1'b0);
            finish_adapt("rfc_a3_6", 130'h2_00000000_00000000_00000000_00000004,
                         128'hffffffff_ffffffff_ffffffff_ffffffff, 128'd3);

            // RFC Appendix A.3 #7.
            start_adapt(128'd1);
            send_adapt_block(128'hffffffff_ffffffff_ffffffff_ffffffff, 1'b0, 1'b0);
            send_adapt_block(128'hf0ff_ffff_ffff_ffff_ffff_ffff_ffff_ffff, 1'b0, 1'b0);
            send_adapt_block(128'h00000000_00000000_00000000_00000011, 1'b1, 1'b0);
            finish_adapt("rfc_a3_7", 130'h0_f1000000_00000000_00000000_00000014, 128'd0,
                         128'hf1000000_00000000_00000000_00000014);

            // RFC Appendix A.3 #8.
            start_adapt(128'd1);
            send_adapt_block(128'hffffffff_ffffffff_ffffffff_ffffffff, 1'b0, 1'b0);
            send_adapt_block(128'hfbfe_fefe_fefe_fefe_fefe_fefe_fefe_fefe, 1'b0, 1'b0);
            send_adapt_block(128'h0101_0101_0101_0101_0101_0101_0101_0101, 1'b1, 1'b0);
            finish_adapt("rfc_a3_8", 130'h0_fd000000_00000000_00000000_00000003, 128'd0,
                         128'hfd000000_00000000_00000000_00000003);

            // RFC Appendix A.3 #9.
            start_adapt(128'd2);
            send_adapt_block(128'hfdff_ffff_ffff_ffff_ffff_ffff_ffff_ffff, 1'b1, 1'b0);
            finish_adapt("rfc_a3_9", 130'h3_fbffffff_ffffffff_ffffffff_fffffffe, 128'd0,
                         128'hfbffffff_ffffffff_ffffffff_fffffffe);

            // RFC Appendix A.3 #10 and #11 use four and three 16-byte blocks.
            start_adapt(128'h00000000_00000004_00000000_00000001);
            send_adapt_block(128'h00000000_00000000_b9435e50_d79435e3, 1'b0, 1'b0);
            send_adapt_block(128'h00000000_00000001_cd79435e_50d79433, 1'b0, 1'b0);
            send_adapt_block(128'd0, 1'b0, 1'b0);
            send_adapt_block(128'd1, 1'b1, 1'b0);
            finish_adapt("rfc_a3_10", 130'h1_00000000_00000055_00000000_00000014, 128'd0,
                         128'h00000000_00000055_00000000_00000014);

            start_adapt(128'h00000000_00000004_00000000_00000001);
            send_adapt_block(128'h00000000_00000000_b9435e50_d79435e3, 1'b0, 1'b0);
            send_adapt_block(128'h00000000_00000001_cd79435e_50d79433, 1'b0, 1'b0);
            send_adapt_block(128'd0, 1'b1, 1'b0);
            finish_adapt("rfc_a3_11", 130'h13, 128'd0, 128'h13);
        end
    endtask

    function [129:0] f_poly_step;
        input [129:0] acc;
        input [127:0] block_data;
        input [127:0] r_value;
        reg [258:0] product;
        begin
            product = ({1'b0, acc} + {1'b1, block_data}) * r_value;
            f_poly_step = product % LP_P;
        end
    endfunction

    task check_boundary_sweep;
        integer n, sent_blocks, timeout;
        reg [127:0] clamped_r, block_data;
        reg [129:0] ref_acc;
        reg [ 31:0] prng;
        begin
            prng = 32'h84a1305;
            clamped_r = 128'h0ffffffc_0ffffffc_0ffffffc_0fffffff;
            for (n = 1; n <= 25; n = n + 1) begin
                start_adapt(clamped_r);
                sent_blocks = 0;
                ref_acc = 130'd0;
                timeout = 0;
                while (sent_blocks < n && timeout < 2000) begin
                    prng = {prng[30:0], prng[31] ^ prng[21] ^ prng[1] ^ prng[0]};
                    block_data = {prng[31:0], prng[31:0], prng[31:0], prng[31:0]};
                    if (n == 1 || ((prng[1:0] != 0) && (n % 4 == 0))) begin
                        send_adapt_block(block_data, sent_blocks == n - 1, 1'b1);
                    end else begin
                        send_adapt_block(block_data, sent_blocks == n - 1, 1'b0);
                    end
                    ref_acc = f_poly_step(ref_acc, block_data, clamped_r);
                    sent_blocks = sent_blocks + 1;
                    timeout = timeout + 1;
                end
                finish_adapt("boundary", ref_acc, 128'd0, ref_acc[127:0]);
                if (sent_blocks != n) begin
                    $display("FAIL boundary N=%0d sent=%0d", n, sent_blocks);
                    errors = errors + 1;
                end
            end

            // K8 = 2^128 edge: r=2^16 and the implicit block bit is exercised.
            start_adapt(128'h00000000_00000000_00000000_00010000);
            ref_acc = 130'd0;
            for (n = 0; n < 9; n = n + 1) begin
                block_data = 128'd0;
                send_adapt_block(block_data, n == 8, 1'b0);
                ref_acc =
                    f_poly_step(ref_acc, block_data, 128'h00000000_00000000_00000000_00010000);
            end
            finish_adapt("k8_edge", ref_acc, 128'd0, ref_acc[127:0]);
        end
    endtask

    initial begin
        r_rst_n = 0;
        r_clear = 0;
        r_a = 0;
        r_b = 0;
        r_c = 0;
        r_vld = 0;
        r_op = 0;
        r_idx = 0;
        r_otk_vld = 0;
        r_otk = 0;
        r_blk_vld = 0;
        r_blk = 0;
        r_blk_last = 0;
        errors = 0;
        random_state = 256'h1;
        kcm_fill = 1'b0;
        kcm_fill_clear = 1'b0;
        kcm_fill_step = 1'b0;
        kcm_base = 0;
        kcm_wa = 0;
        kcm_wd = 0;
        kcm_x = 0;
        kcm_blk = 0;
        repeat (4) @(posedge r_clk);
        r_rst_n = 1;
        drive_mul(0, 0, 0, 1, 0);
        drive_mul(LP_MAX, LP_MAX, 129'h1ffffffffffffffffffffffffffffffff, 2, 1);
        drive_mul(LP_P - 130'd1, LP_P - 130'd1, 129'd0, 3, 2);
        drive_mul(LP_K8, 130'd1, 129'd0, 1, 3);
        // Compact deterministic pseudo-random coverage with independent reference.
        for (cycles = 0; cycles < 1000; cycles = cycles + 1) begin
            random_state = {
                random_state[254:0],
                random_state[255] ^ random_state[251] ^ random_state[248] ^ random_state[240]
            };
            drive_mul(random_state[129:0], random_state[255:126], random_state[128:0],
                      cycles % 3 + 1, cycles[3:0]);
        end
        check_adapt_vectors;
        check_boundary_sweep;
        check_kcm(130'd7, 130'd2, 130'd0);
        check_kcm(130'd1, LP_K8, 130'd7);
        check_kcm(130'd7, 130'h123456789abcdef, 130'hfedcba98765);
        if (errors == 0) $display("TB_POLY1305_PASS");
        else $display("TB_POLY1305_FAIL errors=%0d", errors);
        $finish;
    end
endmodule
`default_nettype wire
