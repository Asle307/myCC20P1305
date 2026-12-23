package require -exact qsys 16.1

create_system soc_system

set_project_property DEVICE_FAMILY {Cyclone V}
set_project_property DEVICE {5CSXFC6D6F31C6}

add_instance clk_0 clock_source
set_instance_parameter_value clk_0 clockFrequency {50000000.0}
set_instance_parameter_value clk_0 clockFrequencyKnown {true}
set_instance_parameter_value clk_0 resetSynchronousEdges {NONE}

add_instance pll_0 altera_pll
set_instance_parameter_value pll_0 gui_reference_clock_frequency {50.0}
set_instance_parameter_value pll_0 gui_number_of_clocks {1}
set_instance_parameter_value pll_0 gui_output_clock_frequency0 {100.0}
set_instance_parameter_value pll_0 gui_operation_mode {direct}
set_instance_parameter_value pll_0 gui_use_locked {true}

add_instance hps_0 altera_hps
set_instance_parameter_value hps_0 F2S_Width {3}
set_instance_parameter_value hps_0 S2F_Width {0}
set_instance_parameter_value hps_0 LWH2F_Enable {true}
set_instance_parameter_value hps_0 F2SDRAM_Type {}
set_instance_parameter_value hps_0 F2SDRAM_Width {}
set_instance_parameter_value hps_0 MEM_DQ_WIDTH {32}
set_instance_parameter_value hps_0 MEM_ROW_ADDR_WIDTH {15}
set_instance_parameter_value hps_0 MEM_COL_ADDR_WIDTH {10}
set_instance_parameter_value hps_0 MEM_BANKADDR_WIDTH {3}
set_instance_parameter_value hps_0 MEM_CLK_FREQ {400.0}

add_instance aead_0 aead_avalon_wrapper

add_interface clk clock sink
set_interface_property clk EXPORT_OF clk_0.clk_in
add_interface reset reset sink
set_interface_property reset EXPORT_OF clk_0.clk_in_reset
add_interface memory conduit end
set_interface_property memory EXPORT_OF hps_0.memory
add_interface pll_locked conduit end
set_interface_property pll_locked EXPORT_OF pll_0.locked

add_connection clk_0.clk pll_0.refclk
add_connection clk_0.clk_reset pll_0.reset

add_connection pll_0.outclk0 hps_0.h2f_lw_axi_clock
add_connection pll_0.outclk0 hps_0.f2h_axi_clock
add_connection pll_0.outclk0 aead_0.clock

add_connection clk_0.clk_reset aead_0.reset
add_connection hps_0.h2f_reset aead_0.reset

add_connection hps_0.h2f_lw_axi_master aead_0.csr
set_connection_parameter_value hps_0.h2f_lw_axi_master/aead_0.csr baseAddress {0x0000}

add_connection aead_0.dma_rd hps_0.f2h_axi_slave
set_connection_parameter_value aead_0.dma_rd/hps_0.f2h_axi_slave baseAddress {0x0000}

add_connection aead_0.dma_wr hps_0.f2h_axi_slave
set_connection_parameter_value aead_0.dma_wr/hps_0.f2h_axi_slave baseAddress {0x0000}

save_system soc_system.qsys
