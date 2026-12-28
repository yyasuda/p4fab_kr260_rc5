namespace eval ::p4fab::vnp4_ram_style {
  variable uram_cam_modes {BCAM STCAM TCAM}
  variable tiny_cam_modes {TINYBCAM TINYTCAM}
}

proc ::p4fab::vnp4_ram_style::is_null_dictionary {value} {
  if {[llength $value] == 0} {
    return 1
  }
  return [expr {
    [llength $value] == 2 &&
    [string equal -nocase [lindex $value 0] null] &&
    [string equal -nocase [lindex $value 1] null]
  }]
}

proc ::p4fab::vnp4_ram_style::normalize_mode {mode} {
  return [string toupper [regsub -all {[^[:alnum:]]} $mode {}]]
}

proc ::p4fab::vnp4_ram_style::validate_entry {kind table_name params} {
  if {[catch {dict size $params}]} {
    error "$kind table '$table_name' parameters are not a Tcl dictionary: $params"
  }
  if {![dict exists $params ram_style]} {
    error "$kind table '$table_name' has no ram_style field: $params"
  }
}

proc ::p4fab::vnp4_ram_style::apply_cam_dictionary {cam_params} {
  variable uram_cam_modes
  variable tiny_cam_modes

  if {[is_null_dictionary $cam_params]} {
    return $cam_params
  }
  if {[catch {dict size $cam_params}]} {
    error "CONFIG.CAM_TABLE_PARAMS is not a Tcl dictionary: $cam_params"
  }

  set result $cam_params
  dict for {table_name params} $cam_params {
    validate_entry CAM $table_name $params
    if {![dict exists $params mode]} {
      error "CAM table '$table_name' has no compiler-selected mode: $params"
    }
    set mode [normalize_mode [dict get $params mode]]
    if {[lsearch -exact $uram_cam_modes $mode] >= 0} {
      dict set result $table_name ram_style URAM
    } elseif {[lsearch -exact $tiny_cam_modes $mode] >= 0} {
      # Tiny CAMs are register/LUT based; preserve the complete entry verbatim.
    } else {
      error "Unknown CAM table mode '$mode' for '$table_name'; refusing to guess RAM style"
    }
  }
  return $result
}

proc ::p4fab::vnp4_ram_style::apply_direct_dictionary {direct_params} {
  if {[is_null_dictionary $direct_params]} {
    return $direct_params
  }
  if {[catch {dict size $direct_params}]} {
    error "CONFIG.DIRECT_TABLE_PARAMS is not a Tcl dictionary: $direct_params"
  }

  set result $direct_params
  dict for {table_name params} $direct_params {
    validate_entry DIRECT $table_name $params
    if {[dict exists $params mode]} {
      set mode [normalize_mode [dict get $params mode]]
      if {$mode ne "DCAM"} {
        error "Unknown Direct table mode '$mode' for '$table_name'; refusing to guess RAM style"
      }
    }
    dict set result $table_name ram_style URAM
  }
  return $result
}

proc ::p4fab::vnp4_ram_style::assert_dictionary_equal {label expected actual} {
  if {[is_null_dictionary $expected] || [is_null_dictionary $actual]} {
    if {![is_null_dictionary $expected] || ![is_null_dictionary $actual]} {
      error "$label readback mismatch: expected '$expected', got '$actual'"
    }
    return
  }
  if {[catch {dict size $expected}] || [catch {dict size $actual}]} {
    error "$label readback mismatch: expected '$expected', got '$actual'"
  }
  if {[lsort [dict keys $expected]] ne [lsort [dict keys $actual]]} {
    error "$label table-key readback mismatch: expected '$expected', got '$actual'"
  }
  dict for {table_name expected_params} $expected {
    set actual_params [dict get $actual $table_name]
    if {[catch {dict size $expected_params}] || [catch {dict size $actual_params}]} {
      error "$label table '$table_name' is not a nested dictionary"
    }
    if {[lsort [dict keys $expected_params]] ne [lsort [dict keys $actual_params]]} {
      error "$label field-key readback mismatch for '$table_name'"
    }
    dict for {field expected_value} $expected_params {
      set actual_value [dict get $actual_params $field]
      if {$actual_value ne $expected_value} {
        error "$label readback mismatch for '$table_name/$field': expected '$expected_value', got '$actual_value'"
      }
    }
  }
}

proc ::p4fab::vnp4_ram_style::apply_to_ip {ip} {
  set cam_before [get_property CONFIG.CAM_TABLE_PARAMS $ip]
  set direct_before [get_property CONFIG.DIRECT_TABLE_PARAMS $ip]
  set cam_after [apply_cam_dictionary $cam_before]
  set direct_after [apply_direct_dictionary $direct_before]

  if {![is_null_dictionary $cam_after]} {
    set_property CONFIG.CAM_TABLE_PARAMS $cam_after $ip
  }
  if {![is_null_dictionary $direct_after]} {
    set_property CONFIG.DIRECT_TABLE_PARAMS $direct_after $ip
  }

  set cam_readback [get_property CONFIG.CAM_TABLE_PARAMS $ip]
  set direct_readback [get_property CONFIG.DIRECT_TABLE_PARAMS $ip]
  assert_dictionary_equal CONFIG.CAM_TABLE_PARAMS $cam_after $cam_readback
  assert_dictionary_equal CONFIG.DIRECT_TABLE_PARAMS $direct_after $direct_readback

  puts "P4FAB_VNP4_CAM_TABLE_PARAMS_BEFORE=$cam_before"
  puts "P4FAB_VNP4_CAM_TABLE_PARAMS_AFTER=$cam_readback"
  puts "P4FAB_VNP4_DIRECT_TABLE_PARAMS_BEFORE=$direct_before"
  puts "P4FAB_VNP4_DIRECT_TABLE_PARAMS_AFTER=$direct_readback"
  puts "P4FAB_VNP4_TABLE_RAM_STYLE_POLICY_PASS"
}
