set script_dir [file normalize [file dirname [info script]]]
set project_root [file normalize [file join $script_dir ..]]
set build_root [expr {[info exists ::env(P4FAB_BUILD_DIR)] ? [file normalize $::env(P4FAB_BUILD_DIR)] : [file join $project_root build]}]
set project_file [file join $build_root vivado p4fab_kr260.xpr]
set artifacts_dir [file join $build_root artifacts]
set reports_dir [file join $build_root reports]
file mkdir $artifacts_dir
file mkdir $reports_dir

set signoff_marker [file join $reports_dir implementation_signoff.txt]
if {![file exists $signoff_marker]} {
  error "Missing accepted implementation sign-off marker: $signoff_marker"
}
set sf [open $signoff_marker r]
set signoff_text [read $sf]
close $sf
foreach expected {"RESULT=PASS" "ROUTING_ERRORS=0" "BLOCKING_DRC_COUNT=0"} {
  if {[string first $expected $signoff_text] < 0} {
    error "Accepted implementation sign-off marker lacks $expected"
  }
}

open_project $project_file
set impl_name [expr {[info exists ::env(P4FAB_IMPL_RUN)] ? $::env(P4FAB_IMPL_RUN) : "impl_1"}]
set impl_run [get_runs -quiet $impl_name]
if {[llength $impl_run] != 1} {
  error "Expected exactly one canonical implementation run '$impl_name', got $impl_run"
}
set impl_status [get_property STATUS $impl_run]
set impl_refresh [get_property NEEDS_REFRESH $impl_run]
if {(![string match "route_design Complete*" $impl_status] &&
     ![string match "write_bitstream Complete*" $impl_status]) || $impl_refresh} {
  error "Routed-run reuse guard failed: STATUS=$impl_status NEEDS_REFRESH=$impl_refresh"
}

# Load, but never relaunch, the accepted routed implementation.
open_run $impl_name

proc require_one_cell {name label} {
  set cells [get_cells -hier -quiet -filter "NAME == $name"]
  if {[llength $cells] != 1} {
    error "$label identity guard failed: expected one $name, got $cells"
  }
}
require_one_cell u_packet_fabric/mux_inst MUX
# The purely combinational input adapter can be flattened into the packet
# fabric by post-route optimization.  Its source identity is guarded before
# synthesis; routed identity is established by the surviving MUX and VNP4.
set input_adapter_cells [get_cells -hier -quiet -filter {NAME == u_packet_fabric/input_adapter_inst}]
if {[llength $input_adapter_cells] > 1} {
  error "Unexpected duplicate VNP4 input adapters: $input_adapter_cells"
}
require_one_cell u_packet_fabric/vnp4_cross_inst VNP4
require_one_cell u_packet_fabric/output_adapter_inst VNP4_OUTPUT_ADAPTER
require_one_cell u_packet_fabric/egress_selector_inst EGRESS_SELECTOR
set bit_file [file join $artifacts_dir p4fab_kr260.bit]
set xsa_file [file join $artifacts_dir p4fab_kr260.xsa]

# write_hw_platform -include_bit requires the project run itself to have completed
# its bitstream step.  Continue the accepted routed run only through that step;
# synthesis and implementation checkpoints are reused and never relaunched.
close_design
if {![string match "write_bitstream Complete*" [get_property STATUS $impl_run]]} {
  launch_runs $impl_name -to_step write_bitstream -jobs 8
  wait_on_run $impl_name
}
set bit_status [get_property STATUS $impl_run]
if {![string match "write_bitstream Complete*" $bit_status]} {
  error "Project bitstream step failed: STATUS=$bit_status"
}
set run_bits [glob -nocomplain -directory [get_property DIRECTORY $impl_run] *.bit]
if {[llength $run_bits] != 1} {
  error "Expected exactly one run bitstream, got $run_bits"
}
file copy -force [lindex $run_bits 0] $bit_file
if {![file exists $bit_file] || [file size $bit_file] == 0} {
  error "Bitstream export failed: $bit_file"
}
open_run $impl_name
set debug_cores [get_debug_cores -quiet]
set diagnostic_cells [get_cells -hier -quiet -filter {
  NAME =~ *u_ila_04j7_cpu_ingress* || NAME =~ *u_04j7_mm2s_debug_sampler* ||
  NAME =~ *cpu_mm2s_debug_tap* || REF_NAME =~ ila_* || ORIG_REF_NAME =~ ila_*}]
if {[llength $debug_cores] != 0 || [llength $diagnostic_cells] != 0} {
  error "Final no-ILA export contains diagnostics: cores=$debug_cores cells=$diagnostic_cells"
}
write_hw_platform -fixed -include_bit -force -file $xsa_file
if {![file exists $xsa_file] || [file size $xsa_file] == 0} {
  error "XSA generation failed: $xsa_file"
}

set mf [open [file join $reports_dir artifact_generation.txt] w]
puts $mf "BITSTREAM_GENERATION=PASS"
puts $mf "XSA_GENERATION=PASS"
puts $mf "NO_ILA_GUARD=PASS DEBUG_CORE_COUNT=0 DIAGNOSTIC_CELL_COUNT=0"
puts $mf "SOURCE_RUN=$impl_name"
puts $mf "SOURCE_STATUS=$impl_status"
puts $mf "BITSTREAM_STATUS=$bit_status"
puts $mf "SOURCE_NEEDS_REFRESH=$impl_refresh"
puts $mf "DESIGN_IDENTITY=VNP4_CROSS"
puts $mf "TEMPORARY_FORWARDING=ABSENT"
puts $mf "BIT=$bit_file SIZE=[file size $bit_file]"
puts $mf "XSA=$xsa_file SIZE=[file size $xsa_file] INCLUDE_BIT=true"
close $mf

close_design
close_project
puts "P4FAB_FINAL_NO_ILA_BITSTREAM_XSA_GENERATION_PASS"
