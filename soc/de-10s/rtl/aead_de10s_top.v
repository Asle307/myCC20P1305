`default_nettype none
`timescale 1ns/1ps
module aead_de10s_top (
    input  wire        CLOCK_50,
    input  wire [ 0:0] KEY,

    output wire [14:0] HPS_DDR3_ADDR,
    output wire [ 2:0] HPS_DDR3_BA,
    output wire        HPS_DDR3_CK_P,
    output wire        HPS_DDR3_CK_N,
    output wire        HPS_DDR3_CKE,
    output wire        HPS_DDR3_CS_N,
    output wire        HPS_DDR3_RAS_N,
    output wire        HPS_DDR3_CAS_N,
    output wire        HPS_DDR3_WE_N,
    output wire        HPS_DDR3_RESET_N,
    inout  wire [31:0] HPS_DDR3_DQ,
    inout  wire [ 3:0] HPS_DDR3_DQS_P,
    inout  wire [ 3:0] HPS_DDR3_DQS_N,
    output wire        HPS_DDR3_ODT,
    output wire [ 3:0] HPS_DDR3_DM,
    input  wire        HPS_DDR3_RZQ,

    output wire [ 0:0] LEDR
);
    wire w_pll_locked;

    assign LEDR[0] = w_pll_locked;

    soc_system u_soc (
        .clk_clk               (CLOCK_50),
        .reset_reset_n         (KEY[0]),
        .pll_locked_export     (w_pll_locked),

        .memory_mem_a          (HPS_DDR3_ADDR),
        .memory_mem_ba         (HPS_DDR3_BA),
        .memory_mem_ck         (HPS_DDR3_CK_P),
        .memory_mem_ck_n       (HPS_DDR3_CK_N),
        .memory_mem_cke        (HPS_DDR3_CKE),
        .memory_mem_cs_n       (HPS_DDR3_CS_N),
        .memory_mem_ras_n      (HPS_DDR3_RAS_N),
        .memory_mem_cas_n      (HPS_DDR3_CAS_N),
        .memory_mem_we_n       (HPS_DDR3_WE_N),
        .memory_mem_reset_n    (HPS_DDR3_RESET_N),
        .memory_mem_dq         (HPS_DDR3_DQ),
        .memory_mem_dqs        (HPS_DDR3_DQS_P),
        .memory_mem_dqs_n      (HPS_DDR3_DQS_N),
        .memory_mem_odt        (HPS_DDR3_ODT),
        .memory_mem_dm         (HPS_DDR3_DM),
        .memory_oct_rzqin      (HPS_DDR3_RZQ)
    );
endmodule
`default_nettype wire
