`default_nettype none
`timescale 1ns/1ps
module p1305_control (
    input  wire       i_clk,
    input  wire       i_rst_n,

    input  wire       i_init,
    input  wire       i_valid,
    input  wire       i_last,
    input  wire       i_done,
    input  wire       i_finish_done,

    output wire [4:0] o_wr_addr,
    output wire       o_wr_en,
    output wire       o_load_r2_en,

    output wire       o_ready,
    output wire       o_square,
    output wire       o_preload,
    output wire       o_accept,
    output wire       o_merge,
    output wire       o_finish
);
    localparam [3:0] ST_IDLE        = 4'd0;
    localparam [3:0] ST_WRITE_R     = 4'd1;
    localparam [3:0] ST_WAIT_SQUARE = 4'd2;
    localparam [3:0] ST_WRITE_R2    = 4'd3;
    localparam [3:0] ST_DATA        = 4'd4;
    localparam [3:0] ST_MERGE       = 4'd5;
    localparam [3:0] ST_FINISH      = 4'd6;
    localparam [3:0] ST_WAIT_FINISH = 4'd7;
    localparam [3:0] ST_COMPLETE    = 4'd8;

    reg [3:0] r_state;
    reg [3:0] r_addr;
    reg [2:0] r_cooldown;
    reg [1:0] r_preload_cnt;
    reg       r_preload_last;

    // Trong lúc ghi bảng KCM, nạp thẳng hai khối đầu vào hai nhánh còn bằng 0.
    // Không cần thực hiện phép nhân 0 × r² rồi cộng khối đầu.
    wire w_preload_state = (r_state == ST_WRITE_R) || (r_state == ST_WAIT_SQUARE) ||
                           (r_state == ST_WRITE_R2) || (r_state == ST_DATA);
    wire w_can_preload   = w_preload_state && (r_preload_cnt != 2'd2) &&
                           !r_preload_last && !i_init;
    wire w_can_accept    = (r_state == ST_DATA) && (r_preload_cnt == 2'd2) &&
                           !r_preload_last && (r_cooldown == 3'd0) && !i_init;

    assign o_ready        = (w_can_preload || w_can_accept || (r_state == ST_COMPLETE)) && !i_init;
    assign o_preload      = w_can_preload && i_valid;
    assign o_accept       = w_can_accept && i_valid;
    assign o_load_r2_en   = (r_state == ST_WAIT_SQUARE) && i_done && !i_init;
    assign o_wr_en        = ((r_state == ST_WRITE_R) || (r_state == ST_WRITE_R2)) && !i_init;
    assign o_wr_addr      = {(r_state == ST_WRITE_R2), r_addr};
    // Khởi động bình phương khi ghi bội cuối của r, tra bảng từ chu kỳ sau.
    assign o_square       = (r_state == ST_WRITE_R) && (r_addr == 4'd15) && !i_init;
    // Khởi động B_last × r sau A × r² đúng năm chu kỳ để kết quả A × r²
    // đến đúng lúc bước kết gói chốt r_addend_p.
    assign o_merge        = (r_state == ST_MERGE) && (r_cooldown == 3'd0) && !i_init;
    assign o_finish       = (r_state == ST_FINISH) && (r_cooldown == 3'd0) && !i_init;

    always @(posedge i_clk) begin
        if (!i_rst_n) begin
            r_state        <= ST_IDLE;
            r_addr         <= 4'd0;
            r_cooldown     <= 3'd0;
            r_preload_cnt  <= 2'd0;
            r_preload_last <= 1'b0;
        end
        else if (i_init) begin
            r_state        <= ST_WRITE_R;
            r_addr         <= 4'd0;
            r_cooldown     <= 3'd0;
            r_preload_cnt  <= 2'd0;
            r_preload_last <= 1'b0;
        end
        else begin
            if (r_cooldown != 3'd0) begin
                r_cooldown <= r_cooldown - 3'd1;
            end

            if (o_preload) begin
                r_preload_cnt <= r_preload_cnt + 2'd1;
                if (i_last) begin
                    r_preload_last <= 1'b1;
                end
            end

            case (r_state)
                ST_IDLE: begin
                    r_state <= ST_IDLE;
                end
                ST_WRITE_R: begin
                    if (r_addr == 4'd15) begin
                        r_addr  <= 4'd0;
                        r_state <= ST_WAIT_SQUARE;
                    end
                    else begin
                        r_addr <= r_addr + 4'd1;
                    end
                end
                ST_WAIT_SQUARE: begin
                    if (i_done) begin
                        r_addr  <= 4'd0;
                        r_state <= ST_WRITE_R2;
                    end
                end
                ST_WRITE_R2: begin
                    if (r_addr == 4'd15) begin
                        r_addr  <= 4'd0;
                        r_state <= (r_preload_last || (o_preload && i_last)) ? ST_MERGE : ST_DATA;
                    end
                    else begin
                        r_addr <= r_addr + 4'd1;
                    end
                end
                ST_DATA: begin
                    if (o_preload && i_last) begin
                        r_state <= ST_MERGE;
                    end
                    else if (o_accept) begin
                        r_cooldown <= 3'd4;
                        if (i_last) begin
                            r_state <= ST_MERGE;
                        end
                    end
                end
                ST_MERGE: begin
                    if (r_cooldown == 3'd0) begin
                        r_cooldown <= 3'd4;
                        r_state    <= ST_FINISH;
                    end
                end
                ST_FINISH: begin
                    if (r_cooldown == 3'd0) begin
                        r_state <= ST_WAIT_FINISH;
                    end
                end
                ST_WAIT_FINISH: begin
                    if (i_finish_done) begin
                        r_state <= ST_COMPLETE;
                    end
                end
                ST_COMPLETE: begin
                    r_state <= ST_COMPLETE;
                end
                default: begin
                    r_state <= ST_IDLE;
                end
            endcase
        end
    end
endmodule
`default_nettype wire
