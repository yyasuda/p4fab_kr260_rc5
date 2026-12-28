# Read back the legacy VCC fallback only when that optional constraint group is
# active.  An enabled group remains fail-closed: every named cell must resolve
# uniquely and must be placed at its requested site.
proc readback_legacy_vcc_placement {enabled placements report_channel} {
  if {!$enabled} {
    puts $report_channel {LEGACY_VCC_READBACK=SKIPPED REASON=DISABLED}
    return
  }

  foreach {cell_name target_loc} $placements {
    set cell [get_cells -quiet $cell_name]
    if {[llength $cell] != 1} {
      error "VCC placement readback target cell is not unique: $cell_name count=[llength $cell]"
    }
    set actual_loc [get_property LOC $cell]
    set actual_bel [get_property BEL $cell]
    puts $report_channel "PLACED_CELL=$cell_name TARGET_LOC=$target_loc ACTUAL_LOC=$actual_loc ACTUAL_BEL=$actual_bel"
    if {$actual_loc ne $target_loc} {
      error "VCC placement readback mismatch: $cell_name target=$target_loc actual=$actual_loc"
    }
  }
}
