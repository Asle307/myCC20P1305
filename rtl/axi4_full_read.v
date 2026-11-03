`default_nettype none

// Single-ID AXI4 INCR reader. Backpressure is permitted on R; a protocol
// violation quarantines the engine because transaction quiescence is unknown.
module axi4_full_read #(
    parameter integer C_AXI_ID_WIDTH = 6,
    parameter integer C_AXI_ADDR_WIDTH = 40,
    parameter [3:0] C_AXI_CACHE = 4'b0010,
    parameter [2:0] C_AXI_PROT = 3'b010
) (
    input  wire                        i_clk,
    input  wire                        i_rst_n,
    input  wire                        i_clear_error,

    input  wire [C_AXI_ADDR_WIDTH-1:0]  i_request_addr,
    input  wire [31:0]                 i_request_bytes,
    input  wire                        i_request_valid,
    output wire                        o_request_ready,
    input  wire                        i_abort,

    output wire [31:0]                 o_data,
    output wire                        o_data_valid,
    input  wire                        i_data_ready,

    output reg  [2:0]                  o_error,
    output wire                        o_busy,
    output reg                         o_done,
    output reg                         o_fatal,

    output wire [C_AXI_ADDR_WIDTH-1:0]  m_axi_araddr,
    output wire [C_AXI_ID_WIDTH-1:0]    m_axi_arid,
    output wire [7:0]                  m_axi_arlen,
    output wire [2:0]                  m_axi_arsize,
    output wire [1:0]                  m_axi_arburst,
    output wire [3:0]                  m_axi_arcache,
    output wire [2:0]                  m_axi_arprot,
    output wire                        m_axi_arlock,
    output wire                        m_axi_arvalid,
    input  wire                        m_axi_arready,

    input  wire [31:0]                 m_axi_rdata,
    input  wire [C_AXI_ID_WIDTH-1:0]    m_axi_rid,
    input  wire [1:0]                  m_axi_rresp,
    input  wire                        m_axi_rlast,
    input  wire                        m_axi_rvalid,
    output wire                        m_axi_rready
);

    localparam [2:0] ST_IDLE   = 3'd0;
    localparam [2:0] ST_PREP   = 3'd1;
    localparam [2:0] ST_AR     = 3'd2;
    localparam [2:0] ST_R      = 3'd3;
    localparam [2:0] ST_FINISH = 3'd4;
    localparam [2:0] ST_FATAL  = 3'd5;

    // Local error values: 1 response, 2 protocol, 3 aborted, 4 request.
    reg [2:0] r_state;
    reg [C_AXI_ADDR_WIDTH-1:0] r_addr;
    reg [31:0] r_words_left;
    reg [4:0] r_burst_words, r_beats_left;
    reg [31:0] r_word;
    reg        r_word_valid, r_cancel;

    wire [32:0] w_rounded_bytes;
    wire [C_AXI_ADDR_WIDTH:0] w_request_end;
    wire [10:0] w_boundary_words;
    reg  [4:0]  w_next_burst;
    wire        w_r_transfer, w_protocol_error, w_response_error;

    assign w_rounded_bytes = ({1'b0, i_request_bytes} + 33'd3) & ~33'd3;
    assign w_request_end = {1'b0, i_request_addr} +
                           {{(C_AXI_ADDR_WIDTH-32){1'b0}}, w_rounded_bytes};
    assign w_boundary_words = 11'd1024 - {1'b0, r_addr[11:2]};

    always @(*) begin
        w_next_burst = 5'd16;
        if (r_words_left < 32'd16) begin
            w_next_burst = r_words_left[4:0];
        end
        if (w_boundary_words < {6'd0, w_next_burst}) begin
            w_next_burst = w_boundary_words[4:0];
        end
    end

    assign o_request_ready = i_rst_n && (r_state == ST_IDLE) && !i_abort;
    assign o_busy = (r_state != ST_IDLE);
    assign o_data = r_word;
    assign o_data_valid = r_word_valid;

    assign m_axi_araddr  = r_addr;
    assign m_axi_arid    = {C_AXI_ID_WIDTH{1'b0}};
    assign m_axi_arlen   = {3'd0, r_burst_words} - 8'd1;
    assign m_axi_arsize  = 3'd2;
    assign m_axi_arburst = 2'b01;
    assign m_axi_arcache = C_AXI_CACHE;
    assign m_axi_arprot  = C_AXI_PROT;
    assign m_axi_arlock  = 1'b0;
    assign m_axi_arvalid = i_rst_n && (r_state == ST_AR);
    assign m_axi_rready = i_rst_n && (r_state == ST_R) &&
                          (r_cancel || i_abort || (o_error != 0) ||
                           !r_word_valid || i_data_ready);
    assign w_r_transfer = m_axi_rvalid && m_axi_rready;
    assign w_protocol_error = (m_axi_rid != {C_AXI_ID_WIDTH{1'b0}}) ||
                              (m_axi_rlast != (r_beats_left == 5'd1));
    assign w_response_error = (m_axi_rresp != 2'b00);

    always @(posedge i_clk) begin
        if (!i_rst_n) begin
            r_state <= ST_IDLE;
            r_addr <= 0;
            r_words_left <= 0;
            r_burst_words <= 0;
            r_beats_left <= 0;
            r_word <= 0;
            r_word_valid <= 1'b0;
            r_cancel <= 1'b0;
            o_error <= 0;
            o_done <= 1'b0;
            o_fatal <= 1'b0;
        end
        else begin
            o_done <= 1'b0;
            if (r_word_valid && i_data_ready) begin
                r_word_valid <= 1'b0;
            end
            if (i_clear_error && r_state == ST_IDLE) begin
                o_error <= 0;
            end
            if (i_abort && r_state != ST_IDLE && r_state != ST_FATAL) begin
                r_cancel <= 1'b1;
                if (o_error == 0) begin
                    o_error <= 3'd3;
                end
            end

            case (r_state)
                ST_IDLE: begin
                    if (i_request_valid && o_request_ready) begin
                        r_cancel <= 1'b0;
                        o_error <= 0;
                        o_fatal <= 1'b0;
                        if ((i_request_bytes > 32'h01000000) ||
                            (i_request_addr[1:0] != 0) ||
                            (w_request_end > {1'b1, {C_AXI_ADDR_WIDTH{1'b0}}})) begin
                            o_error <= 3'd4;
                            r_state <= ST_FINISH;
                        end
                        else if (i_request_bytes == 0) begin
                            r_state <= ST_FINISH;
                        end
                        else begin
                            r_addr <= i_request_addr;
                            r_words_left <= {1'b0, w_rounded_bytes[32:2]};
                            r_state <= ST_PREP;
                        end
                    end
                end
                ST_PREP: begin
                    if (r_cancel || i_abort) begin
                        r_state <= ST_FINISH;
                    end
                    else begin
                        r_burst_words <= w_next_burst;
                        r_beats_left <= w_next_burst;
                        r_state <= ST_AR;
                    end
                end
                ST_AR: begin
                    // ARVALID and its attributes stay asserted through stalls,
                    // even if an abort arrives before the AR handshake.
                    if (m_axi_arready) begin
                        r_state <= ST_R;
                    end
                end
                ST_R: begin
                    if (w_r_transfer) begin
                        r_addr <= r_addr + 4;
                        r_words_left <= r_words_left - 1'b1;
                        r_beats_left <= r_beats_left - 1'b1;
                        if (w_protocol_error) begin
                            o_error <= 3'd2;
                            o_fatal <= 1'b1;
                            r_cancel <= 1'b1;
                        end
                        else if (w_response_error) begin
                            if (o_error == 0) begin
                                o_error <= 3'd1;
                            end
                            r_cancel <= 1'b1;
                        end
                        else if (!r_cancel && !i_abort && o_error == 0) begin
                            r_word <= m_axi_rdata;
                            r_word_valid <= 1'b1;
                        end

                        if (r_beats_left == 5'd1) begin
                            if (o_fatal || w_protocol_error) begin
                                r_state <= ST_FATAL;
                            end
                            else if (r_cancel || i_abort || o_error != 0 || w_response_error ||
                                     r_words_left == 32'd1) begin
                                r_state <= ST_FINISH;
                            end
                            else begin
                                r_state <= ST_PREP;
                            end
                        end
                    end
                end
                ST_FINISH: begin
                    if (!r_word_valid || i_data_ready) begin
                        o_done <= 1'b1;
                        r_state <= ST_IDLE;
                    end
                end
                ST_FATAL: begin
                    // A peer broke AXI framing/ID; only coordinated fabric
                    // recovery may guarantee that DDR can no longer be touched.
                    r_state <= ST_FATAL;
                end
                default: begin
                    r_state <= ST_FATAL;
                    o_fatal <= 1'b1;
                    o_error <= 3'd2;
                end
            endcase
        end
    end
endmodule

`default_nettype wire
