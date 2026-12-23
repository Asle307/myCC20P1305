`default_nettype none
`timescale 1ns/1ps
module aead_axi_regs (
    input  wire         i_clk,
    input  wire         i_rst_n,

    input  wire [ 31:0] i_s_axi_wdata,
    output reg  [ 31:0] o_s_axi_rdata,
    input  wire [ 11:0] i_s_axi_awaddr,
    input  wire [ 11:0] i_s_axi_araddr,
    input  wire [  3:0] i_s_axi_wstrb,
    output wire [  1:0] o_s_axi_bresp,
    output wire [  1:0] o_s_axi_rresp,
    input  wire         i_s_axi_awvalid,
    output wire         o_s_axi_awready,
    input  wire         i_s_axi_wvalid,
    output wire         o_s_axi_wready,
    output reg          o_s_axi_bvalid,
    input  wire         i_s_axi_bready,
    input  wire         i_s_axi_arvalid,
    output wire         o_s_axi_arready,
    output reg          o_s_axi_rvalid,
    input  wire         i_s_axi_rready,

    output reg  [255:0] o_key,
    output reg          o_start,
    output reg          o_clear,

    input  wire         i_busy,
    input  wire         i_done,
    input  wire         i_auth_ok,
    input  wire         i_err,
    input  wire [127:0] i_tag
);
    localparam [9:0] REG_CTRL    = 10'h00;
    localparam [9:0] REG_STATUS  = 10'h01;
    localparam [9:0] REG_KEY0    = 10'h04;
    localparam [9:0] REG_TAG0    = 10'h14;

    reg [9:0]  r_aw_word;
    reg [31:0] r_wdata;
    reg [3:0]  r_wstrb;
    reg        r_aw_seen;
    reg        r_w_seen;

    wire w_aw_fire = i_s_axi_awvalid && o_s_axi_awready;
    wire w_w_fire  = i_s_axi_wvalid  && o_s_axi_wready;
    wire w_wr_en   = (r_aw_seen || w_aw_fire) && (r_w_seen || w_w_fire) && !o_s_axi_bvalid;
    wire [9:0]  w_word = r_aw_seen ? r_aw_word : i_s_axi_awaddr[11:2];
    wire [31:0] w_data = r_w_seen  ? r_wdata   : i_s_axi_wdata;
    wire [3:0]  w_strb = r_w_seen  ? r_wstrb   : i_s_axi_wstrb;

    assign o_s_axi_awready = !r_aw_seen && !o_s_axi_bvalid;
    assign o_s_axi_wready  = !r_w_seen  && !o_s_axi_bvalid;
    assign o_s_axi_bresp   = 2'b00;
    assign o_s_axi_arready = !o_s_axi_rvalid;
    assign o_s_axi_rresp   = 2'b00;

    integer word_idx, lane;

    always @(posedge i_clk) begin
        if (!i_rst_n) begin
            r_aw_seen     <= 1'b0;
            r_w_seen      <= 1'b0;
            o_s_axi_bvalid <= 1'b0;
            o_s_axi_rvalid <= 1'b0;
            o_s_axi_rdata  <= 32'd0;
            o_key         <= 256'd0;
            o_start       <= 1'b0;
            o_clear       <= 1'b0;
        end
        else begin
            o_start <= 1'b0;
            o_clear <= 1'b0;

            if (w_aw_fire) begin
                r_aw_word <= i_s_axi_awaddr[11:2];
                r_aw_seen <= 1'b1;
            end
            if (w_w_fire) begin
                r_wdata  <= i_s_axi_wdata;
                r_wstrb  <= i_s_axi_wstrb;
                r_w_seen <= 1'b1;
            end
            if (o_s_axi_bvalid && i_s_axi_bready) begin
                o_s_axi_bvalid <= 1'b0;
            end

            if (w_wr_en) begin
                r_aw_seen      <= 1'b0;
                r_w_seen       <= 1'b0;
                o_s_axi_bvalid <= 1'b1;
                if ((w_word == REG_CTRL) && w_strb[0] && w_data[1]) begin
                    o_clear <= 1'b1;
                end
                else if (!i_busy) begin
                    if (w_word == REG_CTRL && w_strb[0] && w_data[0]) begin
                        o_start <= 1'b1;
                    end
                    for (word_idx = 0; word_idx < 8; word_idx = word_idx + 1) begin
                        if (w_word == REG_KEY0 + word_idx[9:0]) begin
                            for (lane = 0; lane < 4; lane = lane + 1) begin
                                if (w_strb[lane]) begin
                                    o_key[32*word_idx + 8*lane +: 8] <= w_data[8*lane +: 8];
                                end
                            end
                        end
                    end
                end
            end

            if (o_s_axi_rvalid && i_s_axi_rready) begin
                o_s_axi_rvalid <= 1'b0;
            end
            else if (i_s_axi_arvalid && o_s_axi_arready) begin
                o_s_axi_rvalid <= 1'b1;
                case (i_s_axi_araddr[11:2])
                    REG_STATUS:       o_s_axi_rdata <= {28'd0, i_err, i_auth_ok, i_done, i_busy};
                    REG_TAG0 + 10'd0: o_s_axi_rdata <= i_tag[ 31:  0];
                    REG_TAG0 + 10'd1: o_s_axi_rdata <= i_tag[ 63: 32];
                    REG_TAG0 + 10'd2: o_s_axi_rdata <= i_tag[ 95: 64];
                    REG_TAG0 + 10'd3: o_s_axi_rdata <= i_tag[127: 96];
                    default:          o_s_axi_rdata <= 32'd0;
                endcase
            end
        end
    end
endmodule
`default_nettype wire
