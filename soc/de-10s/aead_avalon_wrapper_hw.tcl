package require -exact qsys 16.1

set_module_property NAME aead_avalon_wrapper
set_module_property VERSION 1.0
set_module_property DISPLAY_NAME "AEAD ChaCha20-Poly1305 (Avalon-MM)"
set_module_property DESCRIPTION "Avalon-MM CSR slave and 128-bit burst DMA master for AEAD ChaCha20-Poly1305"
set_module_property INSTANTIATE_IN_SYSTEM_MODULE true
set_module_property EDITABLE true

add_fileset QUARTUS_SYNTH QUARTUS_SYNTH
set_fileset_property QUARTUS_SYNTH TOP_LEVEL aead_avalon_wrapper
set_fileset_property QUARTUS_SYNTH ENABLE_RELATIVE_INCLUDE_PATHS false

add_fileset_file aead_avalon_wrapper.v VERILOG PATH rtl/aead_avalon_wrapper.v TOP_LEVEL_FILE
add_fileset_file aead_avalon_regs.v VERILOG PATH rtl/aead_avalon_regs.v
add_fileset_file aead_avalon_dma.v VERILOG PATH rtl/aead_avalon_dma.v

foreach path [lsort [glob ../../rtl/*/*.v]] {
    add_fileset_file [file tail $path] VERILOG PATH $path
}

add_interface clock clock end
set_interface_property clock clockRate 0
add_interface_port clock i_clk clk Input 1

add_interface reset reset end
set_interface_property reset associatedClock clock
set_interface_property reset synchronousEdges DEASSERT
add_interface_port reset i_rst_n reset_n Input 1

add_interface csr avalon end
set_interface_property csr associatedClock clock
set_interface_property csr associatedReset reset
set_interface_property csr addressUnits SYMBOLS
set_interface_property csr bitsPerSymbol 8
set_interface_property csr readLatency 1
set_interface_property csr readWaitTime 0
set_interface_property csr writeWaitTime 0
set_interface_property csr setupTime 0
set_interface_property csr holdTime 0
set_interface_property csr maximumPendingReadTransactions 0
add_interface_port csr i_avs_addr address Input 12
add_interface_port csr i_avs_read read Input 1
add_interface_port csr i_avs_write write Input 1
add_interface_port csr i_avs_writedata writedata Input 32
add_interface_port csr i_avs_byteenable byteenable Input 4
add_interface_port csr o_avs_readdata readdata Output 32
add_interface_port csr o_avs_waitrequest waitrequest Output 1

add_interface dma_rd avalon start
set_interface_property dma_rd associatedClock clock
set_interface_property dma_rd associatedReset reset
set_interface_property dma_rd addressUnits SYMBOLS
set_interface_property dma_rd bitsPerSymbol 8
set_interface_property dma_rd burstcountUnits WORDS
set_interface_property dma_rd burstOnBurstBoundariesOnly false
set_interface_property dma_rd linewrapBursts false
add_interface_port dma_rd o_avm_rd_addr address Output 32
add_interface_port dma_rd o_avm_rd_burstcount burstcount Output 5
add_interface_port dma_rd o_avm_rd_read read Output 1
add_interface_port dma_rd i_avm_rd_waitrequest waitrequest Input 1
add_interface_port dma_rd i_avm_rd_readdata readdata Input 128
add_interface_port dma_rd i_avm_rd_response response Input 2
add_interface_port dma_rd i_avm_rd_readdatavalid readdatavalid Input 1

add_interface dma_wr avalon start
set_interface_property dma_wr associatedClock clock
set_interface_property dma_wr associatedReset reset
set_interface_property dma_wr addressUnits SYMBOLS
set_interface_property dma_wr bitsPerSymbol 8
set_interface_property dma_wr burstcountUnits WORDS
set_interface_property dma_wr burstOnBurstBoundariesOnly false
set_interface_property dma_wr linewrapBursts false
add_interface_port dma_wr o_avm_wr_addr address Output 32
add_interface_port dma_wr o_avm_wr_writedata writedata Output 128
add_interface_port dma_wr o_avm_wr_byteenable byteenable Output 16
add_interface_port dma_wr o_avm_wr_burstcount burstcount Output 5
add_interface_port dma_wr o_avm_wr_write write Output 1
add_interface_port dma_wr i_avm_wr_waitrequest waitrequest Input 1
add_interface_port dma_wr i_avm_wr_response response Input 2
add_interface_port dma_wr i_avm_wr_writeresponsevalid writeresponsevalid Input 1
