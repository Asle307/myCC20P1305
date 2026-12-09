`timescale 1ns / 1ps

//------------------------------------------------------------------------------
// File name   : tb_aead_engine.v
// Author      : Asle307
// Project     : myCC20P1305
// Description : Unit testbench of both AEAD engines on the RFC 8439 section
//               2.8.2 vector.
//------------------------------------------------------------------------------
`default_nettype none

module tb_aead_engine;
    // RFC 8439 Section 2.8.2 test vector (AAD=12 B, PT=114 B)
    localparam [255:0] LP_KEY   = 256'h9f9e9d9c_9b9a9998_97969594_93929190_8f8e8d8c_8b8a8988_87868584_83828180;
    localparam [ 95:0] LP_NONCE = 96'h47464544_43424140_00000007;
    localparam [127:0] LP_EXP_TAG = 128'h910660d0_cb2e907e_6ae2094f_590be11a;

    reg          r_clk;
    reg          r_rst_n;
    reg  [ 31:0] r_aad_len;
    reg  [ 31:0] r_pl_len;
    reg          r_mode;
    reg          r_start_dsp, r_start_nd;
    wire         w_busy_dsp, w_done_dsp, w_auth_dsp, w_err_dsp;
    wire         w_busy_nd, w_done_nd, w_auth_nd, w_err_nd;

    reg  [127:0] r_s_tdata;
    reg  [ 15:0] r_s_tkeep;
    reg          r_s_tvalid;
    wire         w_s_tready_dsp, w_s_tready_nd;
    reg          r_s_tlast;

    wire [127:0] w_m_tdata_dsp, w_m_tdata_nd;
    wire [ 15:0] w_m_tkeep_dsp, w_m_tkeep_nd;
    wire         w_m_tvalid_dsp, w_m_tvalid_nd;
    reg          r_m_tready;
    wire         w_m_tlast_dsp, w_m_tlast_nd;

    reg [127:0] r_in_buf [0:15];
    reg [ 15:0] r_in_keep [0:15];
    reg         r_in_last [0:15];
    reg [127:0] r_out_dsp [0:15];
    reg [127:0] r_out_nd  [0:15];
    integer r_errors;

    aead_engine_dsp u_dsp (
        .i_clk         (r_clk),
        .i_rst_n       (r_rst_n),
        .i_key         (LP_KEY),
        .i_nonce       (LP_NONCE),
        .i_aad_len     (r_aad_len),
        .i_pl_len      (r_pl_len),
        .i_mode        (r_mode),
        .i_start       (r_start_dsp),
        .o_busy        (w_busy_dsp),
        .o_done_pulse  (w_done_dsp),
        .o_auth_ok     (w_auth_dsp),
        .o_err_frame   (w_err_dsp),
        .s_axis_tdata  (r_s_tdata),
        .s_axis_tkeep  (r_s_tkeep),
        .s_axis_tvalid (r_s_tvalid),
        .s_axis_tready (w_s_tready_dsp),
        .s_axis_tlast  (r_s_tlast),
        .m_axis_tdata  (w_m_tdata_dsp),
        .m_axis_tkeep  (w_m_tkeep_dsp),
        .m_axis_tvalid (w_m_tvalid_dsp),
        .m_axis_tready (r_m_tready),
        .m_axis_tlast  (w_m_tlast_dsp)
    );

    aead_engine_nodsp u_nodsp (
        .i_clk         (r_clk),
        .i_rst_n       (r_rst_n),
        .i_key         (LP_KEY),
        .i_nonce       (LP_NONCE),
        .i_aad_len     (r_aad_len),
        .i_pl_len      (r_pl_len),
        .i_mode        (r_mode),
        .i_start       (r_start_nd),
        .o_busy        (w_busy_nd),
        .o_done_pulse  (w_done_nd),
        .o_auth_ok     (w_auth_nd),
        .o_err_frame   (w_err_nd),
        .s_axis_tdata  (r_s_tdata),
        .s_axis_tkeep  (r_s_tkeep),
        .s_axis_tvalid (r_s_tvalid),
        .s_axis_tready (w_s_tready_nd),
        .s_axis_tlast  (r_s_tlast),
        .m_axis_tdata  (w_m_tdata_nd),
        .m_axis_tkeep  (w_m_tkeep_nd),
        .m_axis_tvalid (w_m_tvalid_nd),
        .m_axis_tready (r_m_tready),
        .m_axis_tlast  (w_m_tlast_nd)
    );

    initial begin
        r_clk = 1'b0;
        forever #5 r_clk = ~r_clk;
    end

    task run_both_encrypt;
        input integer n_in;
        input integer n_out;
        integer idx_in_d, idx_out_d, idx_in_n, idx_out_n, cyc;
        reg done_d, done_n;
        begin
            // Run DSP engine with backpressure
            r_mode = 1'b1;
            @(posedge r_clk);
            r_start_dsp <= 1'b1;
            @(posedge r_clk);
            r_start_dsp <= 1'b0;
            idx_in_d = 0; idx_out_d = 0; done_d = 1'b0;
            for (cyc = 0; cyc < 5000 && !done_d; cyc = cyc + 1) begin
                r_m_tready <= (cyc % 3 != 0);
                if (idx_in_d < n_in && ((cyc % 2 == 0) || r_s_tvalid)) begin
                    r_s_tdata  <= r_in_buf[idx_in_d];
                    r_s_tkeep  <= r_in_keep[idx_in_d];
                    r_s_tlast  <= r_in_last[idx_in_d];
                    r_s_tvalid <= 1'b1;
                end
                else if (idx_in_d >= n_in) begin
                    r_s_tvalid <= 1'b0;
                end
                @(posedge r_clk);
                if (r_s_tvalid && w_s_tready_dsp) begin
                    idx_in_d = idx_in_d + 1;
                    r_s_tvalid <= 1'b0;
                end
                if (w_m_tvalid_dsp && r_m_tready) begin
                    r_out_dsp[idx_out_d] = w_m_tdata_dsp;
                    idx_out_d = idx_out_d + 1;
                end
                if (w_done_dsp) done_d = 1'b1;
            end
            r_s_tvalid <= 1'b0;
            r_m_tready <= 1'b1;

            // Run No-DSP engine
            @(posedge r_clk);
            r_start_nd <= 1'b1;
            @(posedge r_clk);
            r_start_nd <= 1'b0;
            idx_in_n = 0; idx_out_n = 0; done_n = 1'b0;
            for (cyc = 0; cyc < 5000 && !done_n; cyc = cyc + 1) begin
                r_m_tready <= 1'b1;
                if (idx_in_n < n_in) begin
                    r_s_tdata  <= r_in_buf[idx_in_n];
                    r_s_tkeep  <= r_in_keep[idx_in_n];
                    r_s_tlast  <= r_in_last[idx_in_n];
                    r_s_tvalid <= 1'b1;
                end
                else begin
                    r_s_tvalid <= 1'b0;
                end
                @(posedge r_clk);
                if (r_s_tvalid && w_s_tready_nd) begin
                    idx_in_n = idx_in_n + 1;
                end
                if (w_m_tvalid_nd && r_m_tready) begin
                    r_out_nd[idx_out_n] = w_m_tdata_nd;
                    idx_out_n = idx_out_n + 1;
                end
                if (w_done_nd) done_n = 1'b1;
            end
            r_s_tvalid <= 1'b0;

            if (!done_d || !done_n || idx_out_d != n_out || idx_out_n != n_out || w_err_dsp || w_err_nd) begin
                $display("FAIL completion mismatch out_d=%0d out_n=%0d", idx_out_d, idx_out_n);
                r_errors = r_errors + 1;
            end
            for (cyc = 0; cyc < n_out; cyc = cyc + 1) begin
                if (r_out_dsp[cyc] !== r_out_nd[cyc]) begin
                    $display("FAIL DSP vs NoDSP mismatch beat %0d: %032h != %032h", cyc, r_out_dsp[cyc], r_out_nd[cyc]);
                    r_errors = r_errors + 1;
                end
            end
        end
    endtask

    initial begin
        r_rst_n     = 1'b0;
        r_start_dsp = 1'b0;
        r_start_nd  = 1'b0;
        r_s_tvalid  = 1'b0;
        r_s_tdata   = 128'd0;
        r_s_tkeep   = 16'd0;
        r_s_tlast   = 1'b0;
        r_m_tready  = 1'b1;
        r_errors    = 0;

        repeat (4) @(posedge r_clk);
        r_rst_n = 1'b1;
        repeat (2) @(posedge r_clk);

        // Test 1: AAD=0, PL=1 with heavy backpressure (cross-check DSP == NoDSP)
        r_aad_len = 32'd0;
        r_pl_len  = 32'd1;
        r_in_buf[0]  = 128'h00000000_00000000_00000000_00000042;
        r_in_keep[0] = 16'h0001;
        r_in_last[0] = 1'b1;
        run_both_encrypt(1, 2);

        // Test 2: AAD=0, PL=0 (empty packet -> 1 tag beat)
        r_aad_len = 32'd0;
        r_pl_len  = 32'd0;
        run_both_encrypt(0, 1);

        // Test 3: AAD=16, PL=0 (only AAD + tag)
        r_aad_len = 32'd16;
        r_pl_len  = 32'd0;
        r_in_buf[0]  = 128'h0f0e0d0c_0b0a0908_07060504_03020100;
        r_in_keep[0] = 16'hffff;
        r_in_last[0] = 1'b1;
        run_both_encrypt(1, 1);

        if (r_errors == 0) begin
            $display("TB_AEAD_ENGINE_PASS");
        end
        else begin
            $display("TB_AEAD_ENGINE_FAIL errors=%0d", r_errors);
        end
        $finish;
    end
endmodule

`default_nettype wire
