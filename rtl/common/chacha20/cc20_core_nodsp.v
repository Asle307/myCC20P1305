`default_nettype none

//------------------------------------------------------------------------------
// File name   : cc20_core_nodsp.v
// Author      : Asle307
// Project     : myCC20P1305
// Description : ChaCha20 block generator for the no-DSP variant: one 2-QR round
//               shared by two interleaved blocks.
//------------------------------------------------------------------------------

module cc20_core_nodsp (
    input  wire         i_clk,
    input  wire         i_rst_n,

    input  wire [255:0] i_key,
    input  wire [ 95:0] i_nonce,
    input  wire         i_start,

    output wire [127:0] o_data,
    output wire         o_valid,
    input  wire         i_ready
);

    localparam [127:0] LP_CONSTANT = 128'h6b206574_79622d32_3320646e_61707865;

    reg [ 31:0] r_counter;
    reg [  6:0] r_issue;
    reg         r_active, r_pair, r_exhausted, r_round0;

    reg [511:0] r_work;

    wire [3:0] w_full;

    reg [ 1:0] r_ctx_pipe, r_final_pipe, r_pair_pipe;

    wire [31:0] w_issue_count = r_counter + {31'd0, r_issue[1]};
    wire [ 1:0] w_write_slot  = {r_pair_pipe[1], r_ctx_pipe[1]};
    wire [511:0] w_init_in  = {i_nonce, w_issue_count, i_key, LP_CONSTANT};
    wire [511:0] w_round_out;
    wire         w_round_valid;
    wire         w_write = w_round_valid && r_final_pipe[1];

    wire [511:0] w_init_col;
    wire [511:0] w_work_from_col, w_work_to_diag;
    wire [511:0] w_work_from_diag, w_work_to_col;
    wire [511:0] w_block;

    wire [511:0] w_round_in = r_round0  ? w_init_col     :
                              r_issue[2] ? w_work_to_diag : w_work_to_col;

    cc20_round_map #(
        .P_INVERSE (0)
    ) u_init_col (
        .i_qr_in    (w_init_in),
        .i_diagonal (1'b0),
        .o_qr_out   (w_init_col)
    );

    cc20_round_map #(
        .P_INVERSE (1)
    ) u_from_col (
        .i_qr_in    (r_work),
        .i_diagonal (1'b0),
        .o_qr_out   (w_work_from_col)
    );

    cc20_round_map #(
        .P_INVERSE (0)
    ) u_to_diag (
        .i_qr_in    (w_work_from_col),
        .i_diagonal (1'b1),
        .o_qr_out   (w_work_to_diag)
    );

    cc20_round_map #(
        .P_INVERSE (1)
    ) u_from_diag (
        .i_qr_in    (r_work),
        .i_diagonal (1'b1),
        .o_qr_out   (w_work_from_diag)
    );

    cc20_round_map #(
        .P_INVERSE (0)
    ) u_to_col (
        .i_qr_in    (w_work_from_diag),
        .i_diagonal (1'b0),
        .o_qr_out   (w_work_to_col)
    );

    cc20_round_map #(
        .P_INVERSE (1)
    ) u_block (
        .i_qr_in    (w_round_out),
        .i_diagonal (1'b1),
        .o_qr_out   (w_block)
    );

    cc20_round_nodsp u_round (
        .i_clk       (i_clk),
        .i_rst_n     (i_rst_n && !i_start),

        .i_state_in  (w_round_in),
        .i_valid     (r_active),
        .i_half      (r_issue[0]),

        .o_state_out (w_round_out),
        .o_valid     (w_round_valid)
    );

    cc20_out_nodsp u_out (
        .i_clk        (i_clk),
        .i_rst_n      (i_rst_n),
        .i_start      (i_start),

        .i_key        (i_key),
        .i_nonce      (i_nonce),

        .i_block      (w_block),
        .o_full       (w_full),
        .i_write_slot (w_write_slot),
        .i_write      (w_write),

        .o_data       (o_data),
        .o_valid      (o_valid),
        .i_ready      (i_ready)
    );

    always @(posedge i_clk) begin
        if (!i_rst_n) begin
            r_active       <= 1'b0;
            r_exhausted    <= 1'b1;
            r_round0       <= 1'b0;
        end
        else if (i_start) begin
            r_counter      <= 32'd0;
            r_issue        <= 7'd0;
            r_pair         <= 1'b0;
            r_active       <= 1'b1;
            r_exhausted    <= 1'b0;
            r_round0       <= 1'b1;
        end
        else begin
            r_ctx_pipe   <= {r_ctx_pipe[0],   r_issue[1]};
            r_final_pipe <= {r_final_pipe[0], (r_issue[6:2] == 5'd19)};
            r_pair_pipe  <= {r_pair_pipe[0],  r_pair};

            if (r_active) begin
                if (r_issue == 7'd79) begin
                    r_issue   <= 7'd0;
                    r_pair    <= ~r_pair;
                    r_counter <= r_counter + 32'd2;
                    r_round0  <= 1'b1;
                    if (r_counter == 32'hfffffffe) begin
                        r_exhausted <= 1'b1;
                        r_active    <= 1'b0;
                    end
                    else if ((r_pair == 1'b0 && (w_full[2] || w_full[3])) ||
                             (r_pair == 1'b1 && (w_full[0] || w_full[1]))) begin
                        r_active <= 1'b0;
                    end
                end
                else begin
                    r_issue <= r_issue + 1'b1;
                    if (r_issue == 7'd3) begin
                        r_round0 <= 1'b0;
                    end
                end
            end
            else if (!r_exhausted &&
                     ((r_pair == 1'b0 && !w_full[0] && !w_full[1]) ||
                      (r_pair == 1'b1 && !w_full[2] && !w_full[3]))) begin
                r_active <= 1'b1;
            end

            if (w_round_valid && !r_final_pipe[1]) begin
                r_work <= w_round_out;
            end
        end
    end

endmodule

`default_nettype wire
