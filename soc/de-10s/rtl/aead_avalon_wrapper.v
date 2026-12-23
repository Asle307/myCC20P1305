`default_nettype none
`timescale 1ns/1ps
module aead_avalon_wrapper (
    input  wire         i_clk,
    input  wire         i_rst_n,

    input  wire [ 31:0] i_avs_writedata,
    output wire [ 31:0] o_avs_readdata,
    input  wire [ 11:0] i_avs_addr,
    input  wire [  3:0] i_avs_byteenable,
    input  wire         i_avs_write,
    input  wire         i_avs_read,
    output wire         o_avs_waitrequest,

    output wire [ 31:0] o_avm_rd_addr,
    output wire [  4:0] o_avm_rd_burstcount,
    output wire         o_avm_rd_read,
    input  wire         i_avm_rd_waitrequest,
    input  wire [127:0] i_avm_rd_readdata,
    input  wire [  1:0] i_avm_rd_response,
    input  wire         i_avm_rd_readdatavalid,

    output wire [ 31:0] o_avm_wr_addr,
    output wire [127:0] o_avm_wr_writedata,
    output wire [ 15:0] o_avm_wr_byteenable,
    output wire [  4:0] o_avm_wr_burstcount,
    output wire         o_avm_wr_write,
    input  wire         i_avm_wr_waitrequest,
    input  wire [  1:0] i_avm_wr_response,
    input  wire         i_avm_wr_writeresponsevalid
);
    wire [255:0] w_key;
    wire [127:0] w_tag;
    wire         w_start;
    wire         w_clear;
    wire         w_busy;
    wire         w_done;
    wire         w_auth_ok;
    wire         w_err;

    wire [127:0] w_expected_tag;
    wire [ 95:0] w_nonce;
    wire [ 31:0] w_aad_len;
    wire [ 31:0] w_msg_len;
    wire         w_decrypt;
    wire         w_cmd_valid;
    wire         w_cmd_ready;

    wire [127:0] w_in_data;
    wire         w_in_valid;
    wire         w_in_ready;

    wire [127:0] w_out_data;
    wire [ 15:0] w_out_keep;
    wire         w_out_last;
    wire         w_out_valid;
    wire         w_out_ready;

    wire [127:0] w_core_tag;
    wire         w_core_auth_ok;
    wire         w_core_tag_valid;
    wire         w_core_tag_ready;

    aead_avalon_regs u_regs (
        .i_clk              (i_clk),
        .i_rst_n            (i_rst_n),

        .i_avs_writedata    (i_avs_writedata),
        .o_avs_readdata     (o_avs_readdata),
        .i_avs_addr         (i_avs_addr),
        .i_avs_byteenable   (i_avs_byteenable),
        .i_avs_write        (i_avs_write),
        .i_avs_read         (i_avs_read),
        .o_avs_waitrequest  (o_avs_waitrequest),

        .o_key              (w_key),
        .o_start            (w_start),
        .o_clear            (w_clear),

        .i_tag              (w_tag),
        .i_busy             (w_busy),
        .i_done             (w_done),
        .i_auth_ok          (w_auth_ok),
        .i_err              (w_err)
    );

    aead_avalon_dma u_dma (
        .i_clk                          (i_clk),
        .i_rst_n                        (i_rst_n),

        .o_tag                          (w_tag),
        .i_start                        (w_start),
        .i_clear                        (w_clear),
        .o_busy                         (w_busy),
        .o_done                         (w_done),
        .o_auth_ok                      (w_auth_ok),
        .o_err                          (w_err),

        .o_expected_tag                 (w_expected_tag),
        .o_nonce                        (w_nonce),
        .o_aad_len                      (w_aad_len),
        .o_msg_len                      (w_msg_len),
        .o_decrypt                      (w_decrypt),
        .o_cmd_valid                    (w_cmd_valid),
        .i_cmd_ready                    (w_cmd_ready),

        .o_core_data                    (w_in_data),
        .o_core_valid                   (w_in_valid),
        .i_core_ready                   (w_in_ready),

        .i_core_data                    (w_out_data),
        .i_core_keep                    (w_out_keep),
        .i_core_valid                   (w_out_valid),
        .o_core_ready                   (w_out_ready),

        .i_core_tag                     (w_core_tag),
        .i_core_auth_ok                 (w_core_auth_ok),
        .i_core_tag_valid               (w_core_tag_valid),
        .o_core_tag_ready               (w_core_tag_ready),

        .o_avm_rd_addr                  (o_avm_rd_addr),
        .o_avm_rd_burstcount            (o_avm_rd_burstcount),
        .o_avm_rd_read                  (o_avm_rd_read),
        .i_avm_rd_waitrequest           (i_avm_rd_waitrequest),
        .i_avm_rd_readdata              (i_avm_rd_readdata),
        .i_avm_rd_response              (i_avm_rd_response),
        .i_avm_rd_readdatavalid         (i_avm_rd_readdatavalid),

        .o_avm_wr_addr                  (o_avm_wr_addr),
        .o_avm_wr_writedata             (o_avm_wr_writedata),
        .o_avm_wr_byteenable            (o_avm_wr_byteenable),
        .o_avm_wr_burstcount            (o_avm_wr_burstcount),
        .o_avm_wr_write                 (o_avm_wr_write),
        .i_avm_wr_waitrequest           (i_avm_wr_waitrequest),
        .i_avm_wr_response              (i_avm_wr_response),
        .i_avm_wr_writeresponsevalid    (i_avm_wr_writeresponsevalid)
    );

    aead_top u_core (
        .i_clk          (i_clk),
        .i_rst_n        (i_rst_n && !w_err),

        .i_key          (w_key),
        .i_tag          (w_expected_tag),
        .i_nonce        (w_nonce),
        .i_aad_len      (w_aad_len),
        .i_msg_len      (w_msg_len),
        .i_decrypt      (w_decrypt),
        .i_cmd_valid    (w_cmd_valid),
        .o_cmd_ready    (w_cmd_ready),

        .i_data         (w_in_data),
        .i_valid        (w_in_valid),
        .o_ready        (w_in_ready),

        .o_data         (w_out_data),
        .o_keep         (w_out_keep),
        .o_last         (w_out_last),
        .o_valid        (w_out_valid),
        .i_ready        (w_out_ready),

        .o_tag          (w_core_tag),
        .o_auth_ok      (w_core_auth_ok),
        .o_tag_valid    (w_core_tag_valid),
        .i_tag_ready    (w_core_tag_ready)
    );
endmodule
`default_nettype wire
