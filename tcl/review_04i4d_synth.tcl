if {$argc != 2} {
  error "usage: review_04i4d_synth.tcl <project.xpr> <reports_dir>"
}

set project_file [file normalize [lindex $argv 0]]
set reports_dir [file normalize [lindex $argv 1]]
file mkdir $reports_dir

open_project $project_file
if {[get_property STATUS [get_runs synth_1]] ne "synth_design Complete!"} {
  error "synth_1 is not complete: [get_property STATUS [get_runs synth_1]]"
}
open_run synth_1

proc one_cell {name label} {
  set cells [get_cells -hier -quiet -filter "NAME == $name"]
  if {[llength $cells] != 1} { error "$label expected one cell '$name', got '$cells'" }
  return [lindex $cells 0]
}

proc descendant_leaf_cells {root} {
  return [get_cells -hier -quiet -filter "NAME =~ $root/* && IS_PRIMITIVE"]
}

proc clocks_of_root {root} {
  set leaves [descendant_leaf_cells $root]
  set clock_pins [get_pins -quiet -of_objects $leaves -filter {REF_PIN_NAME == C || REF_PIN_NAME == CLK || REF_PIN_NAME == WCLK || REF_PIN_NAME == RCLK}]
  return [lsort -unique [get_clocks -quiet -of_objects $clock_pins]]
}

set live_root u_packet_fabric/live_counters_inst
set shadow_root u_packet_fabric/counter_snapshot_inst
set axil_root u_packet_fabric/statistics_axil_inst
set live [one_cell $live_root LIVE_COUNTERS]
set shadow [one_cell $shadow_root COUNTER_SNAPSHOT]
set axil [one_cell $axil_root STATISTICS_AXIL]

set pf [open [file join $reports_dir statistics_block_preservation.txt] w]
puts $pf "RESULT=PASS"
foreach {label cell expected_ref} [list LIVE $live p4fab_live_counters SHADOW $shadow p4fab_counter_snapshot AXIL $axil p4fab_statistics_axil] {
  set ref [get_property ORIG_REF_NAME $cell]
  if {$ref eq ""} { set ref [get_property REF_NAME $cell] }
  puts $pf "$label CELL=$cell REF=$ref"
  if {$ref ne $expected_ref} { close $pf; error "$label ref expected $expected_ref, got $ref" }
}

foreach {label root min_ff} [list LIVE $live_root 832 SHADOW $shadow_root 832 AXIL $axil_root 1] {
  set leaves [descendant_leaf_cells $root]
  set ffs [get_cells -hier -quiet -filter "NAME =~ $root/* && REF_NAME =~ FD*"]
  puts $pf "$label LEAF_COUNT=[llength $leaves] FF_COUNT=[llength $ffs]"
  if {[llength $ffs] < $min_ff} { close $pf; error "$label sequential state unexpectedly small: [llength $ffs]" }
}

set required_patterns {
  *ingress_packets_reg* *ingress_bytes_reg* *egress_packets_reg* *egress_bytes_reg*
  *p4_drop_packets_reg* *shadow_ingress_packets_reg* *shadow_ingress_bytes_reg*
  *shadow_egress_packets_reg* *shadow_egress_bytes_reg* *shadow_p4_drop_packets_reg*
  *clear_pending_reg*
}
set all_cells [get_cells -hier -quiet]
foreach pattern $required_patterns {
  set matches {}
  foreach cell $all_cells {
    if {[string match $pattern $cell]} { lappend matches $cell }
  }
  puts $pf "PATTERN=$pattern COUNT=[llength $matches] SAMPLE=[lrange $matches 0 7]"
  if {[llength $matches] == 0} { close $pf; error "Required statistics state missing: $pattern" }
}
close $pf

set expected_gtx_clock clk_out1_stage1g4_clk_wiz
set live_clocks [clocks_of_root $live_root]
set shadow_clocks [clocks_of_root $shadow_root]
set axil_clocks [clocks_of_root $axil_root]
set cf [open [file join $reports_dir statistics_clock_reset_synth.txt] w]
puts $cf "LIVE_CLOCKS=$live_clocks"
puts $cf "SHADOW_CLOCKS=$shadow_clocks"
puts $cf "AXIL_CLOCKS=$axil_clocks"
foreach {label clocks} [list LIVE $live_clocks SHADOW $shadow_clocks AXIL $axil_clocks] {
  if {[llength $clocks] != 1 || [lindex $clocks 0] ne $expected_gtx_clock} {
    close $cf
    error "$label is not exclusively on $expected_gtx_clock: $clocks"
  }
}

set reset_sync [one_cell u_stats_axi_reset_sync STATS_AXI_RESET_SYNC]
proc async_reset_pins_of_root {root} {
  set ffs [get_cells -hier -quiet -filter "NAME =~ $root/* && REF_NAME =~ FD*"]
  return [get_pins -quiet -of_objects $ffs -filter {REF_PIN_NAME == CLR || REF_PIN_NAME == PRE}]
}
set packet_reset_pins [async_reset_pins_of_root $live_root]
set shadow_reset_pins [async_reset_pins_of_root $shadow_root]
set axil_reset_pins [async_reset_pins_of_root $axil_root]
set sync_ffs [get_cells -hier -quiet -filter {NAME =~ u_stats_axi_reset_sync/sync_ff_reg* && REF_NAME =~ FD*}]
set sync_reset_pins [get_pins -quiet -of_objects $sync_ffs -filter {REF_PIN_NAME == CLR || REF_PIN_NAME == PRE}]
set sync_q_pins [get_pins -quiet -of_objects $sync_ffs -filter {REF_PIN_NAME == Q}]
foreach {label pins} [list LIVE_RESET $packet_reset_pins SHADOW_RESET $shadow_reset_pins AXIL_RESET $axil_reset_pins RESET_SYNC_FF $sync_reset_pins] {
  set nets [lsort -unique [get_nets -segments -quiet -of_objects $pins]]
  puts $cf "$label PIN_COUNT=[llength $pins] NETS=$nets"
  if {[llength $pins] == 0 || [llength $nets] == 0} { close $cf; error "$label connection missing" }
}
set packet_reset_nets [lsort -unique [get_nets -segments -quiet -of_objects $packet_reset_pins]]
set shadow_reset_nets [lsort -unique [get_nets -segments -quiet -of_objects $shadow_reset_pins]]
set axil_reset_nets [lsort -unique [get_nets -segments -quiet -of_objects $axil_reset_pins]]
set sync_reset_nets [lsort -unique [get_nets -segments -quiet -of_objects $sync_reset_pins]]
set control_reset_pin [get_pins -quiet u_ps_base/stage1g4_ps_usb_gem2_nomdio_i/ps/pl_resetn0]
set control_reset_nets [get_nets -segments -quiet -of_objects $control_reset_pin]
set packet_shadow_common {}
foreach n $packet_reset_nets { if {[lsearch -exact $shadow_reset_nets $n] >= 0} { lappend packet_shadow_common $n } }
set control_sync_sources {}
foreach segment $control_reset_nets {
  if {[string match *u_stats_axi_reset_sync/control_aresetn* $segment]} {
    lappend control_sync_sources $segment
  }
}
set axil_reset_fanin [all_fanin -flat -quiet -to $axil_reset_pins]
set sync_q_in_axil_fanin {}
foreach p $sync_q_pins { if {[lsearch -exact $axil_reset_fanin $p] >= 0} { lappend sync_q_in_axil_fanin $p } }
puts $cf "PACKET_SHADOW_RESET_COMMON=$packet_shadow_common"
puts $cf "AXIL_RESET_FANIN_SYNC_Q=$sync_q_in_axil_fanin"
puts $cf "CONTROL_SYNC_FANIN=$control_sync_sources CONTROL_RESET_NETS=$control_reset_nets"
if {[llength $packet_shadow_common] == 0 || [llength $sync_q_in_axil_fanin] == 0 || [llength $control_sync_sources] == 0} {
  close $cf
  error "Statistics reset topology mismatch"
}
set packet_axil_common {}
foreach n $packet_reset_nets { if {[lsearch -exact $axil_reset_nets $n] >= 0} { lappend packet_axil_common $n } }
puts $cf "PACKET_AXI_RESET_COMMON=$packet_axil_common"
if {[llength $packet_axil_common] != 0} { close $cf; error "Packet reset unexpectedly reaches AXI protocol reset" }
puts $cf "RESULT=PASS"
close $cf

set smc_root u_ps_base/stage1g4_ps_usb_gem2_nomdio_i/vnp4_control_smc/inst/sc_ul/inst
set smc [one_cell $smc_root SMARTCONNECT_ULTRALITE]
set cdc_cells {}
foreach cell $all_cells {
  if {[string first "$smc_root/M_AXI\[1\].mi_cdc" $cell] == 0} { lappend cdc_cells $cell }
}
set tf [open [file join $reports_dir smartconnect_synthesized_topology.txt] w]
puts $tf "SMARTCONNECT=$smc REF=[get_property ORIG_REF_NAME $smc]"
puts $tf "M01_CDC_CELL_COUNT=[llength $cdc_cells]"
if {[llength $cdc_cells] == 0} { close $tf; error "SmartConnect M01 CDC hierarchy missing" }
set cdc_root_name "$smc_root/M_AXI\[1\].mi_cdc.m_cdc_inst"
set cdc_root [one_cell $cdc_root_name SMARTCONNECT_M01_CDC]
puts $tf "CDC_ROOT=$cdc_root REF=[get_property ORIG_REF_NAME $cdc_root]"
set cdc_clocks [clocks_of_root $cdc_root_name]
puts $tf "CDC_CLOCKS=$cdc_clocks"
if {[lsearch -exact $cdc_clocks clk_pl_0] < 0 || [lsearch -exact $cdc_clocks $expected_gtx_clock] < 0} {
  close $tf
  error "SmartConnect M01 CDC does not contain both control and gtx clocks: $cdc_clocks"
}
set xpm_cells {}
foreach cell $cdc_cells {
  set ref [get_property REF_NAME $cell]
  set orig [get_property ORIG_REF_NAME $cell]
  if {[string match *xpm_cdc* $ref] || [string match *xpm_cdc* $orig] || [string match *async* $cell]} {
    lappend xpm_cells "${cell}(ref=$ref,orig=$orig)"
  }
}
puts $tf "ASYNC_XPM_EVIDENCE_COUNT=[llength $xpm_cells]"
foreach item [lrange $xpm_cells 0 39] { puts $tf "ASYNC_XPM_EVIDENCE=$item" }
if {[llength $xpm_cells] == 0} { close $tf; error "No async/XPM structure found in SmartConnect M01 CDC" }
puts $tf "RESULT=PASS"
close $tf

set af [open [file join $reports_dir address_map_synth.txt] w]
set hwh_files [glob -nocomplain [file join [file dirname $project_file] p4fab_kr260.gen sources_1 bd stage1g4_ps_usb_gem2_nomdio hw_handoff *.hwh]]
if {[llength $hwh_files] != 1} { close $af; error "Expected one generated HWH, got $hwh_files" }
set hwh_file [lindex $hwh_files 0]
set hwh_handle [open $hwh_file r]
set hwh_text [read $hwh_handle]
close $hwh_handle
set vnp4_hwh_ok [regexp {BASEVALUE="0xA0000000"[^>]*HIGHVALUE="0xA0001FFF"[^>]*INSTANCE="M_AXI_VNP4"} $hwh_text]
set stats_hwh_ok [regexp {BASEVALUE="0xA0002000"[^>]*HIGHVALUE="0xA0002FFF"[^>]*INSTANCE="M_AXI_STATS"} $hwh_text]
if {!$vnp4_hwh_ok || !$stats_hwh_ok} { close $af; error "Generated HWH address map mismatch" }
puts $af "SOURCE=generated BD/HWH used by completed synth_1"
puts $af "VNP4_BASE=0xA0000000 VNP4_HIGH=0xA0001FFF RANGE=0x2000"
puts $af "STATS_BASE=0xA0002000 STATS_HIGH=0xA0002FFF RANGE=0x1000"
puts $af "BD_READBACK=[file join $reports_dir statistics_bd_readback.txt]"
puts $af "HWH=$hwh_file VNP4_MATCH=$vnp4_hwh_ok STATS_MATCH=$stats_hwh_ok"
puts $af "RESULT=PASS"
close $af

close_design
close_project
puts "04I4D_SYNTHESIZED_DESIGN_REVIEW_PASS"
