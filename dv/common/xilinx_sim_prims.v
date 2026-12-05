`timescale 1ns / 1ps
`default_nettype none

module LUT6_2 #(
    parameter [63:0] INIT = 64'h0000000000000000
) (
    output wire O5,
    output wire O6,
    input wire I0,
    input wire I1,
    input wire I2,
    input wire I3,
    input wire I4,
    input wire I5
);
    wire [5:0] addr = {I5, I4, I3, I2, I1, I0};

    assign O6 = INIT[addr];
    assign O5 = INIT[{1'b0, I4, I3, I2, I1, I0}];
endmodule

module RAM32M #(
    parameter [63:0] INIT_A = 64'h0,
    parameter [63:0] INIT_B = 64'h0,
    parameter [63:0] INIT_C = 64'h0,
    parameter [63:0] INIT_D = 64'h0
) (
    output wire [1:0] DOA,
    output wire [1:0] DOB,
    output wire [1:0] DOC,
    output wire [1:0] DOD,
    input wire [4:0] ADDRA,
    input wire [4:0] ADDRB,
    input wire [4:0] ADDRC,
    input wire [4:0] ADDRD,
    input wire [1:0] DIA,
    input wire [1:0] DIB,
    input wire [1:0] DIC,
    input wire [1:0] DID,
    input wire WCLK,
    input wire WE
);
    reg [1:0] mem_a [0:31];
    reg [1:0] mem_b [0:31];
    reg [1:0] mem_c [0:31];
    reg [1:0] mem_d [0:31];
    integer i;

    initial begin
        for (i = 0; i < 32; i = i + 1) begin
            mem_a[i] = INIT_A[i * 2 +: 2];
            mem_b[i] = INIT_B[i * 2 +: 2];
            mem_c[i] = INIT_C[i * 2 +: 2];
            mem_d[i] = INIT_D[i * 2 +: 2];
        end
    end

    assign DOA = mem_a[ADDRA];
    assign DOB = mem_b[ADDRB];
    assign DOC = mem_c[ADDRC];
    assign DOD = mem_d[ADDRD];

    always @(posedge WCLK) begin
        if (WE) begin
            mem_a[ADDRD] <= DIA;
            mem_b[ADDRD] <= DIB;
            mem_c[ADDRD] <= DIC;
            mem_d[ADDRD] <= DID;
        end
    end
endmodule

`default_nettype wire
