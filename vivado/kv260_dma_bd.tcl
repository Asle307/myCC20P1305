# KV260 Dual-HP 128-bit AXI-DMA Block Design for KISS ChaCha20-Poly1305 AEAD
# - AXI DMA 128-bit Simple Mode (c_include_sg = 0, burst = 256, length = 23-bit)
# - Independent Dual-HP FPD:
#     axi_dma_0/M_AXI_MM2S -> zynq_ultra_ps_e_0/S_AXI_HP0_FPD (no axi_smc_mem!)
#     axi_dma_0/M_AXI_S2MM -> zynq_ultra_ps_e_0/S_AXI_HP1_FPD
# - Direct 128-bit AEAD core (winning KV260 variant: aead_top_dsp)
#   Usage: vivado -mode batch -source vivado/kv260_dma_bd.tcl [-tclargs impl ?target_mhz?]

set_param general.maxThreads 4

set repo_dir [file normalize [file join [file dirname [info script]] ".."]]
set proj_dir [file join $repo_dir "build" "kv260_dma_project"]
set do_impl [expr {$argc > 0 && [lindex $argv 0] eq "impl"}]

set target_mhz 250
if {$argc > 1} { set target_mhz [lindex $argv 1] }
if {![string is integer -strict $target_mhz] || $target_mhz < 1 || $target_mhz > 300} {
    error "target_mhz must be an integer in 1..300"
}

create_project kv260_dma $proj_dir -part xck26-sfvc784-2LV-c -force
set_property target_language Verilog [current_project]

# Add only synthesizable production RTL (exclude simulation-only primitive models)
set rtl_files {}
foreach group {chacha20 poly1305 aead top} {
    lappend rtl_files {*}[glob -directory [file join $repo_dir rtl $group] *.v]
}
add_files -norecurse $rtl_files
update_compile_order -fileset sources_1

create_bd_design "SOC_top"

# Zynq UltraScale+ MPSoC:
# - M_AXI_HPM0_FPD (control)
# - S_AXI_HP0_FPD (128-bit, dedicated MM2S read path)
# - S_AXI_HP1_FPD (128-bit, dedicated S2MM write path)
# - DDR High 0x8_0000_0000 enabled, PL0 clock from IOPLL
create_bd_cell -type ip -vlnv xilinx.com:ip:zynq_ultra_ps_e:3.5 zynq_ultra_ps_e_0
set_property -dict [list \
    CONFIG.PSU__USE__M_AXI_GP0 {1} \
    CONFIG.PSU__USE__M_AXI_GP1 {0} \
    CONFIG.PSU__USE__M_AXI_GP2 {0} \
    CONFIG.PSU__USE__S_AXI_GP2 {1} \
    CONFIG.PSU__SAXIGP2__DATA_WIDTH {128} \
    CONFIG.PSU__USE__S_AXI_GP3 {1} \
    CONFIG.PSU__SAXIGP3__DATA_WIDTH {128} \
    CONFIG.PSU__DDRC__BUS_WIDTH {64 Bit} \
    CONFIG.PSU__DDRC__DRAM_WIDTH {16 Bits} \
    CONFIG.PSU__DDRC__DEVICE_CAPACITY {8192 MBits} \
    CONFIG.PSU__HIGH_ADDRESS__ENABLE {1} \
    CONFIG.PSU__DDR_HIGH_ADDRESS_GUI_ENABLE {1} \
    CONFIG.PSU__CRL_APB__PL0_REF_CTRL__SRCSEL {IOPLL} \
    CONFIG.PSU__CRL_APB__PL0_REF_CTRL__FREQMHZ $target_mhz \
] [get_bd_cells zynq_ultra_ps_e_0]

# PS 3.5 exposes the IOPLL feedback and output dividers, not FREQMHZ.
set ps [get_bd_cells zynq_ultra_ps_e_0]
if {"CONFIG.PSU__IOPLL__FREQMHZ" in [list_property $ps]} {
    set_property CONFIG.PSU__IOPLL__FREQMHZ 1500 $ps
} else {
    set_property CONFIG.PSU__OVERRIDE__BASIC_CLOCK 1 $ps
    set_property -dict [list \
        CONFIG.PSU__CRL_APB__IOPLL_TO_FPD_CTRL__DIVISOR0 3 \
        CONFIG.PSU__CRL_APB__PCAP_CTRL__DIVISOR0 8 \
        CONFIG.PSU__CRL_APB__LPD_LSBUS_CTRL__DIVISOR0 15 \
        CONFIG.PSU__CRL_APB__DBG_LPD_CTRL__DIVISOR0 6 \
        CONFIG.PSU__CRL_APB__AMS_REF_CTRL__DIVISOR0 30 \
        CONFIG.PSU__CRL_APB__IOPLL_CTRL__FBDIV 90 \
        CONFIG.PSU__CRL_APB__IOPLL_CTRL__DIV2 1 \
        CONFIG.PSU__CRL_APB__PL0_REF_CTRL__DIVISOR0 [expr {round(1500.0/$target_mhz)}] \
        CONFIG.PSU__CRL_APB__PL0_REF_CTRL__DIVISOR1 1] $ps
}

# AXI DMA: 128-bit Simple Mode, 256-beat burst (4 KB AXI4 max), 23-bit length (8 MB)
create_bd_cell -type ip -vlnv xilinx.com:ip:axi_dma:7.1 axi_dma_0
set_property -dict [list \
    CONFIG.c_include_sg {0} \
    CONFIG.c_sg_include_stscntrl_strm {0} \
    CONFIG.c_sg_length_width {23} \
    CONFIG.c_m_axi_mm2s_data_width {128} \
    CONFIG.c_m_axis_mm2s_tdata_width {128} \
    CONFIG.c_mm2s_burst_size {256} \
    CONFIG.c_m_axi_s2mm_data_width {128} \
    CONFIG.c_s_axis_s2mm_tdata_width {128} \
    CONFIG.c_s2mm_burst_size {256} \
    CONFIG.c_addr_width {64} \
] [get_bd_cells axi_dma_0]

# Direct 128-bit KISS AEAD core (KV260 winner: aead_top_dsp)
create_bd_cell -type module -reference aead_top_dsp aead_dma_0

# Control SmartConnect (PS HPM0 -> AXI DMA + AEAD CSR) & Reset
create_bd_cell -type ip -vlnv xilinx.com:ip:smartconnect:1.0 axi_smc_ctrl
set_property -dict [list CONFIG.NUM_SI {1} CONFIG.NUM_MI {2}] [get_bd_cells axi_smc_ctrl]

create_bd_cell -type ip -vlnv xilinx.com:ip:proc_sys_reset:5.0 rst_ps8_200M

# Clocks & Resets
connect_bd_net [get_bd_pins zynq_ultra_ps_e_0/pl_clk0] \
    [get_bd_pins zynq_ultra_ps_e_0/maxihpm0_fpd_aclk] \
    [get_bd_pins zynq_ultra_ps_e_0/saxihp0_fpd_aclk] \
    [get_bd_pins zynq_ultra_ps_e_0/saxihp1_fpd_aclk] \
    [get_bd_pins axi_smc_ctrl/aclk] \
    [get_bd_pins axi_dma_0/s_axi_lite_aclk] \
    [get_bd_pins axi_dma_0/m_axi_mm2s_aclk] \
    [get_bd_pins axi_dma_0/m_axi_s2mm_aclk] \
    [get_bd_pins aead_dma_0/i_clk] \
    [get_bd_pins rst_ps8_200M/slowest_sync_clk]

connect_bd_net [get_bd_pins zynq_ultra_ps_e_0/pl_resetn0] [get_bd_pins rst_ps8_200M/ext_reset_in]
connect_bd_net [get_bd_pins rst_ps8_200M/peripheral_aresetn] \
    [get_bd_pins axi_smc_ctrl/aresetn] \
    [get_bd_pins axi_dma_0/axi_resetn] \
    [get_bd_pins aead_dma_0/i_rst_n]

# AXI4-Lite Control
connect_bd_intf_net [get_bd_intf_pins zynq_ultra_ps_e_0/M_AXI_HPM0_FPD] [get_bd_intf_pins axi_smc_ctrl/S00_AXI]
connect_bd_intf_net [get_bd_intf_pins axi_smc_ctrl/M00_AXI] [get_bd_intf_pins axi_dma_0/S_AXI_LITE]
connect_bd_intf_net [get_bd_intf_pins axi_smc_ctrl/M01_AXI] [get_bd_intf_pins aead_dma_0/s_axi]

# AXI4-Stream Data (Direct 128-bit, zero wrapper overhead)
connect_bd_intf_net [get_bd_intf_pins axi_dma_0/M_AXIS_MM2S] [get_bd_intf_pins aead_dma_0/s_axis]
connect_bd_intf_net [get_bd_intf_pins aead_dma_0/m_axis] [get_bd_intf_pins axi_dma_0/S_AXIS_S2MM]

# Dual-HP Dedicated AXI4-Full Memory (Zero read/write contention)
connect_bd_intf_net [get_bd_intf_pins axi_dma_0/M_AXI_MM2S] [get_bd_intf_pins zynq_ultra_ps_e_0/S_AXI_HP0_FPD]
connect_bd_intf_net [get_bd_intf_pins axi_dma_0/M_AXI_S2MM] [get_bd_intf_pins zynq_ultra_ps_e_0/S_AXI_HP1_FPD]

# Explicit AXI4-Lite address mapping (matches KV260 UIO MY_IP @ 0xA000_0000)
assign_bd_address -target_address_space /zynq_ultra_ps_e_0/Data [get_bd_addr_segs aead_dma_0/s_axi/reg0] -offset 0x00A0000000 -range 0x00001000
assign_bd_address -target_address_space /zynq_ultra_ps_e_0/Data [get_bd_addr_segs axi_dma_0/S_AXI_LITE/Reg] -offset 0x00A0010000 -range 0x00010000
assign_bd_address

# Ensure DDR_HIGH (0x0000_0008_0000_0000, 2G) is mapped on HP0 (MM2S) and HP1 (S2MM)
foreach {master_space slave_seg seg_name} {
    axi_dma_0/Data_MM2S zynq_ultra_ps_e_0/SAXIGP2/HP0_DDR_HIGH SEG_zynq_ultra_ps_e_0_HP0_DDR_HIGH
    axi_dma_0/Data_S2MM zynq_ultra_ps_e_0/SAXIGP3/HP1_DDR_HIGH SEG_zynq_ultra_ps_e_0_HP1_DDR_HIGH
} {
    set excl [get_bd_addr_segs -excluded "${master_space}/${seg_name}" -quiet]
    if {[llength $excl] > 0} {
        include_bd_addr_seg $excl
    }
    set seg [get_bd_addr_segs "${master_space}/${seg_name}" -quiet]
    if {[llength $seg] == 0} {
        assign_bd_address -target_address_space "/${master_space}" [get_bd_addr_segs $slave_seg] -offset 0x0000000800000000 -range 0x0000000080000000
    }
}
assign_bd_address
regenerate_bd_layout
validate_bd_design
set pl0_hz [get_property CONFIG.FREQ_HZ [get_bd_pins zynq_ultra_ps_e_0/pl_clk0]]
if {![string is double -strict $pl0_hz] || abs($pl0_hz - $target_mhz * 1e6) > 1e6} {
    error "pl_clk0 frequency $pl0_hz Hz does not match target $target_mhz MHz"
}
save_bd_design

set bd_file [get_files [file join $proj_dir "kv260_dma.srcs" "sources_1" "bd" "SOC_top" "SOC_top.bd"]]
generate_target all $bd_file
make_wrapper -files $bd_file -top
add_files -norecurse [file join $proj_dir "kv260_dma.gen" "sources_1" "bd" "SOC_top" "hdl" "SOC_top_wrapper.v"]
set_property top SOC_top_wrapper [current_fileset]
update_compile_order -fileset sources_1

if {$do_impl} {
    launch_runs synth_1 -jobs 4
    wait_on_run synth_1
    if {[get_property PROGRESS [get_runs synth_1]] ne "100%"} {
        error "synth_1 failed"
    }
    launch_runs impl_1 -to_step write_bitstream -jobs 4
    wait_on_run impl_1
    if {[get_property PROGRESS [get_runs impl_1]] ne "100%"} {
        error "impl_1 failed"
    }
    open_run impl_1
    set out_dir [file join $repo_dir "build" "kv260_impl"]
    file mkdir $out_dir
    report_clocks -file [file join $out_dir clocks.rpt]
    report_utilization -file [file join $out_dir "utilization.rpt"]
    report_timing_summary -delay_type min_max -max_paths 10 -file [file join $out_dir "timing_summary.rpt"]
    set wns [get_property SLACK [lindex [get_timing_paths -setup -max_paths 1] 0]]
    set whs [get_property SLACK [lindex [get_timing_paths -hold -max_paths 1] 0]]
    puts "KV260_IMPL_DONE wns_ns=$wns whs_ns=$whs bit=[file join $proj_dir kv260_dma.runs impl_1 SOC_top_wrapper.bit]"
}

close_project
