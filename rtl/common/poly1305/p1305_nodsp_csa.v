`default_nettype none

//------------------------------------------------------------------------------
// File name   : p1305_nodsp_csa.v
// Author      : Asle307
// Project     : myCC20P1305
// Description : Carry-save adders for the no-DSP Poly1305 tree: 6-to-2 and
//               3-to-2 compressors.
//------------------------------------------------------------------------------

(* use_dsp = "no", multstyle = "logic" *)
module p1305_nodsp_csa6to2 (
    input  wire [131:0] i_u0,
    input  wire [131:0] i_u1,
    input  wire [129:0] i_u2,
    input  wire [129:0] i_u3,
    input  wire [129:0] i_u4,
    input  wire [129:0] i_u5,

    output wire [131:0] o_v0,
    output wire [131:0] o_v1
);

    localparam LP_COLS   = 132;
    localparam LP_STAGES = 5;
    localparam LP_SLOTS  = 11;

    localparam [29:0] LP_SHIFTS = {5'd15, 5'd10, 5'd5, 5'd0, 5'd20, 5'd20};

    wire [131:0] w_u [0:5];
    wire [131:0] w_rows [0:17];
    wire [LP_SLOTS-1:0] w_col [0:(LP_STAGES + 1) * LP_COLS - 1];

    function [17:0] f_live;
        input integer col;
        integer i, shift, wrap;
        begin
            for (i = 0; i < 6; i = i + 1) begin
                shift = {27'd0, LP_SHIFTS[i * 5 +: 5]};
                wrap  = shift + ((i < 2) ? 2 : 0);
                f_live[3 * i]     = col >= shift && col < 130;
                f_live[3 * i + 1] = col < wrap;
                f_live[3 * i + 2] = col >= 2 && col < wrap + 2 && wrap != 0;
            end
        end
    endfunction

    function integer f_count;
        input [17:0] live;
        integer i;
        begin
            f_count = 0;
            for (i = 0; i < 18; i = i + 1) begin
                if (live[i]) begin
                    f_count = f_count + 1;
                end
            end
        end
    endfunction

    function [(LP_STAGES + 1) * LP_COLS * 8 - 1:0] f_plan;
        input unused;
        integer stage, col, idx, height, excess, fa, ha, carry, target;
        begin
            f_plan = 0;
            for (col = 0; col < LP_COLS; col = col + 1) begin
                height = f_count(f_live(col));
                f_plan[col * 8 +: 4] = height[3:0];
            end
            for (stage = 1; stage <= LP_STAGES; stage = stage + 1) begin
                case (stage)
                    1: target = 9;
                    2: target = 6;
                    3: target = 4;
                    4: target = 3;
                    default: target = 2;
                endcase
                carry = 0;
                for (col = 0; col < LP_COLS; col = col + 1) begin
                    idx    = (stage * LP_COLS + col) * 8;
                    height = {28'd0, f_plan[idx - LP_COLS * 8 +: 4]};
                    excess = height + carry - target;
                    fa     = excess > 0 ? excess / 2 : 0;
                    ha     = excess > 0 ? excess % 2 : 0;
                    height = height + carry - 2 * fa - ha;
                    f_plan[idx +: 8] = {ha[0], fa[2:0], height[3:0]};
                    carry = fa + ha;
                end
            end
        end
    endfunction

    localparam [(LP_STAGES + 1) * LP_COLS * 8 - 1:0] LP_PLAN = f_plan(1'b0);

    assign w_u[0] = i_u0;
    assign w_u[1] = i_u1;
    assign w_u[2] = {2'b00, i_u2};
    assign w_u[3] = {2'b00, i_u3};
    assign w_u[4] = {2'b00, i_u4};
    assign w_u[5] = {2'b00, i_u5};

    genvar i, j, k;
    generate
        for (i = 0; i < 6; i = i + 1) begin : g_align
            localparam LP_SHIFT = LP_SHIFTS[i * 5 +: 5];
            localparam LP_HI    = (i < 2) ? 131 : 129;
            localparam LP_WRAP  = LP_SHIFT + LP_HI - 129;

            wire [131:0] w_high;
            wire [129:0] w_low;

            assign w_low = w_u[i][129:0] << LP_SHIFT;

            assign w_rows[3 * i]     = {2'b00, w_low};
            assign w_rows[3 * i + 1] = w_high;
            assign w_rows[3 * i + 2] = w_high << 2;

            if (LP_WRAP == 0) begin : g_no_wrap
                assign w_high = 132'd0;
            end
            else begin : g_wrap
                assign w_high = {{(132-LP_WRAP){1'b0}}, w_u[i][LP_HI:130-LP_SHIFT]};
            end
        end

        for (j = 0; j < LP_COLS; j = j + 1) begin : g_input
            localparam [17:0] LP_LIVE = f_live(j);
            for (k = 0; k < 18; k = k + 1) begin : g_pack
                if (LP_LIVE[k]) begin : g_live
                    localparam LP_SLOT = f_count(LP_LIVE & ((18'd1 << k) - 18'd1));
                    assign w_col[j][LP_SLOT] = w_rows[k][j];
                end
            end
            for (k = f_count(LP_LIVE); k < LP_SLOTS; k = k + 1) begin : g_zero
                assign w_col[j][k] = 1'b0;
            end
        end

        for (i = 1; i <= LP_STAGES; i = i + 1) begin : g_stage
            for (j = 0; j < LP_COLS; j = j + 1) begin : g_column
                localparam LP_CUR  = i * LP_COLS + j;
                localparam LP_PREV = LP_CUR - LP_COLS;
                localparam LP_FA   = LP_PLAN[LP_CUR * 8 + 4 +: 3];
                localparam LP_HA   = LP_PLAN[LP_CUR * 8 + 7];
                localparam LP_USED = 3 * LP_FA + 2 * LP_HA;
                localparam LP_OLD  = LP_PLAN[LP_PREV * 8 +: 4];
                localparam LP_NEW  = LP_PLAN[LP_CUR * 8 +: 4];

                for (k = 0; k < LP_FA + LP_HA; k = k + 1) begin : g_add
                    localparam LP_NEXT = (LP_CUR + 1) * 8;
                    localparam LP_BASE = LP_PLAN[LP_NEXT - LP_COLS * 8 +: 4]
                                       - 2 * LP_PLAN[LP_NEXT + 4 +: 3] - LP_PLAN[LP_NEXT + 7];

                    wire w_a;
                    wire w_b;
                    wire w_c;

                    assign w_a = w_col[LP_PREV][3 * k];
                    assign w_b = w_col[LP_PREV][3 * k + 1];
                    if (k < LP_FA) begin : g_full
                        assign w_c = w_col[LP_PREV][3 * k + 2];
                    end
                    else begin : g_half
                        assign w_c = 1'b0;
                    end

                    assign w_col[LP_CUR][k]               = w_a ^ w_b ^ w_c;
                    assign w_col[LP_CUR + 1][LP_BASE + k] = (w_a & w_b) | (w_a & w_c) | (w_b & w_c);
                end
                for (k = 0; k < LP_OLD - LP_USED; k = k + 1) begin : g_pass
                    assign w_col[LP_CUR][LP_FA + LP_HA + k] = w_col[LP_PREV][LP_USED + k];
                end
                for (k = LP_NEW; k < LP_SLOTS; k = k + 1) begin : g_zero
                    assign w_col[LP_CUR][k] = 1'b0;
                end
            end
        end

        for (j = 0; j < LP_COLS; j = j + 1) begin : g_output
            assign o_v0[j] = w_col[LP_STAGES * LP_COLS + j][0];
            assign o_v1[j] = w_col[LP_STAGES * LP_COLS + j][1];
        end
    endgenerate

endmodule

(* use_dsp = "no", multstyle = "logic" *)
module p1305_nodsp_csa3to2 (
    input  wire [131:0] i_u0,
    input  wire [131:0] i_u1,
    input  wire [128:0] i_u2,

    output wire [131:0] o_v0,
    output wire [131:0] o_v1
);

    wire [131:0] w_lo0;
    wire [131:0] w_lo1;
    wire [131:0] w_block;

    wire [131:0] w_wrap0;
    wire [131:0] w_wrap1;

    wire [131:0] w_sum0;
    wire [131:0] w_carry0;
    wire [131:0] w_sum1;
    wire [131:0] w_carry1;

    assign w_lo0   = {2'b00, i_u0[129:0]};
    assign w_lo1   = {2'b00, i_u1[129:0]};
    assign w_block = {3'b000, i_u2};

    assign w_wrap0 = {128'd0, i_u0[131:130], i_u0[131:130]};
    assign w_wrap1 = {128'd0, i_u1[131:130], i_u1[131:130]};

    assign w_sum0   = w_lo0 ^ w_lo1 ^ w_block;
    assign w_carry0 = ((w_lo0 & w_lo1) | (w_lo0 & w_block) | (w_lo1 & w_block)) << 1;

    assign w_sum1   = w_sum0 ^ w_carry0 ^ w_wrap0;
    assign w_carry1 = ((w_sum0 & w_carry0) | (w_sum0 & w_wrap0) | (w_carry0 & w_wrap0)) << 1;

    assign o_v0 = w_sum1 ^ w_carry1 ^ w_wrap1;
    assign o_v1 = ((w_sum1 & w_carry1) | (w_sum1 & w_wrap1) | (w_carry1 & w_wrap1)) << 1;

endmodule

`default_nettype wire
