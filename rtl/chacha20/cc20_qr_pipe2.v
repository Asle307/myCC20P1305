`default_nettype none

module cc20_qr_pipe2 (
    input  wire        i_clk,
    input  wire        i_ce,

    input  wire [31:0] i_a,
    input  wire [31:0] i_b,
    input  wire [31:0] i_c,
    input  wire [31:0] i_d,

    output reg  [31:0] o_a,
    output reg  [31:0] o_b,
    output reg  [31:0] o_c,
    output reg  [31:0] o_d
);

    wire [31:0] w_a1     = i_a + i_b;
    wire [31:0] w_d1_xor = i_d ^ w_a1;
    wire [31:0] w_c2     = i_c + {w_d1_xor[15:0], w_d1_xor[31:16]};

    reg [31:0] r_a1_p;
    reg [31:0] r_b_raw_p;
    reg [31:0] r_c2_p;
    reg [31:0] r_d_raw_p;

    always @(posedge i_clk) begin
        if (i_ce) begin
            r_a1_p    <= w_a1;
            r_b_raw_p <= i_b;
            r_c2_p    <= w_c2;
            r_d_raw_p <= i_d;
        end
    end

    // Tầng đầu giữ d gốc. Tầng sau tính lại d1 song song với b2.
    wire [31:0] w_d1_xor_p   = r_d_raw_p ^ r_a1_p;
    wire [31:0] w_d1_rebuilt = {w_d1_xor_p[15:0], w_d1_xor_p[31:16]};

    wire [31:0] w_b2_xor = r_b_raw_p ^ r_c2_p;
    wire [31:0] w_b2     = {w_b2_xor[19:0], w_b2_xor[31:20]};

    wire [31:0] w_a3     = r_a1_p + w_b2;
    wire [31:0] w_d3_xor = w_d1_rebuilt ^ w_a3;
    wire [31:0] w_d3     = {w_d3_xor[23:0], w_d3_xor[31:24]};

    wire [31:0] w_c4     = r_c2_p + w_d3;
    wire [31:0] w_b4_xor = w_b2 ^ w_c4;
    wire [31:0] w_b4     = {w_b4_xor[24:0], w_b4_xor[31:25]};

    always @(posedge i_clk) begin
        if (i_ce) begin
            o_a <= w_a3;
            o_b <= w_b4;
            o_c <= w_c4;
            o_d <= w_d3;
        end
    end

endmodule

`default_nettype wire
