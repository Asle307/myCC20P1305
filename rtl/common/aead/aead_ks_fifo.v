`default_nettype none

//------------------------------------------------------------------------------
// File name   : aead_ks_fifo.v
// Author      : Asle307
// Project     : myCC20P1305
// Description : 64 x 128-bit keystream FIFO with slot reservation between the
//               ChaCha20 core and the engine.
//------------------------------------------------------------------------------

module aead_ks_fifo (
    input  wire         i_clk,
    input  wire         i_rst_n,
    input  wire         i_flush,

    input  wire [127:0] i_data,
    input  wire         i_write,
    input  wire         i_reserve,
    output wire         o_reserve_ready,

    output wire [127:0] o_data,
    output wire         o_valid,
    input  wire         i_ready
);
    (* ram_style = "distributed", ramstyle = "MLAB, no_rw_check" *) reg [127:0] r_mem [0:63];
    reg  [  5:0] r_write_addr;
    reg  [  5:0] r_read_addr;
    reg  [  6:0] r_occupied;
    reg  [  6:0] r_reserved;
    reg          r_valid;
    reg  [127:0] r_data;
    wire         w_read = (r_occupied != 7'd0) && (!r_valid || i_ready);
    wire         w_reserve = i_reserve && o_reserve_ready;
    wire         w_write = i_write && (r_reserved != 7'd0);

    assign o_reserve_ready = ({1'b0, r_occupied} + {1'b0, r_reserved} <= 8'd60);
    assign o_data = r_data;
    assign o_valid = r_valid;

    always @(posedge i_clk) begin
        if (w_write) begin
            r_mem[r_write_addr] <= i_data;
        end
        if (w_read) begin
            r_data <= r_mem[r_read_addr];
        end
    end

    always @(posedge i_clk) begin
        if (!i_rst_n || i_flush) begin
            r_write_addr <= 6'd0;
            r_read_addr <= 6'd0;
            r_occupied <= 7'd0;
            r_reserved <= 7'd0;
            r_valid <= 1'b0;
        end
        else begin
            if (w_write) begin
                r_write_addr <= r_write_addr + 1'b1;
            end
            if (w_read) begin
                r_read_addr <= r_read_addr + 1'b1;
            end
            case ({w_write, w_read})
                2'b10: r_occupied <= r_occupied + 1'b1;
                2'b01: r_occupied <= r_occupied - 1'b1;
                default: begin end
            endcase
            case ({w_reserve, w_write})
                2'b10: r_reserved <= r_reserved + 7'd4;
                2'b01: r_reserved <= r_reserved - 1'b1;
                2'b11: r_reserved <= r_reserved + 7'd3;
                default: begin end
            endcase
            if (w_read) begin
                r_valid <= 1'b1;
            end
            else if (i_ready) begin
                r_valid <= 1'b0;
            end
        end
    end
endmodule

`default_nettype wire
