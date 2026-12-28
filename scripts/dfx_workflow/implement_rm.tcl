set repo $::env(DFX_REPO)
set run $::env(DFX_RUN)
set threads $::env(DFX_THREADS)
set locked $::env(DFX_LOCKED_STATIC)
set initial $::env(DFX_INITIAL_ROUTED)
set artifacts [file join $run artifacts]
set reports [file join $run reports]
set rm [file join $artifacts rm_synth.dcp]
set rp u_packet_fabric/u_vnp4_rp
set expected_boundary $::env(P4FAB_EXPECTED_RP_BOUNDARY)
set_param general.maxThreads $threads
proc stamp {label} { global run; set f [open [file join $run build_times.tsv] a]; puts $f "$label\t[clock milliseconds]"; close $f }
proc capture_gtx_diagnostics {stage} {
  global artifacts reports rp boundary
  set gtx [get_nets -quiet gtx_clk]
  if {[llength $gtx] != 1} {
    set f [open [file join $reports ${stage}_capture_error.txt] w]
    puts $f "gtx_clk net count=[llength $gtx]"
    close $f
    return
  }
  set sink_file [open [file join $reports ${stage}_gtx_sinks.tsv] w]
  puts $sink_file "pin\tcell\tref_name\tref_pin\tloc\tbel\tsite\tclock_region\tin_rp"
  set sinks [get_pins -quiet -leaf -of_objects $gtx -filter {DIRECTION == IN && IS_CLOCK == 1}]
  foreach pin [lsort -dictionary $sinks] {
    set cell [lindex [get_cells -quiet -of_objects $pin] 0]
    set site [get_sites -quiet -of_objects $cell]
    set clock_region [get_clock_regions -quiet -of_objects $site]
    set cell_name [get_property NAME $cell]
    set in_rp [expr {[string first "${rp}/" $cell_name] == 0}]
    puts $sink_file "[get_property NAME $pin]\t$cell_name\t[get_property -quiet REF_NAME $cell]\t[get_property -quiet REF_PIN_NAME $pin]\t[get_property -quiet LOC $cell]\t[get_property -quiet BEL $cell]\t$site\t$clock_region\t$in_rp"
  }
  close $sink_file

  set route_file [open [file join $reports ${stage}_gtx_route.txt] w]
  set nodes [get_nodes -quiet -of_objects $gtx]
  set pips [get_pips -quiet -of_objects $gtx]
  puts $route_file "STAGE=$stage"
  puts $route_file "BOUNDARY=$boundary"
  puts $route_file "NET=$gtx ROUTE_STATUS=[get_property -quiet ROUTE_STATUS $gtx] IS_ROUTE_FIXED=[get_property -quiet IS_ROUTE_FIXED $gtx] CLOCK_ROOT=[get_property -quiet CLOCK_ROOT $gtx] USER_CLOCK_ROOT=[get_property -quiet USER_CLOCK_ROOT $gtx]"
  puts $route_file "SINK_COUNT=[llength $sinks] NODE_COUNT=[llength $nodes] PIP_COUNT=[llength $pips]"
  puts $route_file "R22_NODES=[llength [filter $nodes {NAME =~ */CLK_HDISTR_R22}]] R0_NODES=[llength [filter $nodes {NAME =~ */CLK_HDISTR_R0}]]"
  foreach node [lsort -dictionary $nodes] { puts $route_file "NODE=$node" }
  foreach pip [lsort -dictionary $pips] { puts $route_file "PIP=$pip" }
  close $route_file
}
foreach f [list $locked $initial $rm] { if {![file isfile $f]} { error "missing input $f" } }
stamp open_static_start
open_checkpoint $locked
stamp open_static_end
read_checkpoint -cell $rp $rm
stamp rm_link_end
set cell [get_cells -quiet $rp]
if {[llength $cell] != 1 || ![get_property HD.RECONFIGURABLE $cell]} { error "RP identity failure" }
set boundary [llength [get_pins -quiet -of_objects $cell]]
if {$boundary != $expected_boundary} { error "RP boundary changed: $boundary" }
set apply_gtx_clock_root [expr {[info exists ::env(P4FAB_APPLY_08_5B2A_GTX_CLOCK_ROOT)] ? $::env(P4FAB_APPLY_08_5B2A_GTX_CLOCK_ROOT) : 0}]
if {$apply_gtx_clock_root ni {0 1}} { error "P4FAB_APPLY_08_5B2A_GTX_CLOCK_ROOT must be 0 or 1" }
set clock_root_report [open [file join $reports gtx_clock_root.txt] w]
puts $clock_root_report "ENABLED=$apply_gtx_clock_root TARGET=X1Y1"
if {$apply_gtx_clock_root} {
  set gtx_net [get_nets -quiet gtx_clk]
  if {[llength $gtx_net] != 1} { error "gtx_clk net is not unique: count=[llength $gtx_net]" }
  if {[lsearch -exact [list_property $gtx_net] USER_CLOCK_ROOT] < 0} { error "USER_CLOCK_ROOT is unsupported on gtx_clk" }
  set existing_user_root [get_property -quiet USER_CLOCK_ROOT $gtx_net]
  if {$existing_user_root ne {}} { error "gtx_clk already has USER_CLOCK_ROOT=$existing_user_root" }
  set_property USER_CLOCK_ROOT X1Y1 $gtx_net
  set actual_user_root [get_property USER_CLOCK_ROOT $gtx_net]
  if {$actual_user_root ne {X1Y1}} { error "gtx_clk USER_CLOCK_ROOT readback mismatch: $actual_user_root" }
  puts $clock_root_report "NET=$gtx_net DRIVER=[get_pins -quiet -of_objects $gtx_net -filter {DIRECTION == OUT}] USER_CLOCK_ROOT=$actual_user_root CLOCK_ROOT=[get_property -quiet CLOCK_ROOT $gtx_net]"
} else {
  puts $clock_root_report {RESULT=SKIPPED REASON=DISABLED}
}
close $clock_root_report
set capture_diagnostics [expr {[info exists ::env(P4FAB_CAPTURE_RM_DIAGNOSTICS)] ? $::env(P4FAB_CAPTURE_RM_DIAGNOSTICS) : 0}]
if {$capture_diagnostics ni {0 1}} { error "P4FAB_CAPTURE_RM_DIAGNOSTICS must be 0 or 1" }
set diagnostic_mode_report [open [file join $reports diagnostic_mode.txt] w]
puts $diagnostic_mode_report "ENABLED=$capture_diagnostics"
close $diagnostic_mode_report
source [file join $repo tcl dfx reset_cdc_constraints.tcl]
stamp opt_design_start
opt_design
stamp opt_design_end
stamp place_design_start
place_design
stamp place_design_end
if {$capture_diagnostics} {
  write_checkpoint -force [file join $artifacts diagnostic_post_place.dcp]
  capture_gtx_diagnostics post_place
  report_utilization -hierarchical -file [file join $reports post_place_utilization.rpt]
  report_clock_utilization -file [file join $reports post_place_clock_utilization.rpt]
}
stamp phys_opt_design_start
phys_opt_design
stamp phys_opt_design_end
if {$capture_diagnostics} {
  write_checkpoint -force [file join $artifacts diagnostic_post_phys_opt.dcp]
  capture_gtx_diagnostics post_phys_opt
  report_timing_summary -delay_type min_max -report_unconstrained -check_timing_verbose -file [file join $reports post_phys_opt_timing.rpt]
}
stamp route_design_start
set route_rc [catch {route_design} route_message route_options]
stamp route_design_end
if {$capture_diagnostics} {
  set capture_rc [catch {
    write_checkpoint -force [file join $artifacts diagnostic_post_route.dcp]
    capture_gtx_diagnostics post_route
    report_route_status -file [file join $reports post_route_status.rpt]
    report_timing -delay_type min -max_paths 100 -nworst 10 -path_type full_clock_expanded -file [file join $reports post_route_min_paths.rpt]
    report_timing_summary -delay_type min_max -report_unconstrained -check_timing_verbose -file [file join $reports post_route_timing_summary.rpt]
    report_drc -file [file join $reports post_route_drc.rpt]
  } capture_message]
  if {$capture_rc} {
    set capture_error [open [file join $reports post_route_capture_error.txt] w]
    puts $capture_error $capture_message
    close $capture_error
  }
}
if {$route_rc} {
  return -options $route_options $route_message
}
set route [report_route_status -return_string]
set route_errors -1
regexp {# of nets with routing errors[^:]*:\s*([0-9]+)} $route -> route_errors
set wns [get_property SLACK [get_timing_paths -quiet -delay_type max -max_paths 1]]
set whs [get_property SLACK [get_timing_paths -quiet -delay_type min -max_paths 1]]
set drc_errors [get_drc_violations -quiet -filter {SEVERITY == Error}]
report_route_status -file [file join $reports route_status.rpt]
report_timing_summary -delay_type min_max -report_unconstrained -check_timing_verbose -file [file join $reports timing.rpt]
report_drc -file [file join $reports drc.rpt]
report_utilization -hierarchical -file [file join $reports utilization.rpt]
set gf [open [file join $reports signoff_gate.txt] w]
puts $gf "THREADS=$threads LOCKED_STATIC=$locked INITIAL=$initial RM=$rm"
puts $gf "BOUNDARY=$boundary ROUTE_ERRORS=$route_errors WNS=$wns WHS=$whs DRC_ERRORS=[llength $drc_errors]"
close $gf
if {$route_errors != 0 || $wns < 0 || $whs < 0 || [llength $drc_errors] != 0} { error "DFX RM signoff gate failed" }
write_checkpoint -force [file join $artifacts rm_routed.dcp]
stamp checkpoint_end
pr_verify -full_check -initial $initial -additional [list [file join $artifacts rm_routed.dcp]] -file [file join $reports pr_verify.rpt]
stamp pr_verify_end
write_bitstream -force -cell $rp [file join $artifacts rm_partial.bit]
stamp partial_bit_end
puts DFX_RM_IMPLEMENTATION_PASS
exit
