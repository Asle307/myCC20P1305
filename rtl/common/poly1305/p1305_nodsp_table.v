`default_nettype none

//------------------------------------------------------------------------------
// File name   : p1305_nodsp_table.v
// Author      : Asle307
// Project     : myCC20P1305
// Description : RAM table of key multiples for the no-DSP Poly1305, written
//               during fill and read per window.
//------------------------------------------------------------------------------

module p1305_nodsp_table (
    input  wire         i_clk,

    input  wire [128:0] i_wd,
    input  wire [19:0]  i_addr,
    input  wire [4:0]   i_wa,
    input  wire         i_fill,

    output wire [519:0] o_q
);

    (* ram_style = "distributed", ramstyle = "MLAB, no_rw_check" *) reg [128:0] r_mem0 [0:31];
    (* ram_style = "distributed", ramstyle = "MLAB, no_rw_check" *) reg [128:0] r_mem1 [0:31];
    (* ram_style = "distributed", ramstyle = "MLAB, no_rw_check" *) reg [128:0] r_mem2 [0:31];
    (* ram_style = "distributed", ramstyle = "MLAB, no_rw_check" *) reg [128:0] r_mem3 [0:31];
    reg [128:0] r_q0, r_q1, r_q2, r_q3;

    always @(posedge i_clk) begin
        if (i_fill) begin
            r_mem0[i_wa] <= i_wd;
            r_mem1[i_wa] <= i_wd;
            r_mem2[i_wa] <= i_wd;
            r_mem3[i_wa] <= i_wd;
        end
        r_q0 <= r_mem0[i_addr[4:0]];
        r_q1 <= r_mem1[i_addr[9:5]];
        r_q2 <= r_mem2[i_addr[14:10]];
        r_q3 <= r_mem3[i_addr[19:15]];
    end

    assign o_q = {1'b0, r_q3, 1'b0, r_q2, 1'b0, r_q1, 1'b0, r_q0};

endmodule

`default_nettype wire
