`default_nettype none

// 16-entry 32-bit FIFO. VALID/data remain stable when the sink is stalled.
module aead_axi4f_fifo (
    input  wire        i_clk,
    input  wire        i_rst_n,
    input  wire        i_clear,

    input  wire [31:0] i_data,
    input  wire        i_valid,
    output wire        o_ready,

    output wire [31:0] o_data,
    output wire        o_valid,
    input  wire        i_ready,
    output wire [4:0]  o_count
);
    reg [31:0] r_memory [0:15];
    reg [3:0] r_read, r_write;
    reg [4:0] r_count;
    wire w_push, w_pop;

    assign o_ready = (r_count != 5'd16);
    assign o_valid = (r_count != 0);
    assign o_data = r_memory[r_read];
    assign o_count = r_count;
    assign w_push = i_valid && o_ready;
    assign w_pop = o_valid && i_ready;

    always @(posedge i_clk) begin
        if (!i_rst_n || i_clear) begin
            r_read <= 0;
            r_write <= 0;
            r_count <= 0;
        end
        else begin
            if (w_push) begin
                r_memory[r_write] <= i_data;
                r_write <= r_write + 1'b1;
            end
            if (w_pop) begin
                r_read <= r_read + 1'b1;
            end
            case ({w_push, w_pop})
                2'b10: r_count <= r_count + 1'b1;
                2'b01: r_count <= r_count - 1'b1;
                default: begin
                end
            endcase
        end
    end
endmodule

`default_nettype wire
