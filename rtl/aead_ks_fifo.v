`default_nettype none

module aead_ks_fifo #(
    parameter USE_BRAM = 1
) (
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
    reg [5:0] r_write_addr;
    reg [5:0] r_read_addr;
    reg [6:0] r_occupied;
    reg [6:0] r_reserved;
    reg r_valid;
    wire [127:0] w_data;
    wire w_read = (r_occupied != 0) && (!r_valid || i_ready);
    wire w_reserve = i_reserve && o_reserve_ready;
    wire w_write = i_write && (r_reserved != 0);

    assign o_reserve_ready = ({1'b0, r_occupied} + {1'b0, r_reserved} <= 8'd60);
    assign o_data = w_data;
    assign o_valid = r_valid;

    generate
        if (USE_BRAM != 0) begin : g_block
            (* ram_style = "block" *) reg [127:0] r_mem [0:63];
            reg [127:0] r_data;
            always @(posedge i_clk) begin
                if (w_write) begin
                    r_mem[r_write_addr] <= i_data;
                end
                if (w_read) begin
                    r_data <= r_mem[r_read_addr];
                end
            end
            assign w_data = r_data;
        end
        else begin : g_distributed
            (* ram_style = "distributed" *) reg [127:0] r_mem [0:63];
            reg [127:0] r_data;
            always @(posedge i_clk) begin
                if (w_write) begin
                    r_mem[r_write_addr] <= i_data;
                end
                if (w_read) begin
                    r_data <= r_mem[r_read_addr];
                end
            end
            assign w_data = r_data;
        end
    endgenerate

    always @(posedge i_clk) begin
        if (!i_rst_n || i_flush) begin
            r_write_addr <= 0;
            r_read_addr <= 0;
            r_occupied <= 0;
            r_reserved <= 0;
            r_valid <= 0;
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
