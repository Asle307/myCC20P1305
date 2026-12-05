`default_nettype none

(* use_dsp = "no" *)
module cc20_2qr (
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
    reg [255:0] r_key;
    reg [95:0] r_nonce;
    reg [31:0] r_counter;
    reg [6:0] r_issue;
    reg r_active, r_pair, r_exhausted;
    reg [31:0] r_work [0:31];
    // Four reserved block slots hold at most sixteen keystream beats in FFs.
    (* ram_style = "registers" *) reg [511:0] r_result [0:3];
    reg [3:0] r_full;
    reg [1:0] r_read_slot, r_read_word;
    reg [1:0] r_valid_pipe;
    reg [1:0] r_ctx_pipe, r_half_pipe, r_diag_pipe, r_final_pipe;
    reg [1:0] r_pair_pipe;
    reg [31:0] r_count_pipe [0:1];
    reg [31:0] w_in_a [0:1], w_in_b [0:1], w_in_c [0:1], w_in_d [0:1];
    wire [31:0] w_out_a [0:1], w_out_b [0:1], w_out_c [0:1], w_out_d [0:1];
    reg [4:0] w_ai [0:1], w_bi [0:1], w_ci [0:1], w_di [0:1];
    reg [4:0] w_ao [0:1], w_bo [0:1], w_co [0:1], w_do [0:1];
    integer j, k;
    reg [1:0] w_tuple;
    reg [1:0] w_tuple_out;
    wire [31:0] w_issue_count = r_counter + {31'd0, r_issue[1]};
    wire [1:0] w_write_slot = {r_pair_pipe[1], r_ctx_pipe[1]};
    wire w_pop = o_valid && i_ready;

    function [31:0] f_initial;
        input [3:0] index;
        input [31:0] counter;
        begin
            case (index)
                0: f_initial = LP_CONSTANT[31:0];
                1: f_initial = LP_CONSTANT[63:32];
                2: f_initial = LP_CONSTANT[95:64];
                3: f_initial = LP_CONSTANT[127:96];
                4,5,6,7,8,9,10,11: f_initial = r_key[(index-4)*32 +: 32];
                12: f_initial = counter;
                13,14,15: f_initial = r_nonce[(index-13)*32 +: 32];
                default: f_initial = 32'd0;
            endcase
        end
    endfunction

    always @(*) begin
        for (j = 0; j < 2; j = j + 1) begin
            w_tuple = {r_issue[0], 1'b0} + j;
            w_ai[j] = {r_issue[1], 2'b00, w_tuple};
            w_bi[j] = {r_issue[1], 2'b01, (w_tuple + {1'b0, r_issue[2]})};
            w_ci[j] = {r_issue[1], 2'b10, (w_tuple + {r_issue[2], 1'b0})};
            w_di[j] = {r_issue[1], 2'b11, (w_tuple + {r_issue[2], r_issue[2]})};
            w_tuple_out = {r_half_pipe[1], 1'b0} + j;
            w_ao[j] = {r_ctx_pipe[1], 2'b00, w_tuple_out};
            w_bo[j] = {r_ctx_pipe[1], 2'b01, (w_tuple_out + {1'b0, r_diag_pipe[1]})};
            w_co[j] = {r_ctx_pipe[1], 2'b10, (w_tuple_out + {r_diag_pipe[1], 1'b0})};
            w_do[j] = {r_ctx_pipe[1], 2'b11, (w_tuple_out + {r_diag_pipe[1], r_diag_pipe[1]})};
            w_in_a[j] = (r_issue[6:2] == 0) ? f_initial(w_ai[j][3:0], w_issue_count) : r_work[w_ai[j]];
            w_in_b[j] = (r_issue[6:2] == 0) ? f_initial(w_bi[j][3:0], w_issue_count) : r_work[w_bi[j]];
            w_in_c[j] = (r_issue[6:2] == 0) ? f_initial(w_ci[j][3:0], w_issue_count) : r_work[w_ci[j]];
            w_in_d[j] = (r_issue[6:2] == 0) ? f_initial(w_di[j][3:0], w_issue_count) : r_work[w_di[j]];
        end
    end

    genvar g;
    generate
        for (g = 0; g < 2; g = g + 1) begin : g_qr
            cc20_qr u_qr (
                .i_clk (i_clk), .i_rst_n (i_rst_n),
                .i_a (w_in_a[g]), .i_b (w_in_b[g]),
                .i_c (w_in_c[g]), .i_d (w_in_d[g]),
                .o_a (w_out_a[g]), .o_b (w_out_b[g]),
                .o_c (w_out_c[g]), .o_d (w_out_d[g])
            );
        end
    endgenerate

    assign o_valid = r_full[r_read_slot];
    assign o_data = r_result[r_read_slot][r_read_word*128 +: 128];

    always @(posedge i_clk) begin
        if (!i_rst_n) begin
            r_active <= 1'b0;
            r_exhausted <= 1'b0;
            r_valid_pipe <= 2'b00;
            r_full <= 4'b0000;
            r_read_slot <= 2'd0;
            r_read_word <= 2'd0;
        end
        else if (i_start) begin
            r_key <= i_key;
            r_nonce <= i_nonce;
            r_counter <= 32'd0;
            r_issue <= 7'd0;
            r_pair <= 1'b0;
            r_active <= 1'b1;
            r_exhausted <= 1'b0;
            r_valid_pipe <= 2'b00;
            r_full <= 4'b0000;
            r_read_slot <= 2'd0;
            r_read_word <= 2'd0;
        end
        else begin
            r_valid_pipe <= {r_valid_pipe[0], r_active};
            r_ctx_pipe <= {r_ctx_pipe[0], r_issue[1]};
            r_half_pipe <= {r_half_pipe[0], r_issue[0]};
            r_diag_pipe <= {r_diag_pipe[0], r_issue[2]};
            r_final_pipe <= {r_final_pipe[0], (r_issue[6:2] == 5'd19)};
            r_pair_pipe <= {r_pair_pipe[0], r_pair};
            r_count_pipe[0] <= w_issue_count;
            r_count_pipe[1] <= r_count_pipe[0];
            if (r_active) begin
                if (r_issue == 7'd79) begin
                    r_issue <= 7'd0;
                    r_pair <= ~r_pair;
                    r_counter <= r_counter + 32'd2;
                    if (r_counter == 32'hfffffffe) begin
                        r_exhausted <= 1'b1;
                        r_active <= 1'b0;
                    end
                    else if ((r_pair == 1'b0 && (r_full[2] || r_full[3])) ||
                        (r_pair == 1'b1 && (r_full[0] || r_full[1]))) begin
                        r_active <= 1'b0;
                    end
                end
                else begin
                    r_issue <= r_issue + 1'b1;
                end
            end
            else if (!r_exhausted &&
                     ((r_pair == 1'b0 && !r_full[0] && !r_full[1]) ||
                      (r_pair == 1'b1 && !r_full[2] && !r_full[3]))) begin
                r_active <= 1'b1;
            end
            if (w_pop) begin
                if (r_read_word == 2'd3) begin
                    r_full[r_read_slot] <= 1'b0;
                    r_read_slot <= r_read_slot + 1'b1;
                end
                r_read_word <= r_read_word + 1'b1;
            end
            if (r_valid_pipe[1]) begin
                for (k = 0; k < 2; k = k + 1) begin
                    if (r_final_pipe[1]) begin
                        r_result[w_write_slot][w_ao[k][3:0]*32 +: 32] <= w_out_a[k] + f_initial(w_ao[k][3:0], r_count_pipe[1]);
                        r_result[w_write_slot][w_bo[k][3:0]*32 +: 32] <= w_out_b[k] + f_initial(w_bo[k][3:0], r_count_pipe[1]);
                        r_result[w_write_slot][w_co[k][3:0]*32 +: 32] <= w_out_c[k] + f_initial(w_co[k][3:0], r_count_pipe[1]);
                        r_result[w_write_slot][w_do[k][3:0]*32 +: 32] <= w_out_d[k] + f_initial(w_do[k][3:0], r_count_pipe[1]);
                    end
                    else begin
                        r_work[w_ao[k]] <= w_out_a[k];
                        r_work[w_bo[k]] <= w_out_b[k];
                        r_work[w_co[k]] <= w_out_c[k];
                        r_work[w_do[k]] <= w_out_d[k];
                    end
                end
                if (r_final_pipe[1] && r_half_pipe[1]) begin
                    r_full[w_write_slot] <= 1'b1;
                end
            end
        end
    end
endmodule
`default_nettype wire
