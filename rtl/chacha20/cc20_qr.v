`default_nettype none

module cc20_qr #(
    parameter STAGES = 2
) (
    input  wire        i_clk,
    input  wire        i_rst_n,

    input  wire [31:0] i_a,
    input  wire [31:0] i_b,
    input  wire [31:0] i_c,
    input  wire [31:0] i_d,

    output reg  [31:0] o_a,
    output reg  [31:0] o_b,
    output reg  [31:0] o_c,
    output reg  [31:0] o_d
);

    generate
        if (STAGES == 4) begin : g_s4
            reg  [31:0] r1_a, r1_b, r1_c, r1_d;
            reg  [31:0] r2_a, r2_b, r2_c, r2_d;
            reg  [31:0] r3_a, r3_b, r3_c, r3_d;

            wire [31:0] w_a1     = i_a + i_b;
            wire [31:0] w_d1_xor = i_d ^ w_a1;
            wire [31:0] w_d1     = {w_d1_xor[15:0], w_d1_xor[31:16]};

            wire [31:0] w_c2     = r1_c + r1_d;
            wire [31:0] w_b2_xor = r1_b ^ w_c2;
            wire [31:0] w_b2     = {w_b2_xor[19:0], w_b2_xor[31:20]};

            wire [31:0] w_a3     = r2_a + r2_b;
            wire [31:0] w_d3_xor = r2_d ^ w_a3;
            wire [31:0] w_d3     = {w_d3_xor[23:0], w_d3_xor[31:24]};

            wire [31:0] w_c4     = r3_c + r3_d;
            wire [31:0] w_b4_xor = r3_b ^ w_c4;
            wire [31:0] w_b4     = {w_b4_xor[24:0], w_b4_xor[31:25]};

            always @(posedge i_clk) begin
                if (i_rst_n) begin
                    r1_a <= w_a1; r1_b <= i_b;  r1_c <= i_c;  r1_d <= w_d1;
                    r2_a <= r1_a; r2_b <= w_b2; r2_c <= w_c2; r2_d <= r1_d;
                    r3_a <= w_a3; r3_b <= r2_b; r3_c <= r2_c; r3_d <= w_d3;
                    o_a  <= r3_a; o_b  <= w_b4; o_c  <= w_c4; o_d  <= r3_d;
                end
            end
        end
        else begin : g_s2
            reg  [31:0] r_a, r_b, r_c, r_d;

            wire [31:0] w_a1     = i_a + i_b;
            wire [31:0] w_d1_xor = i_d ^ w_a1;
            wire [31:0] w_d1     = {w_d1_xor[15:0], w_d1_xor[31:16]};

            wire [31:0] w_c2     = i_c + w_d1;
            wire [31:0] w_b2_xor = i_b ^ w_c2;
            wire [31:0] w_b2     = {w_b2_xor[19:0], w_b2_xor[31:20]};

            wire [31:0] w_a3     = r_a + r_b;
            wire [31:0] w_d3_xor = r_d ^ w_a3;
            wire [31:0] w_d3     = {w_d3_xor[23:0], w_d3_xor[31:24]};

            wire [31:0] w_c4     = r_c + w_d3;
            wire [31:0] w_b4_xor = r_b ^ w_c4;
            wire [31:0] w_b4     = {w_b4_xor[24:0], w_b4_xor[31:25]};

            always @(posedge i_clk) begin
                if (i_rst_n) begin
                    r_a <= w_a1; r_b <= w_b2; r_c <= w_c2; r_d <= w_d1;
                    o_a <= w_a3; o_b <= w_b4; o_c <= w_c4; o_d <= w_d3;
                end
            end
        end
    endgenerate

endmodule

`default_nettype wire
