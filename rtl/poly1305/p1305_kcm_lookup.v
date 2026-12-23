`default_nettype none
`timescale 1ns/1ps
module p1305_kcm_lookup (
    input  wire         i_clk,

    input  wire [129:0] i_coeff,
    input  wire         i_load_en,

    input  wire [  4:0] i_wr_addr,
    input  wire         i_wr_en,

    input  wire [ 27:0] i_digits,
    input  wire         i_bank_sel,

    output wire [937:0] o_values,
    output wire [129:0] o_coeff
);
    reg [129:0] r_coeff;
    reg [133:0] r_multiple;

    assign o_coeff = r_coeff;

    genvar g;
    generate
        for (g = 0; g < 7; g = g + 1) begin : g_lookup
            p1305_kcm_bank u_bank (
                .i_clk      (i_clk),

                .i_multiple (r_multiple),
                .i_wr_addr  (i_wr_addr),
                .i_wr_en    (i_wr_en),

                .i_rd_addr  ({i_bank_sel, i_digits[4*g +: 4]}),
                .o_value    (o_values[134*g +: 134])
            );
        end
    endgenerate

    always @(posedge i_clk) begin
        if (i_load_en) begin
            r_coeff    <= i_coeff;
            r_multiple <= 134'd0;
        end
        else if (i_wr_en) begin
            r_multiple <= r_multiple + {4'd0, r_coeff};
        end
    end
endmodule
`default_nettype wire
