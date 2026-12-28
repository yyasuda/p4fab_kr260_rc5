set guard_file [open [file join $reports_dir vnp4_integration_structure_synth.txt] w]
proc q_one {pattern label} {
  set cells [get_cells -hier -quiet -filter "NAME == $pattern"]
  if {[llength $cells] != 1} { error "$label expected one cell '$pattern', got $cells" }
  return [lindex $cells 0]
}
foreach {name label} {
  u_packet_fabric/mux_inst MUX
  u_packet_fabric/input_adapter_inst INPUT_ADAPTER
  u_packet_fabric/vnp4_cross_inst VNP4
  u_packet_fabric/output_adapter_inst OUTPUT_ADAPTER
  u_packet_fabric/egress_selector_inst EGRESS_SELECTOR
} {
  puts $guard_file "$label=[q_one $name $label]"
}
set vnp4 [q_one u_packet_fabric/vnp4_cross_inst VNP4]
set mux [q_one u_packet_fabric/mux_inst MUX]
set selector [q_one u_packet_fabric/egress_selector_inst EGRESS_SELECTOR]
foreach {pin width} {
  s_axis_tdata 32 s_axis_tkeep 4 user_metadata_in 106 user_metadata_out 106
} {
  set p [get_pins -quiet $vnp4/${pin}\[*\]]
  if {[llength $p] != $width} { close $guard_file; error "VNP4 $pin width expected $width, got [llength $p]" }
}
foreach port {0 1} {
  q_one u_port${port}_endpoint/u_tx_frame_store PORT${port}_TX_STORE
  q_one u_port${port}_endpoint/g_clock_converter_${port}.u_rx_clock_converter PORT${port}_CDC
}
q_one u_port0_endpoint/g_rx_store_32.u_rx_frame_store PORT0_RX32_STORE
q_one u_port1_endpoint/g_rx_store_32.u_rx_frame_store PORT1_RX32_STORE
set common [get_nets -segments -quiet -of_objects [list \
  [get_pins $vnp4/s_axis_aclk] [get_pins $mux/aclk] [get_pins $selector/aclk]]]
set clock_net_sets {}
foreach pin [list [get_pins $vnp4/s_axis_aclk] [get_pins $mux/aclk] [get_pins $selector/aclk]] {
  lappend clock_net_sets [get_nets -segments -quiet -of_objects $pin]
}
set common [lindex $clock_net_sets 0]
foreach nets [lrange $clock_net_sets 1 end] {
  set next {}
  foreach n $common { if {[lsearch -exact $nets $n] >= 0} { lappend next $n } }
  set common $next
}
if {[llength $common] == 0} { close $guard_file; error "VNP4/MUX/EGRESS_SELECTOR do not share gtx clock" }
puts $guard_file "VNP4_MUX_EGRESS_SELECTOR_CLOCK_COMMON=$common"
puts $guard_file "MUX=$mux EGRESS_SELECTOR=$selector RESULT=PASS"
close $guard_file
