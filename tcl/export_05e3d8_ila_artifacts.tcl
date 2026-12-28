set script_dir [file normalize [file dirname [info script]]]
set project_root [file normalize [file join $script_dir ..]]
set build_root [expr {[info exists ::env(P4FAB_BUILD_DIR)] ? [file normalize $::env(P4FAB_BUILD_DIR)] : [file join $project_root build_05e3d8_j10b_tx_ila]}]
set project_file [file join $build_root vivado p4fab_kr260.xpr]
set artifacts_dir [file join $build_root artifacts]
set reports_dir [file join $build_root reports]
file mkdir $artifacts_dir

set signoff_marker [file join $reports_dir implementation_signoff.txt]
if {![file exists $signoff_marker]} { error "Missing signoff marker: $signoff_marker" }
set fh [open $signoff_marker r]; set signoff_text [read $fh]; close $fh
foreach expected {RESULT=PASS ROUTING_ERRORS=0 BLOCKING_DRC_COUNT=0} {
  if {[string first $expected $signoff_text] < 0} { error "Signoff marker lacks $expected" }
}

open_project $project_file
set impl_name [expr {[info exists ::env(P4FAB_IMPL_RUN)] ? $::env(P4FAB_IMPL_RUN) : "impl_1"}]
set impl_run [get_runs -quiet $impl_name]
if {[llength $impl_run] != 1 || [get_property NEEDS_REFRESH $impl_run]} {
  error "Accepted routed run unavailable or stale: run=$impl_run"
}
set impl_status [get_property STATUS $impl_run]
if {![string match "route_design Complete*" $impl_status] && ![string match "write_bitstream Complete*" $impl_status]} {
  error "Accepted routed run has unexpected status: $impl_status"
}

open_run $impl_name
set ila_cells [get_cells -hier -quiet -filter {NAME == u_ila_05e3d8_j10b_tx}]
set debug_cores [get_debug_cores -quiet]
set unexpected_cores {}
foreach c $debug_cores {
  if {$c ne "u_ila_05e3d8_j10b_tx" && $c ne "dbg_hub"} { lappend unexpected_cores $c }
}
if {[llength $ila_cells] != 1 || [llength $debug_cores] != 2 || [llength $unexpected_cores] != 0} {
  error "Diagnostic identity guard failed: ila=$ila_cells debug_cores=$debug_cores"
}
set ila_name u_ila_05e3d8_j10b_tx
set debug_core_names {dbg_hub u_ila_05e3d8_j10b_tx}
close_design

if {![string match "write_bitstream Complete*" [get_property STATUS $impl_run]]} {
  launch_runs $impl_name -to_step write_bitstream -jobs 8
  wait_on_run $impl_name
}
set bit_status [get_property STATUS $impl_run]
if {![string match "write_bitstream Complete*" $bit_status]} {
  error "Bitstream generation failed: STATUS=$bit_status"
}
set run_bits [glob -nocomplain -directory [get_property DIRECTORY $impl_run] *.bit]
if {[llength $run_bits] != 1} { error "Expected one run bitstream, got $run_bits" }

set bit_file [file join $artifacts_dir p4fab_kr260_05e3d8_j10b_tx_ila.bit]
set ltx_file [file join $artifacts_dir p4fab_kr260_05e3d8_j10b_tx_ila.ltx]
file copy -force [lindex $run_bits 0] $bit_file
open_run $impl_name
write_debug_probes -force $ltx_file
if {![file exists $bit_file] || [file size $bit_file] == 0 ||
    ![file exists $ltx_file] || [file size $ltx_file] == 0} {
  error "Diagnostic artifact export failed: bit=$bit_file ltx=$ltx_file"
}

set mf [open [file join $reports_dir artifact_generation_05e3d8.txt] w]
puts $mf "RESULT=PASS"
puts $mf "SOURCE_RUN=$impl_name SOURCE_STATUS=$impl_status BITSTREAM_STATUS=$bit_status"
puts $mf "ILA=$ila_name DEBUG_CORE_COUNT=[llength $debug_core_names] DEBUG_CORES=$debug_core_names"
puts $mf "BIT=$bit_file SIZE=[file size $bit_file]"
puts $mf "LTX=$ltx_file SIZE=[file size $ltx_file]"
close $mf
close_design
close_project
puts "P4FAB_05E3D8_ILA_BITSTREAM_LTX_GENERATION_PASS"
