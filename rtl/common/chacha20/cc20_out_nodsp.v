`default_nettype none

//------------------------------------------------------------------------------
// File name   : cc20_out_nodsp.v
// Author      : Asle307
// Project     : myCC20P1305
// Description : Output stage of the no-DSP ChaCha20 core: adds the initial
//               state and serves keystream words from block slots.
//------------------------------------------------------------------------------

module cc20_out_nodsp (
    input  wire         i_clk,
    input  wire         i_rst_n,
    input  wire         i_start,

    input  wire [255:0] i_key,
    input  wire [ 95:0] i_nonce,

    input  wire [511:0] i_block,
    output wire [  3:0] o_full,
    input  wire [  1:0] i_write_slot,
    input  wire         i_write,

    output wire [127:0] o_data,
    output wire         o_valid,
    input  wire         i_ready
);

    localparam [127:0] LP_CONSTANT = 128'h6b206574_79622d32_3320646e_61707865;

    (* ram_style = "distributed", ramstyle = "MLAB, no_rw_check" *) reg [127:0] r_bank0 [0:3];
    (* ram_style = "distributed", ramstyle = "MLAB, no_rw_check" *) reg [127:0] r_bank1 [0:3];
    (* ram_style = "distributed", ramstyle = "MLAB, no_rw_check" *) reg [127:0] r_bank2 [0:3];
    (* ram_style = "distributed", ramstyle = "MLAB, no_rw_check" *) reg [127:0] r_bank3 [0:3];
    reg [127:0] r_out_data;
    reg         r_out_valid;
    reg [31:0] r_read_counter;
    reg [ 3:0] r_full;
    reg [ 1:0] r_read_slot, r_read_word;

    wire        w_write       = i_rst_n && !i_start && i_write;
    wire        w_pull        = r_full[r_read_slot] && (!r_out_valid || i_ready);

    wire [511:0] w_init_read = {i_nonce, r_read_counter, i_key, LP_CONSTANT};
    wire [127:0] w_res_beat  = (r_read_word == 2'd0) ? r_bank0[r_read_slot] :
                               (r_read_word == 2'd1) ? r_bank1[r_read_slot] :
                               (r_read_word == 2'd2) ? r_bank2[r_read_slot] :
                                                       r_bank3[r_read_slot];
    wire [127:0] w_init_beat = w_init_read[r_read_word * 128 +: 128];
    wire [127:0] w_feed_data;

    assign o_data  = r_out_data;
    assign o_valid = r_out_valid;

    genvar k;
    generate
        for (k = 0; k < 4; k = k + 1) begin : g_feed_forward
            assign w_feed_data[k * 32 +: 32] = w_res_beat[k * 32 +: 32] + w_init_beat[k * 32 +: 32];
        end
    endgenerate

    always @(posedge i_clk) begin
        if (w_write) begin
            r_bank0[i_write_slot] <= i_block[127:0];
            r_bank1[i_write_slot] <= i_block[255:128];
            r_bank2[i_write_slot] <= i_block[383:256];
            r_bank3[i_write_slot] <= i_block[511:384];
        end
    end

    assign o_full = r_full;

    always @(posedge i_clk) begin
        if (!i_rst_n || i_start) begin
            r_out_valid    <= 1'b0;
            r_full         <= 4'b0000;
            r_read_slot    <= 2'd0;
            r_read_word    <= 2'd0;
            r_read_counter <= 32'd0;
        end
        else begin
            if (w_pull) begin
                r_out_data  <= w_feed_data;
                r_out_valid <= 1'b1;
                if (r_read_word == 2'd3) begin
                    r_full[r_read_slot] <= 1'b0;
                    r_read_slot         <= r_read_slot + 1'b1;
                    r_read_counter      <= r_read_counter + 1'b1;
                end
                r_read_word <= r_read_word + 1'b1;
            end
            else if (i_ready) begin
                r_out_valid <= 1'b0;
            end

            if (w_write) begin
                r_full[i_write_slot] <= 1'b1;
            end
        end
    end

endmodule

`default_nettype wire
