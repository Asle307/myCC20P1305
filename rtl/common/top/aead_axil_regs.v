`default_nettype none

//------------------------------------------------------------------------------
// File name   : aead_axil_regs.v
// Author      : Asle307
// Project     : myCC20P1305
// Description : AXI4-Lite register file: key, nonce, lengths, mode, control and
//               status; ignores writes while BUSY.
//------------------------------------------------------------------------------

module aead_axil_regs (
    input  wire         i_clk,
    input  wire         i_rst_n,

    input  wire [ 31:0] s_axi_wdata,
    output reg  [ 31:0] s_axi_rdata,
    input  wire [  5:0] s_axi_awaddr,
    input  wire [  5:0] s_axi_araddr,
    input  wire [  3:0] s_axi_wstrb,
    output reg  [  1:0] s_axi_bresp,
    output reg  [  1:0] s_axi_rresp,
    input  wire         s_axi_awvalid,
    output reg          s_axi_awready,
    input  wire         s_axi_wvalid,
    output reg          s_axi_wready,
    output reg          s_axi_bvalid,
    input  wire         s_axi_bready,
    input  wire         s_axi_arvalid,
    output reg          s_axi_arready,
    output reg          s_axi_rvalid,
    input  wire         s_axi_rready,

    output wire [255:0] o_key,
    output wire [ 95:0] o_nonce,
    output reg  [ 31:0] o_aad_len,
    output reg  [ 31:0] o_pl_len,
    output reg          o_mode,
    output reg          o_start,
    output reg          o_soft_reset,

    input  wire         i_done_pulse,
    input  wire         i_auth_ok,
    input  wire         i_err_frame
);

    reg  [31:0] r_key   [0:7];
    reg  [31:0] r_nonce [0:2];
    reg         r_busy, r_done, r_auth_ok, r_err_frame;
    reg         r_aw_pending, r_w_pending;
    reg  [ 5:0] r_awaddr;
    reg  [31:0] r_wdata;
    reg  [ 3:0] r_wstrb;

    wire        w_aw_fire   = s_axi_awvalid && s_axi_awready;
    wire        w_w_fire    = s_axi_wvalid  && s_axi_wready;
    wire        w_commit    = !s_axi_bvalid && (r_aw_pending || w_aw_fire) && (r_w_pending || w_w_fire);
    wire [ 5:0] w_addr      = r_aw_pending ? r_awaddr : s_axi_awaddr;
    wire [31:0] w_data      = r_w_pending  ? r_wdata  : s_axi_wdata;
    wire [ 3:0] w_strb      = r_w_pending  ? r_wstrb  : s_axi_wstrb;
    wire        w_ctrl      = w_commit && (w_addr == 6'h00) && w_strb[0];
    wire        w_reset_cmd = w_ctrl && w_data[2];
    wire        w_start_cmd = w_ctrl && w_data[0] && !w_data[2] && !r_busy;

    assign o_key   = {r_key[7], r_key[6], r_key[5], r_key[4],
                      r_key[3], r_key[2], r_key[1], r_key[0]};
    assign o_nonce = {r_nonce[2], r_nonce[1], r_nonce[0]};

    always @(*) begin
        s_axi_awready = !r_aw_pending && !s_axi_bvalid;
        s_axi_wready  = !r_w_pending  && !s_axi_bvalid;
        s_axi_arready = !s_axi_rvalid;
    end

    integer i, b;

    always @(posedge i_clk) begin
        if (!i_rst_n) begin
            o_aad_len    <= 32'd0;
            o_pl_len     <= 32'd0;
            o_mode       <= 1'b0;
            o_start      <= 1'b0;
            o_soft_reset <= 1'b0;
            r_busy       <= 1'b0;
            r_done       <= 1'b0;
            r_auth_ok    <= 1'b0;
            r_err_frame  <= 1'b0;
            r_aw_pending <= 1'b0;
            r_w_pending  <= 1'b0;
            r_awaddr     <= 6'd0;
            r_wdata      <= 32'd0;
            r_wstrb      <= 4'd0;
            s_axi_bvalid <= 1'b0;
            s_axi_bresp  <= 2'd0;
            s_axi_rvalid <= 1'b0;
            s_axi_rresp  <= 2'd0;
            s_axi_rdata  <= 32'd0;
            for (i = 0; i < 8; i = i + 1) begin
                r_key[i] <= 32'd0;
            end
            for (i = 0; i < 3; i = i + 1) begin
                r_nonce[i] <= 32'd0;
            end
        end
        else begin
            o_start      <= 1'b0;
            o_soft_reset <= 1'b0;

            if (w_aw_fire) begin
                r_awaddr     <= s_axi_awaddr;
                r_aw_pending <= 1'b1;
            end
            if (w_w_fire) begin
                r_wdata     <= s_axi_wdata;
                r_wstrb     <= s_axi_wstrb;
                r_w_pending <= 1'b1;
            end
            if (s_axi_bvalid && s_axi_bready) begin
                s_axi_bvalid <= 1'b0;
            end

            if (w_commit) begin
                r_aw_pending <= 1'b0;
                r_w_pending  <= 1'b0;
                s_axi_bvalid <= 1'b1;
                s_axi_bresp  <= 2'd0;
                if (w_ctrl && !r_busy) begin
                    o_mode <= w_data[1];
                end
                if (!r_busy) begin
                    for (b = 0; b < 4; b = b + 1) begin
                        if (w_strb[b]) begin
                            if (w_addr == 6'h08) begin
                                o_aad_len[b * 8 +: 8] <= w_data[b * 8 +: 8];
                            end
                            if (w_addr == 6'h0c) begin
                                o_pl_len[b * 8 +: 8] <= w_data[b * 8 +: 8];
                            end
                            for (i = 0; i < 8; i = i + 1) begin
                                if (w_addr == 6'h10 + i * 4) begin
                                    r_key[i][b * 8 +: 8] <= w_data[b * 8 +: 8];
                                end
                            end
                            for (i = 0; i < 3; i = i + 1) begin
                                if (w_addr == 6'h30 + i * 4) begin
                                    r_nonce[i][b * 8 +: 8] <= w_data[b * 8 +: 8];
                                end
                            end
                        end
                    end
                end
            end

            if (i_done_pulse && r_busy) begin
                r_busy      <= 1'b0;
                r_done      <= 1'b1;
                r_auth_ok   <= i_auth_ok;
                r_err_frame <= i_err_frame;
            end
            if (w_start_cmd) begin
                o_start     <= 1'b1;
                r_busy      <= 1'b1;
                r_done      <= 1'b0;
                r_auth_ok   <= 1'b0;
                r_err_frame <= 1'b0;
            end
            if (w_reset_cmd) begin
                o_soft_reset <= 1'b1;
                r_busy       <= 1'b0;
                r_done       <= 1'b0;
                r_auth_ok    <= 1'b0;
                r_err_frame  <= 1'b0;
            end

            if (s_axi_rvalid && s_axi_rready) begin
                s_axi_rvalid <= 1'b0;
            end
            if (s_axi_arvalid && s_axi_arready) begin
                s_axi_rvalid <= 1'b1;
                s_axi_rresp  <= 2'd0;
                case (s_axi_araddr)
                    6'h00: s_axi_rdata <= {30'd0, o_mode, 1'b0};
                    6'h04: s_axi_rdata <= {28'd0, r_err_frame, r_auth_ok, r_done, r_busy};
                    6'h08: s_axi_rdata <= o_aad_len;
                    6'h0c: s_axi_rdata <= o_pl_len;
                    6'h10, 6'h14, 6'h18, 6'h1c, 6'h20, 6'h24, 6'h28, 6'h2c:
                        s_axi_rdata <= r_key[(s_axi_araddr - 6'h10) >> 2];
                    6'h30, 6'h34, 6'h38:
                        s_axi_rdata <= r_nonce[(s_axi_araddr - 6'h30) >> 2];
                    default: s_axi_rdata <= 32'd0;
                endcase
            end
        end
    end

endmodule

`default_nettype wire
