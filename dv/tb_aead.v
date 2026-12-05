`timescale 1ns / 1ps
`default_nettype none

module tb_aead;
    localparam integer LP_CLK_PERIOD = 5;
    localparam integer LP_MAX_BEATS  = 4096;

    reg          r_clk;
    reg          r_rst_n;
    reg  [255:0] r_key;
    reg  [ 95:0] r_nonce;
    reg          r_start;
    reg          r_mode;
    wire         w_start_ready;

    reg  [ 31:0] r_in_data;
    reg  [  2:0] r_in_cnt;
    reg          r_in_is_aad;
    reg          r_in_valid;
    wire         w_in_ready;
    reg          r_in_last;

    wire [ 31:0] w_out_data;
    wire [  2:0] w_out_cnt;
    wire         w_out_is_tag;
    wire         w_out_last;
    wire         w_out_valid;
    reg          r_out_ready;

    wire         w_done;
    wire         w_auth_ok;

    reg  [ 31:0] r_in_words   [0:LP_MAX_BEATS-1];
    reg  [ 31:0] r_in_ctrls   [0:LP_MAX_BEATS-1];
    reg  [ 31:0] r_exp_words  [0:LP_MAX_BEATS-1];
    reg  [ 31:0] r_exp_ctrls  [0:LP_MAX_BEATS-1];

    reg  [127:0] r_exp_tag;
    reg  [ 31:0] r_cfg_enc;
    reg  [ 31:0] r_cfg_auth;
    reg  [ 31:0] r_cfg_aad_len;
    reg  [ 31:0] r_cfg_pl_len;
    reg  [ 31:0] r_in_count;
    reg  [ 31:0] r_out_count;

    reg  [8*256-1:0] r_case_dir;
    reg  [8*320-1:0] r_path;

    integer fd;
    integer rc;
    integer i;
    integer in_idx;
    integer out_idx;
    integer cycles;
    integer errors;

    aead_cc20_p1305 u_dut (
        .i_clk             (r_clk),
        .i_rst_n           (r_rst_n),
        .i_key             (r_key),
        .i_nonce           (r_nonce),
        .i_start           (r_start),
        .i_mode            (r_mode),
        .o_start_ready     (w_start_ready),
        .i_data            (r_in_data),
        .i_data_byte_count (r_in_cnt),
        .i_is_aad          (r_in_is_aad),
        .i_data_valid      (r_in_valid),
        .o_data_ready      (w_in_ready),
        .i_data_last       (r_in_last),
        .o_data            (w_out_data),
        .o_data_byte_count (w_out_cnt),
        .o_is_tag          (w_out_is_tag),
        .o_data_last       (w_out_last),
        .o_data_valid      (w_out_valid),
        .i_data_ready      (r_out_ready),
        .o_done            (w_done),
        .o_auth_ok         (w_auth_ok)
    );

    initial begin
        r_clk = 1'b0;
        forever #(LP_CLK_PERIOD / 2) r_clk = ~r_clk;
    end

    task load_case;
        begin
            fd = $fopen("suite_cases.txt", "r");
            if (fd == 0) begin
                fd = $fopen("dv/vectors/suite/suite_cases.txt", "r");
            end
            if (fd == 0) begin
                $display("FAIL: cannot open suite_cases.txt");
                $finish;
            end
            rc = $fscanf(fd, "%s\n", r_case_dir);
            $fclose(fd);

            $sformat(r_path, "%0s/rtl_config.hex", r_case_dir);
            fd = $fopen(r_path, "r");
            if (fd == 0) begin
                $display("FAIL: cannot open %0s", r_path);
                $finish;
            end
            rc = $fscanf(fd, "%h\n", r_key);
            rc = $fscanf(fd, "%h\n", r_nonce);
            rc = $fscanf(fd, "%h\n", r_exp_tag);
            rc = $fscanf(fd, "%h\n", r_cfg_enc);
            rc = $fscanf(fd, "%h\n", r_cfg_auth);
            rc = $fscanf(fd, "%h\n", r_cfg_aad_len);
            rc = $fscanf(fd, "%h\n", r_cfg_pl_len);
            rc = $fscanf(fd, "%h\n", r_in_count);
            rc = $fscanf(fd, "%h\n", r_out_count);
            $fclose(fd);

            $sformat(r_path, "%0s/rtl_input.hex", r_case_dir);
            $readmemh(r_path, r_in_words);
            $sformat(r_path, "%0s/rtl_input_control.hex", r_case_dir);
            $readmemh(r_path, r_in_ctrls);
            $sformat(r_path, "%0s/rtl_expected.hex", r_case_dir);
            $readmemh(r_path, r_exp_words);
            $sformat(r_path, "%0s/rtl_expected_control.hex", r_case_dir);
            $readmemh(r_path, r_exp_ctrls);
        end
    endtask

    initial begin
        r_rst_n     = 1'b0;
        r_start     = 1'b0;
        r_mode      = 1'b1;
        r_in_data   = 32'd0;
        r_in_cnt    = 3'd0;
        r_in_is_aad = 1'b0;
        r_in_valid  = 1'b0;
        r_in_last   = 1'b0;
        r_out_ready = 1'b1;
        in_idx      = 0;
        out_idx     = 0;
        cycles      = 0;
        errors      = 0;

        load_case;
        r_mode = r_cfg_enc[0];

        repeat (4) @(posedge r_clk);
        r_rst_n = 1'b1;
        @(posedge r_clk);

        // Pulse START cleanly on negedge so DUT samples on posedge
        while (!w_start_ready) @(posedge r_clk);
        @(negedge r_clk);
        r_start = 1'b1;
        @(posedge r_clk);
        @(negedge r_clk);
        r_start = 1'b0;

        // Stream input & verify output until DONE
        while (!w_done) begin
            if (in_idx < r_in_count) begin
                r_in_data   = r_in_words[in_idx];
                r_in_cnt    = r_in_ctrls[in_idx][2:0];
                r_in_is_aad = r_in_ctrls[in_idx][8];
                r_in_last   = r_in_ctrls[in_idx][9];
                r_in_valid  = 1'b1;
            end
            else begin
                r_in_valid  = 1'b0;
            end

            @(posedge r_clk);
            cycles = cycles + 1;

            if (r_in_valid && w_in_ready) begin
                in_idx = in_idx + 1;
            end

            if (w_out_valid && r_out_ready) begin
                if (out_idx >= r_out_count) begin
                    $display("FAIL: extra output word %0d", out_idx);
                    errors = errors + 1;
                end
                else if (w_out_data   !== r_exp_words[out_idx] ||
                         w_out_cnt    !== r_exp_ctrls[out_idx][2:0] ||
                         w_out_is_tag !== r_exp_ctrls[out_idx][8] ||
                         w_out_last   !== r_exp_ctrls[out_idx][9]) begin
                    $display("FAIL beat %0d: got data=%08h cnt=%0d tag=%0d last=%0d, exp data=%08h cnt=%0d tag=%0d last=%0d",
                             out_idx, w_out_data, w_out_cnt, w_out_is_tag, w_out_last,
                             r_exp_words[out_idx], r_exp_ctrls[out_idx][2:0],
                             r_exp_ctrls[out_idx][8], r_exp_ctrls[out_idx][9]);
                    errors = errors + 1;
                end
                out_idx = out_idx + 1;
            end
            @(negedge r_clk);
        end

        r_in_valid = 1'b0;

        if (in_idx != r_in_count || out_idx != r_out_count) begin
            $display("FAIL: beat count mismatch in=%0d/%0d out=%0d/%0d",
                     in_idx, r_in_count, out_idx, r_out_count);
            errors = errors + 1;
        end
        if (!r_mode && (w_auth_ok !== r_cfg_auth[0])) begin
            $display("FAIL: auth_ok=%0b expected=%0b", w_auth_ok, r_cfg_auth[0]);
            errors = errors + 1;
        end

        if (errors == 0) begin
            $display("PASS (%0s): %0d cycles, in=%0d beats, out=%0d beats, auth_ok=%0b",
                     r_case_dir, cycles, in_idx, out_idx, w_auth_ok);
        end
        else begin
            $display("FAIL (%0s): %0d errors", r_case_dir, errors);
        end
        $finish;
    end
endmodule

`default_nettype wire
