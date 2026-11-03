`default_nettype none

// Per-job traffic and stall counters plus a reset-cumulative error count.
// Per-job counters wrap modulo 2^32; the cumulative error count does too.
module aead_axi4f_perf (
    input  wire         i_clk,
    input  wire         i_rst_n,

    input  wire         i_start,
    input  wire         i_done,
    input  wire         i_error,
    input  wire         i_input_starved,
    input  wire         i_output_stalled,
    input  wire         i_axi_read_beat,
    input  wire         i_axi_write_beat,
    input  wire         i_axi_read_burst,
    input  wire         i_axi_write_burst,
    input  wire         i_axi_stall,

    output reg  [31:0]  o_input_starved_cycles,
    output reg  [31:0]  o_output_stalled_cycles,
    output reg  [31:0]  o_axi_read_beats,
    output reg  [31:0]  o_axi_write_beats,
    output reg  [31:0]  o_axi_read_bursts,
    output reg  [31:0]  o_axi_write_bursts,
    output reg  [31:0]  o_axi_stall_cycles,
    output reg  [31:0]  o_error_count
);
    reg r_active;

    always @(posedge i_clk) begin
        if (!i_rst_n) begin
            r_active <= 1'b0;
            o_input_starved_cycles <= 0;
            o_output_stalled_cycles <= 0;
            o_axi_read_beats <= 0;
            o_axi_write_beats <= 0;
            o_axi_read_bursts <= 0;
            o_axi_write_bursts <= 0;
            o_axi_stall_cycles <= 0;
            o_error_count <= 0;
        end
        else begin
            if (i_start) begin
                r_active <= !i_done;
                o_input_starved_cycles <= 0;
                o_output_stalled_cycles <= 0;
                o_axi_read_beats <= 0;
                o_axi_write_beats <= 0;
                o_axi_read_bursts <= 0;
                o_axi_write_bursts <= 0;
                o_axi_stall_cycles <= 0;
            end
            else if (r_active) begin
                if (i_input_starved)
                    o_input_starved_cycles <= o_input_starved_cycles + 1'b1;
                if (i_output_stalled)
                    o_output_stalled_cycles <= o_output_stalled_cycles + 1'b1;
                if (i_axi_read_beat)
                    o_axi_read_beats <= o_axi_read_beats + 1'b1;
                if (i_axi_write_beat)
                    o_axi_write_beats <= o_axi_write_beats + 1'b1;
                if (i_axi_read_burst)
                    o_axi_read_bursts <= o_axi_read_bursts + 1'b1;
                if (i_axi_write_burst)
                    o_axi_write_bursts <= o_axi_write_bursts + 1'b1;
                if (i_axi_stall)
                    o_axi_stall_cycles <= o_axi_stall_cycles + 1'b1;
                if (i_done)
                    r_active <= 1'b0;
            end
            if (i_done && i_error)
                o_error_count <= o_error_count + 1'b1;
        end
    end
endmodule

`default_nettype wire
