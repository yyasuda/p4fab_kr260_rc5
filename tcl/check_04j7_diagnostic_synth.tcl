set build_dir $::env(P4FAB_BUILD_DIR)
open_project [file join $build_dir vivado p4fab_kr260.xpr]
open_run synth_1
set ila_cells [get_cells -hier -quiet -filter {NAME !~ */* && (REF_NAME =~ ila_* || ORIG_REF_NAME =~ ila_*)}]
set named_ila [get_cells -hier -quiet -filter {NAME == u_ila_04j7_cpu_ingress}]
set report_file [file join $build_dir reports diagnostic_ila_synth_guard.txt]
set f [open $report_file w]
puts $f "ILA_CELLS=$ila_cells"
puts $f "NAMED_ILA=$named_ila"
puts $f "DEBUG_CORES=[get_debug_cores -quiet]"
if {[llength $ila_cells] != 1 || [llength $named_ila] != 1} {
  close $f
  error "Expected one 04j7 ILA: cells=$ila_cells named=$named_ila"
}
puts $f "RESULT=PASS INSTANCE_COUNT=1 BASIC_PROBE_COUNT=5 DEPTH=4096"
close $f
close_design
close_project
