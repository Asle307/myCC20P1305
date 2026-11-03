`default_nettype none

// Single-ID AXI4 INCR writer. A whole burst is buffered before AW is issued,
// preventing an accepted write address from waiting on the AEAD producer.
module axi4_full_write #(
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

    input  wire [31:0]                 i_data,
    input  wire                        i_data_valid,
    output wire                        o_data_ready,

    output reg  [2:0]                  o_error,
    output wire                        o_busy,
    output reg                         o_done,
    output reg                         o_fatal,

    output wire [C_AXI_ADDR_WIDTH-1:0]  m_axi_awaddr,
    output wire [C_AXI_ID_WIDTH-1:0]    m_axi_awid,
    output wire [7:0]                  m_axi_awlen,
    output wire [2:0]                  m_axi_awsize,
    output wire [1:0]                  m_axi_awburst,
    output wire [3:0]                  m_axi_awcache,
    output wire [2:0]                  m_axi_awprot,
    output wire                        m_axi_awlock,
    output wire                        m_axi_awvalid,
    input  wire                        m_axi_awready,

    output wire [31:0]                 m_axi_wdata,
    output wire [3:0]                  m_axi_wstrb,
    output wire                        m_axi_wlast,
    output wire                        m_axi_wvalid,
    input  wire                        m_axi_wready,

    input  wire [C_AXI_ID_WIDTH-1:0]    m_axi_bid,
    input  wire [1:0]                  m_axi_bresp,
    input  wire                        m_axi_bvalid,
    output wire                        m_axi_bready
);

    localparam [2:0] ST_IDLE    = 3'd0;
    localparam [2:0] ST_PREP    = 3'd1;
    localparam [2:0] ST_COLLECT = 3'd2;
    localparam [2:0] ST_AW      = 3'd3;
    localparam [2:0] ST_W       = 3'd4;
    localparam [2:0] ST_B       = 3'd5;
    localparam [2:0] ST_FINISH  = 3'd6;
    localparam [2:0] ST_FATAL   = 3'd7;

    // Local error values: 1 response, 2 protocol, 3 aborted, 4 request.
    reg [2:0] r_state;
    reg [C_AXI_ADDR_WIDTH-1:0] r_addr;
    reg [31:0] r_bytes_left;
    reg [4:0] r_burst_words, r_collect_index, r_send_index;
    reg [31:0] r_data [0:15];
    reg [3:0] r_strobes [0:15];
    reg        r_cancel;

    wire [32:0] w_rounded_bytes, w_remaining_words;
    wire [C_AXI_ADDR_WIDTH:0] w_request_end;
    wire [10:0] w_boundary_words;
    reg [4:0] w_next_burst;
    reg [3:0] w_next_strobes;

    assign w_rounded_bytes = ({1'b0, i_request_bytes} + 33'd3) & ~33'd3;
    assign w_request_end = {1'b0, i_request_addr} +
                           {{(C_AXI_ADDR_WIDTH-32){1'b0}}, w_rounded_bytes};
    assign w_remaining_words = ({1'b0, r_bytes_left} + 33'd3) >> 2;
    assign w_boundary_words = 11'd1024 - {1'b0, r_addr[11:2]};

    always @(*) begin
        w_next_burst = 5'd16;
        if (w_remaining_words < 33'd16) begin
            w_next_burst = w_remaining_words[4:0];
        end
        if (w_boundary_words < {6'd0, w_next_burst}) begin
            w_next_burst = w_boundary_words[4:0];
        end

        case (r_bytes_left)
            32'd1: w_next_strobes = 4'b0001;
            32'd2: w_next_strobes = 4'b0011;
            32'd3: w_next_strobes = 4'b0111;
            default: w_next_strobes = 4'b1111;
        endcase
    end

    assign o_request_ready = i_rst_n && (r_state == ST_IDLE) && !i_abort;
    assign o_busy = (r_state != ST_IDLE);
    // Once cancellation is latched, drain any FIFO word offered by the
    // session owner. No drained word can create a new AXI write request.
    assign o_data_ready = i_rst_n && (r_cancel ||
                          (r_state == ST_COLLECT && !i_abort));

    assign m_axi_awaddr  = r_addr;
    assign m_axi_awid    = {C_AXI_ID_WIDTH{1'b0}};
    assign m_axi_awlen   = {3'd0, r_burst_words} - 8'd1;
    assign m_axi_awsize  = 3'd2;
    assign m_axi_awburst = 2'b01;
    assign m_axi_awcache = C_AXI_CACHE;
    assign m_axi_awprot  = C_AXI_PROT;
    assign m_axi_awlock  = 1'b0;
    assign m_axi_awvalid = i_rst_n && (r_state == ST_AW);

    assign m_axi_wdata  = r_data[r_send_index[3:0]];
    assign m_axi_wstrb  = r_strobes[r_send_index[3:0]];
    assign m_axi_wlast  = (r_send_index + 1'b1 == r_burst_words);
    assign m_axi_wvalid = i_rst_n && (r_state == ST_W);
    assign m_axi_bready = i_rst_n && (r_state == ST_B);

    always @(posedge i_clk) begin
        if (!i_rst_n) begin
            r_state <= ST_IDLE;
            r_addr <= 0;
            r_bytes_left <= 0;
            r_burst_words <= 0;
            r_collect_index <= 0;
            r_send_index <= 0;
            r_cancel <= 1'b0;
            o_error <= 0;
            o_done <= 1'b0;
            o_fatal <= 1'b0;
        end
        else begin
            o_done <= 1'b0;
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
                            r_bytes_left <= i_request_bytes;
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
                        r_collect_index <= 0;
                        r_state <= ST_COLLECT;
                    end
                end
                ST_COLLECT: begin
                    if (r_cancel || i_abort) begin
                        r_state <= ST_FINISH;
                    end
                    else if (i_data_valid && o_data_ready) begin
                        r_data[r_collect_index[3:0]] <= i_data;
                        r_strobes[r_collect_index[3:0]] <= w_next_strobes;
                        if (r_bytes_left > 4) begin
                            r_bytes_left <= r_bytes_left - 4;
                        end
                        else begin
                            r_bytes_left <= 0;
                        end
                        if (r_collect_index + 1'b1 == r_burst_words) begin
                            r_send_index <= 0;
                            r_state <= ST_AW;
                        end
                        else begin
                            r_collect_index <= r_collect_index + 1'b1;
                        end
                    end
                end
                ST_AW: begin
                    // Once AWVALID is raised, abort cannot withdraw it.
                    if (m_axi_awready) begin
                        r_state <= ST_W;
                    end
                end
                ST_W: begin
                    if (m_axi_wready) begin
                        r_addr <= r_addr + 4;
                        if (m_axi_wlast) begin
                            r_state <= ST_B;
                        end
                        else begin
                            r_send_index <= r_send_index + 1'b1;
                        end
                    end
                end
                ST_B: begin
                    if (m_axi_bvalid) begin
                        if (m_axi_bid != {C_AXI_ID_WIDTH{1'b0}}) begin
                            // A mismatched BID cannot prove that our write has
                            // completed; quarantine until coordinated recovery.
                            o_error <= 3'd2;
                            o_fatal <= 1'b1;
                            r_state <= ST_FATAL;
                        end
                        else if (m_axi_bresp != 2'b00) begin
                            if (o_error == 0) begin
                                o_error <= 3'd1;
                            end
                            r_state <= ST_FINISH;
                        end
                        else if (r_cancel || i_abort || r_bytes_left == 0) begin
                            r_state <= ST_FINISH;
                        end
                        else begin
                            r_state <= ST_PREP;
                        end
                    end
                end
                ST_FINISH: begin
                    o_done <= 1'b1;
                    r_state <= ST_IDLE;
                end
                ST_FATAL: begin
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
