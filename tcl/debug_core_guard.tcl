# Fail closed if a production design contains any debug core (ILA, VIO,
# debug hub, or another JTAG/BSCAN-attached core).  Call with a synthesized or
# implemented design open.
proc assert_no_debug_cores {stage report_path} {
  set cores [get_debug_cores -quiet]
  set cells [get_cells -hier -quiet -filter {
    REF_NAME =~ ila_* || ORIG_REF_NAME =~ ila_* ||
    REF_NAME =~ vio_* || ORIG_REF_NAME =~ vio_* ||
    REF_NAME =~ dbg_hub* || ORIG_REF_NAME =~ dbg_hub* ||
    REF_NAME =~ *system_ila* || ORIG_REF_NAME =~ *system_ila* ||
    REF_NAME == BSCANE2}]
  # IP definitions catch a core whose module name does not follow the patterns.
  set ips [get_ips -all -quiet -filter {
    IPDEF =~ *:ila:* || IPDEF =~ *:system_ila:* || IPDEF =~ *:vio:* ||
    IPDEF =~ *:debug_bridge:* || IPDEF =~ *:jtag_axi:*}]
  set found [expr {[llength $cores] + [llength $cells] + [llength $ips]}]
  set f [open $report_path w]
  puts $f "STAGE=$stage DEBUG_CORE_COUNT=[llength $cores] DEBUG_CELL_COUNT=[llength $cells] DEBUG_IP_COUNT=[llength $ips]"
  puts $f "RESULT=[expr {$found == 0 ? {PASS} : {FAIL}}]"
  close $f
  if {$found != 0} {
    error "Debug cores in production design at $stage: cores={$cores} ips={$ips} cells={[lrange $cells 0 9]}"
  }
}
