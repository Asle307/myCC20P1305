set src [file dirname [file normalize [info script]]]
set root [file normalize $src/../..]
set mode [lindex $argv 0]
if {$mode eq ""} {set mode normal}
if {$mode ni {normal ila xvc check}} {error "Expected normal, ila, xvc or check"}
set out $root/build/kv260/fixed-$mode
set project $out/project
if {[file exists $project/il2.xpr]} {error "Refusing to overwrite $project/il2.xpr"}
file mkdir $out
cd $out
set_param general.maxThreads 4
create_project il2 $project -part xck26-sfvc784-2LV-c
set_property target_language Verilog [current_project]
add_files -norecurse [glob $root/rtl/*/*.v $src/rtl/*.v]
update_compile_order -fileset sources_1
if {$mode eq "check"} {
    foreach {name protocol addr data} {pc_full AXI4 64 128 pc_lite AXI4LITE 12 32} {
        create_ip -name axi_protocol_checker -version 2.0 -vendor xilinx.com -library ip -module_name $name
        set_property -dict [list CONFIG.PROTOCOL $protocol CONFIG.ADDR_WIDTH $addr \
            CONFIG.DATA_WIDTH $data CONFIG.ID_WIDTH 0 CONFIG.CHK_ERR_RESP 0] [get_ips $name]
        generate_target all [get_ips $name]
    }
    add_files -fileset sim_1 -norecurse $src/dv/tb_axi_wrapper.v
    set_property top tb_axi_wrapper [get_filesets sim_1]
    set_property include_dirs [list $root/build/vectors] [get_filesets sim_1]
    set_property verilog_define {AMD_CHECKER} [get_filesets sim_1]
    set_property xsim.simulate.runtime 0ns [get_filesets sim_1]
    launch_simulation
    log_wave -recursive /tb_axi_wrapper/*
    run all
    if {[get_value /tb_axi_wrapper/passed] ne "1"} {error "AXI test failed"}
    close_sim
    close_project
    return
}
create_bd_design soc
if {$mode eq "xvc"} {
    set_msg_config -id {BD 41-1271} -new_severity ERROR
    set_msg_config -id {BD 41-1306} -new_severity ERROR
}

# Linux đã quản lý PS và DDR trên KV260.
create_bd_cell -type ip -vlnv xilinx.com:ip:zynq_ultra_ps_e:3.5 ps
set ps [get_bd_cells ps]
# Giữ HPM0 rộng 128 bit như cấu hình đã kiểm tra trên bo.
set_property -dict {
    CONFIG.PSU__USE__M_AXI_GP0 1
    CONFIG.PSU__MAXIGP0__DATA_WIDTH 128
    CONFIG.PSU__USE__M_AXI_GP1 0
    CONFIG.PSU__USE__M_AXI_GP2 0
    CONFIG.PSU__USE__S_AXI_GP2 1
    CONFIG.PSU__USE__S_AXI_GP3 0
    CONFIG.PSU__SAXIGP2__DATA_WIDTH 128
    CONFIG.PSU__DDRC__BUS_WIDTH {64 Bit}
    CONFIG.PSU__DDRC__DRAM_WIDTH {16 Bits}
    CONFIG.PSU__DDRC__DEVICE_CAPACITY {8192 MBits}
    CONFIG.PSU__DDRC__BG_ADDR_COUNT 1
    CONFIG.PSU__DDRC__ROW_ADDR_COUNT 16
    CONFIG.PSU__HIGH_ADDRESS__ENABLE 1
    CONFIG.PSU__DDR_HIGH_ADDRESS_GUI_ENABLE 1
    CONFIG.PSU__CRL_APB__PL0_REF_CTRL__SRCSEL IOPLL
    CONFIG.PSU__CRL_APB__PL0_REF_CTRL__FREQMHZ 250
} $ps
# PS 3.5: chia IOPLL 1500 MHz cho 6 để tạo xung PL dùng khi phân tích thời gian.
set_property CONFIG.PSU__OVERRIDE__BASIC_CLOCK 1 $ps
set_property -dict {
    CONFIG.PSU__CRL_APB__IOPLL_TO_FPD_CTRL__DIVISOR0 3
    CONFIG.PSU__CRL_APB__PCAP_CTRL__DIVISOR0 8
    CONFIG.PSU__CRL_APB__LPD_LSBUS_CTRL__DIVISOR0 15
    CONFIG.PSU__CRL_APB__DBG_LPD_CTRL__DIVISOR0 6
    CONFIG.PSU__CRL_APB__AMS_REF_CTRL__DIVISOR0 30
    CONFIG.PSU__CRL_APB__IOPLL_CTRL__FBDIV 90
    CONFIG.PSU__CRL_APB__IOPLL_CTRL__DIV2 1
    CONFIG.PSU__CRL_APB__PL0_REF_CTRL__DIVISOR0 6
    CONFIG.PSU__CRL_APB__PL0_REF_CTRL__DIVISOR1 1
} $ps

create_bd_cell -type module -reference aead_axi_wrapper aead
set ctrl [create_bd_cell -type ip -vlnv xilinx.com:ip:smartconnect:1.0 ctrl]
set_property -dict {CONFIG.NUM_SI 1 CONFIG.NUM_MI 1} $ctrl
create_bd_cell -type ip -vlnv xilinx.com:ip:proc_sys_reset:5.0 rst

connect_bd_net [get_bd_pins ps/pl_clk0] \
    [get_bd_pins ps/maxihpm0_fpd_aclk] [get_bd_pins ps/saxihp0_fpd_aclk] \
    [get_bd_pins ctrl/aclk] [get_bd_pins aead/i_clk] [get_bd_pins rst/slowest_sync_clk]
connect_bd_net [get_bd_pins ps/pl_resetn0] [get_bd_pins rst/ext_reset_in]
connect_bd_net [get_bd_pins rst/peripheral_aresetn] [get_bd_pins ctrl/aresetn] \
    [get_bd_pins aead/i_rst_n]
foreach {master slave} {
    ps/M_AXI_HPM0_FPD ctrl/S00_AXI
    ctrl/M00_AXI      aead/s_axi
    aead/m_axi        ps/S_AXI_HP0_FPD
} {
    connect_bd_intf_net [get_bd_intf_pins $master] [get_bd_intf_pins $slave]
}

if {$mode eq "xvc"} {
    # Ánh xạ UIO bắt đầu tại 0xA0000000. Giữ nguyên trang thanh ghi AEAD.
    set_property CONFIG.NUM_MI 2 $ctrl
    set bridge [create_bd_cell -type ip -vlnv xilinx.com:ip:debug_bridge:3.0 xvc]
    set_property CONFIG.C_DEBUG_MODE 2 $bridge
    connect_bd_intf_net [get_bd_intf_pins ctrl/M01_AXI] [get_bd_intf_pins xvc/S_AXI]
    connect_bd_net [get_bd_pins ps/pl_clk0] [get_bd_pins xvc/s_axi_aclk]
    connect_bd_net [get_bd_pins rst/peripheral_aresetn] [get_bd_pins xvc/s_axi_aresetn]
    assign_bd_address -target_address_space /ps/Data [get_bd_addr_segs xvc/S_AXI/Reg0] \
        -offset 0xA0010000 -range 4K
}

if {$mode in {ila xvc}} {
    set ila [create_bd_cell -type ip -vlnv xilinx.com:ip:system_ila:1.1 ila]
    set_property -dict {CONFIG.C_NUM_MONITOR_SLOTS 2 CONFIG.C_DATA_DEPTH 4096
        CONFIG.C_INPUT_PIPE_STAGES 2 CONFIG.C_SLOT_1_AXI_PROTOCOL AXI4LITE} $ila
    if {$mode eq "xvc"} {
        # Dùng ngõ quan sát riêng, không tách các chân khỏi interface AXI.
        set_property -dict {CONFIG.C_MON_TYPE MIX CONFIG.C_NUM_OF_PROBES 4} $ila
        foreach {idx sig} {0 start 1 done 2 auth_ok 3 err} {
            connect_bd_net [get_bd_pins aead/o_dma_$sig] [get_bd_pins ila/probe$idx]
        }
    }
    # Kênh W của AXI4-Lite mang khóa. Chỉ thu các giao dịch đọc trạng thái.
    puts "ILA ports: [get_bd_intf_pins ila/*]"
    set_property -dict {CONFIG.C_SLOT_1_AXI_W_SEL 0 CONFIG.C_SLOT_1_AXI_AW_SEL 0
        CONFIG.C_SLOT_1_AXI_B_SEL 0} $ila
    foreach {slot bus} {0 m_axi 1 s_axi} {
        puts "Tap $bus"
        connect_bd_intf_net [get_bd_intf_pins aead/$bus] [get_bd_intf_pins ila/SLOT_${slot}_AXI]
    }
    connect_bd_net [get_bd_pins ps/pl_clk0] [get_bd_pins ila/clk]
    connect_bd_net [get_bd_pins rst/peripheral_aresetn] [get_bd_pins ila/resetn]
}

# MY_IP chứa trang điều khiển 4 KiB, ddr_high chứa bộ đệm riêng của DMA.
assign_bd_address -target_address_space /ps/Data [get_bd_addr_segs aead/s_axi/*] -offset 0xA0000000 -range 4K
assign_bd_address -target_address_space /aead/m_axi [get_bd_addr_segs ps/SAXIGP2/HP0_DDR_HIGH] \
    -offset 0x800000000 -range 0x80000000
assign_bd_address
validate_bd_design
set hz [get_property CONFIG.FREQ_HZ [get_bd_pins ps/pl_clk0]]
if {abs($hz - 250000000) > 10000} {error "Unexpected PL clock: $hz"}
if {$mode in {ila xvc}} {report_property -file ila-config.rpt $ila}
if {$mode eq "xvc"} {report_property -file bridge-config.rpt $bridge}
save_bd_design
set bd [get_files $project/il2.srcs/sources_1/bd/soc/soc.bd]
generate_target all $bd
make_wrapper -files $bd -top
add_files -norecurse $project/il2.gen/sources_1/bd/soc/hdl/soc_wrapper.v
set_property top soc_wrapper [current_fileset]
update_compile_order -fileset sources_1

launch_runs synth_1 -jobs 3
wait_on_run synth_1
if {[get_property PROGRESS [get_runs synth_1]] ne "100%"} {error "Synthesis failed"}
launch_runs impl_1 -to_step write_bitstream -jobs 3
wait_on_run impl_1
if {[get_property PROGRESS [get_runs impl_1]] ne "100%"} {error "Implementation failed"}
open_run impl_1
report_clocks -file clocks.rpt
report_route_status -file route.rpt
report_utilization -file utilization.rpt
report_utilization -hierarchical -hierarchical_min_primitive_count 0 -file hierarchy.rpt
report_timing_summary -delay_type min_max -max_paths 10 -report_unconstrained -file timing.rpt
foreach kind {setup hold} {
    set path [get_timing_paths -$kind -max_paths 1]
    puts "SOC $kind [get_property SLACK $path]"
}
if {$mode in {ila xvc}} {write_debug_probes -force $out/il2.ltx}
file copy $project/il2.runs/impl_1/soc_wrapper.bit $out/il2.bit
write_hw_platform -fixed -include_bit -file $out/il2.xsa

# Phần cấu hình cho FPGA Manager trên ZynqMP cần đảo thứ tự byte.
set bif [open il2.bif w]
puts $bif {all: { il2.bit }}
close $bif
exec bootgen -arch zynqmp -image il2.bif -process_bitstream bin -w on > bootgen.log 2>@1
if {![file exists il2.bit.bin]} {error "No FPGA Manager image"}
close_project
