`default_nettype none

module aead_dma (
    (* X_INTERFACE_PARAMETER = "ASSOCIATED_BUSIF s_axi:s_axis:m_axis, ASSOCIATED_RESET i_rst_n" *)
    input  wire         i_clk,
    input  wire         i_rst_n,

    input  wire [ 31:0] s_axi_wdata,
    input  wire [  5:0] s_axi_awaddr,
    input  wire [  5:0] s_axi_araddr,
    input  wire [  3:0] s_axi_wstrb,
    input  wire         s_axi_awvalid,
    output reg          s_axi_awready,
    input  wire         s_axi_wvalid,
    output reg          s_axi_wready,
    output reg  [  1:0] s_axi_bresp,
    output reg          s_axi_bvalid,
    input  wire         s_axi_bready,
    input  wire         s_axi_arvalid,
    output reg          s_axi_arready,
    output reg  [ 31:0] s_axi_rdata,
    output reg  [  1:0] s_axi_rresp,
    output reg          s_axi_rvalid,
    input  wire         s_axi_rready,

    input  wire [127:0] s_axis_tdata,
    input  wire [ 15:0] s_axis_tkeep,
    input  wire         s_axis_tvalid,
    output wire         s_axis_tready,
    input  wire         s_axis_tlast,

    output wire [127:0] m_axis_tdata,
    output wire [ 15:0] m_axis_tkeep,
    output wire         m_axis_tvalid,
    input  wire         m_axis_tready,
    output wire         m_axis_tlast
);

    localparam [1:0] ST_IN_IDLE    = 2'd0;
    localparam [1:0] ST_IN_AAD     = 2'd1;
    localparam [1:0] ST_IN_PAYLOAD = 2'd2;
    localparam [1:0] ST_IN_TAG     = 2'd3;

    // CSR registers
    reg         r_busy;
    reg         r_done;
    reg         r_auth_ok;
    reg         r_err_frame;
    reg         r_mode;
    reg         r_start_req;
    reg         r_soft_rst;
    reg  [31:0] r_aad_len;
    reg  [31:0] r_pl_len;
    reg  [31:0] r_key   [0:7];
    reg  [31:0] r_nonce [0:2];

    // AXI4-Lite write latch
    reg         r_aw_seen;
    reg         r_w_seen;
    reg  [ 5:0] r_awaddr_q;
    reg  [31:0] r_wdata_q;
    reg  [ 3:0] r_wstrb_q;

    // Input unpacker
    reg  [  1:0] r_in_state;
    reg  [ 31:0] r_aad_rem;
    reg  [ 31:0] r_pl_rem;
    reg  [  4:0] r_tag_rem;
    reg  [127:0] r_in_beat;
    reg  [ 15:0] r_in_keep;
    reg  [  1:0] r_in_idx;
    reg          r_in_valid;
    reg          r_in_last;

    // Output packer
    reg  [127:0] r_out_beat;
    reg  [ 15:0] r_out_keep;
    reg  [  1:0] r_out_idx;
    reg          r_out_full;
    reg          r_out_last;

    // Native core wires
    wire [255:0] w_key;
    wire [ 95:0] w_nonce;
    wire         w_core_rst_n;
    wire         w_core_start_ready;
    wire [ 31:0] w_core_in_data;
    wire [  2:0] w_core_in_cnt;
    wire         w_core_in_is_aad;
    wire         w_core_in_valid;
    wire         w_core_in_ready;
    wire         w_core_in_last;
    wire [ 31:0] w_core_out_data;
    wire [  2:0] w_core_out_cnt;
    wire         w_core_out_is_tag;
    wire         w_core_out_last;
    wire         w_core_out_valid;
    wire         w_core_out_ready;
    wire         w_core_done;
    wire         w_core_auth_ok;

    integer idx;

    assign w_core_rst_n = i_rst_n && !r_soft_rst;

    assign w_key = {
        r_key[7], r_key[6], r_key[5], r_key[4],
        r_key[3], r_key[2], r_key[1], r_key[0]
    };
    assign w_nonce = {r_nonce[2], r_nonce[1], r_nonce[0]};

    aead_cc20_p1305 u_core (
        .i_clk             (i_clk),
        .i_rst_n           (w_core_rst_n),
        .i_key             (w_key),
        .i_nonce           (w_nonce),
        .i_start           (r_start_req),
        .i_mode            (r_mode),
        .o_start_ready     (w_core_start_ready),
        .i_data            (w_core_in_data),
        .i_data_byte_count (w_core_in_cnt),
        .i_is_aad          (w_core_in_is_aad),
        .i_data_valid      (w_core_in_valid),
        .o_data_ready      (w_core_in_ready),
        .i_data_last       (w_core_in_last),
        .o_data            (w_core_out_data),
        .o_data_byte_count (w_core_out_cnt),
        .o_is_tag          (w_core_out_is_tag),
        .o_data_last       (w_core_out_last),
        .o_data_valid      (w_core_out_valid),
        .i_data_ready      (w_core_out_ready),
        .o_done            (w_core_done),
        .o_auth_ok         (w_core_auth_ok)
    );

    // -------------------------------------------------------------------------
    // AXI4-Lite CSR
    // -------------------------------------------------------------------------
    always @(posedge i_clk) begin
        if (!i_rst_n) begin
            s_axi_awready <= 1'b0;
            s_axi_wready  <= 1'b0;
            s_axi_bvalid  <= 1'b0;
            s_axi_bresp   <= 2'b00;
            s_axi_arready <= 1'b0;
            s_axi_rvalid  <= 1'b0;
            s_axi_rresp   <= 2'b00;
            s_axi_rdata   <= 32'd0;
            r_aw_seen     <= 1'b0;
            r_w_seen      <= 1'b0;
            r_awaddr_q    <= 6'd0;
            r_wdata_q     <= 32'd0;
            r_wstrb_q     <= 4'd0;
            r_mode        <= 1'b1;
            r_start_req   <= 1'b0;
            r_soft_rst    <= 1'b0;
            r_aad_len     <= 32'd0;
            r_pl_len      <= 32'd0;
            for (idx = 0; idx < 8; idx = idx + 1) begin
                r_key[idx] <= 32'd0;
            end
            for (idx = 0; idx < 3; idx = idx + 1) begin
                r_nonce[idx] <= 32'd0;
            end
        end
        else begin
            r_soft_rst <= 1'b0;

            if (r_start_req && w_core_start_ready) begin
                r_start_req <= 1'b0;
            end

            // Write address & data channels (independent VALID/READY)
            s_axi_awready <= !r_aw_seen && !s_axi_bvalid;
            s_axi_wready  <= !r_w_seen  && !s_axi_bvalid;

            if (s_axi_awvalid && s_axi_awready) begin
                r_aw_seen  <= 1'b1;
                r_awaddr_q <= s_axi_awaddr;
            end
            if (s_axi_wvalid && s_axi_wready) begin
                r_w_seen  <= 1'b1;
                r_wdata_q <= s_axi_wdata;
                r_wstrb_q <= s_axi_wstrb;
            end

            if (s_axi_bvalid && s_axi_bready) begin
                s_axi_bvalid <= 1'b0;
            end
            else if (r_aw_seen && r_w_seen && !s_axi_bvalid) begin
                r_aw_seen    <= 1'b0;
                r_w_seen     <= 1'b0;
                s_axi_bvalid <= 1'b1;
                s_axi_bresp  <= 2'b00;

                if (r_wstrb_q == 4'hF) begin
                    case (r_awaddr_q[5:2])
                        4'h0: begin
                            if (r_wdata_q[2]) begin
                                r_soft_rst  <= 1'b1;
                                r_start_req <= 1'b0;
                            end
                            else if (!r_busy) begin
                                r_mode <= r_wdata_q[1];
                                if (r_wdata_q[0]) begin
                                    r_start_req <= 1'b1;
                                end
                            end
                        end
                        4'h2: if (!r_busy) r_aad_len  <= r_wdata_q;
                        4'h3: if (!r_busy) r_pl_len   <= r_wdata_q;
                        4'h4: if (!r_busy) r_key[0]   <= r_wdata_q;
                        4'h5: if (!r_busy) r_key[1]   <= r_wdata_q;
                        4'h6: if (!r_busy) r_key[2]   <= r_wdata_q;
                        4'h7: if (!r_busy) r_key[3]   <= r_wdata_q;
                        4'h8: if (!r_busy) r_key[4]   <= r_wdata_q;
                        4'h9: if (!r_busy) r_key[5]   <= r_wdata_q;
                        4'hA: if (!r_busy) r_key[6]   <= r_wdata_q;
                        4'hB: if (!r_busy) r_key[7]   <= r_wdata_q;
                        4'hC: if (!r_busy) r_nonce[0] <= r_wdata_q;
                        4'hD: if (!r_busy) r_nonce[1] <= r_wdata_q;
                        4'hE: if (!r_busy) r_nonce[2] <= r_wdata_q;
                        default: begin end
                    endcase
                end
            end

            // Read channel
            s_axi_arready <= !s_axi_rvalid;
            if (s_axi_rvalid && s_axi_rready) begin
                s_axi_rvalid <= 1'b0;
            end
            else if (s_axi_arvalid && s_axi_arready) begin
                s_axi_rvalid <= 1'b1;
                s_axi_rresp  <= 2'b00;
                case (s_axi_araddr[5:2])
                    4'h0: s_axi_rdata <= {29'd0, 1'b0, r_mode, r_start_req};
                    4'h1: s_axi_rdata <= {28'd0, r_err_frame, r_auth_ok, r_done, r_busy};
                    4'h2: s_axi_rdata <= r_aad_len;
                    4'h3: s_axi_rdata <= r_pl_len;
                    4'h4: s_axi_rdata <= r_key[0];
                    4'h5: s_axi_rdata <= r_key[1];
                    4'h6: s_axi_rdata <= r_key[2];
                    4'h7: s_axi_rdata <= r_key[3];
                    4'h8: s_axi_rdata <= r_key[4];
                    4'h9: s_axi_rdata <= r_key[5];
                    4'hA: s_axi_rdata <= r_key[6];
                    4'hB: s_axi_rdata <= r_key[7];
                    4'hC: s_axi_rdata <= r_nonce[0];
                    4'hD: s_axi_rdata <= r_nonce[1];
                    4'hE: s_axi_rdata <= r_nonce[2];
                    default: s_axi_rdata <= 32'd0;
                endcase
            end
        end
    end

    // -------------------------------------------------------------------------
    // Input Unpacker (128-bit AXIS -> 32-bit native)
    // -------------------------------------------------------------------------
    wire w_in_empty_aad;
    wire w_in_empty_pl;
    wire w_in_need_beat;
    wire w_in_word_last;
    wire [2:0] w_in_word_bytes;
    wire w_in_accept;

    assign w_in_empty_aad  = (r_in_state == ST_IN_AAD) && (r_aad_rem == 32'd0);
    assign w_in_empty_pl   = (r_in_state == ST_IN_PAYLOAD) && (r_pl_rem == 32'd0);
    assign w_in_need_beat  = (r_in_state != ST_IN_IDLE) && !w_in_empty_aad && !w_in_empty_pl;

    assign w_in_word_bytes = (r_in_state == ST_IN_AAD)     ? ((r_aad_rem >= 32'd4) ? 3'd4 : r_aad_rem[2:0]) :
                             (r_in_state == ST_IN_PAYLOAD) ? ((r_pl_rem  >= 32'd4) ? 3'd4 : r_pl_rem[2:0])  :
                             (r_in_state == ST_IN_TAG)     ? ((r_tag_rem >=  5'd4) ? 3'd4 : r_tag_rem[2:0]) : 3'd0;

    assign w_in_word_last  = (r_in_state == ST_IN_AAD)     ? (r_aad_rem <= 32'd4) :
                             (r_in_state == ST_IN_PAYLOAD) ? (r_pl_rem  <= 32'd4) :
                             (r_in_state == ST_IN_TAG)     ? (r_tag_rem <=  5'd4) : 1'b0;

    assign w_core_in_data   = (w_in_empty_aad || w_in_empty_pl) ? 32'd0 : r_in_beat[r_in_idx * 32 +: 32];
    assign w_core_in_cnt    = (w_in_empty_aad || w_in_empty_pl) ? 3'd0  : w_in_word_bytes;
    assign w_core_in_is_aad = (r_in_state == ST_IN_AAD);
    assign w_core_in_last   = (w_in_empty_aad || w_in_empty_pl) ? 1'b1  : w_in_word_last;
    assign w_core_in_valid  = (r_in_state != ST_IN_IDLE) && (!w_in_need_beat || r_in_valid);
    assign w_in_accept      = w_core_in_valid && w_core_in_ready;

    wire w_beat_done;
    assign w_beat_done = w_in_accept && w_in_need_beat &&
                         ((r_in_idx == 2'd3) || (w_in_word_last && (r_in_state == ST_IN_PAYLOAD ? r_mode : (r_in_state == ST_IN_TAG))));

    assign s_axis_tready = !r_in_valid || w_beat_done;

    always @(posedge i_clk) begin
        if (!w_core_rst_n) begin
            r_busy      <= 1'b0;
            r_done      <= 1'b0;
            r_auth_ok   <= 1'b0;
            r_err_frame <= 1'b0;
            r_in_state  <= ST_IN_IDLE;
            r_aad_rem   <= 32'd0;
            r_pl_rem    <= 32'd0;
            r_tag_rem   <= 5'd0;
            r_in_beat   <= 128'd0;
            r_in_keep   <= 16'd0;
            r_in_idx    <= 2'd0;
            r_in_valid  <= 1'b0;
            r_in_last   <= 1'b0;
        end
        else begin
            if (r_start_req && w_core_start_ready) begin
                r_busy      <= 1'b1;
                r_done      <= 1'b0;
                r_auth_ok   <= 1'b0;
                r_err_frame <= 1'b0;
                r_in_state  <= ST_IN_AAD;
                r_aad_rem   <= r_aad_len;
                r_pl_rem    <= r_pl_len;
                r_tag_rem   <= 5'd16;
                r_in_valid  <= 1'b0;
                r_in_idx    <= 2'd0;
            end

            if (w_core_done) begin
                r_busy    <= 1'b0;
                r_done    <= 1'b1;
                r_auth_ok <= w_core_auth_ok;
            end

            if (s_axis_tvalid && s_axis_tready) begin
                r_in_beat  <= s_axis_tdata;
                r_in_keep  <= s_axis_tkeep;
                r_in_last  <= s_axis_tlast;
                r_in_idx   <= 2'd0;
                r_in_valid <= 1'b1;
            end
            else if (w_in_accept && w_in_need_beat) begin
                if (w_beat_done) begin
                    r_in_valid <= 1'b0;
                    r_in_idx   <= 2'd0;
                end
                else begin
                    r_in_idx <= r_in_idx + 2'd1;
                end
            end

            if (w_in_accept) begin
                case (r_in_state)
                    ST_IN_AAD: begin
                        if (w_in_empty_aad || w_in_word_last) begin
                            r_aad_rem  <= 32'd0;
                            r_in_state <= ST_IN_PAYLOAD;
                        end
                        else begin
                            r_aad_rem <= r_aad_rem - 32'd4;
                        end
                    end
                    ST_IN_PAYLOAD: begin
                        if (w_in_empty_pl || w_in_word_last) begin
                            r_pl_rem   <= 32'd0;
                            r_in_state <= r_mode ? ST_IN_IDLE : ST_IN_TAG;
                        end
                        else begin
                            r_pl_rem <= r_pl_rem - 32'd4;
                        end
                    end
                    ST_IN_TAG: begin
                        if (w_in_word_last) begin
                            r_tag_rem  <= 5'd0;
                            r_in_state <= ST_IN_IDLE;
                        end
                        else begin
                            r_tag_rem <= r_tag_rem - 5'd4;
                        end
                    end
                    default: r_in_state <= ST_IN_IDLE;
                endcase
            end
        end
    end

    // -------------------------------------------------------------------------
    // Output Packer (32-bit native -> 128-bit AXIS)
    // -------------------------------------------------------------------------
    wire w_out_pkt_last;
    wire w_out_accept;
    wire [3:0] w_out_lane_keep;

    assign w_out_pkt_last  = w_core_out_last && (r_mode ? w_core_out_is_tag : !w_core_out_is_tag);
    assign w_core_out_ready = !r_out_full || m_axis_tready;
    assign w_out_accept     = w_core_out_valid && w_core_out_ready;
    assign w_out_lane_keep  = (w_core_out_cnt == 3'd4) ? 4'hF :
                              (w_core_out_cnt == 3'd3) ? 4'h7 :
                              (w_core_out_cnt == 3'd2) ? 4'h3 :
                              (w_core_out_cnt == 3'd1) ? 4'h1 : 4'h0;

    assign m_axis_tdata  = r_out_beat;
    assign m_axis_tkeep  = r_out_keep;
    assign m_axis_tvalid = r_out_full;
    assign m_axis_tlast  = r_out_last;

    always @(posedge i_clk) begin
        if (!w_core_rst_n) begin
            r_out_beat <= 128'd0;
            r_out_keep <= 16'd0;
            r_out_idx  <= 2'd0;
            r_out_full <= 1'b0;
            r_out_last <= 1'b0;
        end
        else begin
            if (m_axis_tvalid && m_axis_tready && !w_out_accept) begin
                r_out_full <= 1'b0;
                r_out_last <= 1'b0;
            end

            if (w_out_accept) begin
                if (r_out_idx == 2'd0) begin
                    r_out_beat <= {96'd0, w_core_out_data};
                    r_out_keep <= {12'd0, w_out_lane_keep};
                end
                else begin
                    r_out_beat[r_out_idx * 32 +: 32] <= w_core_out_data;
                    r_out_keep[r_out_idx * 4  +:  4] <= w_out_lane_keep;
                end

                if (r_out_idx == 2'd3 || w_out_pkt_last) begin
                    r_out_full <= 1'b1;
                    r_out_last <= w_out_pkt_last;
                    r_out_idx  <= 2'd0;
                end
                else begin
                    r_out_full <= 1'b0;
                    r_out_idx  <= r_out_idx + 2'd1;
                end
            end
        end
    end

endmodule

`default_nettype wire
