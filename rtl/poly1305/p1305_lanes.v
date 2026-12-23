`default_nettype none
`timescale 1ns/1ps
module p1305_lanes (
    input  wire         i_clk,
    input  wire         i_rst_n,

    input  wire [129:0] i_fold_result,
    input  wire [127:0] i_block,

    input  wire         i_init,
    input  wire         i_preload,
    input  wire         i_accept,
    input  wire         i_merge,

    output wire [129:0] o_current
);
    reg         r_sel;
    reg [  8:0] r_accept_pipe;
    reg         r_wr_sel;
    reg [129:0] r_lane0;
    reg [129:0] r_lane1;

    // Ghi lại ở chu kỳ 9, sớm hơn lần đọc lại cùng nhánh ở chu kỳ 10.
    assign o_current = r_sel ? r_lane1 : r_lane0;

    always @(posedge i_clk) begin
        if (!i_rst_n || i_init) begin
            r_accept_pipe <= 9'd0;
            r_wr_sel      <= 1'b0;
            r_sel         <= 1'b0;
            r_lane0       <= 130'd0;
            r_lane1       <= 130'd0;
        end
        else begin
            r_accept_pipe <= {r_accept_pipe[7:0], i_accept};

            if (i_preload || i_accept || i_merge) begin
                r_sel <= !r_sel;
            end

            if (i_preload) begin
                if (!r_sel) begin
                    r_lane0 <= {2'b01, i_block};
                end
                else begin
                    r_lane1 <= {2'b01, i_block};
                end
            end
            else if (r_accept_pipe[8]) begin
                // Nạp trước hai khối. Kết quả ghi về theo thứ tự từ nhánh 0.
                r_wr_sel <= !r_wr_sel;
                if (!r_wr_sel) begin
                    r_lane0 <= i_fold_result;
                end
                else begin
                    r_lane1 <= i_fold_result;
                end
            end
        end
    end
endmodule
`default_nettype wire
