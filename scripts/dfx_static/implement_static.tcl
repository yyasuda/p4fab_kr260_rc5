# Explicit source-first reset-capable static implementation.  This is a
# reviewable consolidation of the final R7 placement/routing procedure; it
# does not evaluate or rewrite another Tcl script at runtime.
set repo [file normalize $::env(DFX_STATIC_REPO)]
set run [file normalize $::env(DFX_STATIC_RUN)]
set threads $::env(DFX_STATIC_THREADS)
set artifacts [file join $run artifacts]
set reports [file join $run reports]
set static_dcp [file join $artifacts static_reset_synth.dcp]
set rm_dcp [file join $artifacts rm_initial_synth.dcp]
source [file join $repo scripts dfx_static placement_readback_guard.tcl]
set_param general.maxThreads $threads
proc stamp {label} {
  global run
  set f [open [file join $run build_times.tsv] a]
  puts $f "$label\t[clock milliseconds]"
  close $f
}
foreach f [list $static_dcp $rm_dcp] { if {![file isfile $f]} { error "missing implementation input $f" } }
stamp implementation_start
open_checkpoint $static_dcp
set rp_path u_packet_fabric/u_vnp4_rp
set expected_boundary $::env(P4FAB_EXPECTED_RP_BOUNDARY)
read_checkpoint -cell $rp_path $rm_dcp
set_property HD.RECONFIGURABLE true [get_cells $rp_path]
set guard [open [file join $reports axi_response_buffer_guard.txt] w]
puts $guard "SOURCE_GUARD=RM DCP SHA-256 is checked externally against the corrected-wrapper record"
puts $guard "SEMANTICS=four DONT_TOUCH LUT1 INIT=2'h2 identity combinational buffers; no clock/register/cycle latency"
puts $guard "NOTE=synthesis may rename constant-driven LUT1 cells; routed boundary and route-error checks are authoritative"
puts $guard "AXI_RESPONSE=BRESP/RRESP remain VNP4-driven 2'b00 OKAY"
close $guard
create_pblock pblock_vnp4
set apply_08_5b2a_rp20_geometry [expr {[info exists ::env(P4FAB_APPLY_08_5B2A_RP20_GEOMETRY)] && $::env(P4FAB_APPLY_08_5B2A_RP20_GEOMETRY) eq "1"}]
set apply_08_5b2a_rp35_geometry [expr {[info exists ::env(P4FAB_APPLY_08_5B2A_RP35_GEOMETRY)] && $::env(P4FAB_APPLY_08_5B2A_RP35_GEOMETRY) eq "1"}]
if {$apply_08_5b2a_rp35_geometry} {
  set rp_grid_ranges {SLICE_X23Y54:SLICE_X60Y125 RAMB18_X0Y24:RAMB18_X2Y47 RAMB36_X0Y12:RAMB36_X2Y23 DSP48E2_X6Y24:DSP48E2_X12Y47 URAM288_X0Y12:URAM288_X0Y15}
} elseif {$apply_08_5b2a_rp20_geometry} {
  set rp_grid_ranges {SLICE_X15Y60:SLICE_X60Y119 RAMB18_X0Y24:RAMB18_X2Y47 RAMB36_X0Y12:RAMB36_X2Y23 DSP48E2_X6Y24:DSP48E2_X12Y47 URAM288_X0Y12:URAM288_X0Y15}
} else {
  set rp_grid_ranges {SLICE_X23Y60:SLICE_X60Y119 RAMB18_X0Y24:RAMB18_X2Y47 RAMB36_X0Y12:RAMB36_X2Y23 DSP48E2_X6Y24:DSP48E2_X12Y47 URAM288_X0Y12:URAM288_X0Y15}
}
resize_pblock [get_pblocks pblock_vnp4] -add $rp_grid_ranges
set_property SNAPPING_MODE ROUTING [get_pblocks pblock_vnp4]
set_property RESET_AFTER_RECONFIG true [get_pblocks pblock_vnp4]
add_cells_to_pblock [get_pblocks pblock_vnp4] [get_cells $rp_path]
set rp_geometry_report [open [file join $reports rp_geometry.txt] w]
puts $rp_geometry_report "APPLY_08_5B2A_RP20_GEOMETRY=$apply_08_5b2a_rp20_geometry"
puts $rp_geometry_report "APPLY_08_5B2A_RP35_GEOMETRY=$apply_08_5b2a_rp35_geometry"
puts $rp_geometry_report "GRID_RANGES=[get_property GRID_RANGES [get_pblocks pblock_vnp4]]"
puts $rp_geometry_report "DERIVED_RANGES=[get_property DERIVED_RANGES [get_pblocks pblock_vnp4]]"
close $rp_geometry_report
set ::env(P4FAB_BUILD_DIR) [file join $run five-port]
set ::env(P4FAB_J10B_RX_IDELAY_PS) 900
source [file join $repo tcl apply_five_port_impl_constraints.tcl]
source [file join $repo tcl dfx reset_cdc_constraints.tcl]
opt_design
proc check_shared_ce {stage report_path include_stats} {
  set f [open $report_path a]
  set ok 1
  set expected {u_r5_gtx_clk_bufgce u_r5_refclk_bufgce}
  if {$include_stats} { lappend expected u_packet_fabric/statistics_axil_inst/snapshot_pulse_reg_bufg_place }
  set common_driver {}
  foreach c $expected {
    set cell [get_cells -quiet $c]
    set ce [get_pins -quiet $c/CE]
    set net [get_nets -quiet -segments -of_objects $ce]
    set drv [get_pins -quiet -leaf -of_objects $net -filter {DIRECTION == OUT}]
    set drv_cells [get_cells -quiet -of_objects $drv]
    puts $f "STAGE=$stage CELL=$c REF=[get_property REF_NAME $cell] CE_NET=$net DRIVER=$drv DRIVER_CELL=$drv_cells DRIVER_REF=[get_property REF_NAME $drv_cells]"
    if {[llength $cell] != 1 || [llength $drv_cells] != 1 || [get_property REF_NAME $drv_cells] ne {LUT1}} { set ok 0 }
    if {$common_driver eq {}} { set common_driver $drv_cells }
    if {$drv_cells ne $common_driver} { set ok 0 }
  }
  puts $f "STAGE=$stage COMMON_DRIVER=$common_driver EXPECTED=u_r7_shared_ce_lut"
  if {$common_driver ne {u_r7_shared_ce_lut}} { set ok 0 }
  puts $f "STAGE=$stage RESULT=[expr {$ok ? {PASS} : {FAIL}}]"
  close $f
  if {!$ok} { error "R7 shared CE topology invalid at $stage" }
}
set ce_report [file join $reports ce_routing_guard.txt]
check_shared_ce POST_OPT $ce_report 0
proc check_debug_absent {stage report_path} {
  set f [open $report_path a]
  set ila [get_cells -quiet -hier -filter {REF_NAME =~ ila_* || ORIG_REF_NAME =~ ila_*}]
  set vio [get_cells -quiet -hier -filter {REF_NAME =~ vio_* || ORIG_REF_NAME =~ vio_*}]
  set dbg [get_cells -quiet -hier -filter {NAME =~ dbg_hub || NAME =~ dbg_hub/*}]
  set dbgb [get_cells -quiet -hier -filter {NAME =~ dbg_hub/* && REF_NAME == BUFGCE}]
  puts $f "STAGE=$stage ILA_COUNT=[llength $ila] VIO_COUNT=[llength $vio] DEBUG_HUB_COUNT=[llength $dbg] DEBUG_HUB_BUFGCE_COUNT=[llength $dbgb]"
  close $f
  if {[llength $ila] || [llength $vio] || [llength $dbg] || [llength $dbgb]} { error "debug core reappeared at $stage" }
}
proc check_untouched_bufgce {stage report_path} {
  set untouched {
    u_gem0_endpoint/rr/sync_ff_reg[2]_bufg_place
    u_gem1_endpoint/rr/sync_ff_reg[2]_bufg_place
    u_port0_endpoint/u_rx_reset_sync/sync_ff_reg[2]_bufg_place
    u_port0_verilog_ethernet/u_rgmii_phy_if/rx_ssio_ddr_inst/clk_bufg
    u_port1_endpoint/u_rx_reset_sync/sync_ff_reg[2]_bufg_place
    u_port1_verilog_ethernet/u_rgmii_phy_if/rx_ssio_ddr_inst/clk_bufg
  }
  set f [open $report_path a]
  set ok [expr {[llength [get_cells -quiet -hier -filter {REF_NAME == BUFGCE}]] == 9}]
  puts $f "STAGE=$stage BUFGCE_COUNT=[llength [get_cells -quiet -hier -filter {REF_NAME == BUFGCE}]]"
  foreach c $untouched {
    set ce [get_pins -quiet $c/CE]
    set net [get_nets -quiet -segments -of_objects $ce]
    set drv [get_pins -quiet -leaf -of_objects $net -filter {DIRECTION == OUT}]
    set dc [get_cells -quiet -of_objects $drv]
    set ref [get_property REF_NAME $dc]
    puts $f "STAGE=$stage UNTOUCHED_CELL=$c CE_NET=$net DRIVER=$dc DRIVER_REF=$ref"
    if {[llength $dc] != 1 || $ref ne {VCC}} { set ok 0 }
  }
  puts $f "STAGE=$stage UNTOUCHED_RESULT=[expr {$ok ? {PASS} : {FAIL}}]"
  close $f
  if {!$ok} { error "non-target BUFGCE topology changed at $stage" }
}
set debug_report [file join $reports debug_exclusion_guard.txt]
set untouched_report [file join $reports untouched_bufgce_guard.txt]
check_debug_absent POST_OPT $debug_report
set guard [open [file join $reports axi_response_buffer_guard.txt] a]
foreach c [get_cells -quiet -hier -filter {NAME =~ *resp*}] {
  puts $guard "POST_OPT_CELL=$c REF_NAME=[get_property REF_NAME $c] DONT_TOUCH=[get_property DONT_TOUCH $c]"
}
close $guard
set apply_vcc_loc [expr {[info exists ::env(P4FAB_APPLY_VCC_LOC)] && $::env(P4FAB_APPLY_VCC_LOC) eq "1"}]
set apply_08_5a4b_mac_loc [expr {[info exists ::env(P4FAB_APPLY_08_5A4B_MAC_LOC)] && $::env(P4FAB_APPLY_08_5A4B_MAC_LOC) eq "1"}]
set apply_08_5a4d_reset_loc [expr {[info exists ::env(P4FAB_APPLY_08_5A4D_RESET_LOC)] && $::env(P4FAB_APPLY_08_5A4D_RESET_LOC) eq "1"}]
set apply_08_5a4f_vcc_pblock [expr {[info exists ::env(P4FAB_APPLY_08_5A4F_VCC_PBLOCK)] && $::env(P4FAB_APPLY_08_5A4F_VCC_PBLOCK) eq "1"}]
set apply_08_5a4h_lut_locs [expr {[info exists ::env(P4FAB_APPLY_08_5A4H_LUT_LOCS)] && $::env(P4FAB_APPLY_08_5A4H_LUT_LOCS) eq "1"}]
set apply_08_5b2a_coplacement [expr {[info exists ::env(P4FAB_APPLY_08_5B2A_COPLACEMENT)] && $::env(P4FAB_APPLY_08_5B2A_COPLACEMENT) eq "1"}]
set apply_08_5b2a_dual_ff_coplacement [expr {[info exists ::env(P4FAB_APPLY_08_5B2A_DUAL_FF_COPLACEMENT)] && $::env(P4FAB_APPLY_08_5B2A_DUAL_FF_COPLACEMENT) eq "1"}]
set apply_08_5b2a_x42_aff2 [expr {[info exists ::env(P4FAB_APPLY_08_5B2A_X42_AFF2)] && $::env(P4FAB_APPLY_08_5B2A_X42_AFF2) eq "1"}]
set apply_08_5b2a_cdc_3ff [expr {[info exists ::env(P4FAB_APPLY_08_5B2A_CDC_3FF)] && $::env(P4FAB_APPLY_08_5B2A_CDC_3FF) eq "1"}]
set apply_08_5b2a_cdc_single_anchor [expr {[info exists ::env(P4FAB_APPLY_08_5B2A_CDC_SINGLE_ANCHOR)] && $::env(P4FAB_APPLY_08_5B2A_CDC_SINGLE_ANCHOR) eq "1"}]
set apply_08_5b2a_reset_fdce_4cell [expr {[info exists ::env(P4FAB_APPLY_08_5B2A_RESET_FDCE_4CELL)] && $::env(P4FAB_APPLY_08_5B2A_RESET_FDCE_4CELL) eq "1"}]
if {[expr {$apply_08_5b2a_coplacement + $apply_08_5b2a_dual_ff_coplacement + $apply_08_5b2a_x42_aff2}] > 1} {
  error "08-5b-2a: placement trials are mutually exclusive"
}
set vcc_static_placement_report [file join $reports vcc_static_placement.txt]
set vcc_static_placement {
  {u_port1_endpoint/u_tx_frame_store/g_bank_ram[2].u_bank_ram/tx_tdata[7]_i_6} SLICE_X24Y125
  {u_port1_endpoint/u_tx_frame_store/reader_load_pending_reg} SLICE_X23Y128
  {u_port1_endpoint/u_tx_frame_store/drain_lane[1]_i_1} SLICE_X24Y127
  {u_port1_endpoint/u_tx_frame_store/current_level_bytes0__0_carry_i_21} SLICE_X24Y125
}
set vcc_place [open $vcc_static_placement_report w]
puts $vcc_place "APPLY_VCC_LOC=$apply_vcc_loc"
puts $vcc_place "APPLY_08_5A4B_MAC_LOC=$apply_08_5a4b_mac_loc"
puts $vcc_place "APPLY_08_5A4D_RESET_LOC=$apply_08_5a4d_reset_loc"
puts $vcc_place "APPLY_08_5A4F_VCC_PBLOCK=$apply_08_5a4f_vcc_pblock"
puts $vcc_place "APPLY_08_5A4H_LUT_LOCS=$apply_08_5a4h_lut_locs"
puts $vcc_place "APPLY_08_5B2A_COPLACEMENT=$apply_08_5b2a_coplacement"
puts $vcc_place "APPLY_08_5B2A_DUAL_FF_COPLACEMENT=$apply_08_5b2a_dual_ff_coplacement"
puts $vcc_place "APPLY_08_5B2A_X42_AFF2=$apply_08_5b2a_x42_aff2"
puts $vcc_place "APPLY_08_5B2A_CDC_3FF=$apply_08_5b2a_cdc_3ff"
puts $vcc_place "APPLY_08_5B2A_CDC_SINGLE_ANCHOR=$apply_08_5b2a_cdc_single_anchor"
puts $vcc_place "APPLY_08_5B2A_RESET_FDCE_4CELL=$apply_08_5b2a_reset_fdce_4cell"
puts $vcc_place {BASIS=known-good RC4 static_initial_routed.dcp placement; optional fallback for diagnosed Static TX frame-store VCC loads}
if {$apply_vcc_loc} {
  foreach {cell_name target_loc} $vcc_static_placement {
    set cell [get_cells -quiet $cell_name]
    if {[llength $cell] != 1} {
      close $vcc_place
      error "VCC placement target cell is not unique: $cell_name count=[llength $cell]"
    }
    set_property LOC $target_loc $cell
    puts $vcc_place "CONSTRAINT_CELL=$cell_name TARGET_LOC=$target_loc REF_NAME=[get_property REF_NAME $cell]"
  }
}
# 08-5a-4a identified this Static MAC RX-control FDRE as the run1
# HDPostRouteDRC-04 VCC load at SLICE_X43Y59.  The selected LOC is the
# placement used by both run2 and the validated 08-4e2d5 Static.  Keep this
# correction independent of the legacy four-cell fallback so that the next
# implementation changes exactly one placement variable.
set mac_loc_cell_name {u_port0_verilog_ethernet/u_mac/mac_ctrl.mac_ctrl_rx_inst/m_axis_tlast_reg_reg}
set mac_loc_target SLICE_X26Y171
if {$apply_08_5a4b_mac_loc} {
  set mac_loc_cell [get_cells -quiet $mac_loc_cell_name]
  if {[llength $mac_loc_cell] != 1} {
    close $vcc_place
    error "08-5a-4b: target cell not uniquely found: $mac_loc_cell_name count=[llength $mac_loc_cell]"
  }
  set_property LOC $mac_loc_target $mac_loc_cell
  puts $vcc_place "08_5A4B_CONSTRAINT_CELL=$mac_loc_cell_name TARGET_LOC=$mac_loc_target REF_NAME=[get_property REF_NAME $mac_loc_cell]"
}
# 08-5a-4c traced Constraints 18-4430 to this high-fanout boundary
# reset driver being placed immediately above the RP.  This LOC is the
# placement used by the validated 08-4e2d5 Static.  Keep it separately
# switchable and do not constrain its BEL or any PartPin.
set reset_loc_cell_name {u_software_reset/controller/dataplane_resetn_reg}
set reset_loc_target SLICE_X33Y137
if {$apply_08_5a4d_reset_loc} {
  set reset_loc_cell [get_cells -quiet $reset_loc_cell_name]
  if {[llength $reset_loc_cell] != 1} {
    close $vcc_place
    error "08-5a-4d: reset driver not uniquely found: $reset_loc_cell_name count=[llength $reset_loc_cell]"
  }
  set_property LOC $reset_loc_target $reset_loc_cell
  puts $vcc_place "08_5A4D_CONSTRAINT_CELL=$reset_loc_cell_name TARGET_LOC=$reset_loc_target REF_NAME=[get_property REF_NAME $reset_loc_cell]"
}
# 08-5a-4e traced the run4d special-VCC violation to the unused A6
# physical inputs of exactly these two Static LUTs when the placer put them
# at SLICE_X43Y59, immediately below the RP.  Guide only these cells to the
# compact region containing every previously safe placement.  This is a
# normal Static placement Pblock: do not contain routing, exclude unrelated
# placement, prohibit sites, or fix either cell to a LOC/BEL.
set vcc_pblock_name pblock_08_5a4f_vcc_loads
set vcc_pblock_range {SLICE_X39Y120:SLICE_X51Y127}
set vcc_arbiter_cell_name {u_packet_fabric/mux_inst/inst/gen_int_arbiter.gen_arbiter.axis_switch_v1_1_36_axis_switch_arbiter/gen_mi_arb[0].gen_arb_algorithm.gen_round_robin.inst_arb_rr_0/gen_fpga.genblk2.gen_mux_5_8[117].mux_s2_inst_i_1}
set vcc_adapter_cell_name {u_packet_fabric/input_adapter_inst/u_vnp4_rp_i_2}
set vcc_arbiter_loc_target SLICE_X40Y127
set vcc_adapter_loc_target SLICE_X42Y120
if {$apply_08_5a4h_lut_locs} {
  set vcc_arbiter_cell [get_cells -quiet $vcc_arbiter_cell_name]
  set vcc_adapter_cell [get_cells -quiet $vcc_adapter_cell_name]
  if {[llength $vcc_arbiter_cell] != 1 || [llength $vcc_adapter_cell] != 1} {
    close $vcc_place
    error "08-5a-4h: LUT target resolution failed: arbiter=[llength $vcc_arbiter_cell] adapter=[llength $vcc_adapter_cell]"
  }
  if {[get_property REF_NAME $vcc_arbiter_cell] ne {LUT2} || [get_property REF_NAME $vcc_adapter_cell] ne {LUT3}} {
    close $vcc_place
    error "08-5a-4h: target primitive mismatch: arbiter=[get_property REF_NAME $vcc_arbiter_cell] adapter=[get_property REF_NAME $vcc_adapter_cell]"
  }
  foreach {cell target} [list $vcc_arbiter_cell $vcc_arbiter_loc_target $vcc_adapter_cell $vcc_adapter_loc_target] {
    set site [get_sites -quiet $target]
    if {[llength $site] != 1} {
      close $vcc_place
      error "08-5a-4h: target site does not uniquely exist: $target count=[llength $site]"
    }
    if {[llength [get_pblocks -quiet -of_objects $cell]] != 0} {
      close $vcc_place
      error "08-5a-4h: target is not unconstrained Static logic: $cell pblocks=[get_pblocks -quiet -of_objects $cell]"
    }
    if {[lsearch -exact [get_sites -quiet -of_objects [get_pblocks pblock_vnp4]] $site] >= 0} {
      close $vcc_place
      error "08-5a-4h: target site is inside RP placement pblock: $target"
    }
    set occupants [get_cells -quiet -hier -filter "LOC == $target"]
    if {[llength $occupants] != 0} {
      close $vcc_place
      error "08-5a-4h: target site already has explicit LOC cells: $target occupants=$occupants"
    }
    set_property LOC $target $cell
  }
  puts $vcc_place "08_5A4H_CONSTRAINT_CELL=$vcc_arbiter_cell_name TARGET_LOC=$vcc_arbiter_loc_target REF_NAME=[get_property REF_NAME $vcc_arbiter_cell]"
  puts $vcc_place "08_5A4H_CONSTRAINT_CELL=$vcc_adapter_cell_name TARGET_LOC=$vcc_adapter_loc_target REF_NAME=[get_property REF_NAME $vcc_adapter_cell]"
}
# 08-5b-2a-10 changes exactly one placement variable: move only the
# output-adapter Destination FF beside the existing Source FF.  The Source
# remains unconstrained by this trial and must read back at its established
# SLICE_X41Y59/DFF2 placement after place_design.
set coplace_source_name {u_packet_fabric/output_adapter_inst/in_packet_reg}
set coplace_destination_name {u_packet_fabric/output_adapter_inst/selected_mask_reg[4]}
set coplace_peer_name {u_packet_fabric/output_adapter_inst/selected_mask_reg[6]}
set coplace_source_loc SLICE_X41Y59
set coplace_source_bel DFF2
set coplace_destination_loc SLICE_X41Y59
set coplace_destination_bel FFF2
if {$apply_08_5b2a_coplacement || $apply_08_5b2a_dual_ff_coplacement} {
  set coplace_source [get_cells -quiet $coplace_source_name]
  set coplace_destination [get_cells -quiet $coplace_destination_name]
  set coplace_peer [get_cells -quiet $coplace_peer_name]
  set coplace_site [get_sites -quiet $coplace_destination_loc]
  set coplace_bel [get_bels -quiet ${coplace_destination_loc}/${coplace_destination_bel}]
  if {[llength $coplace_source] != 1 || [llength $coplace_destination] != 1 || [llength $coplace_peer] != 1} {
    close $vcc_place
    error "08-5b-2a-10: cell uniqueness failed source=[llength $coplace_source] destination=[llength $coplace_destination] peer=[llength $coplace_peer]"
  }
  foreach cell [list $coplace_source $coplace_destination $coplace_peer] {
    if {[get_property REF_NAME $cell] ne {FDCE} || [get_property INIT $cell] ne {1'b0}} {
      close $vcc_place
      error "08-5b-2a-10: primitive/INIT mismatch cell=$cell ref=[get_property REF_NAME $cell] init=[get_property INIT $cell]"
    }
  }
  if {[llength $coplace_site] != 1 || [llength $coplace_bel] != 1 || [get_property TYPE $coplace_bel] ne {FFF2}} {
    close $vcc_place
    error "08-5b-2a-10: target site/BEL illegal site=$coplace_site bel=$coplace_bel"
  }
  foreach pin {C CE CLR} {
    set destination_net [get_nets -quiet -of_objects [get_pins -quiet ${coplace_destination}/${pin}]]
    set peer_net [get_nets -quiet -of_objects [get_pins -quiet ${coplace_peer}/${pin}]]
    if {$destination_net ne $peer_net} {
      close $vcc_place
      error "08-5b-2a-10: peer control tuple mismatch pin=$pin destination=$destination_net peer=$peer_net"
    }
  }
  if {[get_property -quiet LOC $coplace_destination] ne {} || [get_property -quiet BEL $coplace_destination] ne {}} {
    close $vcc_place
    error "08-5b-2a-10: destination already has placement guidance LOC=[get_property -quiet LOC $coplace_destination] BEL=[get_property -quiet BEL $coplace_destination]"
  }
  if {$apply_08_5b2a_dual_ff_coplacement &&
      ([get_property -quiet LOC $coplace_source] ne {} || [get_property -quiet BEL $coplace_source] ne {})} {
    close $vcc_place
    error "08-5b-2a-11: source already has placement guidance LOC=[get_property -quiet LOC $coplace_source] BEL=[get_property -quiet BEL $coplace_source]"
  }
  if {$apply_08_5b2a_dual_ff_coplacement} {
    set source_site [get_sites -quiet $coplace_source_loc]
    set source_bel [get_bels -quiet ${coplace_source_loc}/${coplace_source_bel}]
    if {[llength $source_site] != 1 || [llength $source_bel] != 1 || [get_property TYPE $source_bel] ne {DFF2}} {
      close $vcc_place
      error "08-5b-2a-11: source site/BEL illegal site=$source_site bel=$source_bel"
    }
    set_property LOC $coplace_source_loc $coplace_source
    set_property BEL $coplace_source_bel $coplace_source
  }
  set_property LOC $coplace_destination_loc $coplace_destination
  set_property BEL $coplace_destination_bel $coplace_destination
  puts $vcc_place "08_5B2A_COPLACEMENT_SOURCE=$coplace_source_name EXPECTED_LOC=$coplace_source_loc EXPECTED_BEL=$coplace_source_bel"
  puts $vcc_place "08_5B2A_COPLACEMENT_DESTINATION=$coplace_destination_name TARGET_LOC=$coplace_destination_loc TARGET_BEL=$coplace_destination_bel"
  puts $vcc_place "08_5B2A_COPLACEMENT_PEER=$coplace_peer_name PEER_CONTROL_TUPLE_MATCH=1"
  puts $vcc_place "08_5B2A_DUAL_FF_SOURCE_GUIDANCE=$apply_08_5b2a_dual_ff_coplacement"
}
# 08-5b-2a-16 changes only the Destination FF placement.  X42/AFF2 uses
# the X29 clock terminal class, which is outside the RP placement footprint.
# The Source remains unconstrained and is guarded after place_design.
set x42_destination_loc SLICE_X42Y59
set x42_destination_bel AFF2
set x42_peer_name {u_packet_fabric/output_adapter_inst/selected_mask_reg[7]}
if {$apply_08_5b2a_x42_aff2} {
  set x42_source [get_cells -quiet $coplace_source_name]
  set x42_destination [get_cells -quiet $coplace_destination_name]
  set x42_peer [get_cells -quiet $x42_peer_name]
  set x42_site [get_sites -quiet $x42_destination_loc]
  set x42_bel [get_bels -quiet ${x42_destination_loc}/${x42_destination_bel}]
  if {[llength $x42_source] != 1 || [llength $x42_destination] != 1 || [llength $x42_peer] != 1} {
    close $vcc_place
    error "08-5b-2a-16: cell uniqueness failed source=[llength $x42_source] destination=[llength $x42_destination] peer=[llength $x42_peer]"
  }
  foreach cell [list $x42_source $x42_destination $x42_peer] {
    if {[get_property REF_NAME $cell] ne {FDCE} || [get_property INIT $cell] ne {1'b0}} {
      close $vcc_place
      error "08-5b-2a-16: primitive/INIT mismatch cell=$cell ref=[get_property REF_NAME $cell] init=[get_property INIT $cell]"
    }
  }
  if {[llength $x42_site] != 1 || [llength $x42_bel] != 1 || [get_property TYPE $x42_bel] ne {AFF2}} {
    close $vcc_place
    error "08-5b-2a-16: target site/BEL illegal site=$x42_site bel=$x42_bel"
  }
  if {[llength [get_cells -quiet -of_objects $x42_bel]] != 0} {
    close $vcc_place
    error "08-5b-2a-16: target BEL occupied: $x42_bel occupants=[get_cells -quiet -of_objects $x42_bel]"
  }
  foreach pin {C CE CLR} {
    set destination_net [get_nets -quiet -of_objects [get_pins -quiet ${x42_destination}/${pin}]]
    set peer_net [get_nets -quiet -of_objects [get_pins -quiet ${x42_peer}/${pin}]]
    if {$destination_net ne $peer_net} {
      close $vcc_place
      error "08-5b-2a-16: peer control tuple mismatch pin=$pin destination=$destination_net peer=$peer_net"
    }
  }
  if {[get_property -quiet LOC $x42_source] ne {} || [get_property -quiet BEL $x42_source] ne {}} {
    close $vcc_place
    error "08-5b-2a-16: Source must remain unconstrained LOC=[get_property -quiet LOC $x42_source] BEL=[get_property -quiet BEL $x42_source]"
  }
  if {[get_property -quiet LOC $x42_destination] ne {} || [get_property -quiet BEL $x42_destination] ne {}} {
    close $vcc_place
    error "08-5b-2a-16: Destination already constrained LOC=[get_property -quiet LOC $x42_destination] BEL=[get_property -quiet BEL $x42_destination]"
  }
  set_property LOC $x42_destination_loc $x42_destination
  set_property BEL $x42_destination_bel $x42_destination
  puts $vcc_place "08_5B2A_X42_SOURCE=$coplace_source_name GUIDANCE=NONE EXPECTED_LOC=$coplace_source_loc EXPECTED_BEL=$coplace_source_bel"
  puts $vcc_place "08_5B2A_X42_DESTINATION=$coplace_destination_name TARGET_LOC=$x42_destination_loc TARGET_BEL=$x42_destination_bel"
  puts $vcc_place "08_5B2A_X42_PEER=$x42_peer_name PEER_CONTROL_TUPLE_MATCH=1"
}
# 08-5b-2a-22 guides only the three ASYNC_REG stages of the Statistics AXI
# clock-converter synchronizer.  The run2 placement is reused because both
# the logic site and its control-routing INT tile are outside the RP DFX
# footprint.  The related LUT deliberately remains unconstrained.
set cdc_root {u_ps_base/stage1g4_ps_usb_gem2_nomdio_i/stats_axi_clock_converter/inst/gen_clock_conv.gen_async_lite_conv.clock_conv_lite_resp_r/handshake/xpm_cdc_single_src2dest_inst}
set cdc_site_name SLICE_X20Y63
set cdc_guidance [list \
  ${cdc_root}/syncstages_ff_reg\[0\] DFF2 \
  ${cdc_root}/syncstages_ff_reg\[1\] AFF2 \
  ${cdc_root}/syncstages_ff_reg\[2\] BFF2]
if {$apply_08_5b2a_cdc_3ff} {
  set cdc_site [get_sites -quiet $cdc_site_name]
  set rp_cell [get_cells -quiet $rp_path]
  if {[llength $cdc_site] != 1 || [llength $rp_cell] != 1} {
    close $vcc_place
    error "08-5b-2a-22: CDC site/RP resolution failed site=[llength $cdc_site] rp=[llength $rp_cell]"
  }
  set cdc_logic_tile [get_tiles -quiet -of_objects $cdc_site]
  set cdc_int_tile [get_tiles -quiet INT_X14Y63]
  set place_footprint [get_dfx_footprint -place -of_objects $rp_cell]
  set route_footprint [get_dfx_footprint -route -of_objects $rp_cell]
  foreach tile [list $cdc_logic_tile $cdc_int_tile] {
    if {[llength $tile] != 1 ||
        [lsearch -exact $place_footprint $tile] >= 0 ||
        [lsearch -exact $route_footprint $tile] >= 0} {
      close $vcc_place
      error "08-5b-2a-22: CDC tile intersects RP footprint tile=$tile"
    }
  }
  set cdc_cells [list]
  set control_tuple {}
  foreach {cell_name target_bel} $cdc_guidance {
    set cell [get_cells -quiet $cell_name]
    set bel [get_bels -quiet ${cdc_site_name}/${target_bel}]
    if {[llength $cell] != 1 || [llength $bel] != 1 || [get_property TYPE $bel] ne $target_bel} {
      close $vcc_place
      error "08-5b-2a-22: CDC cell/BEL resolution failed cell=$cell_name count=[llength $cell] bel=$bel"
    }
    if {[get_property REF_NAME $cell] ne {FDRE} ||
        [get_property INIT $cell] ne {1'b0} ||
        [get_property ASYNC_REG $cell] ne {1}} {
      close $vcc_place
      error "08-5b-2a-22: CDC primitive contract mismatch cell=$cell ref=[get_property REF_NAME $cell] init=[get_property INIT $cell] async=[get_property ASYNC_REG $cell]"
    }
    if {[get_property -quiet LOC $cell] ne {} || [get_property -quiet BEL $cell] ne {}} {
      close $vcc_place
      error "08-5b-2a-22: CDC cell already constrained cell=$cell LOC=[get_property -quiet LOC $cell] BEL=[get_property -quiet BEL $cell]"
    }
    set tuple [list]
    foreach pin {C CE R} {
      lappend tuple [get_nets -quiet -segments -of_objects [get_pins -quiet ${cell}/${pin}]]
    }
    if {$control_tuple eq {}} {
      set control_tuple $tuple
    } elseif {$tuple ne $control_tuple} {
      close $vcc_place
      error "08-5b-2a-22: CDC control tuple mismatch cell=$cell tuple=$tuple expected=$control_tuple"
    }
    set_property LOC $cdc_site_name $cell
    set_property BEL $target_bel $cell
    lappend cdc_cells $cell
    puts $vcc_place "08_5B2A_CDC_CONSTRAINT_CELL=$cell TARGET_LOC=$cdc_site_name TARGET_BEL=$target_bel REF_NAME=[get_property REF_NAME $cell] ASYNC_REG=[get_property ASYNC_REG $cell]"
  }
  puts $vcc_place "08_5B2A_CDC_CONTROL_TUPLE=$control_tuple LOGIC_TILE=$cdc_logic_tile INT_TILE=$cdc_int_tile FOOTPRINT_OUTSIDE=1"
}
# 08-5b-2a-24 anchors only stage0.  The ASYNC_REG-aware placer remains
# responsible for stage1/stage2; do not impose their LOC or BEL.
set cdc_stage_names [list \
  ${cdc_root}/syncstages_ff_reg\[0\] \
  ${cdc_root}/syncstages_ff_reg\[1\] \
  ${cdc_root}/syncstages_ff_reg\[2\]]
if {$apply_08_5b2a_cdc_single_anchor} {
  if {$apply_08_5b2a_cdc_3ff} {
    close $vcc_place
    error "08-5b-2a-24: single-anchor conflicts with legacy CDC 3FF guidance"
  }
  set cdc_site [get_sites -quiet $cdc_site_name]
  set cdc_anchor_bel [get_bels -quiet ${cdc_site_name}/DFF2]
  set rp_cell [get_cells -quiet $rp_path]
  if {[llength $cdc_site] != 1 || [llength $cdc_anchor_bel] != 1 || [llength $rp_cell] != 1} {
    close $vcc_place
    error "08-5b-2a-24: CDC anchor site/BEL/RP resolution failed"
  }
  set cdc_logic_tile [get_tiles -quiet -of_objects $cdc_site]
  set cdc_int_tile [get_tiles -quiet INT_X14Y63]
  set place_footprint [get_dfx_footprint -place -of_objects $rp_cell]
  set route_footprint [get_dfx_footprint -route -of_objects $rp_cell]
  foreach tile [list $cdc_logic_tile $cdc_int_tile] {
    if {[llength $tile] != 1 || [lsearch -exact $place_footprint $tile] >= 0 || [lsearch -exact $route_footprint $tile] >= 0} {
      close $vcc_place
      error "08-5b-2a-24: CDC anchor tile intersects RP footprint tile=$tile"
    }
  }
  set cdc_cells [list]
  set cdc_control_tuple {}
  foreach cell_name $cdc_stage_names {
    set cell [get_cells -quiet $cell_name]
    if {[llength $cell] != 1 || [get_property REF_NAME $cell] ne {FDRE} ||
        [get_property INIT $cell] ne {1'b0} || [get_property ASYNC_REG $cell] ne {1}} {
      close $vcc_place
      error "08-5b-2a-24: CDC stage contract failed cell=$cell_name count=[llength $cell]"
    }
    if {[get_property -quiet LOC $cell] ne {} || [get_property -quiet BEL $cell] ne {} ||
        [get_property IS_LOC_FIXED $cell] || [get_property IS_BEL_FIXED $cell]} {
      close $vcc_place
      error "08-5b-2a-24: CDC stage has explicit placement before anchoring cell=$cell LOC=[get_property -quiet LOC $cell] BEL=[get_property -quiet BEL $cell]"
    }
    set tuple [list]
    foreach pin {C CE R} {
      lappend tuple [get_nets -quiet -segments -of_objects [get_pins -quiet ${cell}/${pin}]]
    }
    if {$cdc_control_tuple eq {}} {
      set cdc_control_tuple $tuple
    } elseif {$tuple ne $cdc_control_tuple} {
      close $vcc_place
      error "08-5b-2a-24: CDC control tuple mismatch cell=$cell"
    }
    lappend cdc_cells $cell
  }
  set cdc_anchor [lindex $cdc_cells 0]
  set_property LOC $cdc_site_name $cdc_anchor
  set_property BEL DFF2 $cdc_anchor
  puts $vcc_place "08_5B2A_CDC_SINGLE_ANCHOR=$cdc_anchor TARGET_LOC=$cdc_site_name TARGET_BEL=DFF2"
  puts $vcc_place "08_5B2A_CDC_UNCONSTRAINED_STAGE=[lindex $cdc_cells 1]"
  puts $vcc_place "08_5B2A_CDC_UNCONSTRAINED_STAGE=[lindex $cdc_cells 2]"
  puts $vcc_place "08_5B2A_CDC_CONTROL_TUPLE=$cdc_control_tuple LOGIC_TILE=$cdc_logic_tile INT_TILE=$cdc_int_tile FOOTPRINT_OUTSIDE=1"
}
# 08-5b-2a-29 moves exactly the four diagnosed Static reset sinks away
# from the RP lower-boundary routing hotspot.  These placements were first
# proven legal against the run10 synthesized design by 08-5b-2a-28.
set reset_fdce_root {u_packet_fabric/counter_snapshot_inst}
set reset_fdce_guidance [list \
  [list ${reset_fdce_root}/shadow_ingress_bytes_reg\[133\] SLICE_X34Y123 EFF] \
  [list ${reset_fdce_root}/shadow_ingress_bytes_reg\[134\] SLICE_X35Y125 EFF] \
  [list ${reset_fdce_root}/shadow_ingress_bytes_reg\[135\] SLICE_X35Y123 EFF] \
  [list ${reset_fdce_root}/shadow_ingress_bytes_reg\[136\] SLICE_X34Y123 AFF]]
if {$apply_08_5b2a_reset_fdce_4cell} {
  set rp_cell [get_cells -quiet $rp_path]
  if {[llength $rp_cell] != 1} {
    close $vcc_place
    error "08-5b-2a-29: RP cell is not unique"
  }
  set place_footprint [get_dfx_footprint -place -of_objects $rp_cell]
  set route_footprint [get_dfx_footprint -route -of_objects $rp_cell]
  set reset_fdce_control_tuple {}
  foreach spec $reset_fdce_guidance {
    lassign $spec cell_name target_loc target_bel
    set cell [get_cells -quiet $cell_name]
    set site [get_sites -quiet $target_loc]
    set bel [get_bels -quiet ${target_loc}/${target_bel}]
    if {[llength $cell] != 1 || [llength $site] != 1 || [llength $bel] != 1 ||
        [get_property TYPE $bel] ne $target_bel} {
      close $vcc_place
      error "08-5b-2a-29: reset FDCE cell/site/BEL resolution failed cell=$cell_name site=$target_loc bel=$target_bel"
    }
    if {[get_property REF_NAME $cell] ne {FDCE} || [get_property INIT $cell] ne {1'b0} ||
        [get_property IS_LOC_FIXED $cell] || [get_property IS_BEL_FIXED $cell] ||
        [get_property -quiet LOC $cell] ne {} || [get_property -quiet BEL $cell] ne {}} {
      close $vcc_place
      error "08-5b-2a-29: reset FDCE baseline contract failed cell=$cell ref=[get_property REF_NAME $cell] init=[get_property INIT $cell] LOC=[get_property -quiet LOC $cell] BEL=[get_property -quiet BEL $cell]"
    }
    set tuple [list]
    foreach pin {C CE CLR} {
      lappend tuple [get_nets -quiet -segments -of_objects [get_pins -quiet ${cell}/${pin}]]
    }
    if {$reset_fdce_control_tuple eq {}} {
      set reset_fdce_control_tuple $tuple
    } elseif {$tuple ne $reset_fdce_control_tuple} {
      close $vcc_place
      error "08-5b-2a-29: reset FDCE control tuple mismatch cell=$cell tuple=$tuple expected=$reset_fdce_control_tuple"
    }
    set tile [get_tiles -quiet -of_objects $site]
    set control_nodes [get_nodes -quiet -of_objects [get_site_pins -quiet -of_objects $site -filter {NAME =~ */CLK* || NAME =~ */CKEN* || NAME =~ */SRST*}]]
    set footprint_nodes {}
    foreach node $control_nodes {
      set node_tile [get_tiles -quiet -of_objects $node]
      if {[lsearch -exact $place_footprint $node_tile] >= 0 || [lsearch -exact $route_footprint $node_tile] >= 0} {
        lappend footprint_nodes $node
      }
    }
    if {[lsearch -exact $place_footprint $tile] >= 0 || [lsearch -exact $route_footprint $tile] >= 0 || [llength $footprint_nodes] != 0} {
      close $vcc_place
      error "08-5b-2a-29: reset FDCE candidate intersects RP footprint cell=$cell site=$site tile=$tile nodes=$footprint_nodes"
    }
    set_property LOC $target_loc $cell
    set_property BEL $target_bel $cell
    puts $vcc_place "08_5B2A_RESET_FDCE_CONSTRAINT_CELL=$cell TARGET_LOC=$target_loc TARGET_BEL=$target_bel REF_NAME=[get_property REF_NAME $cell] CONTROL_TUPLE=$tuple FOOTPRINT_OUTSIDE=1"
  }
  puts $vcc_place "08_5B2A_RESET_FDCE_CONTROL_TUPLE=$reset_fdce_control_tuple"
}
set vcc_pblock_report [file join $reports localized_vcc_pblock.txt]
set vcc_pb_out [open $vcc_pblock_report w]
puts $vcc_pb_out "APPLY_08_5A4F_VCC_PBLOCK=$apply_08_5a4f_vcc_pblock"
puts $vcc_pb_out "PBLOCK=$vcc_pblock_name EXPECTED_RANGE=$vcc_pblock_range"
if {$apply_08_5a4f_vcc_pblock} {
  set vcc_arbiter_cell [get_cells -quiet $vcc_arbiter_cell_name]
  set vcc_adapter_cell [get_cells -quiet $vcc_adapter_cell_name]
  if {[llength $vcc_arbiter_cell] != 1 || [llength $vcc_adapter_cell] != 1} {
    close $vcc_pb_out
    error "08-5a-4f: target LUT cells not uniquely resolved: arbiter=[llength $vcc_arbiter_cell] adapter=[llength $vcc_adapter_cell]"
  }
  if {[get_property REF_NAME $vcc_arbiter_cell] ne {LUT2} || [get_property REF_NAME $vcc_adapter_cell] ne {LUT3}} {
    close $vcc_pb_out
    error "08-5a-4f: target primitive mismatch: arbiter=[get_property REF_NAME $vcc_arbiter_cell] adapter=[get_property REF_NAME $vcc_adapter_cell]"
  }
  if {[llength [get_pblocks -quiet $vcc_pblock_name]] != 0} {
    close $vcc_pb_out
    error "08-5a-4f: pblock already exists: $vcc_pblock_name"
  }
  create_pblock $vcc_pblock_name
  set vcc_pblock [get_pblocks $vcc_pblock_name]
  add_cells_to_pblock $vcc_pblock [list $vcc_arbiter_cell $vcc_adapter_cell]
  resize_pblock $vcc_pblock -add $vcc_pblock_range
  set_property IS_SOFT false $vcc_pblock
  set vcc_leaf_cells [get_cells -quiet -of_objects $vcc_pblock -filter {IS_PRIMITIVE == 1}]
  set vcc_sites [get_sites -quiet -of_objects $vcc_pblock]
  set rp_sites [get_sites -quiet -of_objects [get_pblocks pblock_vnp4]]
  set overlap_sites {}
  foreach site $vcc_sites {
    if {[lsearch -exact $rp_sites $site] >= 0} { lappend overlap_sites $site }
  }
  set overlap_sites [lsort -unique $overlap_sites]
  puts $vcc_pb_out "ARBITER_CELL=$vcc_arbiter_cell REF=[get_property REF_NAME $vcc_arbiter_cell]"
  puts $vcc_pb_out "ADAPTER_CELL=$vcc_adapter_cell REF=[get_property REF_NAME $vcc_adapter_cell]"
  puts $vcc_pb_out "GRID_RANGES=[get_property GRID_RANGES $vcc_pblock]"
  puts $vcc_pb_out "IS_SOFT=[get_property IS_SOFT $vcc_pblock] CONTAIN_ROUTING=[get_property CONTAIN_ROUTING $vcc_pblock] EXCLUDE_PLACEMENT=[get_property EXCLUDE_PLACEMENT $vcc_pblock]"
  puts $vcc_pb_out "LEAF_COUNT=[llength $vcc_leaf_cells] LEAF_CELLS=$vcc_leaf_cells"
  puts $vcc_pb_out "RP_OVERLAP_SITE_COUNT=[llength $overlap_sites]"
  if {[llength $vcc_leaf_cells] != 2 || [get_property GRID_RANGES $vcc_pblock] ne $vcc_pblock_range ||
      [get_property IS_SOFT $vcc_pblock] || [get_property CONTAIN_ROUTING $vcc_pblock] ||
      [get_property EXCLUDE_PLACEMENT $vcc_pblock] || [llength $overlap_sites] != 0} {
    close $vcc_pb_out
    error "08-5a-4f: localized Static Pblock guard failed"
  }
}
close $vcc_pb_out
close $vcc_place
place_design
set vcc_place [open $vcc_static_placement_report a]
set vcc_placement_ok 1
readback_legacy_vcc_placement $apply_vcc_loc $vcc_static_placement $vcc_place
set mac_loc_cell [get_cells -quiet $mac_loc_cell_name]
set mac_actual_loc [get_property -quiet LOC $mac_loc_cell]
set mac_actual_bel [get_property -quiet BEL $mac_loc_cell]
puts $vcc_place "08_5A4B_PLACED_CELL=$mac_loc_cell_name TARGET_LOC=$mac_loc_target ACTUAL_LOC=$mac_actual_loc ACTUAL_BEL=$mac_actual_bel"
if {$apply_08_5a4b_mac_loc && ([llength $mac_loc_cell] != 1 || $mac_actual_loc ne $mac_loc_target)} {
  set vcc_placement_ok 0
}
set reset_loc_cell [get_cells -quiet $reset_loc_cell_name]
set reset_actual_loc [get_property -quiet LOC $reset_loc_cell]
set reset_actual_bel [get_property -quiet BEL $reset_loc_cell]
puts $vcc_place "08_5A4D_PLACED_CELL=$reset_loc_cell_name TARGET_LOC=$reset_loc_target ACTUAL_LOC=$reset_actual_loc ACTUAL_BEL=$reset_actual_bel"
if {$apply_08_5a4d_reset_loc && ([llength $reset_loc_cell] != 1 || $reset_actual_loc ne $reset_loc_target)} {
  set vcc_placement_ok 0
}
set vcc_arbiter_cell [get_cells -quiet $vcc_arbiter_cell_name]
set vcc_adapter_cell [get_cells -quiet $vcc_adapter_cell_name]
set vcc_arbiter_actual_loc [get_property -quiet LOC $vcc_arbiter_cell]
set vcc_adapter_actual_loc [get_property -quiet LOC $vcc_adapter_cell]
puts $vcc_place "08_5A4H_PLACED_CELL=$vcc_arbiter_cell_name TARGET_LOC=$vcc_arbiter_loc_target ACTUAL_LOC=$vcc_arbiter_actual_loc ACTUAL_BEL=[get_property -quiet BEL $vcc_arbiter_cell]"
puts $vcc_place "08_5A4H_PLACED_CELL=$vcc_adapter_cell_name TARGET_LOC=$vcc_adapter_loc_target ACTUAL_LOC=$vcc_adapter_actual_loc ACTUAL_BEL=[get_property -quiet BEL $vcc_adapter_cell]"
if {$apply_08_5a4h_lut_locs && ($vcc_arbiter_actual_loc ne $vcc_arbiter_loc_target || $vcc_adapter_actual_loc ne $vcc_adapter_loc_target)} {
  set vcc_placement_ok 0
}
set coplace_source [get_cells -quiet $coplace_source_name]
set coplace_destination [get_cells -quiet $coplace_destination_name]
set coplace_source_actual_loc [get_property -quiet LOC $coplace_source]
set coplace_source_actual_bel [get_property -quiet BEL $coplace_source]
set coplace_destination_actual_loc [get_property -quiet LOC $coplace_destination]
set coplace_destination_actual_bel [get_property -quiet BEL $coplace_destination]
puts $vcc_place "08_5B2A_COPLACEMENT_PLACED_SOURCE=$coplace_source_name ACTUAL_LOC=$coplace_source_actual_loc ACTUAL_BEL=$coplace_source_actual_bel"
puts $vcc_place "08_5B2A_COPLACEMENT_PLACED_DESTINATION=$coplace_destination_name ACTUAL_LOC=$coplace_destination_actual_loc ACTUAL_BEL=$coplace_destination_actual_bel"
if {($apply_08_5b2a_coplacement || $apply_08_5b2a_dual_ff_coplacement) &&
    ($coplace_source_actual_loc ne $coplace_source_loc || ![string match *.$coplace_source_bel $coplace_source_actual_bel] ||
     $coplace_destination_actual_loc ne $coplace_destination_loc || ![string match *.$coplace_destination_bel $coplace_destination_actual_bel])} {
  set vcc_placement_ok 0
}
if {$apply_08_5b2a_x42_aff2} {
  puts $vcc_place "08_5B2A_X42_PLACED_SOURCE=$coplace_source_name ACTUAL_LOC=$coplace_source_actual_loc ACTUAL_BEL=$coplace_source_actual_bel"
  puts $vcc_place "08_5B2A_X42_PLACED_DESTINATION=$coplace_destination_name ACTUAL_LOC=$coplace_destination_actual_loc ACTUAL_BEL=$coplace_destination_actual_bel"
  set x42_source_legal [expr {
    [llength $coplace_source] == 1 &&
    [get_property REF_NAME $coplace_source] eq {FDCE} &&
    $coplace_source_actual_loc ne {} &&
    $coplace_source_actual_bel ne {} &&
    ![string match ${rp_path}/* $coplace_source]
  }]
  puts $vcc_place "08_5B2A_X42_SOURCE_LEGAL=$x42_source_legal POLICY=UNCONSTRAINED_STATIC_FF_NO_LEGACY_COORDINATE_MATCH"
  if {!$x42_source_legal ||
      $coplace_destination_actual_loc ne $x42_destination_loc || ![string match *.$x42_destination_bel $coplace_destination_actual_bel]} {
    set vcc_placement_ok 0
  }
}
if {$apply_08_5b2a_cdc_3ff} {
  foreach {cell_name target_bel} $cdc_guidance {
    set cell [get_cells $cell_name]
    set actual_loc [get_property LOC $cell]
    set actual_bel [get_property BEL $cell]
    puts $vcc_place "08_5B2A_CDC_PLACED_CELL=$cell ACTUAL_LOC=$actual_loc ACTUAL_BEL=$actual_bel ASYNC_REG=[get_property ASYNC_REG $cell]"
    if {$actual_loc ne $cdc_site_name || ![string match *.$target_bel $actual_bel] || [get_property ASYNC_REG $cell] ne {1}} {
      set vcc_placement_ok 0
    }
  }
}
if {$apply_08_5b2a_cdc_single_anchor} {
  set cdc_placed_sites [list]
  set cdc_placed_ok 1
  foreach cell_name $cdc_stage_names {
    set cell [get_cells -quiet $cell_name]
    set actual_loc [get_property -quiet LOC $cell]
    set actual_bel [get_property -quiet BEL $cell]
    set actual_site [get_sites -quiet -of_objects $cell]
    set actual_tile [get_tiles -quiet -of_objects $actual_site]
    set inside_place [expr {[llength $actual_tile] != 1 || [lsearch -exact $place_footprint $actual_tile] >= 0}]
    set inside_route [expr {[llength $actual_tile] != 1 || [lsearch -exact $route_footprint $actual_tile] >= 0}]
    puts $vcc_place "08_5B2A_CDC_SINGLE_PLACED_CELL=$cell LOC=$actual_loc BEL=$actual_bel SITE=$actual_site TILE=$actual_tile INSIDE_PLACE=$inside_place INSIDE_ROUTE=$inside_route REF_NAME=[get_property -quiet REF_NAME $cell] ASYNC_REG=[get_property -quiet ASYNC_REG $cell] INIT=[get_property -quiet INIT $cell]"
    if {[llength $cell] != 1 || [get_property REF_NAME $cell] ne {FDRE} ||
        [get_property INIT $cell] ne {1'b0} || [get_property ASYNC_REG $cell] ne {1} ||
        $actual_loc eq {} || $actual_bel eq {} || $inside_place || $inside_route} {
      set cdc_placed_ok 0
    }
    lappend cdc_placed_sites $actual_site
  }
  set cdc_placed_sites [lsort -unique $cdc_placed_sites]
  puts $vcc_place "08_5B2A_CDC_SINGLE_SITE_COUNT=[llength $cdc_placed_sites] SITES=$cdc_placed_sites"
  if {[llength $cdc_placed_sites] != 1 || [lindex $cdc_placed_sites 0] ne $cdc_site_name} {
    puts $vcc_place {08_5B2A_CDC_SINGLE_PROXIMITY=FAIL REASON=STAGES_NOT_COLOCATED_AT_VALIDATED_SAFE_SITE}
    set cdc_placed_ok 0
  } else {
    puts $vcc_place {08_5B2A_CDC_SINGLE_PROXIMITY=PASS}
  }
  if {!$cdc_placed_ok} { set vcc_placement_ok 0 }
}
if {$apply_08_5b2a_reset_fdce_4cell} {
  foreach spec $reset_fdce_guidance {
    lassign $spec cell_name target_loc target_bel
    set cell [get_cells -quiet $cell_name]
    set actual_loc [get_property -quiet LOC $cell]
    set actual_bel [get_property -quiet BEL $cell]
    set match [expr {[llength $cell] == 1 && $actual_loc eq $target_loc && [string match *.$target_bel $actual_bel]}]
    puts $vcc_place "08_5B2A_RESET_FDCE_PLACED_CELL=$cell ACTUAL_LOC=$actual_loc ACTUAL_BEL=$actual_bel TARGET_LOC=$target_loc TARGET_BEL=$target_bel MATCH=$match"
    if {!$match} { set vcc_placement_ok 0 }
  }
}
set explicit_loc_count [expr {($apply_08_5a4b_mac_loc ? 1 : 0) + ($apply_08_5a4d_reset_loc ? 1 : 0) + ($apply_08_5a4h_lut_locs ? 2 : 0) + ($apply_vcc_loc ? 4 : 0) + ($apply_08_5b2a_coplacement ? 1 : 0) + ($apply_08_5b2a_dual_ff_coplacement ? 2 : 0) + ($apply_08_5b2a_x42_aff2 ? 1 : 0) + ($apply_08_5b2a_cdc_3ff ? 3 : 0) + ($apply_08_5b2a_cdc_single_anchor ? 1 : 0) + ($apply_08_5b2a_reset_fdce_4cell ? 4 : 0)}]
puts $vcc_place "EXPLICIT_LOC_COUNT=$explicit_loc_count"
puts $vcc_place "PLACEMENT_RESULT=[expr {$vcc_placement_ok ? {PASS} : {FAIL}}]"
close $vcc_place
if {($apply_vcc_loc || $apply_08_5a4b_mac_loc || $apply_08_5a4d_reset_loc || $apply_08_5a4h_lut_locs || $apply_08_5b2a_coplacement || $apply_08_5b2a_dual_ff_coplacement || $apply_08_5b2a_x42_aff2 || $apply_08_5b2a_cdc_3ff || $apply_08_5b2a_cdc_single_anchor || $apply_08_5b2a_reset_fdce_4cell) && !$vcc_placement_ok} { error {Static placement constraint readback failed} }
if {$apply_08_5a4f_vcc_pblock} {
  set vcc_pb_out [open $vcc_pblock_report a]
  set vcc_pblock [get_pblocks $vcc_pblock_name]
  set vcc_placement_ok 1
  foreach cell_name [list $vcc_arbiter_cell_name $vcc_adapter_cell_name] {
    set cell [get_cells $cell_name]
    set loc [get_property LOC $cell]
    set bel [get_property BEL $cell]
    set inside [expr {[lsearch -exact [get_sites -quiet -of_objects $vcc_pblock] [get_sites -quiet $loc]] >= 0}]
    puts $vcc_pb_out "PLACED_CELL=$cell LOC=$loc BEL=$bel INSIDE_PBLOCK=$inside"
    if {!$inside} { set vcc_placement_ok 0 }
  }
  puts $vcc_pb_out "PLACEMENT_RESULT=[expr {$vcc_placement_ok ? {PASS} : {FAIL}}]"
  close $vcc_pb_out
  if {!$vcc_placement_ok} { error "08-5a-4f: localized Static Pblock placement readback failed" }
}
set api [open [file join $reports tcl_api_status.txt] w]
puts $api "CONNECT_NET=[expr {[llength [info commands connect_net]] ? {AVAILABLE} : {MISSING}}]"
puts $api "DISCONNECT_NET=[expr {[llength [info commands disconnect_net]] ? {AVAILABLE} : {MISSING}}]"
puts $api "SCOPE=official Vivado netlist editing commands documented for an open Implemented Design"
close $api
if {![llength [info commands connect_net]] || ![llength [info commands disconnect_net]]} {
  error "official Vivado netlist editing commands are unavailable"
}

set stats_cell_name u_packet_fabric/statistics_axil_inst/snapshot_pulse_reg_bufg_place
set stats_cell [get_cells -quiet $stats_cell_name]
set stats_ce [get_pins -quiet $stats_cell_name/CE]
set stats_old_net [get_nets -quiet -segments -of_objects $stats_ce]
set stats_old_drv [get_pins -quiet -leaf -of_objects $stats_old_net -filter {DIRECTION == OUT}]
set stats_old_drv_cell [get_cells -quiet -of_objects $stats_old_drv]
set shared_lut [get_cells -quiet u_r7_shared_ce_lut]
set shared_out [get_pins -quiet u_r7_shared_ce_lut/O]
set shared_net [get_nets -quiet -of_objects $shared_out]
set rw [open [file join $reports ce_rewire_readback.txt] w]
puts $rw "BEFORE_CELL=$stats_cell LOC=[get_property LOC $stats_cell] BEL=[get_property BEL $stats_cell]"
puts $rw "BEFORE_CE_NET=$stats_old_net DRIVER_PIN=$stats_old_drv DRIVER_CELL=$stats_old_drv_cell DRIVER_REF=[get_property REF_NAME $stats_old_drv_cell]"
puts $rw "SHARED_LUT=$shared_lut REF=[get_property REF_NAME $shared_lut] INIT=[get_property INIT $shared_lut] DONT_TOUCH=[get_property DONT_TOUCH $shared_lut] LOC=[get_property LOC $shared_lut] BEL=[get_property BEL $shared_lut]"
puts $rw "SHARED_NET_BEFORE=$shared_net"
if {[llength $stats_cell] != 1 || [llength $stats_ce] != 1 || [llength $stats_old_drv_cell] != 1 || [get_property REF_NAME $stats_old_drv_cell] ne {VCC}} {
  close $rw
  error "statistics BUFGCE was not proven constant-high before rewire"
}
if {[llength $shared_lut] != 1 || [get_property REF_NAME $shared_lut] ne {LUT1} || [get_property INIT $shared_lut] ne {2'h2} || [get_property DONT_TOUCH $shared_lut] ne {1}} {
  close $rw
  error "shared constant-high LUT guard failed before rewire"
}
disconnect_net -net $stats_old_net -objects $stats_ce
connect_net -hierarchical -basename r7_shared_ce -net $shared_net -objects $stats_ce
set stats_new_net [get_nets -quiet -segments -of_objects $stats_ce]
set stats_new_drv [get_pins -quiet -leaf -of_objects $stats_new_net -filter {DIRECTION == OUT}]
set stats_new_drv_cell [get_cells -quiet -of_objects $stats_new_drv]
puts $rw "AFTER_CE_NET=$stats_new_net DRIVER_PIN=$stats_new_drv DRIVER_CELL=$stats_new_drv_cell DRIVER_REF=[get_property REF_NAME $stats_new_drv_cell]"
puts $rw "AFTER_CELL_LOC=[get_property LOC $stats_cell] BEL=[get_property BEL $stats_cell]"
puts $rw "RP_BOUNDARY_PIN_COUNT=[llength [get_pins -quiet -of_objects [get_cells $rp_path]]]"
close $rw
if {$stats_new_drv_cell ne {u_r7_shared_ce_lut}} { error "statistics CE did not connect to shared LUT" }
if {[llength [get_pins -quiet -of_objects [get_cells $rp_path]]] != $expected_boundary} { error "RP boundary changed during CE rewire" }
check_shared_ce POST_REWIRE $ce_report 1
check_untouched_bufgce POST_REWIRE $untouched_report
phys_opt_design
check_shared_ce POST_PHYS_OPT $ce_report 1
check_debug_absent POST_PHYS_OPT $debug_report
check_untouched_bufgce POST_PHYS_OPT $untouched_report
write_checkpoint [file join $artifacts static_placed.dcp]
proc write_vcc_containment_diagnostic {report_path checkpoint_path route_result route_message} {
  global rp_path
  set nodes {
    INT_X31Y56/IMUX_E21
    INT_X31Y57/CTRL_E2
    INT_X31Y57/IMUX_E20
    INT_X31Y57/IMUX_E47
  }
  set rp [get_cells -quiet $rp_path]
  set pblock [get_pblocks -quiet pblock_vnp4]
  set pblock_sites [get_sites -quiet -of_objects $pblock]
  set f [open $report_path w]
  puts $f "ROUTE_RESULT=$route_result"
  puts $f "ROUTE_MESSAGE=$route_message"
  puts $f "RP_CELL=$rp_path"
  puts $f "PBLOCK_GRID_RANGES=[get_property -quiet GRID_RANGES $pblock]"
  puts $f "PBLOCK_DERIVED_RANGES=[get_property -quiet DERIVED_RANGES $pblock]"
  puts $f "RP_BOUNDARY_PIN_COUNT=[llength [get_pins -quiet -of_objects $rp]]"
  foreach pin [lsort [get_pins -quiet -of_objects $rp]] {
    set pin_net [get_nets -quiet -segments -of_objects $pin]
    puts $f "PARTITION_PIN=$pin DIRECTION=[get_property -quiet DIRECTION $pin] NET=$pin_net HD_PARTPIN_LOCS=[get_property -quiet HD.PARTPIN_LOCS $pin] HD_PARTPIN_LOCS_FIXED=[get_property -quiet HD.PARTPIN_LOCS_FIXED $pin]"
  }
  foreach node_name $nodes {
    set node [get_nodes -quiet $node_name]
    set tile [get_tiles -quiet -of_objects $node]
    set sites [get_sites -quiet -of_objects $tile]
    set inside_sites {}
    foreach site $sites {
      if {[lsearch -exact $pblock_sites $site] >= 0} { lappend inside_sites $site }
    }
    set nets [get_nets -quiet -segments -of_objects $node]
    puts $f "NODE=$node_name OBJECT=$node TILE=$tile SITES=$sites PBLOCK_SITES=$inside_sites NETS=$nets"
    foreach net [lsort -unique $nets] {
      puts $f "NET=$net ROUTE_STATUS=[get_property -quiet ROUTE_STATUS $net] IS_ROUTE_FIXED=[get_property -quiet IS_ROUTE_FIXED $net] ROUTE=[get_property -quiet ROUTE $net]"
      set pins [get_pins -quiet -leaf -of_objects $net]
      foreach pin [lsort $pins] {
        set cell [get_cells -quiet -of_objects $pin]
        set direction [get_property -quiet DIRECTION $pin]
        set membership STATIC
        if {$cell eq $rp_path || [string match "${rp_path}/*" $cell]} { set membership RP }
        puts $f "  PIN=$pin DIRECTION=$direction CELL=$cell MEMBERSHIP=$membership REF_NAME=[get_property -quiet REF_NAME $cell] LOC=[get_property -quiet LOC $cell] BEL=[get_property -quiet BEL $cell] SITE=[get_sites -quiet -of_objects $cell]"
      }
    }
  }
  set checkpoint_result PASS
  set checkpoint_message {}
  if {[catch {write_checkpoint -force $checkpoint_path} checkpoint_message]} {
    set checkpoint_result FAIL
  }
  puts $f "DIAGNOSTIC_CHECKPOINT=$checkpoint_path"
  puts $f "DIAGNOSTIC_CHECKPOINT_RESULT=$checkpoint_result"
  puts $f "DIAGNOSTIC_CHECKPOINT_MESSAGE=$checkpoint_message"
  close $f
}
set route_result PASS
set route_message {}
set route_options {}
if {[catch {route_design} route_message route_options]} {
  set route_result FAIL
}
set diagnostic_enabled [expr {[info exists ::env(DFX_VCC_DIAGNOSTIC_ONLY)] && $::env(DFX_VCC_DIAGNOSTIC_ONLY) eq {1}}]
if {$route_result eq {FAIL} || $diagnostic_enabled} {
  set diagnostic_report [file join $reports vcc_containment_diagnostic.txt]
  set diagnostic_checkpoint [file join $artifacts static_route_diagnostic.dcp]
  write_vcc_containment_diagnostic $diagnostic_report $diagnostic_checkpoint $route_result $route_message
}
if {$route_result eq {FAIL}} {
  return -options $route_options $route_message
}
if {$diagnostic_enabled} {
  error "DFX_VCC_DIAGNOSTIC_ONLY: stopping after the single static route"
}
set uram_report [open [file join $reports rp_uram_placement.txt] w]
set rp_uram_cells [get_cells -quiet -hier -filter "NAME =~ ${rp_path}/* && (PRIMITIVE_TYPE =~ BLOCKRAM.URAM.* || REF_NAME == URAM288)"]
set rp_uram_sites [lsort -unique [get_sites -quiet -of_objects $rp_uram_cells]]
set pblock_sites [get_sites -quiet -of_objects [get_pblocks pblock_vnp4]]
set uram_outside {}
foreach site $rp_uram_sites {
  if {[lsearch -exact $pblock_sites $site] < 0} { lappend uram_outside $site }
}
puts $uram_report "URAM_CELL_COUNT=[llength $rp_uram_cells]"
puts $uram_report "URAM_SITES=$rp_uram_sites"
puts $uram_report "URAM_OUTSIDE_PBLOCK=$uram_outside"
foreach cell [lsort $rp_uram_cells] {
  puts $uram_report "CELL=$cell LOC=[get_property LOC $cell] SITE=[get_sites -quiet -of_objects $cell]"
}
set uram_ok [expr {[llength $rp_uram_cells] == 4 && [llength $rp_uram_sites] == 4 && [llength $uram_outside] == 0}]
puts $uram_report "RESULT=[expr {$uram_ok ? {PASS} : {FAIL}}]"
close $uram_report
if {!$uram_ok} { error "RP URAM placement invalid cells=[llength $rp_uram_cells] sites=$rp_uram_sites outside=$uram_outside" }
check_shared_ce POST_ROUTE $ce_report 1
check_debug_absent POST_ROUTE $debug_report
check_untouched_bufgce POST_ROUTE $untouched_report
report_timing_summary -delay_type min_max -report_unconstrained -check_timing_verbose -file [file join $reports timing_summary.rpt]
report_utilization -file [file join $reports utilization.rpt]
report_utilization -hierarchical -hierarchical_depth 6 -file [file join $reports utilization_hierarchical.rpt]
report_drc -file [file join $reports drc.rpt]
report_route_status -file [file join $reports route_status.rpt]
report_clock_utilization -file [file join $reports clock_utilization.rpt]
set setup [get_timing_paths -quiet -delay_type max -max_paths 1]
set hold [get_timing_paths -quiet -delay_type min -max_paths 1]
set wns [get_property SLACK $setup]
set whs [get_property SLACK $hold]
set errors [get_drc_violations -quiet -filter {SEVERITY == Error}]
set route [report_route_status -return_string]
set route_errors -1
regexp {# of nets with routing errors[^:]*:\s*([0-9]+)} $route -> route_errors
set f [open [file join $reports signoff.txt] w]
puts $f "WNS=$wns\nWHS=$whs\nDRC_ERROR_COUNT=[llength $errors]\nROUTING_ERROR_NETS=$route_errors\nRP=$rp_path\nPBLOCK=[get_property GRID_RANGES [get_pblocks pblock_vnp4]]"
if {$wns < 0 || $whs < 0 || [llength $errors] != 0 || $route_errors != 0} { puts $f RESULT=FAIL; close $f; error "signoff failed WNS=$wns WHS=$whs DRC=[llength $errors] route=$route_errors" }
puts $f RESULT=PASS
close $f
write_checkpoint [file join $artifacts static_full_routed.dcp]
stamp implementation_end
puts DFX_STATIC_IMPLEMENTATION_PASS
exit
