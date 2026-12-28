set repo [file normalize $::env(DFX_STATIC_REPO)]
set run [file normalize $::env(DFX_STATIC_RUN)]
set project [file normalize $::env(DFX_STATIC_PROJECT)]
set xci [file normalize $::env(DFX_STATIC_XCI)]
set threads $::env(DFX_STATIC_THREADS)
set reports [file join $run reports]
set artifacts [file join $run artifacts]
set part xck26-sfvc784-2LV-c
set rp_path u_packet_fabric/u_vnp4_rp
set dfx_addr_width $::env(P4FAB_DFX_ADDR_WIDTH)
set expected_boundary $::env(P4FAB_EXPECTED_RP_BOUNDARY)
set generation_text $::env(P4FAB_GENERATION)
if {![regexp {^0[xX][0-9a-fA-F]{8}$} $generation_text]} {
  error "P4FAB_GENERATION must be an explicit 32-bit hexadecimal value: $generation_text"
}
set generation [expr {wide($generation_text)}]
set vnp4_addr_width 0
set_param general.maxThreads $threads
foreach f [list $project $xci] { if {![file isfile $f]} { error "missing source-first input $f" } }

# Build the matching initial RM directly from the XCI produced in this run.
create_project -in_memory -part $part
read_verilog -sv [file join $repo rtl dfx p4fab_vnp4_dfx_rm.sv]
read_ip $xci
generate_target all [get_ips vitis_net_p4_core]
synth_ip [get_ips vitis_net_p4_core]
set vnp4_addr_width [get_property CONFIG.S_AXI_ADDR_WIDTH [get_ips vitis_net_p4_core]]
if {![string is integer -strict $vnp4_addr_width] || $vnp4_addr_width < 1 || $vnp4_addr_width > $dfx_addr_width} {
  error "invalid initial RM address width $vnp4_addr_width for DFX width $dfx_addr_width"
}
synth_design -top p4fab_vnp4_dfx_rm -mode out_of_context -part $part \
  -generic DFX_ADDR_WIDTH=$dfx_addr_width -generic VNP4_ADDR_WIDTH=$vnp4_addr_width
set rm_ports [open [file join $reports rm_ports.txt] w]
foreach p [lsort [get_ports]] {
  puts $rm_ports "$p DIR=[get_property DIRECTION $p] WIDTH=[get_property BUS_WIDTH $p]"
}
close $rm_ports
report_utilization -file [file join $reports rm_synth_utilization.rpt]
write_checkpoint -force [file join $artifacts rm_initial_synth.dcp]
close_project

# Convert a freshly generated normal five-port project into the reset-capable
# DFX static project.  No generated historical project or DCP is read here.
open_project $project
set bd_file [get_files -quiet */stage1g4_ps_usb_gem2_nomdio.bd]
if {[llength $bd_file] != 1} { error "expected one platform BD: $bd_file" }
open_bd_design $bd_file
set smc [get_bd_cells vnp4_control_smc]
if {[get_property CONFIG.NUM_MI $smc] != 8} { error "unexpected baseline NUM_MI" }
set_property CONFIG.NUM_MI 9 $smc
set reset_port [create_bd_intf_port -mode Master -vlnv xilinx.com:interface:aximm_rtl:1.0 M_AXI_RESET]
set_property -dict [list CONFIG.PROTOCOL AXI4LITE CONFIG.ADDR_WIDTH 32 CONFIG.DATA_WIDTH 32 \
  CONFIG.READ_WRITE_MODE READ_WRITE CONFIG.HAS_BURST 0 CONFIG.HAS_LOCK 0 \
  CONFIG.HAS_CACHE 0 CONFIG.HAS_PROT 0 CONFIG.HAS_QOS 0 CONFIG.HAS_REGION 0] $reset_port
set control_clk [get_bd_ports control_clk_100m]
set_property CONFIG.FREQ_HZ [get_property CONFIG.FREQ_HZ $control_clk] $reset_port
set associated [get_property CONFIG.ASSOCIATED_BUSIF $control_clk]
set_property CONFIG.ASSOCIATED_BUSIF [join [concat [split $associated :] M_AXI_RESET] :] $control_clk
connect_bd_intf_net [get_bd_intf_pins $smc/M08_AXI] $reset_port
set reset_seg [get_bd_addr_segs -quiet -of_objects $reset_port]
if {[llength $reset_seg] != 1} { error "expected reset address segment: $reset_seg" }
assign_bd_address -force -target_address_space [get_bd_addr_spaces ps/Data] \
  -offset $::env(P4FAB_RST1_BASE) -range 4K $reset_seg
validate_bd_design
save_bd_design
generate_target all $bd_file
add_files -norecurse [make_wrapper -files $bd_file -top]
set amap [open [file join $reports address_map.txt] w]
foreach p {M_AXI_VNP4 M_AXI_STATS M_AXI_RESET} {
  set seg [get_bd_addr_segs -quiet -of_objects [get_bd_intf_ports $p]]
  puts $amap "$p OFFSET=[get_property OFFSET $seg] RANGE=[get_property RANGE $seg]"
}
foreach {label segment_name expected_offset expected_range} [list \
  VNP4 SEG_M_AXI_VNP4_Reg $::env(P4FAB_VNP4_PHYS_BASE) $::env(P4FAB_VNP4_PLATFORM_RANGE) \
  STATS SEG_M_AXI_STATS_Reg $::env(P4FAB_STATS_PHYS_BASE) $::env(P4FAB_STATS_PLATFORM_RANGE) \
  RESET SEG_M_AXI_RESET_Reg $::env(P4FAB_RST1_BASE) 0x1000] {
  set seg [get_bd_addr_segs -quiet ps/Data/$segment_name]
  if {[llength $seg] != 1} { close $amap; error "$label address segment not unique: $seg" }
  set actual_offset [get_property OFFSET $seg]
  set actual_range [get_property RANGE $seg]
  puts $amap "$label OFFSET=$actual_offset RANGE=$actual_range EXPECTED_OFFSET=$expected_offset EXPECTED_RANGE=$expected_range"
  if {[expr {wide($actual_offset) != wide($expected_offset) || wide($actual_range) != wide($expected_range)}]} {
    close $amap
    error "$label address mismatch actual=$actual_offset/$actual_range expected=$expected_offset/$expected_range"
  }
}
foreach {label segment_name expected} [list \
  GEM0_CONTROL SEG_gem0_csr_reg0 $::env(P4FAB_GEM0_CONTROL_BASE) \
  GEM0_FIFO SEG_gem0_pause_status_reg0 $::env(P4FAB_GEM0_FIFO_STATUS_BASE) \
  GEM0_CONFIG SEG_gem0_pause_config_reg0 $::env(P4FAB_GEM0_PAUSE_CONFIG_BASE) \
  GEM1_CONTROL SEG_gem1_csr_reg0 $::env(P4FAB_GEM1_CONTROL_BASE) \
  GEM1_FIFO SEG_gem1_pause_status_reg0 $::env(P4FAB_GEM1_FIFO_STATUS_BASE) \
  GEM1_CONFIG SEG_gem1_pause_config_reg0 $::env(P4FAB_GEM1_PAUSE_CONFIG_BASE)] {
  # OFFSET belongs to the mapped segment in the PS address space, not to the
  # target address block returned from the slave interface pin.
  set seg [get_bd_addr_segs -quiet ps/Data/$segment_name]
  if {[llength $seg] != 1} { error "$label mapped address segment not found: $seg" }
  puts $amap "$label OFFSET=[get_property OFFSET $seg] RANGE=[get_property RANGE $seg] EXPECTED=$expected"
  if {[expr {wide([get_property OFFSET $seg]) != wide($expected)}]} { error "$label address mismatch" }
}
close $amap

set clk_ip [get_ips stage1g4_clk_wiz]
set_property -dict [list CONFIG.CLKOUT1_DRIVES No_buffer CONFIG.CLKOUT2_DRIVES No_buffer] $clk_ip
reset_target all $clk_ip
generate_target all $clk_ip
# A fresh stop-after-BD project does not necessarily create a named OOC run
# for this IP.  The subsequent top synthesis consumes the regenerated target;
# do not depend on a run object inherited from a historical project.

set original_packet [get_files -quiet */rtl/five_port/p4fab_packet_fabric_5port.sv]
set original_top [get_files -quiet */rtl/five_port/p4fab_07d4v_top.sv]
if {[llength $original_packet] != 1 || [llength $original_top] != 1} {
  error "normal source guard failed packet=$original_packet top=$original_top"
}
remove_files [concat $original_packet $original_top]
add_files -norecurse [list \
  [file join $repo rtl five_port p4fab_axis_egress_selector_1to5.sv] \
  [file join $repo rtl five_port p4fab_axis_frame_drop_on_disable.sv] \
  [file join $repo rtl dfx p4fab_vnp4_dfx_rm_stub.sv] \
  [file join $repo rtl dfx p4fab_packet_fabric_5port_dfx.sv] \
  [file join $repo rtl dfx p4fab_dataplane_reset_controller.sv] \
  [file join $repo rtl dfx p4fab_reset_axil_csr.sv] \
  [file join $repo rtl dfx p4fab_software_reset_subsystem.sv] \
  [file join $repo rtl dfx p4fab_07d4v_top_dfx_reset.sv]]
set_property top p4fab_07d4v_top_dfx_reset [current_fileset]
set expected_generics "DFX_ADDR_WIDTH=$dfx_addr_width VNP4_ADDR_WIDTH=$vnp4_addr_width GENERATION=$generation"
set_property generic $expected_generics [current_fileset]
if {[get_property generic [current_fileset]] ne $expected_generics} {
  error "top generic propagation mismatch: [get_property generic [current_fileset]]"
}
update_compile_order -fileset sources_1
reset_run synth_1
launch_runs synth_1 -jobs $threads
wait_on_run synth_1
if {[get_property STATUS [get_runs synth_1]] ne {synth_design Complete!}} {
  error "static synthesis failed: [get_property STATUS [get_runs synth_1]]"
}
open_run synth_1
set rp [get_cells -quiet $rp_path]
set csr [get_cells -quiet u_software_reset/csr]
set ctl [get_cells -quiet u_software_reset/controller]
set boundary [llength [get_pins -quiet -of_objects $rp]]
if {[llength $rp] != 1 || $boundary != $expected_boundary || [llength $csr] != 1 || [llength $ctl] != 1} {
  error "static ABI failure rp=$rp boundary=$boundary csr=$csr controller=$ctl"
}
set_property HD.RECONFIGURABLE true $rp
set sf [open [file join $reports static_structure.txt] w]
puts $sf "RP=$rp BOUNDARY=$boundary HD.RECONFIGURABLE=[get_property HD.RECONFIGURABLE $rp]"
puts $sf "DFX_ADDR_WIDTH=$dfx_addr_width VNP4_ADDR_WIDTH=$vnp4_addr_width HARDWARE_ABI=$::env(P4FAB_HARDWARE_ABI)"
puts $sf "GENERATION_CONTRACT=$generation_text GENERATION_GENERIC=$generation"
puts $sf "RESET_CSR=$csr RESET_CONTROLLER=$ctl"
puts $sf "CLKOUT1_DRIVES=[get_property CONFIG.CLKOUT1_DRIVES $clk_ip]"
puts $sf "CLKOUT2_DRIVES=[get_property CONFIG.CLKOUT2_DRIVES $clk_ip]"
close $sf
report_utilization -hierarchical -hierarchical_depth 5 -file [file join $reports static_synth_utilization.rpt]
report_timing_summary -file [file join $reports static_synth_timing.rpt]
write_checkpoint -force [file join $artifacts static_reset_synth.dcp]
close_project
puts DFX_STATIC_PREPARE_PASS
exit
