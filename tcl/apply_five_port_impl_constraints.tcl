# Preserve the exact RC2 RGMII/IODELAY implementation guard, then add the
# validated 06c mailbox bundle constraint after all OOC netlists are linked.
set eval_tcl_dir [file normalize [file dirname [info script]]]
set eval_root [file normalize [file join $eval_tcl_dir ..]]
source [file join $eval_root tcl apply_impl_constraints.tcl]
source [file join $eval_root constraints pause_config_mailbox_five_port.xdc]
if {[llength $cfg_mailbox_src] != 12 || [llength $cfg_mailbox_dst] != 12} {
  error "06d-3 mailbox bundle constraint guard failed: src=[llength $cfg_mailbox_src] dst=[llength $cfg_mailbox_dst]"
}

# The RC2 routed checkpoint placed the J10B RX BUFG at X1Y3.  With the larger
# four-port design unconstrained placement selected X1Y1, adding ~1.38 ns of
# clock insertion delay and breaking the otherwise unchanged 340 ps input
# timing contract.  Preserve the validated RC2 clock root; do not alter the
# PHY or IDELAY values.
set j10b_bufg [get_cells -hier -quiet -filter {NAME =~ u_port0_verilog_ethernet/u_rgmii_phy_if/* && REF_NAME == BUFGCE}]
if {[llength $j10b_bufg] != 1} {
  error "06d-3 J10B RX BUFG guard failed: $j10b_bufg"
}
set j10b_rx_net [get_nets -quiet -of_objects [get_pins -of_objects $j10b_bufg -filter {REF_PIN_NAME == O}]]
if {[llength $j10b_rx_net] != 1} {
  error "06d-3 J10B RX clock-net guard failed: $j10b_rx_net"
}
set_property USER_CLOCK_ROOT X1Y3 $j10b_rx_net
# RC2 routed checkpoint used BUFGCE_X0Y88.  The unconstrained four-port
# placement selected X0Y91 inside the same root and still lost hold margin.
set_property LOC BUFGCE_X0Y88 $j10b_bufg

# Each GEM DATAPATH linux_ready crosses from its independent 100 MHz CSR
# domain into the common 125 MHz endpoint lifecycle through a two-flop
# ASYNC_REG synchronizer.  Exclude only the two asynchronous launches into
# the first stages; both second stages remain timed.
set ready_sync_d [get_pins -hier -quiet -filter {NAME =~ */ready_to_fabric/m_reg/D}]
if {[llength $ready_sync_d] != 2} {
  error "07d-1 GEM0/GEM1 READY synchronizer first-stage guard failed: $ready_sync_d"
}
set_false_path -to $ready_sync_d

# quiesce_idle is registered in each endpoint's 125 MHz lifecycle source
# domain.  Exclude only that registered Q -> matching 100 MHz synchronizer
# first-stage D asynchronous launch.  The first-stage Q -> second-stage D
# paths remain normally timed.  Exact one-to-one guards prevent accidental
# widening if hierarchy or synthesis names change.
if {![info exists ::env(P4FAB_BUILD_DIR)]} { error "P4FAB_BUILD_DIR is required" }
set cdc_guard_path [file join [file normalize $::env(P4FAB_BUILD_DIR)] reports lifecycle_pause_cdc_exception_guard.txt]
file mkdir [file dirname $cdc_guard_path]
set cdc_guard [open $cdc_guard_path w]
foreach gem {gem0 gem1} {
  set src_ff [get_cells -hier -quiet -filter "NAME =~ u_${gem}_endpoint/life/quiesce_idle_reg"]
  set dst_d [get_pins -hier -quiet -filter "NAME =~ */${gem}_pause/inst/datapath_meta_reg/D"]
  if {[llength $src_ff] != 1 || [llength $dst_d] != 1} {
    close $cdc_guard
    error "07d-4n ${gem} lifecycle/PAUSE CDC endpoint guard failed: src=$src_ff dst=$dst_d"
  }
  set_false_path -from $src_ff -to $dst_d
  puts $cdc_guard "GEM=$gem SOURCE=$src_ff SOURCE_Q=[get_pins -of_objects $src_ff -filter {REF_PIN_NAME == Q}] DESTINATION=$dst_d EXCEPTION=FALSE_PATH"
}
puts $cdc_guard "RESULT=PASS COUNT=2"
close $cdc_guard

# control_aresetn is now the proc_sys_reset peripheral reset, synchronous to
# clk_pl_0 (100 MHz), and is intentionally used as the asynchronous assertion
# input of the existing 125 MHz statistics reset synchronizer.  All three
# ASYNC_REG stages share that asynchronous CLR; recovery/removal are provided
# by the three-cycle synchronous deassertion sequence, not by timing CLR
# against the unrelated 125 MHz clock.  Exclude only those three CLR pins;
# every D/C path between synchronizer stages remains normally timed.
set stats_reset_async_clr [get_pins -hier -quiet -filter {NAME =~ u_stats_axi_reset_sync/sync_ff_reg[*]/CLR}]
if {[llength $stats_reset_async_clr] != 3} {
  error "06d-4 reset-fix statistics reset CLR guard failed: $stats_reset_async_clr"
}
set_false_path -to $stats_reset_async_clr
