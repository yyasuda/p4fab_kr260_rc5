set script_dir [file normalize [file dirname [info script]]]
set project_root [file normalize [file join $script_dir ..]]
set source_build [file join $project_root build_04i4e_implementation]
set deliverable_build [file join $project_root build_04i4g1_deliverable]
set project_file [file join $source_build vivado p4fab_kr260.xpr]
set impl_name impl_04i_explore
set artifacts_dir [file join $deliverable_build artifacts]
set reports_dir [file join $deliverable_build reports]
file mkdir $artifacts_dir
file mkdir $reports_dir

proc write_text {path text} {
  set f [open $path w]
  puts -nonewline $f $text
  close $f
}

open_project $project_file
set impl_run [get_runs $impl_name]
set impl_status [get_property STATUS $impl_run]
set impl_refresh [get_property NEEDS_REFRESH $impl_run]
set impl_strategy [get_property STRATEGY $impl_run]
if {![string match "route_design Complete*" $impl_status] || $impl_refresh} {
  error "Validated routed-run reuse guard failed: STATUS=$impl_status NEEDS_REFRESH=$impl_refresh"
}
if {$impl_strategy ne "Performance_Explore"} {
  error "Validated routed-run strategy guard failed: $impl_strategy"
}

# Open the accepted routed result.  This script never launches or resets a run.
open_run $impl_name
set timing [report_timing_summary -delay_type min_max -check_timing_verbose -return_string]
write_text [file join $reports_dir timing_summary_post_bitgen.rpt] $timing

set setup_paths [get_timing_paths -quiet -delay_type max -max_paths 1]
set hold_paths [get_timing_paths -quiet -delay_type min -max_paths 1]
if {[llength $setup_paths] != 1 || [llength $hold_paths] != 1} {
  error "Unable to read back routed setup/hold timing"
}
set wns [get_property SLACK [lindex $setup_paths 0]]
set whs [get_property SLACK [lindex $hold_paths 0]]
set setup_bad [get_timing_paths -quiet -delay_type max -slack_lesser_than 0 -max_paths 1]
set hold_bad [get_timing_paths -quiet -delay_type min -slack_lesser_than 0 -max_paths 1]
if {$wns < 0 || $whs < 0 || [llength $setup_bad] != 0 || [llength $hold_bad] != 0} {
  error "Timing guard failed: WNS=$wns WHS=$whs setup_bad=$setup_bad hold_bad=$hold_bad"
}

set bit_file [file join $artifacts_dir p4fab_kr260_04i4g1.bit]
write_bitstream -force $bit_file
if {![file exists $bit_file] || [file size $bit_file] == 0} {
  error "Bitstream generation failed: $bit_file"
}

# Re-read timing from the same open routed design after write_bitstream.
set post_timing [report_timing_summary -delay_type min_max -check_timing_verbose -return_string]
write_text [file join $reports_dir timing_summary_after_write_bitstream.rpt] $post_timing
set sf [open [file join $reports_dir bitstream_generation.txt] w]
puts $sf "RESULT=PASS"
puts $sf "SOURCE_PROJECT=$project_file"
puts $sf "SOURCE_RUN=$impl_name"
puts $sf "SOURCE_STATUS=$impl_status"
puts $sf "SOURCE_NEEDS_REFRESH=$impl_refresh"
puts $sf "SOURCE_STRATEGY=$impl_strategy"
puts $sf "WNS_NS=$wns"
puts $sf "WHS_NS=$whs"
puts $sf "SETUP_VIOLATING_PATHS=[llength $setup_bad]"
puts $sf "HOLD_VIOLATING_PATHS=[llength $hold_bad]"
puts $sf "BITSTREAM=$bit_file"
puts $sf "BITSTREAM_SIZE=[file size $bit_file]"
close $sf

close_design
close_project
puts "04I4G1_VALIDATED_ROUTE_BITSTREAM_PASS WNS=$wns WHS=$whs"
