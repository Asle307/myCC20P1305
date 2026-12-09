`default_nettype none

module cc20_qr_pipe2 (
    input wire i_clk,
    input wire i_rst_n,

    input wire [31:0] i_a,
    input wire [31:0] i_b,
    input wire [31:0] i_c,
    input wire [31:0] i_d,

    output reg [31:0] o_a,
    output reg [31:0] o_b,
    output reg [31:0] o_c,
    output reg [31:0] o_d
);

    reg [31:0] r_a, r_b, r_c, r_d;

    wire [31:0] w_a1 = i_a + i_b;
    wire [31:0] w_d1_xor = i_d ^ w_a1;
    wire [31:0] w_d1 = {w_d1_xor[15:0], w_d1_xor[31:16]};

    wire [31:0] w_c2 = i_c + w_d1;

    // The stage register keeps raw b and d next to a1 (r_a) and c2 (r_c). d1 and b2 are
    // rebuilt after the register, so each XOR folds into the LUTs of the adder that uses
    // it instead of taking its own LUT in front of the register.
    wire [31:0] w_d1_reg_xor = r_d ^ r_a;
    wire [31:0] w_d1_reg = {w_d1_reg_xor[15:0], w_d1_reg_xor[31:16]};

    wire [31:0] w_b2_xor = r_b ^ r_c;
    wire [31:0] w_b2 = {w_b2_xor[19:0], w_b2_xor[31:20]};

    wire [31:0] w_a3 = r_a + w_b2;
    wire [31:0] w_d3_xor = w_d1_reg ^ w_a3;
    wire [31:0] w_d3 = {w_d3_xor[23:0], w_d3_xor[31:24]};

    wire [31:0] w_c4 = r_c + w_d3;
    wire [31:0] w_b4_xor = w_b2 ^ w_c4;
    wire [31:0] w_b4 = {w_b4_xor[24:0], w_b4_xor[31:25]};

    always @(posedge i_clk) begin
        if (i_rst_n) begin
            r_a <= w_a1;
            r_b <= i_b;
            r_c <= w_c2;
            r_d <= i_d;

            o_a <= w_a3;
            o_b <= w_b4;
            o_c <= w_c4;
            o_d <= w_d3;
        end
    end

endmodule

`default_nettype wire
