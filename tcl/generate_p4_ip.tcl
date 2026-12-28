set script_dir [file normalize [file dirname [info script]]]
source [file join $script_dir vnp4_table_ram_style_policy.tcl]
set project_root [file normalize [file join $script_dir ..]]
set build_root [expr {[info exists ::env(P4FAB_BUILD_DIR)] ? [file normalize $::env(P4FAB_BUILD_DIR)] : [file join $project_root build]}]
set project_dir [file join $build_root p4 vivado_project]
set ip_dir [file join $project_dir ip]
set p4_file [file join $project_root p4 main.p4]
set p4info_dir [file join $build_root p4 p4info]
set p4info_file [file join $p4info_dir p4fab.p4info.json]
set runtime_env [file join $build_root p4 runtime-config.env]
set part xck26-sfvc784-2LV-c

# This directory is generated exclusively by this rule.  Reusing it lets
# create_ip silently choose a suffixed module directory (for example _1),
# leaving the Makefile-visible XCI stale while P4Info is regenerated.
set expected_project_dir [file join $build_root p4 vivado_project]
if {$project_dir ne $expected_project_dir} {
  error "Refusing to clean unexpected P4 project directory: $project_dir"
}
file delete -force $project_dir
file delete -force $p4info_file $runtime_env
file mkdir $ip_dir
file mkdir $p4info_dir
create_project p4fab_vnp4 $project_dir -part $part -force
set_property target_language Verilog [current_project]

set ip_defs [get_ipdefs -all xilinx.com:ip:vitis_net_p4:2.5]
if {[llength $ip_defs] != 1} {
  error "Expected exactly one Vitis Networking P4 v2.5 definition, got: $ip_defs"
}
create_ip -name vitis_net_p4 -vendor xilinx.com -library ip -version 2.5 \
  -module_name vitis_net_p4_core -dir $ip_dir
set ip [get_ips vitis_net_p4_core]
set expected_ip_file [file normalize [file join $ip_dir vitis_net_p4_core vitis_net_p4_core.xci]]
set actual_ip_file [file normalize [get_property IP_FILE $ip]]
if {$actual_ip_file ne $expected_ip_file} {
  error "Unexpected generated XCI path: expected=$expected_ip_file actual=$actual_ip_file"
}
set_property -dict [list \
  CONFIG.P4_FILE $p4_file \
  CONFIG.P4C_ARGS "--p4runtime-files $p4info_file --p4runtime-format json" \
  CONFIG.EXDES_SELECT {false} \
  CONFIG.AXIS_CLK_FREQ_MHZ {125.0} \
  CONFIG.PKT_RATE {125.0} \
  CONFIG.TDATA_NUM_BYTES {4} \
  CONFIG.CAM_MEM_CLK_ENABLE {1} \
  CONFIG.CAM_MEM_CLK_FREQ_MHZ {125.0} \
  CONFIG.USER_META_DATA_WIDTH {106} \
  CONFIG.S_AXI_ADDR_WIDTH {20} \
  CONFIG.RESTORE_METADATA_PORTS {true}] $ip

# Apply the table memory policy after P4 compilation/customization has populated
# the per-table dictionaries and before generating any output products.
::p4fab::vnp4_ram_style::apply_to_ip $ip

foreach {property expected} {
  CONFIG.AXIS_CLK_FREQ_MHZ 125.0
  CONFIG.PKT_RATE 125.0
  CONFIG.TDATA_NUM_BYTES 4
  CONFIG.CAM_MEM_CLK_ENABLE 1
  CONFIG.CAM_MEM_CLK_FREQ_MHZ 125.0
  CONFIG.USER_META_DATA_WIDTH 106
  CONFIG.S_AXI_ADDR_WIDTH 20
  CONFIG.RESTORE_METADATA_PORTS true
} {
  set actual [get_property $property $ip]
  if {$actual ne $expected} { error "$property expected $expected, got $actual" }
}
generate_target all $ip
export_ip_user_files -of_objects $ip -no_script -sync -force
set ip_file [get_property IP_FILE $ip]
if {![file exists $ip_file]} { error "Generated XCI not found: $ip_file" }
set generated_xcis [glob -nocomplain [file join $ip_dir vitis_net_p4_core* *.xci]]
if {[llength $generated_xcis] != 1 || [file normalize [lindex $generated_xcis 0]] ne $expected_ip_file} {
  error "Ambiguous generated XCI set: $generated_xcis"
}
set main_json [file join [file dirname $ip_file] main.json]
if {![file exists $main_json]} { error "Generated VNP4 JSON not found: $main_json" }
if {![file exists $p4info_file]} { error "Generated P4Info JSON not found: $p4info_file" }
set addr_width [get_property CONFIG.S_AXI_ADDR_WIDTH $ip]
if {![string is integer -strict $addr_width] || $addr_width <= 0 || $addr_width >= 63} {
  error "Invalid generated S_AXI_ADDR_WIDTH: $addr_width"
}
set generated_aperture [expr {wide(1) << $addr_width}]
set platform_range [expr {[info exists ::env(P4FAB_VNP4_PLATFORM_RANGE)] ? $::env(P4FAB_VNP4_PLATFORM_RANGE) : 0}]
if {$platform_range <= 0 || $generated_aperture > $platform_range} {
  error "Generated aperture $generated_aperture exceeds platform range $platform_range"
}
set ef [open $runtime_env w]
puts $ef [format "P4FAB_GENERATED_APERTURE=0x%X" $generated_aperture]
puts $ef "P4FAB_TARGET_CONFIG_HEADER=vitis_net_p4_core_defs.h"
puts $ef "P4FAB_TARGET_CONFIG_SYMBOL=XilVitisNetP4TargetConfig_vitis_net_p4_core"
close $ef
puts "P4FAB_VNP4_XCI=$ip_file"
puts "P4FAB_P4INFO_JSON=$p4info_file"
puts [format "P4FAB_GENERATED_APERTURE=0x%X" $generated_aperture]
puts "P4FAB_P4_GENERATION_PASS"
close_project
exit
