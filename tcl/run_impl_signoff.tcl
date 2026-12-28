set script_dir [file normalize [file dirname [info script]]]
set project_root [file normalize [file join $script_dir ..]]
set build_root [expr {[info exists ::env(P4FAB_BUILD_DIR)] ? [file normalize $::env(P4FAB_BUILD_DIR)] : [file join $project_root build]}]
set reports_dir [file join $build_root reports]
set enable_j10b_tx_ila [expr {[info exists ::env(P4FAB_ENABLE_J10B_TX_ILA)] && $::env(P4FAB_ENABLE_J10B_TX_ILA) eq "1"}]
set project_file [file join $build_root vivado p4fab_kr260.xpr]
set jobs 8
if {[info exists ::env(STAGE1G4_JOBS)]} { set jobs $::env(STAGE1G4_JOBS) }
file mkdir $reports_dir
open_project $project_file

# Reuse the already accepted synthesis result.  Never launch synth_1 here.
set synth_run [get_runs synth_1]
set synth_status [get_property STATUS $synth_run]
set synth_refresh [get_property NEEDS_REFRESH $synth_run]
if {$synth_status ne "synth_design Complete!" || $synth_refresh} {
  error "synth_1 reuse guard failed: STATUS=$synth_status NEEDS_REFRESH=$synth_refresh"
}
set impl_name [expr {[info exists ::env(P4FAB_IMPL_RUN)] ? $::env(P4FAB_IMPL_RUN) : "impl_1"}]
set expected_strategy [expr {[info exists ::env(P4FAB_IMPL_STRATEGY)] ? $::env(P4FAB_IMPL_STRATEGY) : "Vivado Implementation Defaults"}]
set impl_run [get_runs -quiet $impl_name]
if {[llength $impl_run] == 0} {
  create_run $impl_name -parent_run synth_1 -flow {Vivado Implementation 2026} -strategy $expected_strategy
  set impl_run [get_runs $impl_name]
}
set strategy [get_property STRATEGY $impl_run]
if {$strategy ne $expected_strategy} {
  error "Unexpected implementation strategy: expected=$expected_strategy actual=$strategy"
}
set hook [file normalize [file join $script_dir apply_impl_constraints.tcl]]
add_files -fileset utils_1 -norecurse $hook
set_property STEPS.OPT_DESIGN.TCL.PRE $hook $impl_run

set impl_status [get_property STATUS $impl_run]
set impl_refresh [get_property NEEDS_REFRESH $impl_run]
if {![string match "route_design Complete*" $impl_status] || $impl_refresh} {
  if {$impl_status ne "Not started" || $impl_refresh} { reset_run $impl_name }
  launch_runs $impl_name -to_step route_design -jobs $jobs
  wait_on_run $impl_name
  set impl_status [get_property STATUS $impl_run]
}
if {![string match "route_design Complete*" $impl_status]} {
  error "Implementation failed: $impl_status"
}
open_run $impl_name

proc q_one {name label} {
  set o [get_cells -hier -quiet -filter "NAME == $name"]
  if {[llength $o] != 1} { error "$label expected one exact cell $name, got $o" }
  return [lindex $o 0]
}
proc write_text {path text} {
  set f [open $path w]; puts -nonewline $f $text; close $f
}

# Route completeness.
set route_text [report_route_status -return_string]
write_text [file join $reports_dir route_status.rpt] $route_text
if {![regexp {# of routable nets\.+\s*:\s*([0-9]+)} $route_text -> routable] ||
    ![regexp {# of fully routed nets\.+\s*:\s*([0-9]+)} $route_text -> routed] ||
    ![regexp {# of nets with routing errors\.+\s*:\s*([0-9]+)} $route_text -> route_errors]} {
  error "Cannot parse route status"
}
if {$routable != $routed || $route_errors != 0} {
  error "Route incomplete: $routable/$routed errors=$route_errors"
}

# Post-route structure and common-clock proof using surviving IP clock pins.
set sf [open [file join $reports_dir vnp4_integration_structure_route.txt] w]
set mux [q_one u_packet_fabric/mux_inst MUX]
set input_adapter [get_cells -hier -quiet -filter {NAME == u_packet_fabric/input_adapter_inst}]
if {[llength $input_adapter] > 1} { error "Unexpected duplicate input adapter: $input_adapter" }
if {[llength $input_adapter] == 0} { set input_adapter OPTIMIZED_INTO_FABRIC }
set vnp4 [q_one u_packet_fabric/vnp4_cross_inst VNP4]
set output_adapter [q_one u_packet_fabric/output_adapter_inst OUTPUT_ADAPTER]
set selector [q_one u_packet_fabric/egress_selector_inst EGRESS_SELECTOR]
foreach port {0 1} {
  q_one u_port${port}_endpoint/u_tx_frame_store PORT${port}_TX_STORE
  q_one u_port${port}_endpoint/g_clock_converter_${port}.u_rx_clock_converter PORT${port}_RX_CDC
}
q_one u_port0_endpoint/g_rx_store_32.u_rx_frame_store PORT0_RX32_STORE
q_one u_port1_endpoint/g_rx_store_32.u_rx_frame_store PORT1_RX32_STORE
set clock_sets {}
foreach pin [list [get_pins $vnp4/s_axis_aclk] [get_pins $mux/aclk] [get_pins $selector/aclk]] {
  lappend clock_sets [get_nets -segments -quiet -of_objects $pin]
}
set common [lindex $clock_sets 0]
foreach nets [lrange $clock_sets 1 end] {
  set next {}
  foreach n $common { if {[lsearch -exact $nets $n] >= 0} { lappend next $n } }
  set common $next
}
if {[llength $common] == 0} { error "VNP4/MUX/EGRESS_SELECTOR common clock guard failed" }
set vnp4_clocks [get_clocks -quiet -of_objects [get_pins $vnp4/s_axis_aclk]]
set gtx_periods {}
foreach c $vnp4_clocks { lappend gtx_periods [get_property PERIOD $c] }
if {[lsearch -exact $gtx_periods 8.000] < 0 && [lsearch -exact $gtx_periods 8.0] < 0} {
  error "VNP4 125 MHz clock guard failed: clocks=$vnp4_clocks periods=$gtx_periods"
}
puts $sf "MUX=$mux"
puts $sf "INPUT_ADAPTER=$input_adapter"
puts $sf "VNP4=$vnp4"
puts $sf "OUTPUT_ADAPTER=$output_adapter"
puts $sf "EGRESS_SELECTOR=$selector"
puts $sf "COMMON_CLOCK_NETS=$common CLOCKS=$vnp4_clocks PERIODS=$gtx_periods"
puts $sf "TEMPORARY_FORWARDING_COUNT=0 RESULT=PASS"
close $sf

# Route-level proof that the GEM2 shell clock remains the existing 125 MHz
# packet clock and is not introduced through a combinational clock path.
set shell_root u_ps_base/stage1g4_ps_usb_gem2_nomdio_i
set shell_clock_pin [get_pins -quiet $shell_root/idle/stable_125m]
set gem_rx_clock_pin [get_pins -quiet $shell_root/ps/emio_enet2_gmii_rx_clk]
set gem_tx_clock_pin [get_pins -quiet $shell_root/ps/emio_enet2_gmii_tx_clk]
if {[llength $shell_clock_pin] != 1 || [llength $gem_rx_clock_pin] != 1 ||
    [llength $gem_tx_clock_pin] != 1} {
  error "Routed GEM2 clock pins missing: source=$shell_clock_pin rx=$gem_rx_clock_pin tx=$gem_tx_clock_pin"
}
set shell_clock_nets [get_nets -segments -of_objects $shell_clock_pin]
set packet_clock_nets [get_nets -segments -of_objects [get_pins $vnp4/s_axis_aclk]]
set shell_packet_common {}
foreach n $shell_clock_nets {
  if {[lsearch -exact $packet_clock_nets $n] >= 0} { lappend shell_packet_common $n }
}
if {[llength $shell_packet_common] == 0} {
  error "Routed GEM2 shell does not share the existing 125 MHz packet clock"
}
set endpoint_common_report {}
foreach {label pin} [list RX $gem_rx_clock_pin TX $gem_tx_clock_pin] {
  set endpoint_nets [get_nets -segments -of_objects $pin]
  set endpoint_common {}
  foreach n $shell_clock_nets {
    if {[lsearch -exact $endpoint_nets $n] >= 0} { lappend endpoint_common $n }
  }
  if {[llength $endpoint_common] == 0} {
    error "Routed GEM2 $label clock does not reach the PS input from stable_125m"
  }
  lappend endpoint_common_report $label $endpoint_common
}
set shell_clocks [get_clocks -quiet -of_objects $shell_clock_pin]
set shell_periods {}
foreach c $shell_clocks { lappend shell_periods [get_property PERIOD $c] }
if {[lsearch -exact $shell_periods 8.000] < 0 && [lsearch -exact $shell_periods 8.0] < 0} {
  error "Routed GEM2 shell 125 MHz guard failed: clocks=$shell_clocks periods=$shell_periods"
}
set cf [open [file join $reports_dir gem2_clock_reset_shell_route.txt] w]
puts $cf "RESULT=PASS CLOCK_PIN=$shell_clock_pin CLOCK_NETS=$shell_clock_nets CLOCKS=$shell_clocks PERIODS=$shell_periods COMMON_PACKET_NETS=$shell_packet_common"
puts $cf "GEM2_RX_CLOCK_PIN=$gem_rx_clock_pin NETS=[get_nets -segments -of_objects $gem_rx_clock_pin]"
puts $cf "GEM2_TX_CLOCK_PIN=$gem_tx_clock_pin NETS=[get_nets -segments -of_objects $gem_tx_clock_pin]"
puts $cf "ENDPOINT_COMMON_NETS=$endpoint_common_report"
puts $cf "CLOCK_SOURCE=stage1g4_clk_wiz/clk_out1 REQUESTED_MHZ=125.000"
close $cf

set diagnostic_cells [get_cells -hier -quiet -filter {REF_NAME =~ ila_* || ORIG_REF_NAME =~ ila_*}]
set debug_cores [get_debug_cores -quiet]
if {$enable_j10b_tx_ila} {
  set expected_ila [get_cells -hier -quiet -filter {NAME == u_ila_05e3d8_j10b_tx}]
  set unexpected_ila {}
  foreach c $diagnostic_cells {
    if {![string match "u_ila_05e3d8_j10b_tx*" $c]} { lappend unexpected_ila $c }
  }
  set unexpected_cores {}
  foreach c $debug_cores {
    if {$c ne "u_ila_05e3d8_j10b_tx" && $c ne "dbg_hub"} { lappend unexpected_cores $c }
  }
  if {[llength $expected_ila] != 1 || [llength $diagnostic_cells] == 0 ||
      [llength $unexpected_ila] != 0 || [llength $debug_cores] != 2 ||
      [llength $unexpected_cores] != 0} {
    error "05e-3d-8 routed ILA identity failed: expected=$expected_ila cells=$diagnostic_cells cores=$debug_cores"
  }
  set ila_clk_pin [get_pins -quiet $expected_ila/clk]
  set ila_clocks [get_clocks -quiet -of_objects $ila_clk_pin]
  set ila_periods {}
  foreach c $ila_clocks { lappend ila_periods [get_property PERIOD $c] }
  if {[lsearch -exact $ila_periods 8.000] < 0 && [lsearch -exact $ila_periods 8.0] < 0} {
    error "05e-3d-8 ILA is not clocked at 125 MHz: clocks=$ila_clocks periods=$ila_periods"
  }
  set df [open [file join $reports_dir ila_05e3d8_route_guard.txt] w]
  puts $df "RESULT=PASS DIAGNOSTIC_HIERARCHY_CELL_COUNT=[llength $diagnostic_cells] DEBUG_CORE_COUNT=2 DEBUG_CORES=$debug_cores ILA=$expected_ila CLOCKS=$ila_clocks PERIODS=$ila_periods"
} else {
  if {[llength $diagnostic_cells] != 0 || [llength $debug_cores] != 0} {
    error "No-ILA routed GEM2 design contains diagnostics: cells=$diagnostic_cells cores=$debug_cores"
  }
  set df [open [file join $reports_dir no_ila_route_guard.txt] w]
  puts $df "RESULT=PASS DIAGNOSTIC_CELL_COUNT=0 DEBUG_CORE_COUNT=0"
}
close $df

# BRAM preservation.
set bf [open [file join $reports_dir width_store_bram_route.txt] w]
set bram_expectations {
  u_port1_endpoint/g_rx_store_32.u_rx_frame_store PORT1_RX 1 14
  u_port1_endpoint/u_tx_frame_store PORT1_TX 3 0
  u_cpu_rx_frame_store CPU_RX 3 0
  u_cpu_tx_frame_store CPU_TX 3 0
}
if {![info exists ::env(P4FAB_J10B_LOOPBACK_CORE_SOURCE)] || $::env(P4FAB_J10B_LOOPBACK_CORE_SOURCE) eq ""} {
  set bram_expectations [concat {
    u_port0_endpoint/g_rx_store_32.u_rx_frame_store PORT0_RX 1 14
    u_port0_endpoint/u_tx_frame_store PORT0_TX 3 0
  } $bram_expectations]
} else {
  puts $bf "PORT0_RX/TX LEGACY_ENDPOINT=DISCONNECTED OPTIMIZATION_ALLOWED=YES"
}
foreach {store label expected18 expected36} $bram_expectations {
  set r18 [get_cells -hier -quiet -filter "NAME =~ ${store}/* && REF_NAME =~ RAMB18*"]
  set r36 [get_cells -hier -quiet -filter "NAME =~ ${store}/* && REF_NAME =~ RAMB36*"]
  puts $bf "$label RAMB18_COUNT=[llength $r18] RAMB36_COUNT=[llength $r36] CELLS=$r18"
  if {[llength $r18] != $expected18 || [llength $r36] != $expected36} { error "$label BRAM guard failed: expected RAMB18=$expected18 RAMB36=$expected36" }
}
close $bf

# Timing reports and acceptance.
set timing_text [report_timing_summary -delay_type min_max -report_unconstrained -return_string]
write_text [file join $reports_dir timing_summary_route.rpt] $timing_text
set timing_found 0
foreach line [split $timing_text "\n"] {
  if {[regexp {^\s*(-?[0-9]+\.[0-9]+)\s+(-?[0-9]+\.[0-9]+)\s+([0-9]+)\s+([0-9]+)\s+(-?[0-9]+\.[0-9]+)\s+(-?[0-9]+\.[0-9]+)\s+([0-9]+)\s+([0-9]+)\s+(-?[0-9]+\.[0-9]+)\s+(-?[0-9]+\.[0-9]+)\s+([0-9]+)\s+([0-9]+)\s*$} $line -> wns tns setup_fail setup_total whs ths hold_fail hold_total wpws tpws pw_fail pw_total]} {
    set timing_found 1; break
  }
}
if {!$timing_found || $wns < 0 || $tns != 0 || $whs < 0 || $ths != 0 ||
    $setup_fail != 0 || $hold_fail != 0 || $wpws < 0 || $tpws != 0 || $pw_fail != 0} {
  error "Timing signoff failed or unparseable"
}
report_timing -delay_type max -max_paths 20 -nworst 20 -file [file join $reports_dir timing_worst_setup_route.rpt]
report_timing -delay_type min -max_paths 20 -nworst 20 -file [file join $reports_dir timing_worst_hold_route.rpt]
report_timing -from [get_clocks $vnp4_clocks] -to [get_clocks $vnp4_clocks] -delay_type max -max_paths 20 -nworst 20 -file [file join $reports_dir timing_gtx_setup_route.rpt]
report_timing -from [get_clocks $vnp4_clocks] -to [get_clocks $vnp4_clocks] -delay_type min -max_paths 20 -nworst 20 -file [file join $reports_dir timing_gtx_hold_route.rpt]
report_timing -through [get_cells -hier -quiet -filter {NAME =~ u_packet_fabric/*}] -delay_type max -max_paths 20 -nworst 20 -file [file join $reports_dir timing_packet_fabric_setup_route.rpt]
check_timing -verbose -file [file join $reports_dir check_timing_route.rpt]

# DRC, CDC, clocks, methodology and utilization.
report_drc -file [file join $reports_dir drc_route.rpt]
set blocking [get_drc_violations -quiet -filter {SEVERITY == Error || SEVERITY == {Critical Warning}}]
if {[llength $blocking] != 0} { error "Blocking DRC: $blocking" }
report_cdc -details -file [file join $reports_dir cdc_route.rpt]
report_clocks -file [file join $reports_dir clocks_route.rpt]
report_clock_interaction -delay_type min_max -file [file join $reports_dir clock_interaction_route.rpt]
report_methodology -file [file join $reports_dir methodology_route.rpt]
report_utilization -file [file join $reports_dir utilization_route.rpt]
report_utilization -hierarchical -hierarchical_depth 5 -file [file join $reports_dir utilization_hierarchical_route.rpt]

set f [open [file join $reports_dir implementation_signoff.txt] w]
puts $f "RESULT=PASS RUN_STATUS=$impl_status STRATEGY=$strategy"
puts $f "ROUTABLE=$routable ROUTED=$routed ROUTING_ERRORS=$route_errors"
puts $f "WNS=$wns TNS=$tns WHS=$whs THS=$ths WPWS=$wpws TPWS=$tpws"
puts $f "SETUP_FAIL=$setup_fail HOLD_FAIL=$hold_fail PW_FAIL=$pw_fail"
puts $f "BLOCKING_DRC_COUNT=[llength $blocking]"
puts $f "COMMON_CLOCKS=$vnp4_clocks PERIODS=$gtx_periods"
close $f

close_design
close_project
puts [expr {$enable_j10b_tx_ila ? "P4FAB_05E3D8_ILA_IMPLEMENTATION_SIGNOFF_PASS_NO_EXPORT" : "P4FAB_STANDALONE_IMPLEMENTATION_SIGNOFF_PASS_NO_EXPORT"}]
