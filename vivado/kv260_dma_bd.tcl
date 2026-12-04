set repo_dir [file normalize [file join [file dirname [info script]] ".."]]
set proj_dir [file join $repo_dir "vivado" "kv260_dma"]

create_project kv260_dma $proj_dir -part xck26-sfvc784-2LV-c -force
set_property target_language Verilog [current_project]

add_files -norecurse [glob [file join $repo_dir "rtl" "*.v"]]
update_compile_order -fileset sources_1

create_bd_design "SOC_top"

# Zynq UltraScale+ MPSoC (HPM0_FPD 128-bit + HP0_FPD 128-bit + DDR High 0x8_0000_0000)
create_bd_cell -type ip -vlnv xilinx.com:ip:zynq_ultra_ps_e:3.5 zynq_ultra_ps_e_0
set_property -dict [list \
    CONFIG.PSU__USE__M_AXI_GP0 {1} \
    CONFIG.PSU__USE__M_AXI_GP1 {0} \
    CONFIG.PSU__USE__M_AXI_GP2 {0} \
    CONFIG.PSU__USE__S_AXI_GP2 {1} \
    CONFIG.PSU__SAXIGP2__DATA_WIDTH {128} \
    CONFIG.PSU__DDRC__BUS_WIDTH {64 Bit} \
    CONFIG.PSU__DDRC__DRAM_WIDTH {16 Bits} \
    CONFIG.PSU__DDRC__DEVICE_CAPACITY {8192 MBits} \
    CONFIG.PSU__HIGH_ADDRESS__ENABLE {1} \
    CONFIG.PSU__DDR_HIGH_ADDRESS_GUI_ENABLE {1} \
    CONFIG.PSU__CRL_APB__PL0_REF_CTRL__FREQMHZ {200} \
] [get_bd_cells zynq_ultra_ps_e_0]

# AXI DMA (128-bit memory & stream, scatter-gather disabled for simple bring-up)
create_bd_cell -type ip -vlnv xilinx.com:ip:axi_dma:7.1 axi_dma_0
set_property -dict [list \
    CONFIG.c_include_sg {0} \
    CONFIG.c_sg_include_stscntrl_strm {0} \
    CONFIG.c_m_axi_mm2s_data_width {128} \
    CONFIG.c_m_axis_mm2s_tdata_width {128} \
    CONFIG.c_mm2s_burst_size {16} \
    CONFIG.c_m_axi_s2mm_data_width {128} \
    CONFIG.c_s_axis_s2mm_tdata_width {128} \
    CONFIG.c_s2mm_burst_size {16} \
    CONFIG.c_addr_width {64} \
] [get_bd_cells axi_dma_0]

# AEAD DMA wrapper (RTL module reference)
create_bd_cell -type module -reference aead_dma aead_dma_0

# SmartConnects (control + memory) & Reset
create_bd_cell -type ip -vlnv xilinx.com:ip:smartconnect:1.0 axi_smc_ctrl
set_property -dict [list CONFIG.NUM_SI {1} CONFIG.NUM_MI {2}] [get_bd_cells axi_smc_ctrl]

create_bd_cell -type ip -vlnv xilinx.com:ip:smartconnect:1.0 axi_smc_mem
set_property -dict [list CONFIG.NUM_SI {2} CONFIG.NUM_MI {1}] [get_bd_cells axi_smc_mem]

create_bd_cell -type ip -vlnv xilinx.com:ip:proc_sys_reset:5.0 rst_ps8_200M

# Clocks & Resets
connect_bd_net [get_bd_pins zynq_ultra_ps_e_0/pl_clk0] \
    [get_bd_pins zynq_ultra_ps_e_0/maxihpm0_fpd_aclk] \
    [get_bd_pins zynq_ultra_ps_e_0/saxihp0_fpd_aclk] \
    [get_bd_pins axi_smc_ctrl/aclk] \
    [get_bd_pins axi_smc_mem/aclk] \
    [get_bd_pins axi_dma_0/s_axi_lite_aclk] \
    [get_bd_pins axi_dma_0/m_axi_mm2s_aclk] \
    [get_bd_pins axi_dma_0/m_axi_s2mm_aclk] \
    [get_bd_pins aead_dma_0/i_clk] \
    [get_bd_pins rst_ps8_200M/slowest_sync_clk]

connect_bd_net [get_bd_pins zynq_ultra_ps_e_0/pl_resetn0] [get_bd_pins rst_ps8_200M/ext_reset_in]
connect_bd_net [get_bd_pins rst_ps8_200M/peripheral_aresetn] \
    [get_bd_pins axi_smc_ctrl/aresetn] \
    [get_bd_pins axi_smc_mem/aresetn] \
    [get_bd_pins axi_dma_0/axi_resetn] \
    [get_bd_pins aead_dma_0/i_rst_n]

# AXI4-Lite Control
connect_bd_intf_net [get_bd_intf_pins zynq_ultra_ps_e_0/M_AXI_HPM0_FPD] [get_bd_intf_pins axi_smc_ctrl/S00_AXI]
connect_bd_intf_net [get_bd_intf_pins axi_smc_ctrl/M00_AXI] [get_bd_intf_pins axi_dma_0/S_AXI_LITE]
connect_bd_intf_net [get_bd_intf_pins axi_smc_ctrl/M01_AXI] [get_bd_intf_pins aead_dma_0/s_axi]

# AXI4-Stream Data (128-bit)
connect_bd_intf_net [get_bd_intf_pins axi_dma_0/M_AXIS_MM2S] [get_bd_intf_pins aead_dma_0/s_axis]
connect_bd_intf_net [get_bd_intf_pins aead_dma_0/m_axis] [get_bd_intf_pins axi_dma_0/S_AXIS_S2MM]

# AXI4-Full Memory (128-bit)
connect_bd_intf_net [get_bd_intf_pins axi_dma_0/M_AXI_MM2S] [get_bd_intf_pins axi_smc_mem/S00_AXI]
connect_bd_intf_net [get_bd_intf_pins axi_dma_0/M_AXI_S2MM] [get_bd_intf_pins axi_smc_mem/S01_AXI]
connect_bd_intf_net [get_bd_intf_pins axi_smc_mem/M00_AXI] [get_bd_intf_pins zynq_ultra_ps_e_0/S_AXI_HP0_FPD]

# Explicit AXI4-Lite & DDR High address mapping (matches KV260 UIO MY_IP & ddr_high)
assign_bd_address -target_address_space /zynq_ultra_ps_e_0/Data [get_bd_addr_segs aead_dma_0/s_axi/reg0] -offset 0x00A0000000 -range 0x00001000
assign_bd_address -target_address_space /zynq_ultra_ps_e_0/Data [get_bd_addr_segs axi_dma_0/S_AXI_LITE/Reg] -offset 0x00A0010000 -range 0x00010000
assign_bd_address

# Ensure HP0_DDR_HIGH (0x0000_0008_0000_0000, 2G) is mapped for both MM2S and S2MM
foreach master_space {axi_dma_0/Data_MM2S axi_dma_0/Data_S2MM} {
    set excl [get_bd_addr_segs -excluded "${master_space}/SEG_zynq_ultra_ps_e_0_HP0_DDR_HIGH" -quiet]
    if {[llength $excl] > 0} {
        include_bd_addr_seg $excl
    }
    set seg [get_bd_addr_segs "${master_space}/SEG_zynq_ultra_ps_e_0_HP0_DDR_HIGH" -quiet]
    if {[llength $seg] == 0} {
        assign_bd_address -target_address_space "/${master_space}" [get_bd_addr_segs zynq_ultra_ps_e_0/SAXIGP2/HP0_DDR_HIGH] -offset 0x0000000800000000 -range 0x0000000080000000
    }
}
assign_bd_address
regenerate_bd_layout
validate_bd_design
save_bd_design

generate_target all [get_files [file join $proj_dir "kv260_dma.srcs" "sources_1" "bd" "SOC_top" "SOC_top.bd"]]
make_wrapper -files [get_files [file join $proj_dir "kv260_dma.srcs" "sources_1" "bd" "SOC_top" "SOC_top.bd"]] -top
add_files -norecurse [file join $proj_dir "kv260_dma.gen" "sources_1" "bd" "SOC_top" "hdl" "SOC_top_wrapper.v"]
set_property top SOC_top_wrapper [current_fileset]
update_compile_order -fileset sources_1
close_project
