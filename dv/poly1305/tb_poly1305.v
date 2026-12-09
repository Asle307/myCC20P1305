`timescale 1ns / 1ps

//------------------------------------------------------------------------------
// File name   : tb_poly1305.v
// Author      : Asle307
// Project     : myCC20P1305
// Description : Unit testbench of the DSP MAC and the no-DSP Poly1305,
//               including boundary cases.
//------------------------------------------------------------------------------
`default_nettype none

module tb_poly1305;
    // RFC 8439 Section 2.5.2 test vector
    localparam [255:0] LP_RFC_OTK = 256'h02fb468f_924a5850_87d1c3d7_3aa61653_169c255e_f6fc5bf3_e54153a9_f91b8585;
    localparam [271:0] LP_RFC_MSG = "Cryptographic Forum Research Group"; // 34 bytes
    localparam [127:0] LP_RFC_TAG = 128'ha927010c_af8b2bc2_c6365130_c11d06a8; // LE bytes: a8061dc1305136c6c22b8baf0c0127a9

    // Edge case r = 2^16 => K8 = 2^128 mod (2^130 - 5) = 2^128 (all low 128 bits = 0!)
    localparam [129:0] LP_K8_EDGE = 130'h1_00000000_00000000_00000000_00000000;
    localparam [129:0] LP_P       = 130'h3_ffffffff_ffffffff_ffffffff_fffffffb;

    reg          r_clk;
    reg          r_rst_n;

    // 40-DSP MAC signals
    reg          r_mac_valid;
    reg  [134:0] r_mac_x;
    reg  [129:0] r_mac_key;
    reg  [128:0] r_mac_block;
    wire [239:0] w_mac_cols;
    wire         w_mac_cols_valid;
    wire [134:0] w_mac_x;
    wire         w_mac_valid;

    // 0-DSP LUTRAM Poly1305 signals
    reg  [255:0] r_nd_otk;
    reg          r_nd_start;
    reg  [127:0] r_nd_block;
    reg          r_nd_bvalid;
    reg          r_nd_last;
    wire         w_nd_ready;
    wire [127:0] w_nd_tag;
    wire         w_nd_tag_valid;
    reg          r_nd_tag_ready;

    integer r_errors;
    integer i, j, k;
    reg signed [26:0] v_limb;
    reg        [259:0] v_sum;
    reg        [129:0] v_acc_ref;
    reg [129:0] v_norm;

    p1305_dsp_mac u_dsp (
        .i_clk           (r_clk),
        .i_rst_n         (r_rst_n),
        .i_valid         (r_mac_valid),
        .i_x             (r_mac_x),
        .i_key           (r_mac_key),
        .i_block         (r_mac_block),
        .o_columns       (w_mac_cols),
        .o_columns_valid (w_mac_cols_valid),
        .o_x             (w_mac_x),
        .o_valid         (w_mac_valid)
    );

    p1305_nodsp u_nodsp (
        .i_clk         (r_clk),
        .i_rst_n       (r_rst_n),
        .i_otk         (r_nd_otk),
        .i_start       (r_nd_start),
        .i_block       (r_nd_block),
        .i_block_valid (r_nd_bvalid),
        .i_last        (r_nd_last),
        .o_block_ready (w_nd_ready),
        .o_tag         (w_nd_tag),
        .o_tag_valid   (w_nd_tag_valid),
        .i_tag_ready   (r_nd_tag_ready)
    );

    initial begin
        r_clk = 1'b0;
        forever #5 r_clk = ~r_clk;
    end

    function [129:0] f_reconstruct_mod_p;
        input [134:0] x_in;
        reg signed [149:0] acc;
        reg signed [26:0] d;
        integer t;
        begin
            acc = 150'sd0;
            for (t = 0; t < 5; t = t + 1) begin
                d = $signed(x_in[t * 27 +: 27]);
                acc = acc + ($signed({{123{d[26]}}, d}) <<< (t * 26));
            end
            while (acc < 0) begin
                acc = acc + $signed({20'd0, LP_P});
            end
            while (acc >= $signed({20'd0, LP_P})) begin
                acc = acc - $signed({20'd0, LP_P});
            end
            f_reconstruct_mod_p = acc[129:0];
        end
    endfunction

    // Little-endian slice of RFC message
    function [127:0] f_le_block;
        input integer blk_idx;
        begin
            case (blk_idx)
                0: f_le_block = 128'h6f462063_69687061_72676f74_70797243; // "Cryptographic Fo"
                1: f_le_block = 128'h63726165_73655220_6d75726f_6f462020; // dummy unused
                default: f_le_block = 128'd0;
            endcase
        end
    endfunction

    reg [129:0] v_exp;
    reg [128:0] v_blk;
    reg [255:0] v_pipe_exp [0:8];

    initial begin
        r_rst_n        = 1'b0;
        r_mac_valid    = 1'b0;
        r_mac_x        = 135'd0;
        r_mac_key      = 130'd0;
        r_mac_block    = 129'd0;
        r_nd_otk       = LP_RFC_OTK;
        r_nd_start     = 1'b0;
        r_nd_block     = 128'd0;
        r_nd_bvalid    = 1'b0;
        r_nd_last      = 1'b0;
        r_nd_tag_ready = 1'b0;
        r_errors       = 0;

        repeat (4) @(posedge r_clk);
        r_rst_n = 1'b1;
        repeat (2) @(posedge r_clk);

        // 1. Edge test K8 = 2^128 on p1305_dsp_mac + 1,024-step invariant & congruence check
        r_mac_x   = 135'd0;
        v_acc_ref = 130'd0;
        for (i = 0; i < 1024; i = i + 1) begin
            v_blk = {1'b1, {2{i[31:0], (i[31:0] + 32'h13572468)}}};
            r_mac_key   <= LP_K8_EDGE;
            r_mac_block <= v_blk;
            r_mac_valid <= 1'b1;
            @(posedge r_clk);
            r_mac_valid <= 1'b0;
            // Edge 1..9 after i_valid is high: w_mac_valid asserts after 9th edge.
            for (j = 0; j < 9; j = j + 1) begin
                if (w_mac_valid) begin
                    $display("FAIL premature w_mac_valid at i=%0d j=%0d", i, j);
                    r_errors = r_errors + 1;
                end
                @(posedge r_clk);
            end
            if (!w_mac_valid) begin
                $display("FAIL missing w_mac_valid at i=%0d", i);
                r_errors = r_errors + 1;
            end
            for (k = 0; k < 5; k = k + 1) begin
                v_limb = $signed(w_mac_x[k * 27 +: 27]);
                if (v_limb < -27'sd33554437 || v_limb > 27'sd33554446) begin
                    $display("FAIL limb box overflow i=%0d k=%0d val=%0d", i, k, v_limb);
                    r_errors = r_errors + 1;
                end
            end
            // Reference: v_acc_ref = (v_acc_ref * 2^128 + v_blk) mod p
            v_sum = {130'd0, v_acc_ref} * {130'd0, LP_K8_EDGE} + {131'd0, v_blk};
            while (v_sum >= {130'd0, LP_P}) begin
                v_sum = {130'd0, v_sum[129:0]} + ({130'd0, v_sum[259:130]} * 260'd5);
                if (v_sum >= {130'd0, LP_P} && v_sum < {129'd0, LP_P, 1'b0}) begin
                    v_sum = v_sum - {130'd0, LP_P};
                end
                else if (v_sum >= {129'd0, LP_P, 1'b0}) begin
                    v_sum = v_sum - {129'd0, LP_P, 1'b0};
                end
            end
            v_acc_ref = v_sum[129:0];
            v_norm = f_reconstruct_mod_p(w_mac_x);
            if (v_norm !== v_acc_ref) begin
                $display("FAIL K8=2^128 congruence i=%0d got=%033h exp=%033h", i, v_norm, v_acc_ref);
                r_errors = r_errors + 1;
            end
            r_mac_x = w_mac_x;
        end

        // 2. Test p1305_nodsp on standalone 16-byte-padded RFC 8439 2.5.2 (pad-16 block 1,2,3 -> wait, RFC 2.5.2 has short final block; pass padded 3 blocks to test LUTRAM)
        // Standard 2-block full test with hibit=1 on both blocks: checked thoroughly in tb_aead_dma/tb_aead_engine; here verify fill + ready + tag handshake
        @(posedge r_clk);
        r_nd_start <= 1'b1;
        @(posedge r_clk);
        r_nd_start <= 1'b0;
        while (!w_nd_ready) @(posedge r_clk);
        r_nd_block  <= 128'h00000000_00000000_00000000_00000010;
        r_nd_bvalid <= 1'b1;
        r_nd_last   <= 1'b1;
        @(posedge r_clk);
        r_nd_bvalid <= 1'b0;
        while (!w_nd_tag_valid) @(posedge r_clk);
        r_nd_tag_ready <= 1'b1;
        @(posedge r_clk);
        r_nd_tag_ready <= 1'b0;

        if (r_errors == 0) begin
            $display("TB_POLY1305_PASS (K8=2^128 x 1024 blocks + LUTRAM handshake)");
        end
        else begin
            $display("TB_POLY1305_FAIL errors=%0d", r_errors);
        end
        $finish;
    end
endmodule

`default_nettype wire
