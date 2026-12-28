set repo $::env(DFX_REPO)
set run $::env(DFX_RUN)
set p4 $::env(DFX_P4_SOURCE)
set threads $::env(DFX_THREADS)
set part xck26-sfvc784-2LV-c
set build [file join $run build]
set reports [file join $run reports]
set artifacts [file join $run artifacts]
set dfx_addr_width $::env(P4FAB_DFX_ADDR_WIDTH)
file mkdir $build $reports $artifacts [file join $build generated_ip]
set_param general.maxThreads $threads
set tf [open [file join $run build_times.tsv] a]
puts $tf "vivado_threads\t$threads\t[clock milliseconds]"
close $tf
proc stamp {label} { global run; set f [open [file join $run build_times.tsv] a]; puts $f "$label\t[clock milliseconds]"; close $f }

set wrapper [file join $repo rtl dfx p4fab_vnp4_dfx_rm.sv]
stamp p4_vnp4_start
create_project dfx_rm_ip [file join $build ip] -part $part -force
set_property target_language Verilog [current_project]
create_ip -name vitis_net_p4 -vendor xilinx.com -library ip -version 2.5 -module_name vitis_net_p4_core -dir [file join $build generated_ip]
set ip [get_ips vitis_net_p4_core]
set p4info [file join $run p4info p4fab.p4info.json]
set_property -dict [list CONFIG.P4_FILE $p4 CONFIG.P4C_ARGS "--p4runtime-files $p4info --p4runtime-format json" CONFIG.EXDES_SELECT false CONFIG.AXIS_CLK_FREQ_MHZ 125.0 CONFIG.PKT_RATE 125.0 CONFIG.TDATA_NUM_BYTES 4 CONFIG.CAM_MEM_CLK_ENABLE 1 CONFIG.CAM_MEM_CLK_FREQ_MHZ 125.0 CONFIG.USER_META_DATA_WIDTH 98 CONFIG.RESTORE_METADATA_PORTS true] $ip
source [file join $repo tcl vnp4_table_ram_style_policy.tcl]
::p4fab::vnp4_ram_style::apply_to_ip $ip
generate_target all $ip
stamp p4_vnp4_generated
synth_ip $ip
stamp p4_vnp4_synthesized
report_ip_status -file [file join $reports ip_status.rpt]
set xci [get_property IP_FILE $ip]
set f [open [file join $artifacts xci_path.txt] w]; puts $f $xci; close $f
set main_json [file join [file dirname $xci] main.json]
foreach f [list $xci $main_json $p4info] { if {![file isfile $f]} { error "missing generated output $f" } }
set addr_width [get_property CONFIG.S_AXI_ADDR_WIDTH $ip]
if {![string is integer -strict $addr_width] || $addr_width < 1 || $addr_width > $dfx_addr_width} {
  error "generated address width $addr_width is outside 1..$dfx_addr_width"
}
set aperture [expr {wide(1) << $addr_width}]
if {$aperture > $::env(P4FAB_VNP4_PLATFORM_RANGE)} { error "generated aperture exceeds static platform aperture: $aperture" }
set f [open [file join $run runtime-config.env] w]
puts $f [format "P4FAB_GENERATED_APERTURE=0x%X" $aperture]
puts $f "P4FAB_GENERATED_ADDR_WIDTH=$addr_width"
puts $f "P4FAB_DFX_ADDR_WIDTH=$dfx_addr_width"
puts $f "P4FAB_TARGET_CONFIG_HEADER=vitis_net_p4_core_defs.h"
puts $f "P4FAB_TARGET_CONFIG_SYMBOL=XilVitisNetP4TargetConfig_vitis_net_p4_core"
close $f
close_project

stamp rm_ooc_start
create_project -in_memory -part $part
read_verilog -sv $wrapper
read_ip $xci
generate_target all [get_ips vitis_net_p4_core]
synth_ip [get_ips vitis_net_p4_core]
synth_design -top p4fab_vnp4_dfx_rm -mode out_of_context -part $part \
  -generic DFX_ADDR_WIDTH=$dfx_addr_width -generic VNP4_ADDR_WIDTH=$addr_width
report_utilization -file [file join $reports rm_ooc_utilization.rpt]
set pf [open [file join $reports rm_top_ports.txt] w]
foreach p [lsort [get_ports]] { puts $pf "$p WIDTH=[get_property BUS_WIDTH $p] DIR=[get_property DIRECTION $p]" }
close $pf
write_checkpoint -force [file join $artifacts rm_synth.dcp]
stamp rm_ooc_end
puts DFX_RM_GENERATION_PASS
exit
