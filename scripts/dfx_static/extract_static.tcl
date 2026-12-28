set run [file normalize $::env(DFX_STATIC_RUN)]
set artifacts [file join $run artifacts]
set reports [file join $run reports]
set input [file join $artifacts static_full_routed.dcp]
set rp_path u_packet_fabric/u_vnp4_rp
set expected_boundary $::env(P4FAB_EXPECTED_RP_BOUNDARY)
proc clock_uphill_pips {net pin_name} {
  set pin [get_pins -quiet $pin_name]
  if {[llength $pin] != 1} { error "clock audit pin is not unique: $pin_name" }
  set net_pips [dict create]
  foreach pip [get_pips -quiet -of_objects $net] { dict set net_pips $pip 1 }
  set frontier [get_nodes -quiet -of_objects $pin]
  set seen_nodes [dict create]
  set seen_pips [dict create]
  while {[llength $frontier] > 0} {
    set next [list]
    foreach node $frontier {
      if {[dict exists $seen_nodes $node]} { continue }
      dict set seen_nodes $node 1
      foreach pip [get_pips -quiet -uphill -of_objects $node] {
        if {![dict exists $net_pips $pip]} { continue }
        dict set seen_pips $pip 1
        foreach upnode [get_nodes -quiet -uphill -of_objects $pip] {
          if {![dict exists $seen_nodes $upnode]} { lappend next $upnode }
        }
      }
    }
    set frontier [lsort -unique $next]
  }
  return [lsort [dict keys $seen_pips]]
}
proc write_clock_path {fh stage role net pin_name} {
  set pips [clock_uphill_pips $net $pin_name]
  puts $fh "STAGE=$stage ROLE=$role PIN=$pin_name PIP_COUNT=[llength $pips]"
  foreach pip $pips { puts $fh "STAGE=$stage ROLE=$role PIP=$pip" }
  return $pips
}
if {![file isfile $input]} { error "missing routed static input $input" }
open_checkpoint $input
set rp [get_cells -quiet $rp_path]
set boundary [llength [get_pins -quiet -of_objects $rp]]
set route_text [report_route_status -return_string]
set route_errors -1
regexp {# of nets with routing errors[^:]*:\s*([0-9]+)} $route_text -> route_errors
set wns [get_property SLACK [get_timing_paths -quiet -delay_type max -max_paths 1]]
set whs [get_property SLACK [get_timing_paths -quiet -delay_type min -max_paths 1]]
set drc_errors [get_drc_violations -quiet -filter {SEVERITY == Error}]
set csr [get_cells -quiet u_software_reset/csr]
set ctl [get_cells -quiet u_software_reset/controller]
if {[llength $rp] != 1 || $boundary != $expected_boundary || [llength $csr] != 1 || [llength $ctl] != 1 ||
    $route_errors != 0 || $wns < 0 || $whs < 0 || [llength $drc_errors] != 0} {
  error "pre-extraction gate failed boundary=$boundary route=$route_errors WNS=$wns WHS=$whs DRC=[llength $drc_errors]"
}
set g [open [file join $reports extraction_gate.txt] w]
puts $g "BOUNDARY=$boundary ROUTE_ERRORS=$route_errors WNS=$wns WHS=$whs DRC_ERRORS=[llength $drc_errors]"
puts $g "RESET_CSR=$csr RESET_CONTROLLER=$ctl RESULT=PASS"
close $g
write_checkpoint -force [file join $artifacts static_initial_routed.dcp]
pr_verify -full_check \
  -initial [file join $artifacts static_initial_routed.dcp] \
  -additional [list [file join $artifacts static_full_routed.dcp]] \
  -file [file join $reports pr_verify_initial_rm.rpt]
write_bitstream -force [file join $artifacts p4fab_dfx_initial_full.bit]
write_bitstream -force -cell $rp_path [file join $artifacts p4fab_dfx_initial_partial.bit]
write_checkpoint -force -cell $rp_path [file join $artifacts rm_initial_routed.dcp]
set clock_net [get_nets -quiet gtx_clk]
if {[llength $clock_net] != 1} { error "gtx_clk is not unique before extraction" }
set clock_audit [open [file join $reports static_clock_pruning_before_after.txt] w]
set source_pin u_packet_fabric/output_adapter_inst/in_packet_reg/C
set destination_pin {u_packet_fabric/output_adapter_inst/selected_mask_reg[4]/C}
set source_before [write_clock_path $clock_audit BEFORE_BLACKBOX SOURCE $clock_net $source_pin]
set destination_before [write_clock_path $clock_audit BEFORE_BLACKBOX DESTINATION $clock_net $destination_pin]
set place_footprint [lsort [get_dfx_footprint -place -of_objects $rp]]
set route_footprint [lsort [get_dfx_footprint -route -of_objects $rp]]
foreach {role pips} [list SOURCE $source_before DESTINATION $destination_before] {
  foreach pip $pips {
    set tile [get_tiles -quiet -of_objects $pip]
    set in_place [expr {[llength $tile] == 1 && [lsearch -exact $place_footprint $tile] >= 0}]
    set in_route [expr {[llength $tile] == 1 && [lsearch -exact $route_footprint $tile] >= 0}]
    if {[string match *CLK_LEAF* $pip] || [string match *HDISTR* $pip] || [string match INT_* $pip]} {
      puts $clock_audit "BEFORE_FOOTPRINT ROLE=$role PIP=$pip TILE=$tile IN_PLACE=$in_place IN_ROUTE=$in_route"
    }
  }
}
set rp20_geometry [expr {[info exists ::env(P4FAB_APPLY_08_5B2A_RP20_GEOMETRY)] && $::env(P4FAB_APPLY_08_5B2A_RP20_GEOMETRY) eq "1"}]
set rp35_geometry [expr {[info exists ::env(P4FAB_APPLY_08_5B2A_RP35_GEOMETRY)] && $::env(P4FAB_APPLY_08_5B2A_RP35_GEOMETRY) eq "1"}]
set destination_x29 0
set destination_r22_leaf10 0
foreach pip $destination_before {
  if {[string match {INT_X29Y59/*} $pip]} { set destination_x29 1 }
  if {[string match {RCLK_INT_L_X29Y29/*CLK_HDISTR_FT0_22*CLK_LEAF_SITES_10*} $pip]} { set destination_r22_leaf10 1 }
}
puts $clock_audit "RP20_GEOMETRY=$rp20_geometry RP35_GEOMETRY=$rp35_geometry BEFORE_DESTINATION_X29=$destination_x29 BEFORE_DESTINATION_R22_LEAF10=$destination_r22_leaf10"
if {[llength $source_before] == 0 || [llength $destination_before] == 0 || (!$rp20_geometry && !$rp35_geometry && (!$destination_x29 || !$destination_r22_leaf10))} {
  close $clock_audit
  error "pre-blackbox clock path guard failed source=[llength $source_before] destination=[llength $destination_before] x29=$destination_x29 r22_leaf10=$destination_r22_leaf10"
}
update_design -cell $rp_path -black_box
set source_after_blackbox [write_clock_path $clock_audit AFTER_BLACKBOX SOURCE $clock_net $source_pin]
set destination_after_blackbox [write_clock_path $clock_audit AFTER_BLACKBOX DESTINATION $clock_net $destination_pin]
if {$source_after_blackbox ne $source_before || $destination_after_blackbox ne $destination_before} {
  puts $clock_audit "AFTER_BLACKBOX_RESULT=FAIL"
  close $clock_audit
  error "clock branch changed after update_design -black_box source_before=[llength $source_before] source_after=[llength $source_after_blackbox] destination_before=[llength $destination_before] destination_after=[llength $destination_after_blackbox]"
}
puts $clock_audit "AFTER_BLACKBOX_RESULT=PASS"
lock_design -level routing
set source_after_lock [write_clock_path $clock_audit AFTER_LOCK SOURCE $clock_net $source_pin]
set destination_after_lock [write_clock_path $clock_audit AFTER_LOCK DESTINATION $clock_net $destination_pin]
if {$source_after_lock ne $source_before || $destination_after_lock ne $destination_before} {
  puts $clock_audit "AFTER_LOCK_RESULT=FAIL"
  close $clock_audit
  error "clock branch changed after lock_design source_before=[llength $source_before] source_after=[llength $source_after_lock] destination_before=[llength $destination_before] destination_after=[llength $destination_after_lock]"
}
puts $clock_audit "AFTER_LOCK_RESULT=PASS"
close $clock_audit
write_checkpoint -force [file join $artifacts static_locked.dcp]
puts DFX_STATIC_EXTRACTION_PASS
exit
