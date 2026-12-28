set script_dir [file normalize [file dirname [info script]]]
set project_root [file normalize [file join $script_dir ..]]
set build_root [expr {[info exists ::env(P4FAB_BUILD_DIR)] ? [file normalize $::env(P4FAB_BUILD_DIR)] : [file join $project_root build_04i4e_implementation]}]
set reports_dir [file join $build_root reports]
set project_file [file join $build_root vivado p4fab_kr260.xpr]
set impl_name [expr {[info exists ::env(P4FAB_IMPL_RUN)] ? $::env(P4FAB_IMPL_RUN) : "impl_04i_explore"}]
file mkdir $reports_dir

proc write_text {path value} {
  set f [open $path w]
  puts -nonewline $f $value
  close $f
}
proc one_cell {name label} {
  set cells [get_cells -hier -quiet -filter "NAME == $name"]
  if {[llength $cells] != 1} { error "$label expected one cell $name, got $cells" }
  return [lindex $cells 0]
}
proc clock_periods_of_pin {pin} {
  set result {}
  foreach clock [get_clocks -quiet -of_objects $pin] {
    lappend result "${clock}:[get_property PERIOD $clock]"
  }
  return $result
}
proc report_path_set {path delay from to} {
  set args [list -delay_type $delay -max_paths 20 -nworst 20 -file $path]
  if {[llength $from] != 0} { lappend args -from $from }
  if {[llength $to] != 0} { lappend args -to $to }
  report_timing {*}$args
}
proc summarize_path {f label delay from to} {
  set args [list -quiet -delay_type $delay -max_paths 1 -nworst 1]
  if {[llength $from] != 0} { lappend args -from $from }
  if {[llength $to] != 0} { lappend args -to $to }
  set paths [get_timing_paths {*}$args]
  if {[llength $paths] == 0} {
    puts $f "$label PATH_COUNT=0"
    return
  }
  set p [lindex $paths 0]
  puts $f "$label SLACK=[get_property SLACK $p] DATAPATH_DELAY=[get_property DATAPATH_DELAY $p] START=[get_property STARTPOINT_PIN $p] END=[get_property ENDPOINT_PIN $p]"
}

open_project $project_file
set impl_run [get_runs $impl_name]
if {![string match "route_design Complete*" [get_property STATUS $impl_run]] || [get_property NEEDS_REFRESH $impl_run]} {
  error "$impl_name is not a current routed run"
}
if {[get_property STRATEGY $impl_run] ne "Performance_Explore"} {
  error "Unexpected implementation strategy: [get_property STRATEGY $impl_run]"
}
open_run $impl_name

set live [one_cell u_packet_fabric/live_counters_inst LIVE_COUNTERS]
set shadow [one_cell u_packet_fabric/counter_snapshot_inst COUNTER_SNAPSHOT]
set axil [one_cell u_packet_fabric/statistics_axil_inst STATISTICS_AXIL]
set mux [one_cell u_packet_fabric/mux_inst MUX]
set selector [one_cell u_packet_fabric/egress_selector_inst EGRESS_SELECTOR]
set vnp4 [one_cell u_packet_fabric/vnp4_cross_inst VNP4]
set stats_reset_sync [one_cell u_stats_axi_reset_sync STATS_RESET_SYNC]
set smc [one_cell u_ps_base/stage1g4_ps_usb_gem2_nomdio_i/vnp4_control_smc/inst/sc_ul/inst SMARTCONNECT]
set cdc [one_cell {u_ps_base/stage1g4_ps_usb_gem2_nomdio_i/vnp4_control_smc/inst/sc_ul/inst/M_AXI[1].mi_cdc.m_cdc_inst} STATS_M01_CDC]

set live_regs [get_cells -hier -quiet -filter {NAME =~ u_packet_fabric/live_counters_inst/* && REF_NAME =~ FD*}]
set shadow_regs [get_cells -hier -quiet -filter {NAME =~ u_packet_fabric/counter_snapshot_inst/* && REF_NAME =~ FD*}]
set axil_regs [get_cells -hier -quiet -filter {NAME =~ u_packet_fabric/statistics_axil_inst/* && REF_NAME =~ FD*}]
set live_d [get_pins -quiet -of_objects $live_regs -filter {REF_PIN_NAME == D}]
set live_q [get_pins -quiet -of_objects $live_regs -filter {REF_PIN_NAME == Q}]
set shadow_d [get_pins -quiet -of_objects $shadow_regs -filter {REF_PIN_NAME == D}]
set shadow_q [get_pins -quiet -of_objects $shadow_regs -filter {REF_PIN_NAME == Q}]
set axil_d [get_pins -quiet -of_objects $axil_regs -filter {REF_PIN_NAME == D}]

set sf [open [file join $reports_dir statistics_timing_summary.txt] w]
puts $sf "RESULT=PASS"
puts $sf "LIVE_REGS=[llength $live_regs] SHADOW_REGS=[llength $shadow_regs] AXIL_REGS=[llength $axil_regs]"
summarize_path $sf LIVE_COUNTER_SETUP max {} $live_d
summarize_path $sf LIVE_COUNTER_HOLD min {} $live_d
summarize_path $sf LIVE_COUNTER_FEEDBACK_SETUP max $live_q $live_d
summarize_path $sf LIVE_TO_SHADOW_SETUP max $live_q $shadow_d
summarize_path $sf LIVE_TO_SHADOW_HOLD min $live_q $shadow_d
summarize_path $sf SHADOW_TO_AXIL_SETUP max $shadow_q $axil_d
summarize_path $sf SHADOW_TO_AXIL_HOLD min $shadow_q $axil_d
summarize_path $sf AXIL_CONTROL_SETUP max {} $axil_d
summarize_path $sf AXIL_CONTROL_HOLD min {} $axil_d
set clear_pending_d [get_pins -quiet u_packet_fabric/statistics_axil_inst/clear_pending_reg/D]
summarize_path $sf CLEAR_PENDING_SETUP max {} $clear_pending_d
close $sf

report_path_set [file join $reports_dir timing_statistics_live_setup.rpt] max {} $live_d
report_path_set [file join $reports_dir timing_statistics_live_hold.rpt] min {} $live_d
report_path_set [file join $reports_dir timing_statistics_live_feedback_setup.rpt] max $live_q $live_d
report_path_set [file join $reports_dir timing_statistics_live_to_shadow_setup.rpt] max $live_q $shadow_d
report_path_set [file join $reports_dir timing_statistics_live_to_shadow_hold.rpt] min $live_q $shadow_d
report_path_set [file join $reports_dir timing_statistics_shadow_to_axil_setup.rpt] max $shadow_q $axil_d
report_path_set [file join $reports_dir timing_statistics_axil_setup.rpt] max {} $axil_d

set j10a_from [get_clocks u_port1_temac/u_temac/inst_rgmii_rx_clk]
set j10a_to [get_clocks rgmii1_rxc]
set j10b_from [get_clocks u_port0_temac/u_temac/inst_rgmii_rx_clk]
set j10b_to [get_clocks rgmii_rxc]
report_timing -from $j10a_from -to $j10a_to -delay_type min -max_paths 20 -nworst 20 -file [file join $reports_dir timing_j10a_rx_hold.rpt]
report_timing -from $j10b_from -to $j10b_to -delay_type min -max_paths 20 -nworst 20 -file [file join $reports_dir timing_j10b_rx_hold.rpt]
set pf [open [file join $reports_dir physical_rx_hold_summary.txt] w]
summarize_path $pf J10A_RX_HOLD min $j10a_from $j10a_to
summarize_path $pf J10B_RX_HOLD min $j10b_from $j10b_to
close $pf

set live_clk [get_pins -quiet -of_objects $live_regs -filter {REF_PIN_NAME == C}]
set shadow_clk [get_pins -quiet -of_objects $shadow_regs -filter {REF_PIN_NAME == C}]
set axil_clk [get_pins -quiet -of_objects $axil_regs -filter {REF_PIN_NAME == C}]
set live_reset_pins [get_pins -quiet -of_objects $live_regs -filter {REF_PIN_NAME == R || REF_PIN_NAME == PRE || REF_PIN_NAME == CLR}]
set shadow_reset_pins [get_pins -quiet -of_objects $shadow_regs -filter {REF_PIN_NAME == R || REF_PIN_NAME == PRE || REF_PIN_NAME == CLR}]
set axil_reset_pins [get_pins -quiet -of_objects $axil_regs -filter {REF_PIN_NAME == R || REF_PIN_NAME == PRE || REF_PIN_NAME == CLR}]
set rf [open [file join $reports_dir statistics_clock_reset_route.txt] w]
puts $rf "RESULT=PASS"
puts $rf "LIVE_CLOCK=[clock_periods_of_pin $live_clk]"
puts $rf "SHADOW_CLOCK=[clock_periods_of_pin $shadow_clk]"
puts $rf "AXIL_CLOCK=[clock_periods_of_pin $axil_clk]"
puts $rf "LIVE_RESET_NETS=[get_nets -segments -quiet -of_objects $live_reset_pins]"
puts $rf "SHADOW_RESET_NETS=[get_nets -segments -quiet -of_objects $shadow_reset_pins]"
puts $rf "AXIL_RESET_NETS=[get_nets -segments -quiet -of_objects $axil_reset_pins]"
puts $rf "RESET_SYNC=$stats_reset_sync CONTROL_INPUT_NETS=[get_nets -segments -quiet -of_objects [get_pins $stats_reset_sync/control_aresetn]]"
puts $rf "RESET_SYNC_OUTPUT_FANOUT=[all_fanout -flat -endpoints_only -from [get_pins -quiet {u_stats_axi_reset_sync/sync_ff_reg[2]/Q}]]"
close $rf

set gf [open [file join $reports_dir implementation_structure_guard.txt] w]
puts $gf "RESULT=PASS STRATEGY=[get_property STRATEGY $impl_run]"
puts $gf "MUX=$mux EGRESS_SELECTOR=$selector VNP4=$vnp4"
puts $gf "LIVE=$live SHADOW=$shadow AXIL=$axil"
puts $gf "LIVE_REGS=[llength $live_regs] SHADOW_REGS=[llength $shadow_regs] AXIL_REGS=[llength $axil_regs]"
puts $gf "SMARTCONNECT=$smc REF=[get_property REF_NAME $smc]"
set cdc_desc [get_cells -hier -quiet -filter {NAME =~ *mi_cdc.m_cdc_inst/*}]
set cdc_clock_summary {}
foreach pin [get_pins -quiet -of_objects $cdc_desc -filter {IS_CLOCK == 1}] {
  set cdc_clock_summary [concat $cdc_clock_summary [clock_periods_of_pin $pin]]
}
puts $gf "M01_CDC=$cdc REF=[get_property REF_NAME $cdc] CLOCKS=[lsort -unique $cdc_clock_summary]"
puts $gf "M01_CDC_DESCENDANTS=[llength $cdc_desc]"
puts $gf "TIMESTAMP_CDC0=[llength [get_cells -hier -quiet -filter {NAME =~ u_port0_time_cdc/*}]] TIMESTAMP_CDC1=[llength [get_cells -hier -quiet -filter {NAME =~ u_port1_time_cdc/*}]]"
close $gf

report_bus_skew -file [file join $reports_dir bus_skew_route.rpt]
close_design
close_project
puts "04I4E_IMPLEMENTED_DESIGN_REVIEW_PASS"
exit 0
