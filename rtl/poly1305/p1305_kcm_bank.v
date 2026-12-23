`default_nettype none
`timescale 1ns/1ps
module p1305_kcm_bank (
    input  wire         i_clk,

    input  wire [133:0] i_multiple,
    input  wire [  4:0] i_wr_addr,
    input  wire         i_wr_en,

    input  wire [  4:0] i_rd_addr,
    output wire [133:0] o_value
);
    (* ramstyle = "no_rw_check" *) reg [133:0] r_r2_table [0:31];

    always @(posedge i_clk) begin
        if (i_wr_en) begin
            r_r2_table[i_wr_addr] <= i_multiple;
        end
    end

    assign o_value = r_r2_table[i_rd_addr];
endmodule
`default_nettype wire
