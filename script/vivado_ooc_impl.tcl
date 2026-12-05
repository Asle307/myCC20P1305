# Non-project out-of-context synthesis and implementation for one DMA variant.

set_param general.maxThreads 4

if {$argc != 5} {
    error "usage: vivado_ooc_impl.tcl <top> <part> <period_ns> <variant> <out_dir>"
}

lassign $argv top part period variant out_dir
file mkdir $out_dir

set rtl_files [list \
    rtl/cc20_qr.v \
    rtl/cc20_round.v \
    rtl/aead_ks_fifo.v \
    rtl/cc20_d4.v \
    rtl/p1305_dsp_mac.v \
    rtl/aead_engine_dsp.v \
    rtl/cc20_2qr.v \
    rtl/p1305_nodsp_heaps.v \
    rtl/p1305_nodsp_tables.v \
    rtl/p1305_nodsp.v \
    rtl/aead_engine_nodsp.v \
    rtl/aead_dma.v \
    rtl/${top}.v]

read_verilog $rtl_files

set extra_synth_args [list]
switch -- $variant {
    v1_dsp_bram {}
    v2_dsp_nobram { lappend extra_synth_args -max_bram 0 }
    v3_nodsp_bram { lappend extra_synth_args -max_dsp 0 }
    v4_nodsp_nobram {
        lappend extra_synth_args -max_dsp 0
        lappend extra_synth_args -max_bram 0
    }
    default { error "unknown variant: $variant" }
}
if {[string match "xck*" $part]} {
    lappend extra_synth_args -max_uram 0
}

synth_design -top $top -part $part -mode out_of_context {*}$extra_synth_args
create_clock -name i_clk -period $period [get_ports {i_clk}]
opt_design
place_design
phys_opt_design
route_design

proc first_slack {kind} {
    set paths [get_timing_paths -$kind -max_paths 1]
    if {[llength $paths] == 0} {
        error "no $kind timing path was reported"
    }
    return [get_property SLACK [lindex $paths 0]]
}

set wns [first_slack setup]
set whs [first_slack hold]

report_utilization -file [file join $out_dir utilization.rpt]
report_utilization -hierarchical -file [file join $out_dir utilization_hier.rpt]
report_timing_summary -delay_type min_max -report_unconstrained -max_paths 10 \
    -file [file join $out_dir timing_summary.rpt]
report_timing -sort_by slack -max_paths 15 -input_pins -routable_nets \
    -file [file join $out_dir timing_paths.rpt]

set setup_path [lindex [get_timing_paths -setup -max_paths 1] 0]
set hold_path [lindex [get_timing_paths -hold -max_paths 1] 0]
set metrics [open [file join $out_dir metrics.txt] w]
puts $metrics "period_ns=$period"
puts $metrics "wns_ns=$wns"
puts $metrics "whs_ns=$whs"
puts $metrics "setup_startpoint=[get_property STARTPOINT_PIN $setup_path]"
puts $metrics "setup_endpoint=[get_property ENDPOINT_PIN $setup_path]"
puts $metrics "setup_datapath_delay_ns=[get_property DATAPATH_DELAY $setup_path]"
puts $metrics "hold_startpoint=[get_property STARTPOINT_PIN $hold_path]"
puts $metrics "hold_endpoint=[get_property ENDPOINT_PIN $hold_path]"
close $metrics

puts "OOC_RESULT top=$top part=$part variant=$variant period_ns=$period wns_ns=$wns whs_ns=$whs out_dir=$out_dir"
