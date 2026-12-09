`default_nettype none

module cc20_core_dsp (
    input  wire         i_clk,
    input  wire         i_rst_n,
    input  wire         i_flush,

    input  wire [255:0] i_key,
    input  wire [ 95:0] i_nonce,
    input  wire         i_start,

    output wire [255:0] o_otk,
    output wire         o_otk_valid,

    input  wire         i_reserve_ready,
    output wire         o_reserve,
    output wire [127:0] o_ks_data,
    output wire         o_ks_write
);

    localparam [127:0] LP_CONSTANT = 128'h6b206574_79622d32_3320646e_61707865;

    reg [255:0] r_key;
    reg [ 95:0] r_nonce;
    reg [ 31:0] r_counter;
    reg [  2:0] r_phase;
    reg         r_active;

    reg [7:0] r_valid;
    (* max_fanout = 16 *) reg r_fb_sel;

    wire [511:0] w_initial;
    wire [511:0] w_round [0:4];
    wire [  4:0] w_round_valid;

    wire w_feedback = r_fb_sel;
    wire w_launch   = r_active && (r_phase == 3'd0) && ((r_counter == 32'd0) || i_reserve_ready);
    wire w_issue    = w_feedback || w_launch;
    wire w_out_valid = r_valid[7] && (r_phase == 3'd0);

    assign w_initial        = {r_nonce, r_counter, r_key, LP_CONSTANT};
    assign w_round[0]       = w_feedback ? w_round[4] : w_initial;
    assign w_round_valid[0] = w_issue;
    assign o_reserve        = w_launch && (r_counter != 32'd0);

    genvar g;
    generate
        for (g = 0; g < 4; g = g + 1) begin : g_round
            cc20_round_4qr #(
                .P_DIAGONAL ((g % 2) != 0)
            ) u_round (
                .i_clk       (i_clk),
                .i_rst_n     (i_rst_n && !i_flush),

                .i_state_in  (w_round[g]),
                .i_valid     (w_round_valid[g]),

                .o_state_out (w_round[g + 1]),
                .o_valid     (w_round_valid[g + 1])
            );
        end
    endgenerate

    cc20_out_dsp u_out (
        .i_clk       (i_clk),
        .i_rst_n     (i_rst_n),
        .i_flush     (i_flush || i_start),

        .i_key       (r_key),
        .i_nonce     (r_nonce),

        .i_block     (w_round[4]),
        .i_valid     (w_out_valid),

        .o_otk       (o_otk),
        .o_otk_valid (o_otk_valid),

        .o_ks_data   (o_ks_data),
        .o_ks_write  (o_ks_write)
    );

    always @(posedge i_clk) begin
        if (!i_rst_n || i_flush) begin
            r_active  <= 1'b0;
            r_phase   <= 3'd0;
            r_counter <= 32'd0;
            r_valid   <= 8'd0;
            r_fb_sel  <= 1'b0;
        end
        else begin
            if (i_start) begin
                r_key     <= i_key;
                r_nonce   <= i_nonce;
                r_counter <= 32'd0;
                r_phase   <= 3'd0;
                r_active  <= 1'b1;
                r_valid   <= 8'd0;
                r_fb_sel  <= 1'b0;
            end
            else begin
                if (r_active || (r_valid != 8'd0)) begin
                    if (r_phase == 3'd4) begin
                        r_phase <= 3'd0;
                    end
                    else begin
                        r_phase <= r_phase + 1'b1;
                    end
                end

                if (w_launch) begin
                    r_counter <= r_counter + 1'b1;
                    if (r_counter == 32'hffffffff) begin
                        r_active <= 1'b0;
                    end
                end

                r_valid  <= {r_valid[6:0], w_issue};
                r_fb_sel <= r_valid[6] && (r_phase != 3'd4);
            end
        end
    end

endmodule

`default_nettype wire
