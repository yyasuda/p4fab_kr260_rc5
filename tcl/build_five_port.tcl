set script_dir [file normalize [file dirname [info script]]]
set project_root [file normalize [file join $script_dir ..]]
set workspace_root [file normalize [file join $project_root ..]]
set repo_dir $project_root
# Fail closed before synthesis if production wrapper/adapters do not match the
# generated VNP4 contract.  Vivado otherwise permits implicit net extension.
source [file join $script_dir debug_core_guard.tcl]
proc read_text {path} {
  set fd [open $path r]
  set value [read $fd]
  close $fd
  return $value
}
set input_adapter_text [read_text [file join $repo_dir rtl five_port p4fab_vnp4_input_adapter_6lane.sv]]
set output_adapter_text [read_text [file join $repo_dir rtl five_port p4fab_vnp4_output_adapter_6lane.sv]]
if {![regexp {output logic \[105:0\] user_metadata_out} $input_adapter_text]} {
  error "VNP4 input adapter is not 106-bit"
}
if {![regexp {input logic \[105:0\] user_metadata_in} $output_adapter_text]} {
  error "VNP4 output adapter is not 106-bit"
}
set build_root [expr {[info exists ::env(P4FAB_BUILD_DIR)] ? [file normalize $::env(P4FAB_BUILD_DIR)] : [file join $project_root build]}]
set project_dir [file join $build_root vivado]
set reports_dir [file join $build_root reports]
set enable_j10b_temac_tx_io [expr {[info exists ::env(P4FAB_J10B_TEMAC_TX_IO)] && $::env(P4FAB_J10B_TEMAC_TX_IO) eq "1"}]
set disable_j10b_pause [expr {[info exists ::env(P4FAB_J10B_DISABLE_PAUSE)] && $::env(P4FAB_J10B_DISABLE_PAUSE) eq "1"}]
set ve_root [file normalize [file join $repo_dir third_party verilog-ethernet]]
set rx32_source [file normalize [file join $repo_dir rtl p4fab_rx_frame_store_8to32_unified.sv]]
set j10b_wrapper_source [expr {[info exists ::env(P4FAB_J10B_WRAPPER_SOURCE)] ? [file normalize $::env(P4FAB_J10B_WRAPPER_SOURCE)] : [file join $repo_dir rtl p4fab_verilog_ethernet_rgmii_wrapper.sv]}]
set j10b_loopback_core_source [expr {[info exists ::env(P4FAB_J10B_LOOPBACK_CORE_SOURCE)] ? [file normalize $::env(P4FAB_J10B_LOOPBACK_CORE_SOURCE)] : ""}]
if {![file exists [file join $ve_root rtl eth_mac_1g.v]]} { error "Missing pinned verilog-ethernet source: $ve_root" }
if {![file exists $rx32_source]} { error "Missing validated 05e-3b RX32 source: $rx32_source" }
set ve_hash [string trim [exec git -C $ve_root rev-parse HEAD]]
if {$ve_hash ne "77320a9471d19c7dd383914bc049e02d9f4f1ffb"} { error "Unexpected verilog-ethernet commit: $ve_hash" }
set build_jobs 8
if {[info exists ::env(STAGE1G4_JOBS)]} { set build_jobs $::env(STAGE1G4_JOBS) }
file mkdir $project_dir
file mkdir $reports_dir

create_project p4fab_kr260 $project_dir -part xck26-sfvc784-2LV-c -force
set_property board_part xilinx.com:kr260_som:part0:2.0 [current_project]
set_property board_connections {som240_1_connector xilinx.com:kr260_carrier:som240_1_connector:2.0 som240_2_connector xilinx.com:kr260_carrier:som240_2_connector:2.0} [current_project]
set_property target_language Verilog [current_project]
set c06 [file join $project_root rtl]
set b2 [file join $project_root rtl]
set evalrtl [file join $project_root rtl five_port]
set generation_id [expr {[info exists ::env(P4FAB_GENERATION)] ? $::env(P4FAB_GENERATION) : ""}]
if {[string is integer -strict $generation_id]} {
  set generation_id [format "0x%08x" $generation_id]
}
if {[string length $generation_id] != 10 || ![regexp {^0x[0-9A-Fa-f]+$} $generation_id]} {
  error "P4FAB_GENERATION must be an explicit 32-bit hexadecimal value; got '$generation_id'"
}
add_files -norecurse [list \
 [file join $c06 p4fab_gem1_handshake_csr.sv] [file join $c06 p4fab_gem1_pause_sequencer.sv] \
 [file join $c06 p4fab_pause_watermark_runtime.sv] [file join $c06 p4fab_pause_config_cdc.sv] \
 [file join $c06 p4fab_pause_config_csr.sv] [file join $c06 p4fab_pause_status_csr.sv] \
 [file join $c06 p4fab_level_sync.sv]]
add_files -norecurse [list [file join $repo_dir rtl gmii_idle_terminator.v]]
set mdio_master_source [file join $repo_dir rtl mdio_clause22_master.sv]
set dp83867_init_source [file join $repo_dir rtl dp83867_init.sv]
foreach source [list $mdio_master_source $dp83867_init_source] {
  if {![file exists $source]} { error "Missing known-good 03o source: $source" }
}

# Dual verilog-ethernet production clocking and packet-fabric IP.
create_ip -name clk_wiz -vendor xilinx.com -library ip -version 6.0 -module_name stage1g4_clk_wiz
set_property -dict [list CONFIG.PRIM_IN_FREQ {25.000} CONFIG.CLK_IN1_BOARD_INTERFACE {som240_1_connector_hpa_clk0p_clk} CONFIG.CLKOUT1_REQUESTED_OUT_FREQ {125.000} CONFIG.CLKOUT2_USED {true} CONFIG.CLKOUT2_REQUESTED_OUT_FREQ {333.333} CONFIG.USE_LOCKED {true} CONFIG.USE_RESET {false}] [get_ips stage1g4_clk_wiz]
create_ip -name axis_clock_converter -vendor xilinx.com -library ip -version 1.1 -module_name axis_clock_converter_03m_rx
set_property -dict [list \
  CONFIG.TDATA_NUM_BYTES {4} \
  CONFIG.HAS_TSTRB {0} \
  CONFIG.HAS_TKEEP {1} \
  CONFIG.HAS_TLAST {1} \
  CONFIG.TID_WIDTH {0} \
  CONFIG.TDEST_WIDTH {0} \
  CONFIG.TUSER_WIDTH {80} \
  CONFIG.IS_ACLK_ASYNC {1} \
  CONFIG.SYNCHRONIZATION_STAGES {2}] [get_ips axis_clock_converter_03m_rx]
create_ip -name axis_clock_converter -vendor xilinx.com -library ip -version 1.1 -module_name axis_clock_converter_03p_rx1
set_property -dict [list CONFIG.TDATA_NUM_BYTES {4} CONFIG.HAS_TSTRB {0} CONFIG.HAS_TKEEP {1} \
  CONFIG.HAS_TLAST {1} CONFIG.TID_WIDTH {0} CONFIG.TDEST_WIDTH {0} CONFIG.TUSER_WIDTH {80} \
  CONFIG.IS_ACLK_ASYNC {1} CONFIG.SYNCHRONIZATION_STAGES {2}] [get_ips axis_clock_converter_03p_rx1]
create_ip -name axis_clock_converter -vendor xilinx.com -library ip -version 1.1 -module_name axis_clock_converter_06d3_gem_rx
set_property -dict [list CONFIG.TDATA_NUM_BYTES {4} CONFIG.HAS_TSTRB {0} CONFIG.HAS_TKEEP {1} \
 CONFIG.HAS_TLAST {1} CONFIG.TID_WIDTH {0} CONFIG.TDEST_WIDTH {0} CONFIG.TUSER_WIDTH {80} \
 CONFIG.IS_ACLK_ASYNC {1} CONFIG.SYNCHRONIZATION_STAGES {2}] [get_ips axis_clock_converter_06d3_gem_rx]
if {$enable_j10b_temac_tx_io} {
  set current_defines [get_property verilog_define [get_filesets sources_1]]
  lappend current_defines P4FAB_J10B_TEMAC_TX_IO
  set_property verilog_define $current_defines [get_filesets sources_1]
}
if {$disable_j10b_pause} {
  set current_defines [get_property verilog_define [get_filesets sources_1]]
  lappend current_defines P4FAB_J10B_DISABLE_PAUSE
  set_property verilog_define $current_defines [get_filesets sources_1]
}


set axis_guard_file [open [file join $reports_dir axis_clock_converter_configuration.txt] w]
foreach {property expected} {
  CONFIG.TDATA_NUM_BYTES 4
  CONFIG.HAS_TSTRB 0
  CONFIG.HAS_TKEEP 1
  CONFIG.HAS_TLAST 1
  CONFIG.TID_WIDTH 0
  CONFIG.TDEST_WIDTH 0
  CONFIG.TUSER_WIDTH 80
  CONFIG.IS_ACLK_ASYNC 1
  CONFIG.SYNCHRONIZATION_STAGES 2
} {
  foreach ip {axis_clock_converter_03m_rx axis_clock_converter_03p_rx1 axis_clock_converter_06d3_gem_rx} {
    set actual [get_property $property [get_ips $ip]]
    puts $axis_guard_file "$ip $property expected={$expected} resolved={$actual}"
    if {$actual ne $expected} {
      close $axis_guard_file
      error "$ip $property expected '$expected', got '$actual'"
    }
  }
}
close $axis_guard_file

# The Makefile-generated XCI is the only accepted VNP4 input.  There is no
# fallback to a historical checkpoint because that could mix BIT and P4Info.
if {![info exists ::env(P4FAB_VNP4_XCI)]} { error "P4FAB_VNP4_XCI is required" }
set vnp4_xci [file normalize $::env(P4FAB_VNP4_XCI)]
if {![file exists $vnp4_xci]} { error "Missing generated VNP4 XCI: $vnp4_xci" }
add_files -norecurse $vnp4_xci
set vnp4_ip [get_ips -quiet vitis_net_p4_core]
if {[llength $vnp4_ip] != 1} { error "Expected exactly one generated VNP4 IP" }
set generated_vnp4_width [get_property CONFIG.S_AXI_ADDR_WIDTH $vnp4_ip]
if {![string is integer -strict $generated_vnp4_width] || $generated_vnp4_width < 1 || $generated_vnp4_width > 20} {
  error "VNP4 generated S_AXI_ADDR_WIDTH invalid for 1 MiB ABI: $generated_vnp4_width"
}
puts "VNP4_XCI_ADDR_WIDTH=$generated_vnp4_width"
foreach {property expected} {
  CONFIG.TDATA_NUM_BYTES 4
  CONFIG.USER_META_DATA_WIDTH 106
  CONFIG.AXIS_CLK_FREQ_MHZ 125.0
  CONFIG.CAM_MEM_CLK_ENABLE 1
  CONFIG.CAM_MEM_CLK_FREQ_MHZ 125.0
} {
  set actual [get_property $property $vnp4_ip]
  if {$actual ne $expected} { error "VNP4 $property expected '$expected', got '$actual'" }
}
set packet_guard_file [open [file join $reports_dir packet_configuration_guard.txt] w]
foreach {property expected} {
  CONFIG.PRIM_IN_FREQ 25.000
  CONFIG.CLKOUT1_REQUESTED_OUT_FREQ 125.000
  CONFIG.CLKOUT2_USED true
  CONFIG.CLKOUT2_REQUESTED_OUT_FREQ 333.333
  CONFIG.USE_LOCKED true
  CONFIG.USE_RESET false
} {
  set actual [get_property $property [get_ips stage1g4_clk_wiz]]
  puts $packet_guard_file "$property expected={$expected} resolved={$actual}"
  if {$actual ne $expected} { close $packet_guard_file; error "Packet clock wizard $property expected '$expected', got '$actual'" }
}
close $packet_guard_file
set generated_ips [get_ips {stage1g4_clk_wiz axis_clock_converter_03m_rx axis_clock_converter_03p_rx1 axis_clock_converter_06d3_gem_rx}]
generate_target all $generated_ips

# USB0/USB1と将来CPU port用GEM2を維持し、PS MDIOだけを無効化する。
create_bd_design stage1g4_ps_usb_gem2_nomdio
set ps [create_bd_cell -type ip -vlnv xilinx.com:ip:zynq_ultra_ps_e:3.5 ps]
apply_bd_automation -rule xilinx.com:bd_rule:zynq_ultra_ps_e -config {apply_board_preset "1"} $ps
set_property -dict [list \
  CONFIG.PSU__USB0__PERIPHERAL__ENABLE 1 \
  CONFIG.PSU__USB0__PERIPHERAL__IO {MIO 52 .. 63} \
  CONFIG.PSU__USB0__RESET__ENABLE 1 \
  CONFIG.PSU__USB0__RESET__IO {MIO 76} \
  CONFIG.PSU__USB0__REF_CLK_SEL {Ref Clk2} \
  CONFIG.PSU__USB0__REF_CLK_FREQ 26 \
  CONFIG.PSU__USB1__PERIPHERAL__ENABLE 1 \
  CONFIG.PSU__USB1__PERIPHERAL__IO {MIO 64 .. 75} \
  CONFIG.PSU__USB1__RESET__ENABLE 1 \
  CONFIG.PSU__USB1__RESET__IO {MIO 77} \
  CONFIG.PSU__USB1__REF_CLK_SEL {Ref Clk3} \
  CONFIG.PSU__USB1__REF_CLK_FREQ 26 \
  CONFIG.PSU__ENET2__PERIPHERAL__ENABLE 1 \
  CONFIG.PSU__ENET2__PERIPHERAL__IO EMIO \
  CONFIG.PSU__ENET2__GRP_MDIO__ENABLE 0 \
  CONFIG.PSU__USE__S_AXI_GP6 1 CONFIG.PSU__SAXIGP6__DATA_WIDTH 32 \
  CONFIG.PSU__EXPAND__LOWER_LPS_SLAVES 1 \
  CONFIG.PSU__ENET0__PERIPHERAL__ENABLE 1 \
  CONFIG.PSU__ENET0__FIFO__ENABLE 1 \
  CONFIG.PSU__ENET1__PERIPHERAL__ENABLE 1 \
  CONFIG.PSU__ENET1__PERIPHERAL__IO {MIO 38 .. 49} \
  CONFIG.PSU__ENET1__GRP_MDIO__ENABLE 1 \
  CONFIG.PSU__ENET1__GRP_MDIO__IO {MIO 50 .. 51} \
  CONFIG.PSU__ENET1__FIFO__ENABLE 1] $ps

# Step 2cと同じくpresetのHPM0/HPM1を有効のままPL0 clockへ接続する。
connect_bd_net [get_bd_pins $ps/pl_clk0] [get_bd_pins $ps/maxihpm0_fpd_aclk] [get_bd_pins $ps/maxihpm1_fpd_aclk]
connect_bd_net [get_bd_pins $ps/pl_clk0] [get_bd_pins $ps/saxi_lpd_aclk]
set rst100 [create_bd_cell -type ip -vlnv xilinx.com:ip:proc_sys_reset:5.0 gem0_rst100]
connect_bd_net [get_bd_pins $ps/pl_clk0] [get_bd_pins $rst100/slowest_sync_clk]
connect_bd_net [get_bd_pins $ps/pl_resetn0] [get_bd_pins $rst100/ext_reset_in]

# 04f-3 control plane: use the already-enabled HPM0 FPD master and the
# existing 100 MHz PL0 clock.  SmartConnect performs AXI4/data-width to
# 32-bit AXI4-Lite adaptation; the VNP4 remains instantiated in RTL.
set control_clk_port [create_bd_port -dir O -type clk control_clk_100m]
set control_reset_port [create_bd_port -dir O -type rst control_aresetn]
set control_freq_hz [get_property CONFIG.FREQ_HZ [get_bd_pins $ps/pl_clk0]]
set_property -dict [list CONFIG.FREQ_HZ $control_freq_hz] $control_clk_port
set_property -dict [list CONFIG.POLARITY ACTIVE_LOW] $control_reset_port
connect_bd_net [get_bd_pins $ps/pl_clk0] $control_clk_port
# Runtime full-PL programming does not provide a fresh, synchronized reset
# sequence on the raw PS pl_resetn0 output.  Use the same proc_sys_reset
# peripheral reset as the hardware-validated 06c control slaves.
connect_bd_net [get_bd_pins $rst100/peripheral_aresetn] $control_reset_port

set control_smc [create_bd_cell -type ip -vlnv xilinx.com:ip:smartconnect:1.0 vnp4_control_smc]
set_property -dict [list CONFIG.NUM_SI 1 CONFIG.NUM_MI 8 CONFIG.NUM_CLKS 1] $control_smc
set stats_cdc [create_bd_cell -type ip -vlnv xilinx.com:ip:axi_clock_converter:2.1 stats_axi_clock_converter]
set control_axi_port [create_bd_intf_port -mode Master -vlnv xilinx.com:interface:aximm_rtl:1.0 M_AXI_VNP4]
set stats_axi_port [create_bd_intf_port -mode Master -vlnv xilinx.com:interface:aximm_rtl:1.0 M_AXI_STATS]
set_property -dict [list CONFIG.ASSOCIATED_BUSIF M_AXI_VNP4 \
  CONFIG.ASSOCIATED_RESET control_aresetn] $control_clk_port
set_property -dict [list \
  CONFIG.PROTOCOL AXI4LITE CONFIG.ADDR_WIDTH 32 CONFIG.DATA_WIDTH 32 \
  CONFIG.READ_WRITE_MODE READ_WRITE \
  CONFIG.HAS_BURST 0 CONFIG.HAS_LOCK 0 CONFIG.HAS_CACHE 0 \
  CONFIG.HAS_PROT 0 CONFIG.HAS_QOS 0 CONFIG.HAS_REGION 0] $control_axi_port
set_property -dict [list \
  CONFIG.PROTOCOL AXI4LITE CONFIG.ADDR_WIDTH 32 CONFIG.DATA_WIDTH 32 \
  CONFIG.READ_WRITE_MODE READ_WRITE \
  CONFIG.HAS_BURST 0 CONFIG.HAS_LOCK 0 CONFIG.HAS_CACHE 0 \
  CONFIG.HAS_PROT 0 CONFIG.HAS_QOS 0 CONFIG.HAS_REGION 0] $stats_axi_port
set_property CONFIG.FREQ_HZ {125000000} $stats_axi_port
connect_bd_intf_net [get_bd_intf_pins $ps/M_AXI_HPM0_FPD] [get_bd_intf_pins $control_smc/S00_AXI]
connect_bd_intf_net [get_bd_intf_pins $control_smc/M00_AXI] $control_axi_port
connect_bd_intf_net [get_bd_intf_pins $control_smc/M01_AXI] [get_bd_intf_pins $stats_cdc/S_AXI]
connect_bd_intf_net [get_bd_intf_pins $stats_cdc/M_AXI] $stats_axi_port
connect_bd_net [get_bd_pins $ps/pl_clk0] [get_bd_pins $control_smc/aclk]
connect_bd_net [get_bd_pins $ps/pl_clk0] [get_bd_pins $stats_cdc/s_axi_aclk]
connect_bd_net [get_bd_pins $rst100/peripheral_aresetn] [get_bd_pins $stats_cdc/s_axi_aresetn]
# Keep the HPM SmartConnect in reset until the 100 MHz proc_sys_reset startup
# sequence completes.  The former raw pl_resetn0 connection could leave this
# interconnect without a runtime-load reset and hang the first CSR access.
connect_bd_net [get_bd_pins $rst100/interconnect_aresetn] [get_bd_pins $control_smc/aresetn]

set control_addr_space [get_bd_addr_spaces $ps/Data]
set control_addr_seg [get_bd_addr_segs -quiet -of_objects $control_axi_port]
if {[llength $control_addr_seg] != 1} {
  error "Expected one address segment for M_AXI_VNP4, got: $control_addr_seg"
}
if {![info exists ::env(P4FAB_VNP4_PHYS_BASE)] || ![info exists ::env(P4FAB_VNP4_PLATFORM_RANGE)]} {
  error "P4FAB VNP4 platform address contract is missing"
}
set vnp4_phys_base $::env(P4FAB_VNP4_PHYS_BASE)
set vnp4_platform_range $::env(P4FAB_VNP4_PLATFORM_RANGE)
assign_bd_address -target_address_space $control_addr_space \
  -offset $vnp4_phys_base -range $vnp4_platform_range $control_addr_seg

set stats_addr_seg [get_bd_addr_segs -quiet -of_objects $stats_axi_port]
if {[llength $stats_addr_seg] != 1} {
  error "Expected one address segment for M_AXI_STATS, got: $stats_addr_seg"
}
if {![info exists ::env(P4FAB_STATS_PHYS_BASE)] || ![info exists ::env(P4FAB_STATS_PLATFORM_RANGE)]} {
  error "P4FAB statistics platform address candidate is missing"
}
set stats_phys_base $::env(P4FAB_STATS_PHYS_BASE)
set stats_platform_range $::env(P4FAB_STATS_PLATFORM_RANGE)
assign_bd_address -target_address_space $control_addr_space \
  -offset $stats_phys_base -range $stats_platform_range $stats_addr_seg

# 06c validated GEM1 management/PAUSE plane.  Generation changes because
# this bitstream has a four-port fabric; a matching driver/DT is a 06d-4 gate.
set csr [create_bd_cell -type module -reference p4fab_gem1_handshake_csr gem0_csr]
set pause [create_bd_cell -type module -reference p4fab_gem1_pause_sequencer gem0_pause]
set pstat [create_bd_cell -type module -reference p4fab_pause_status_csr gem0_pause_status]
set pcfg [create_bd_cell -type module -reference p4fab_pause_config_csr gem0_pause_config]
set gem0_ncr_addr 0x00FF0B0000
set gem0_pause_count_addr 0x00FF0B0114
set_property -dict [list \
  CONFIG.GEM1_NCR_ADDR $gem0_ncr_addr \
  CONFIG.GEM1_PAUSE_TX_COUNT_ADDR $gem0_pause_count_addr] $pause
set_property CONFIG.GENERATION_ID $generation_id $pcfg

# The module name and parameter names remain GEM1-derived, but this instance
# owns GEM0.  Fail before generation if either absolute address regresses.
set pause_addr_guard [open [file join $reports_dir gem0_pause_address_guard.txt] w]
foreach {property expected} [list \
  CONFIG.GEM1_NCR_ADDR $gem0_ncr_addr \
  CONFIG.GEM1_PAUSE_TX_COUNT_ADDR $gem0_pause_count_addr] {
  set actual [get_property $property $pause]
  puts $pause_addr_guard "BD_CELL $property expected=$expected resolved=$actual"
  if {[expr {wide($actual) != wide($expected)}]} {
    close $pause_addr_guard
    error "GEM0 PAUSE address guard failed: $property expected $expected, got $actual"
  }
}
connect_bd_net [get_bd_pins $ps/pl_clk0] [get_bd_pins $csr/s_axi_aclk] [get_bd_pins $pause/clk] [get_bd_pins $pstat/s_axi_aclk] [get_bd_pins $pcfg/s_axi_aclk]
connect_bd_net [get_bd_pins $rst100/peripheral_aresetn] [get_bd_pins $csr/s_axi_aresetn] [get_bd_pins $pause/resetn] [get_bd_pins $pstat/s_axi_aresetn] [get_bd_pins $pcfg/s_axi_aresetn]
connect_bd_intf_net [get_bd_intf_pins $control_smc/M02_AXI] [get_bd_intf_pins $csr/S_AXI]
connect_bd_intf_net [get_bd_intf_pins $control_smc/M03_AXI] [get_bd_intf_pins $pstat/S_AXI]
connect_bd_intf_net [get_bd_intf_pins $control_smc/M04_AXI] [get_bd_intf_pins $pcfg/S_AXI]

set lpd [create_bd_cell -type ip -vlnv xilinx.com:ip:smartconnect:1.0 gem0_lpd_smc]
set_property -dict [list CONFIG.NUM_SI 2 CONFIG.NUM_MI 1 CONFIG.NUM_CLKS 1] $lpd
connect_bd_intf_net [get_bd_intf_pins $pause/M_AXI] [get_bd_intf_pins $lpd/S00_AXI]
connect_bd_intf_net [get_bd_intf_pins $lpd/M00_AXI] [get_bd_intf_pins $ps/S_AXI_LPD]
connect_bd_net [get_bd_pins $ps/pl_clk0] [get_bd_pins $lpd/aclk]
connect_bd_net [get_bd_pins $rst100/interconnect_aresetn] [get_bd_pins $lpd/aresetn]
set idle_and [create_bd_cell -type ip -vlnv xilinx.com:ip:util_vector_logic:2.0 gem0_idle_and]
set_property -dict [list CONFIG.C_SIZE 1 CONFIG.C_OPERATION and] $idle_and
connect_bd_net [get_bd_pins $pause/ctrl_idle] [get_bd_pins $idle_and/Op1] [get_bd_pins $pcfg/total_idle]
connect_bd_net [get_bd_pins $pcfg/config_idle] [get_bd_pins $idle_and/Op2]
connect_bd_net [get_bd_pins $idle_and/Res] [get_bd_pins $csr/ctrl_idle_async]
connect_bd_net [get_bd_pins $pause/ctrl_alive] [get_bd_pins $csr/ctrl_alive_async]
connect_bd_net [get_bd_pins $csr/linux_ready] [get_bd_pins $pause/linux_ready_async] [get_bd_pins $pcfg/linux_ready]
connect_bd_net [get_bd_pins $pause/fault_latched] [get_bd_pins $pcfg/pause_fault]
connect_bd_net [get_bd_pins $pcfg/active_refresh] [get_bd_pins $pause/refresh_cycles_active]
foreach p {confirmed_valid confirmed_congested policy_armed fault_latched ctrl_idle ctrl_alive state_debug xoff_issue_count xon_issue_count refresh_issue_count tx_confirm_count axi_error_count axi_timeout_count completion_timeout_count unexpected_count_value_count desired_overwrite_count baseline_nonzero_count} {connect_bd_net [get_bd_pins $pause/$p] [get_bd_pins $pstat/$p]}
connect_bd_net [get_bd_pins $pause/desired_congested_sync] [get_bd_pins $pstat/desired_congested]

proc extpin {name dir {width 1}} {if {$width==1} {return [create_bd_port -dir $dir $name]} {return [create_bd_port -dir $dir -from [expr {$width-1}] -to 0 $name]}}
set p_ready [extpin gem0_linux_ready O];connect_bd_net $p_ready [get_bd_pins $csr/linux_ready]
set p_idle [extpin gem0_datapath_idle I];connect_bd_net $p_idle [get_bd_pins $pause/datapath_quiescent_async]
set p_des [extpin gem0_desired_congested I];connect_bd_net $p_des [get_bd_pins $pause/desired_congested_async]
set p_diag [extpin gem0_diag_bridge I 5]
set p_xoff [extpin gem0_xoff_active O 6];connect_bd_net $p_xoff [get_bd_pins $pcfg/rx_active_xoff]
set p_xon [extpin gem0_xon_active O 6];connect_bd_net $p_xon [get_bd_pins $pcfg/rx_active_xon]
set p_crx [create_bd_port -dir I -type clk gem0_config_rx_clk];connect_bd_net $p_crx [get_bd_pins $pcfg/rx_clk]
set p_crst [create_bd_port -dir I -type rst gem0_config_resetn];connect_bd_net $p_crst [get_bd_pins $pcfg/rx_resetn]

# FIFO_ENET0 exact pin mapping exported to the RTL top.  The endpoint RTL is
# protocol-generic; only the PS port, clocks and GEM MMIO target differ.
foreach {n dir w pp} {gem0_rx_clk O 1 fmio_gem0_fifo_rx_clk_to_pl_bufg gem0_tx_clk O 1 fmio_gem0_fifo_tx_clk_to_pl_bufg gem0_rx_w_wr O 1 emio_enet0_rx_w_wr gem0_rx_w_data O 8 emio_enet0_rx_w_data gem0_rx_w_sop O 1 emio_enet0_rx_w_sop gem0_rx_w_eop O 1 emio_enet0_rx_w_eop gem0_rx_w_err O 1 emio_enet0_rx_w_err gem0_rx_w_flush O 1 emio_enet0_rx_w_flush gem0_rx_w_status O 45 emio_enet0_rx_w_status gem0_tx_r_rd O 1 emio_enet0_tx_r_rd gem0_tx_r_fixed_lat O 1 emio_enet0_tx_r_fixed_lat gem0_tx_r_dma_tx_end_tog O 1 emio_enet0_dma_tx_end_tog gem0_tx_r_status O 4 emio_enet0_tx_r_status} {set q [extpin $n $dir $w];connect_bd_net $q [get_bd_pins $ps/$pp]}
foreach {n dir w pp} {gem0_rx_w_overflow I 1 emio_enet0_rx_w_overflow gem0_tx_r_data_rdy I 1 emio_enet0_tx_r_data_rdy gem0_tx_r_data I 8 emio_enet0_tx_r_data gem0_tx_r_valid I 1 emio_enet0_tx_r_valid gem0_tx_r_sop I 1 emio_enet0_tx_r_sop gem0_tx_r_eop I 1 emio_enet0_tx_r_eop gem0_tx_r_err I 1 emio_enet0_tx_r_err gem0_tx_r_underflow I 1 emio_enet0_tx_r_underflow gem0_tx_r_flushed I 1 emio_enet0_tx_r_flushed gem0_tx_r_control I 1 emio_enet0_tx_r_control gem0_tx_r_dma_tx_status_tog I 1 emio_enet0_dma_tx_status_tog} {set q [extpin $n $dir $w];connect_bd_net $q [get_bd_pins $ps/$pp]}

# GEM1/J10C independent lifecycle and PAUSE plane.  Append-only HPM map:
# handshake 0x6000, status 0x7000, config 0x8000.
set gem1_csr [create_bd_cell -type module -reference p4fab_gem1_handshake_csr gem1_csr]
set gem1_pause [create_bd_cell -type module -reference p4fab_gem1_pause_sequencer gem1_pause]
set gem1_pstat [create_bd_cell -type module -reference p4fab_pause_status_csr gem1_pause_status]
set gem1_pcfg [create_bd_cell -type module -reference p4fab_pause_config_csr gem1_pause_config]
set gem1_ncr_addr 0x00FF0C0000
set gem1_pause_count_addr 0x00FF0C0114
set_property -dict [list CONFIG.GEM1_NCR_ADDR $gem1_ncr_addr \
  CONFIG.GEM1_PAUSE_TX_COUNT_ADDR $gem1_pause_count_addr] $gem1_pause
set_property CONFIG.GENERATION_ID $generation_id $gem1_pcfg
set generation_guard [open [file join $reports_dir generation_csr_readback.txt] w]
foreach cell [list $pcfg $gem1_pcfg] {
  set actual [get_property CONFIG.GENERATION_ID $cell]
  puts $generation_guard "BD_CELL=[get_property NAME $cell] expected=$generation_id resolved=$actual"
  if {[expr {wide($actual) != wide($generation_id)}]} {
    close $generation_guard
    error "generation CSR readback failed for [get_property NAME $cell]: expected $generation_id, got $actual"
  }
}
puts $generation_guard "RESULT=PASS"
close $generation_guard
foreach {property expected} [list \
  CONFIG.GEM1_NCR_ADDR $gem1_ncr_addr \
  CONFIG.GEM1_PAUSE_TX_COUNT_ADDR $gem1_pause_count_addr] {
  set actual [get_property $property $gem1_pause]
  puts $pause_addr_guard "GEM1_BD_CELL $property expected=$expected resolved=$actual"
  if {[expr {wide($actual) != wide($expected)}]} {
    close $pause_addr_guard
    error "GEM1 PAUSE address guard failed: $property expected $expected, got $actual"
  }
}
connect_bd_net [get_bd_pins $ps/pl_clk0] [get_bd_pins $gem1_csr/s_axi_aclk] \
  [get_bd_pins $gem1_pause/clk] [get_bd_pins $gem1_pstat/s_axi_aclk] [get_bd_pins $gem1_pcfg/s_axi_aclk]
connect_bd_net [get_bd_pins $rst100/peripheral_aresetn] [get_bd_pins $gem1_csr/s_axi_aresetn] \
  [get_bd_pins $gem1_pause/resetn] [get_bd_pins $gem1_pstat/s_axi_aresetn] [get_bd_pins $gem1_pcfg/s_axi_aresetn]
connect_bd_intf_net [get_bd_intf_pins $control_smc/M05_AXI] [get_bd_intf_pins $gem1_csr/S_AXI]
connect_bd_intf_net [get_bd_intf_pins $control_smc/M06_AXI] [get_bd_intf_pins $gem1_pstat/S_AXI]
connect_bd_intf_net [get_bd_intf_pins $control_smc/M07_AXI] [get_bd_intf_pins $gem1_pcfg/S_AXI]
connect_bd_intf_net [get_bd_intf_pins $gem1_pause/M_AXI] [get_bd_intf_pins $lpd/S01_AXI]
set gem1_idle_and [create_bd_cell -type ip -vlnv xilinx.com:ip:util_vector_logic:2.0 gem1_idle_and]
set_property -dict [list CONFIG.C_SIZE 1 CONFIG.C_OPERATION and] $gem1_idle_and
connect_bd_net [get_bd_pins $gem1_pause/ctrl_idle] [get_bd_pins $gem1_idle_and/Op1] [get_bd_pins $gem1_pcfg/total_idle]
connect_bd_net [get_bd_pins $gem1_pcfg/config_idle] [get_bd_pins $gem1_idle_and/Op2]
connect_bd_net [get_bd_pins $gem1_idle_and/Res] [get_bd_pins $gem1_csr/ctrl_idle_async]
connect_bd_net [get_bd_pins $gem1_pause/ctrl_alive] [get_bd_pins $gem1_csr/ctrl_alive_async]
connect_bd_net [get_bd_pins $gem1_csr/linux_ready] [get_bd_pins $gem1_pause/linux_ready_async] [get_bd_pins $gem1_pcfg/linux_ready]
connect_bd_net [get_bd_pins $gem1_pause/fault_latched] [get_bd_pins $gem1_pcfg/pause_fault]
connect_bd_net [get_bd_pins $gem1_pcfg/active_refresh] [get_bd_pins $gem1_pause/refresh_cycles_active]
foreach p {confirmed_valid confirmed_congested policy_armed fault_latched ctrl_idle ctrl_alive state_debug xoff_issue_count xon_issue_count refresh_issue_count tx_confirm_count axi_error_count axi_timeout_count completion_timeout_count unexpected_count_value_count desired_overwrite_count baseline_nonzero_count} {connect_bd_net [get_bd_pins $gem1_pause/$p] [get_bd_pins $gem1_pstat/$p]}
connect_bd_net [get_bd_pins $gem1_pause/desired_congested_sync] [get_bd_pins $gem1_pstat/desired_congested]
set q [extpin gem1_linux_ready O];connect_bd_net $q [get_bd_pins $gem1_csr/linux_ready]
set q [extpin gem1_datapath_idle I];connect_bd_net $q [get_bd_pins $gem1_pause/datapath_quiescent_async]
set q [extpin gem1_desired_congested I];connect_bd_net $q [get_bd_pins $gem1_pause/desired_congested_async]
set q [extpin gem1_diag_bridge I 5]
set q [extpin gem1_xoff_active O 6];connect_bd_net $q [get_bd_pins $gem1_pcfg/rx_active_xoff]
set q [extpin gem1_xon_active O 6];connect_bd_net $q [get_bd_pins $gem1_pcfg/rx_active_xon]
set q [create_bd_port -dir I -type clk gem1_config_rx_clk];connect_bd_net $q [get_bd_pins $gem1_pcfg/rx_clk]
set q [create_bd_port -dir I -type rst gem1_config_resetn];connect_bd_net $q [get_bd_pins $gem1_pcfg/rx_resetn]

foreach {n dir w pp} {gem1_rx_clk O 1 fmio_gem1_fifo_rx_clk_to_pl_bufg gem1_tx_clk O 1 fmio_gem1_fifo_tx_clk_to_pl_bufg gem1_rx_w_wr O 1 emio_enet1_rx_w_wr gem1_rx_w_data O 8 emio_enet1_rx_w_data gem1_rx_w_sop O 1 emio_enet1_rx_w_sop gem1_rx_w_eop O 1 emio_enet1_rx_w_eop gem1_rx_w_err O 1 emio_enet1_rx_w_err gem1_rx_w_flush O 1 emio_enet1_rx_w_flush gem1_rx_w_status O 45 emio_enet1_rx_w_status gem1_tx_r_rd O 1 emio_enet1_tx_r_rd gem1_tx_r_fixed_lat O 1 emio_enet1_tx_r_fixed_lat gem1_tx_r_dma_tx_end_tog O 1 emio_enet1_dma_tx_end_tog gem1_tx_r_status O 4 emio_enet1_tx_r_status} {set q [extpin $n $dir $w];connect_bd_net $q [get_bd_pins $ps/$pp]}
foreach {n dir w pp} {gem1_rx_w_overflow I 1 emio_enet1_rx_w_overflow gem1_tx_r_data_rdy I 1 emio_enet1_tx_r_data_rdy gem1_tx_r_data I 8 emio_enet1_tx_r_data gem1_tx_r_valid I 1 emio_enet1_tx_r_valid gem1_tx_r_sop I 1 emio_enet1_tx_r_sop gem1_tx_r_eop I 1 emio_enet1_tx_r_eop gem1_tx_r_err I 1 emio_enet1_tx_r_err gem1_tx_r_underflow I 1 emio_enet1_tx_r_underflow gem1_tx_r_flushed I 1 emio_enet1_tx_r_flushed gem1_tx_r_control I 1 emio_enet1_tx_r_control gem1_tx_r_dma_tx_status_tog I 1 emio_enet1_dma_tx_status_tog} {set q [extpin $n $dir $w];connect_bd_net $q [get_bd_pins $ps/$pp]}

set pause_space [get_bd_addr_spaces $pause/m_axi]
set gem0_target [get_bd_addr_segs $ps/SAXIGP6/LPD_GEM0]
assign_bd_address -force -target_address_space $pause_space -offset 0xFF0B0000 -range 64K $gem0_target
set gem0_mapped_segments [get_bd_addr_segs -quiet -of_objects $pause_space]
if {[llength $gem0_mapped_segments] != 1} {
  close $pause_addr_guard
  error "Expected exactly one GEM0 PAUSE address segment, got $gem0_mapped_segments"
}
set gem0_mapped_segment [lindex $gem0_mapped_segments 0]
set gem0_segment_offset [get_property OFFSET $gem0_mapped_segment]
set gem0_segment_range [get_property RANGE $gem0_mapped_segment]
puts $pause_addr_guard "BD_SEGMENT segment=$gem0_mapped_segment offset=$gem0_segment_offset range=$gem0_segment_range"
if {[expr {wide($gem0_segment_offset) != wide($gem0_ncr_addr) || wide($gem0_segment_range) != 65536}]} {
  close $pause_addr_guard
  error "GEM0 PAUSE segment mismatch: offset=$gem0_segment_offset range=$gem0_segment_range"
}
puts $pause_addr_guard "BD_GUARD=PASS"

set gem1_pause_space [get_bd_addr_spaces $gem1_pause/m_axi]
set gem1_target [get_bd_addr_segs $ps/SAXIGP6/LPD_GEM1]
assign_bd_address -force -target_address_space $gem1_pause_space -offset 0xFF0C0000 -range 64K $gem1_target

foreach name {GEM0_CONTROL GEM0_FIFO_STATUS GEM0_PAUSE_CONFIG GEM1_CONTROL GEM1_FIFO_STATUS GEM1_PAUSE_CONFIG} {
  if {![info exists ::env(P4FAB_${name}_BASE)]} { error "P4FAB_${name}_BASE is required" }
}
assign_bd_address -force -target_address_space $control_addr_space -offset $::env(P4FAB_GEM0_CONTROL_BASE) -range 4K [lindex [get_bd_addr_segs -of_objects [get_bd_intf_pins $csr/S_AXI]] 0]
assign_bd_address -force -target_address_space $control_addr_space -offset $::env(P4FAB_GEM0_FIFO_STATUS_BASE) -range 4K [lindex [get_bd_addr_segs -of_objects [get_bd_intf_pins $pstat/S_AXI]] 0]
assign_bd_address -force -target_address_space $control_addr_space -offset $::env(P4FAB_GEM0_PAUSE_CONFIG_BASE) -range 4K [lindex [get_bd_addr_segs -of_objects [get_bd_intf_pins $pcfg/S_AXI]] 0]
assign_bd_address -force -target_address_space $control_addr_space -offset $::env(P4FAB_GEM1_CONTROL_BASE) -range 4K [lindex [get_bd_addr_segs -of_objects [get_bd_intf_pins $gem1_csr/S_AXI]] 0]
assign_bd_address -force -target_address_space $control_addr_space -offset $::env(P4FAB_GEM1_FIFO_STATUS_BASE) -range 4K [lindex [get_bd_addr_segs -of_objects [get_bd_intf_pins $gem1_pstat/S_AXI]] 0]
assign_bd_address -force -target_address_space $control_addr_space -offset $::env(P4FAB_GEM1_PAUSE_CONFIG_BASE) -range 4K [lindex [get_bd_addr_segs -of_objects [get_bd_intf_pins $gem1_pcfg/S_AXI]] 0]

set cf [open [file join $reports_dir vnp4_control_bd.txt] w]
puts $cf "PS_MASTER=[get_bd_intf_pins $ps/M_AXI_HPM0_FPD]"
puts $cf "SMARTCONNECT=$control_smc SI=[get_bd_intf_pins $control_smc/S00_AXI] MI=[get_bd_intf_pins $control_smc/M00_AXI]"
puts $cf "EXTERNAL_INTERFACE=$control_axi_port PROTOCOL=[get_property CONFIG.PROTOCOL $control_axi_port] DATA_WIDTH=[get_property CONFIG.DATA_WIDTH $control_axi_port] ADDR_WIDTH=[get_property CONFIG.ADDR_WIDTH $control_axi_port] FREQ_HZ=[get_property CONFIG.FREQ_HZ $control_axi_port]"
puts $cf "ADDRESS_SPACE=$control_addr_space SEGMENT=$control_addr_seg OFFSET=[get_property OFFSET $control_addr_seg] RANGE=[get_property RANGE $control_addr_seg]"
puts $cf "CLOCK_PORT=$control_clk_port NET=[get_bd_nets -of_objects $control_clk_port] FREQ_HZ=[get_property CONFIG.FREQ_HZ $control_clk_port]"
puts $cf "RESET_PORT=$control_reset_port NET=[get_bd_nets -of_objects $control_reset_port] POLARITY=[get_property CONFIG.POLARITY $control_reset_port]"
close $cf

set idle [create_bd_cell -type module -reference gmii_idle_terminator idle]
proc require_one_bd_pin {pattern} {
  set pins [get_bd_pins -quiet $pattern]
  if {[llength $pins] != 1} { error "Expected one BD pin for $pattern, got [llength $pins]: $pins" }
  return [lindex $pins 0]
}
set gmii_rx_clk [require_one_bd_pin $ps/emio_enet2_gmii_rx_clk]
set gmii_tx_clk [require_one_bd_pin $ps/emio_enet2_gmii_tx_clk]
set gmii_clk_port [create_bd_port -dir I -type clk -freq_hz 125000000 gem2_gmii_clk_125m]
set gmii_reset_port [create_bd_port -dir I -type rst gem2_gmii_async_resetn]
set stats_reset_port [create_bd_port -dir I -type rst stats_axi_aresetn]
set gmii_txd_port [create_bd_port -dir O -from 7 -to 0 gem2_gmii_txd]
set gmii_tx_en_port [create_bd_port -dir O gem2_gmii_tx_en]
set gmii_tx_er_port [create_bd_port -dir O gem2_gmii_tx_er]
set gmii_rxd_port [create_bd_port -dir I -from 7 -to 0 gem2_gmii_rxd]
set gmii_rx_dv_port [create_bd_port -dir I gem2_gmii_rx_dv]
set gmii_rx_er_port [create_bd_port -dir I gem2_gmii_rx_er]
set gmii_crs_port [create_bd_port -dir I gem2_gmii_crs]
set gmii_col_port [create_bd_port -dir I gem2_gmii_col]
set_property CONFIG.POLARITY ACTIVE_LOW $gmii_reset_port
set_property CONFIG.POLARITY ACTIVE_LOW $stats_reset_port
set_property -dict [list CONFIG.ASSOCIATED_BUSIF M_AXI_STATS \
  CONFIG.ASSOCIATED_RESET stats_axi_aresetn] $gmii_clk_port
connect_bd_net $gmii_clk_port [get_bd_pins $stats_cdc/m_axi_aclk]
connect_bd_net $stats_reset_port [get_bd_pins $stats_cdc/m_axi_aresetn]
# SmartConnect clock-pin ASSOCIATED_BUSIF is read-only in Vivado 2026.1.
# Statistics is deliberately outside the single-clock control SmartConnect.
# The explicit AXI Clock Converter owns the 100/125 MHz CDC.
connect_bd_net $gmii_clk_port [get_bd_pins $idle/stable_125m]
connect_bd_net $gmii_reset_port [get_bd_pins $idle/async_resetn]
connect_bd_net [get_bd_pins $idle/gmii_rx_clk] $gmii_rx_clk
connect_bd_net [get_bd_pins $idle/gmii_tx_clk] $gmii_tx_clk
foreach {ps_pin idle_pin} {
  emio_enet2_gmii_txd gmii_txd
  emio_enet2_gmii_tx_en gmii_tx_en
  emio_enet2_gmii_tx_er gmii_tx_er
} {
  connect_bd_net [require_one_bd_pin $ps/$ps_pin] [get_bd_pins $idle/$idle_pin]
}
connect_bd_net [require_one_bd_pin $ps/emio_enet2_gmii_rxd] $gmii_rxd_port
connect_bd_net [require_one_bd_pin $ps/emio_enet2_gmii_rx_dv] $gmii_rx_dv_port
connect_bd_net [require_one_bd_pin $ps/emio_enet2_gmii_rx_er] $gmii_rx_er_port
connect_bd_net [require_one_bd_pin $ps/emio_enet2_gmii_crs] $gmii_crs_port
connect_bd_net [require_one_bd_pin $ps/emio_enet2_gmii_col] $gmii_col_port
connect_bd_net [require_one_bd_pin $ps/emio_enet2_gmii_txd] $gmii_txd_port
connect_bd_net [require_one_bd_pin $ps/emio_enet2_gmii_tx_en] $gmii_tx_en_port
connect_bd_net [require_one_bd_pin $ps/emio_enet2_gmii_tx_er] $gmii_tx_er_port

set expected_properties [dict create \
  CONFIG.PSU__USB0__PERIPHERAL__ENABLE 1 \
  CONFIG.PSU__USB0__PERIPHERAL__IO {MIO 52 .. 63} \
  CONFIG.PSU__USB0__RESET__ENABLE 1 \
  CONFIG.PSU__USB0__RESET__IO {MIO 76} \
  CONFIG.PSU__USB0__REF_CLK_SEL {Ref Clk2} \
  CONFIG.PSU__USB0__REF_CLK_FREQ 26 \
  CONFIG.PSU__USB1__PERIPHERAL__ENABLE 1 \
  CONFIG.PSU__USB1__PERIPHERAL__IO {MIO 64 .. 75} \
  CONFIG.PSU__USB1__RESET__ENABLE 1 \
  CONFIG.PSU__USB1__RESET__IO {MIO 77} \
  CONFIG.PSU__USB1__REF_CLK_SEL {Ref Clk3} \
  CONFIG.PSU__USB1__REF_CLK_FREQ 26 \
  CONFIG.PSU__ENET2__PERIPHERAL__ENABLE 1 \
  CONFIG.PSU__ENET2__PERIPHERAL__IO EMIO \
  CONFIG.PSU__ENET2__GRP_MDIO__ENABLE 0 \
  CONFIG.PSU__ENET0__PERIPHERAL__ENABLE 1 \
  CONFIG.PSU__ENET0__FIFO__ENABLE 1 \
  CONFIG.PSU__ENET0__PERIPHERAL__IO {GT Lane0} \
  CONFIG.PSU__ENET1__FIFO__ENABLE 1 \
  CONFIG.PSU__UART1__PERIPHERAL__ENABLE 1 \
  CONFIG.PSU__UART1__PERIPHERAL__IO {MIO 36 .. 37} \
  CONFIG.PSU__UART1__BAUD_RATE 115200 \
  CONFIG.PSU__QSPI__PERIPHERAL__ENABLE 1 \
  CONFIG.PSU__QSPI__PERIPHERAL__IO {MIO 0 .. 5} \
  CONFIG.PSU__FPGA_PL0_ENABLE 1 \
  CONFIG.PSU__CRL_APB__PL0_REF_CTRL__FREQMHZ 100 \
  CONFIG.PSU__FPGA_PL1_ENABLE 1 \
  CONFIG.PSU__CRL_APB__PL1_REF_CTRL__FREQMHZ 100 \
  CONFIG.PSU__FPGA_PL2_ENABLE 0 \
  CONFIG.PSU__FPGA_PL3_ENABLE 0 \
  CONFIG.PSU__NUM_FABRIC_RESETS 1]
set pf [open [file join $reports_dir resolved_ps_config.txt] w]
set mismatches {}
dict for {p expected} $expected_properties {
  set actual [get_property $p $ps]
  set result [expr {$actual eq $expected ? "MATCH" : "MISMATCH"}]
  puts $pf "$result $p expected={$expected} resolved={$actual}"
  if {$actual ne $expected} { lappend mismatches "$p={$actual}" }
}
foreach p {
  CONFIG.PSU__CRL_APB__PL0_REF_CTRL__ACT_FREQMHZ
  CONFIG.PSU__CRL_APB__PL1_REF_CTRL__ACT_FREQMHZ
  CONFIG.PSU__USE__M_AXI_GP0 CONFIG.PSU__USE__M_AXI_GP1
} { puts $pf "INFO $p resolved={[get_property $p $ps]}" }
close $pf
if {[llength $mismatches]} { error "Step 2c PS configuration mismatch: $mismatches" }

set mdio_if [get_bd_intf_pins -quiet $ps/MDIO_ENET2]
set gmii_if [get_bd_intf_pins -quiet $ps/GMII_ENET2]
if {[llength $mdio_if] != 0} { error "PS GEM2 MDIO interface must be absent: $mdio_if" }
if {[llength $gmii_if] != 1} { error "Expected one GMII_ENET2 interface" }

set gr [open [file join $reports_dir gmii_connections.txt] w]
puts $gr "GMII_ENET2_COUNT=[llength $gmii_if] MDIO_ENET2_COUNT=[llength $mdio_if]"
foreach p [lsort [get_bd_pins $ps/emio_enet2_gmii_*]] {
  puts $gr "$p DIR=[get_property DIR $p] NET=[get_bd_nets -of_objects $p] CONNECTED=[get_bd_pins -of_objects [get_bd_nets -of_objects $p]]"
}
puts $gr "EXTERNAL_GMII_PORTS=[get_bd_ports -quiet *gmii*]"
close $gr

set mgmt_cells [get_bd_cells -quiet mgmt_clk125]
if {[llength $mgmt_cells] != 0} { error "mgmt_clk125 must not exist: $mgmt_cells" }
set rx_clk_net [get_bd_nets -of_objects $gmii_rx_clk]
set tx_clk_net [get_bd_nets -of_objects $gmii_tx_clk]
set rx_clk_connections [get_bd_pins -of_objects $rx_clk_net]
set tx_clk_connections [get_bd_pins -of_objects $tx_clk_net]
if {[lsearch -exact $rx_clk_connections $idle/gmii_rx_clk] < 0} { error "GEM2 RX_CLK is not connected to preserved 04d-1 clock shell" }
if {[lsearch -exact $tx_clk_connections $idle/gmii_tx_clk] < 0} { error "GEM2 TX_CLK is not connected to preserved 04d-1 clock shell" }
set source_clk_net [get_bd_nets -of_objects [get_bd_pins $idle/stable_125m]]
set source_clk_ports [get_bd_ports -of_objects $source_clk_net]
if {[lsearch -exact $source_clk_ports $gmii_clk_port] < 0} { error "Preserved 04d-1 clock shell is not sourced by gem2_gmii_clk_125m" }
if {[get_property CONFIG.FREQ_HZ $gmii_clk_port] != 125000000} { error "GEM2 GMII clock port is not 125 MHz" }
set cr [open [file join $reports_dir management_clock_report.txt] w]
puts $cr "MGMT_CLK125_BD_CELL_COUNT=[llength $mgmt_cells]"
puts $cr "SOURCE_PORT=$gmii_clk_port FREQ_HZ=[get_property CONFIG.FREQ_HZ $gmii_clk_port] NET=$source_clk_net CONNECTED=[get_bd_pins -of_objects $source_clk_net]"
puts $cr "RX_CLK_PIN=$gmii_rx_clk NET=$rx_clk_net CONNECTED=$rx_clk_connections SOURCE=$idle/gmii_rx_clk"
puts $cr "TX_CLK_PIN=$gmii_tx_clk NET=$tx_clk_net CONNECTED=$tx_clk_connections SOURCE=$idle/gmii_tx_clk"
puts $cr "RESET_PORT=$gmii_reset_port POLARITY=[get_property CONFIG.POLARITY $gmii_reset_port] CONNECTED=[get_bd_pins -of_objects [get_bd_nets -of_objects $gmii_reset_port]]"
close $cr

save_bd_design
set vf [open [file join $reports_dir bd_validation.txt] w]
set vrc [catch {validate_bd_design} verr vopts]
if {$vrc} {
  puts $vf "RESULT=FAIL\nERROR=$verr\nERRORINFO=[dict get $vopts -errorinfo]"
  close $vf
  error $verr
}
puts $vf "RESULT=PASS"
puts $vf "WARNINGS=REVIEWED_FOR_PRODUCTION"
close $vf
save_bd_design

set rb [open [file join $reports_dir statistics_bd_readback.txt] w]
foreach {property expected} {
  CONFIG.NUM_SI 1
  CONFIG.NUM_MI 8
  CONFIG.NUM_CLKS 1
} {
  set actual [get_property $property $control_smc]
  puts $rb "SMARTCONNECT $property expected={$expected} resolved={$actual}"
  if {$actual ne $expected} { close $rb; error "SmartConnect $property expected $expected, got $actual" }
}
foreach pin {S00_AXI M00_AXI M01_AXI M02_AXI M03_AXI M04_AXI M05_AXI M06_AXI M07_AXI} {
  set obj [get_bd_intf_pins $control_smc/$pin]
  puts $rb "SMARTCONNECT_INTERFACE pin=$obj net=[get_bd_intf_nets -of_objects $obj] connected=[find_bd_objs -thru_hier -relation CONNECTED_TO $obj]"
}
foreach pin {aclk aresetn} {
  set obj [get_bd_pins $control_smc/$pin]
  puts $rb "SMARTCONNECT_PIN pin=$obj net=[get_bd_nets -of_objects $obj] associated_busif={[get_property CONFIG.ASSOCIATED_BUSIF $obj]}"
}
set control_smc_assoc [split [get_property CONFIG.ASSOCIATED_BUSIF [get_bd_pins $control_smc/aclk]] :]
foreach required {S00_AXI M00_AXI M01_AXI M02_AXI M03_AXI M04_AXI M05_AXI M06_AXI M07_AXI} {
  if {[lsearch -exact $control_smc_assoc $required] < 0} {
    close $rb
    error "SmartConnect aclk is not associated with $required: $control_smc_assoc"
  }
}
if {[llength $control_smc_assoc] != 9} {
  close $rb
  error "Unexpected single-clock SmartConnect association: aclk=$control_smc_assoc"
}
puts $rb "CONTROL_CLOCK port=$control_clk_port freq_hz=[get_property CONFIG.FREQ_HZ $control_clk_port] associated_busif={[get_property CONFIG.ASSOCIATED_BUSIF $control_clk_port]} associated_reset={[get_property CONFIG.ASSOCIATED_RESET $control_clk_port]}"
puts $rb "STATS_CLOCK port=$gmii_clk_port freq_hz=[get_property CONFIG.FREQ_HZ $gmii_clk_port] associated_busif={[get_property CONFIG.ASSOCIATED_BUSIF $gmii_clk_port]} associated_reset={[get_property CONFIG.ASSOCIATED_RESET $gmii_clk_port]}"
if {[get_property CONFIG.FREQ_HZ $gmii_clk_port] != 125000000} { close $rb; error "Statistics clock is not 125 MHz" }
if {[get_property CONFIG.ASSOCIATED_BUSIF $gmii_clk_port] ne "M_AXI_STATS"} { close $rb; error "Statistics clock association is incorrect" }
if {[get_property CONFIG.ASSOCIATED_RESET $gmii_clk_port] ne "stats_axi_aresetn"} { close $rb; error "Statistics reset association is incorrect" }
puts $rb "STATISTICS_CDC cell=$stats_cdc s_clk=[get_bd_nets -of_objects [get_bd_pins $stats_cdc/s_axi_aclk]] m_clk=[get_bd_nets -of_objects [get_bd_pins $stats_cdc/m_axi_aclk]]"
puts $rb "SMARTCONNECT_RESET pin=[get_bd_pins $control_smc/aresetn] net=[get_bd_nets -of_objects [get_bd_pins $control_smc/aresetn]]"
foreach {label port} [list VNP4 $control_axi_port STATS $stats_axi_port] {
  puts $rb "$label AXI_INTERFACE=$port protocol=[get_property CONFIG.PROTOCOL $port] data_width=[get_property CONFIG.DATA_WIDTH $port] addr_width=[get_property CONFIG.ADDR_WIDTH $port] freq_hz=[get_property CONFIG.FREQ_HZ $port]"
  if {[get_property CONFIG.PROTOCOL $port] ne "AXI4LITE"} { close $rb; error "$label protocol is not AXI4-Lite" }
  if {[get_property CONFIG.DATA_WIDTH $port] != 32} { close $rb; error "$label data width is not 32" }
  if {[get_property CONFIG.ADDR_WIDTH $port] != 32} { close $rb; error "$label address width is not 32" }
}
if {[get_property CONFIG.FREQ_HZ $stats_axi_port] != 125000000} { close $rb; error "Statistics AXI interface is not 125 MHz" }

set mapped_segments [get_bd_addr_segs -quiet -of_objects $control_addr_space]
set vnp4_mapping {}
set stats_mapping {}
foreach seg $mapped_segments {
  set offset [get_property OFFSET $seg]
  set range [get_property RANGE $seg]
  puts $rb "ADDRESS master=$control_addr_space segment=$seg offset=$offset range=$range"
  if {$offset ne "" && $range ne ""} {
    if {[expr {wide($offset) == wide($vnp4_phys_base) && wide($range) == wide($vnp4_platform_range)}]} { lappend vnp4_mapping $seg }
    if {[expr {wide($offset) == wide($stats_phys_base) && wide($range) == wide($stats_platform_range)}]} { lappend stats_mapping $seg }
  }
}
if {[llength $vnp4_mapping] != 1} { close $rb; error "Expected VNP4 mapping $vnp4_phys_base/$vnp4_platform_range, got $vnp4_mapping" }
if {[llength $stats_mapping] != 1} { close $rb; error "Expected statistics mapping $stats_phys_base/$stats_platform_range, got $stats_mapping" }
set vnp4_high [format 0x%08X [expr {wide($vnp4_phys_base) + wide($vnp4_platform_range) - 1}]]
set stats_high [format 0x%08X [expr {wide($stats_phys_base) + wide($stats_platform_range) - 1}]]
puts $rb "VNP4_ACCEPTED base=$vnp4_phys_base high=$vnp4_high range=$vnp4_platform_range mapping=$vnp4_mapping"
puts $rb "STATS_ACCEPTED base=$stats_phys_base high=$stats_high range=$stats_platform_range mapping=$stats_mapping"
if {[expr {wide($vnp4_phys_base) + wide($vnp4_platform_range) > wide($stats_phys_base)}]} {
  close $rb
  error "VNP4 and statistics address segments overlap"
}
set control_net [get_bd_nets -of_objects [get_bd_pins $control_smc/aclk]]
set stats_net [get_bd_nets -of_objects [get_bd_pins $stats_cdc/m_axi_aclk]]
puts $rb "CLOCK_DOMAINS control_net=$control_net stats_net=$stats_net distinct=[expr {$control_net ne $stats_net}]"
if {$control_net eq $stats_net} { close $rb; error "Explicit statistics CDC clocks must be distinct" }
puts $rb "VALIDATE_DESIGN=PASS"
puts $rb "ASYNC_CONVERTER_TOPOLOGY=EXPLICIT_OUTSIDE_CONTROL_SMARTCONNECT"
close $rb

set bd_file [get_files */stage1g4_ps_usb_gem2_nomdio.bd]
generate_target all $bd_file

# Verify the generated module-reference artifacts, not only the requested BD
# property.  This catches the exact 07c-5 failure mode.
set pause_xci [get_files -quiet *gem0_pause_0.xci]
if {[llength $pause_xci] != 1} {
  close $pause_addr_guard
  error "Expected one generated gem0_pause XCI, got $pause_xci"
}
set xci_fd [open [lindex $pause_xci 0] r]
set xci_text [read $xci_fd]
close $xci_fd
foreach expected_text {0x00FF0B0000 0x00FF0B0114} {
  if {[string first $expected_text $xci_text] < 0} {
    close $pause_addr_guard
    error "Generated XCI missing GEM0 address $expected_text"
  }
}
if {[string first 0x00FF0C0000 $xci_text] >= 0 || [string first 0x00FF0C0114 $xci_text] >= 0} {
  close $pause_addr_guard
  error "Generated XCI retained a GEM1 PAUSE absolute address"
}
puts $pause_addr_guard "XCI_GUARD=PASS file=[lindex $pause_xci 0]"

set pause_wrapper_glob [file join $project_dir p4fab_kr260.gen sources_1 bd \
  stage1g4_ps_usb_gem2_nomdio ip \
  stage1g4_ps_usb_gem2_nomdio_gem0_pause_0 synth \
  stage1g4_ps_usb_gem2_nomdio_gem0_pause_0.sv]
set pause_wrappers [glob -nocomplain $pause_wrapper_glob]
if {[llength $pause_wrappers] != 1} {
  close $pause_addr_guard
  error "Expected one generated gem0_pause synthesis wrapper, got $pause_wrappers"
}
set wrapper_fd [open [lindex $pause_wrappers 0] r]
set wrapper_text [read $wrapper_fd]
close $wrapper_fd
foreach expected_text {40'H00FF0B0000 40'H00FF0B0114} {
  if {[string first $expected_text $wrapper_text] < 0} {
    close $pause_addr_guard
    error "Generated synthesis wrapper missing GEM0 address $expected_text"
  }
}
if {[string first 40'H00FF0C0000 $wrapper_text] >= 0 || [string first 40'H00FF0C0114 $wrapper_text] >= 0} {
  close $pause_addr_guard
  error "Generated synthesis wrapper retained a GEM1 PAUSE absolute address"
}
puts $pause_addr_guard "WRAPPER_GUARD=PASS file=[lindex $pause_wrappers 0]"
puts $pause_addr_guard "RESULT=PASS"
close $pause_addr_guard
set wrapper_file [make_wrapper -files $bd_file -top]
add_files -norecurse $wrapper_file

add_files -norecurse [list \
  [file join $ve_root rtl lfsr.v] \
  [file join $ve_root rtl axis_gmii_rx.v] \
  [file join $ve_root rtl axis_gmii_tx.v] \
  [file join $ve_root rtl mac_ctrl_rx.v] \
  [file join $ve_root rtl mac_ctrl_tx.v] \
  [file join $ve_root rtl mac_pause_ctrl_rx.v] \
  [file join $ve_root rtl mac_pause_ctrl_tx.v] \
  [file join $ve_root rtl eth_mac_1g.v] \
  [file join $ve_root rtl iddr.v] \
  [file join $ve_root rtl oddr.v] \
  [file join $ve_root rtl ssio_ddr_in.v] \
  [file join $ve_root rtl rgmii_phy_if.v] \
  $rx32_source \
  [file join $repo_dir rtl p4fab_frame_buffer_noready_8.sv] \
  [file join $repo_dir rtl p4fab_pack_8to32.sv] \
  [file join $repo_dir rtl p4fab_unpack_32to8.sv] \
  [file join $repo_dir rtl p4fab_frame_bank_ram.sv] \
  [file join $repo_dir rtl p4fab_gem2_gmii_rx_frontend.sv] \
  [file join $repo_dir rtl p4fab_gem2_gmii_rx_backend.sv] \
  [file join $repo_dir rtl p4fab_global_timebase.sv] \
  [file join $repo_dir rtl p4fab_gray_time_cdc.sv] \
  [file join $repo_dir rtl p4fab_rx_frame_store_8to32.sv] \
  [file join $repo_dir rtl p4fab_tx_frame_store_32to8.sv] \
  [file join $repo_dir rtl p4fab_reset_sync.sv] \
  [file join $repo_dir rtl p4fab_pause_watermark_ctrl.sv] \
  $j10b_wrapper_source \
  [file join $repo_dir rtl p4fab_temac_endpoint_width_store.sv] \
  [file join $evalrtl p4fab_vnp4_input_adapter_6lane.sv] \
  [file join $evalrtl p4fab_vnp4_output_adapter_6lane.sv] \
  [file join $repo_dir rtl p4fab_axis_mux_6to1_recirc.sv] \
  [file join $repo_dir rtl p4fab_recirc_frame_store_32.sv] \
  [file join $evalrtl p4fab_axis_atomic_multicast_1to6_recirc.sv] \
  [file join $evalrtl p4fab_axis_frame_drop_on_disable.sv] \
  [file join $repo_dir rtl p4fab_live_counters.sv] \
  [file join $repo_dir rtl p4fab_counter_snapshot.sv] \
  [file join $repo_dir rtl p4fab_statistics_axil.sv] \
  [file join $evalrtl p4fab_packet_fabric_5port.sv] \
  [file join $b2 p4fab_gem1_rx_push_adapter.sv] \
  [file join $b2 p4fab_gem1_rx_store_endpoint.sv] \
  [file join $c06 p4fab_gem1_tx_pull_adapter.sv] \
  [file join $evalrtl p4fab_async_packet_fifo_8_xpm.sv] \
  [file join $evalrtl p4fab_gem0_tx_store_endpoint_xpm.sv] \
  [file join $c06 p4fab_gem_tx_control_cdc.sv] \
  [file join $evalrtl p4fab_bridge_lifecycle.sv] \
  [file join $evalrtl p4fab_gem0_fabric_endpoint.sv] \
  [file join $evalrtl p4fab_gem1_fabric_endpoint.sv] \
  [file join $repo_dir rtl phy_reset_timer.sv] \
  $mdio_master_source \
  $dp83867_init_source \
  [file join $evalrtl p4fab_07d4v_top.sv]]
if {$j10b_loopback_core_source ne ""} { add_files -norecurse $j10b_loopback_core_source }
if {$j10b_loopback_core_source ne ""} {
  add_files -norecurse [list \
    [file join $ve_root rtl eth_mac_1g_rgmii_fifo.v] \
    [file join $ve_root rtl eth_mac_1g_rgmii.v] \
    [file join $ve_root rtl ssio_ddr_out.v] \
    [file join $ve_root lib axis rtl axis_async_fifo_adapter.v] \
    [file join $ve_root lib axis rtl axis_async_fifo.v] \
    [file join $ve_root lib axis rtl sync_reset.v]]
}
set_property top p4fab_07d4v_top [current_fileset]
# Set the top-level synthesis parameter before elaboration.
set_property generic [list VNP4_ADDR_WIDTH=$generated_vnp4_width] [get_filesets sources_1]
puts "VNP4_TOP_GENERIC=[get_property generic [get_filesets sources_1]]"
add_files -fileset constrs_1 -norecurse [file join $project_root constraints stage1g4_five_port_final.xdc]
update_compile_order -fileset sources_1

# 07d-5j scope guard: both GEM endpoints must instantiate the same validated
# XPM wrapper at an explicit depth of 4096.  Legacy FIFO sources are excluded
# from the project source set above.
set depth_guard [open [file join $reports_dir fifo_depth_source_guard.txt] w]
set gem0_endpoint_text [read [set fh [open [file join $evalrtl p4fab_gem0_fabric_endpoint.sv] r]]]
close $fh
set gem0_wrapper_text [read [set fh [open [file join $evalrtl p4fab_gem0_tx_store_endpoint_xpm.sv] r]]]
close $fh
set gem1_endpoint_text [read [set fh [open [file join $evalrtl p4fab_gem1_fabric_endpoint.sv] r]]]
close $fh
# Permit additional named parameters in the wrapper instantiation while still
# requiring the validated explicit CDC depth on the actual `tx` instance.
# Atomic Multicast adds EXTERNAL_COMMIT beside CDC_DEPTH; the previous regexp
# accidentally treated CDC_DEPTH as the only legal parameter.
set gem0_depth_pattern {p4fab_gem0_tx_store_endpoint_xpm\s*#\s*\([^;]*\.CDC_DEPTH\s*\(\s*4096\s*\)[^;]*\)\s+tx\s*\(}
set gem1_depth_pattern {p4fab_gem0_tx_store_endpoint_xpm\s*#\s*\([^;]*\.CDC_DEPTH\s*\(\s*4096\s*\)[^;]*\)\s+tx\s*\(}
set depth_ok [expr {
  [regexp $gem0_depth_pattern $gem0_endpoint_text] &&
  [regexp $gem1_depth_pattern $gem1_endpoint_text] &&
  [regexp {CDC_DEPTH\s*=\s*8192} $gem0_wrapper_text]
}]
puts $depth_guard "GEM0_EXPLICIT_DEPTH_4096=[regexp {\.CDC_DEPTH\s*\(\s*4096\s*\)} $gem0_endpoint_text]"
puts $depth_guard "GEM1_EXPLICIT_DEPTH_4096=[regexp {\.CDC_DEPTH\s*\(\s*4096\s*\)} $gem1_endpoint_text]"
puts $depth_guard "WRAPPER_DEFAULT_8192=[regexp {CDC_DEPTH\s*=\s*8192} $gem0_wrapper_text]"
puts $depth_guard "GEM1_USES_GEM0_XPM_WRAPPER=[regexp {p4fab_gem0_tx_store_endpoint_xpm} $gem1_endpoint_text]"
puts $depth_guard "RESULT=[expr {$depth_ok ? {PASS} : {FAIL}}]"
close $depth_guard
if {!$depth_ok} { error "07d-5j shared FIFO source guard failed" }

if {[info exists ::env(STAGE1G4_STOP_AFTER_BD)] && $::env(STAGE1G4_STOP_AFTER_BD) eq "1"} {
  puts "STAGE1G4_STOP_AFTER_BD=1: BD generation and validation passed; stopping before synthesis"
  close_project
  exit 0
}

# synth_1のRTL elaborationはIP synthesis checkpointを含む通常flowで行う。
launch_runs synth_1 -jobs $build_jobs
wait_on_run synth_1
if {[get_property STATUS [get_runs synth_1]] ne "synth_design Complete!"} { error "Synthesis failed: [get_property STATUS [get_runs synth_1]]" }
open_run synth_1
report_utilization -file [file join $reports_dir utilization_synth.rpt]
report_utilization -hierarchical -hierarchical_depth 5 -file [file join $reports_dir utilization_hierarchical_synth.rpt]

# 07d-5j memory-implementation guard.  Both GEM endpoints must use XPM/BRAM
# and neither may retain RAM64-based distributed storage.
set gem0_bram [get_cells -hier -quiet -filter {NAME =~ u_gem0_endpoint/tx/cdc_fifo/* && (REF_NAME =~ RAMB18* || REF_NAME =~ RAMB36*)}]
set gem0_lutram [get_cells -hier -quiet -filter {NAME =~ u_gem0_endpoint/tx/cdc_fifo/* && REF_NAME =~ RAM64*}]
set gem1_bram [get_cells -hier -quiet -filter {NAME =~ u_gem1_endpoint/tx/cdc_fifo/* && (REF_NAME =~ RAMB18* || REF_NAME =~ RAMB36*)}]
set gem1_lutram [get_cells -hier -quiet -filter {NAME =~ u_gem1_endpoint/tx/cdc_fifo/* && REF_NAME =~ RAM64*}]
set gem0_xpm_cells [get_cells -hier -quiet -filter {NAME =~ u_gem0_endpoint/tx/cdc_fifo/xpm_fifo*}]
set gem1_xpm_cells [get_cells -hier -quiet -filter {NAME =~ u_gem1_endpoint/tx/cdc_fifo/xpm_fifo*}]
set mg [open [file join $reports_dir gem_tx_cdc_memory_guard.txt] w]
puts $mg "GEM0_XPM_CELLS=[llength $gem0_xpm_cells] $gem0_xpm_cells"
puts $mg "GEM1_XPM_CELLS=[llength $gem1_xpm_cells] $gem1_xpm_cells"
puts $mg "GEM0_BRAM=[llength $gem0_bram] $gem0_bram"
puts $mg "GEM0_LUTRAM=[llength $gem0_lutram] $gem0_lutram"
puts $mg "GEM1_BRAM=[llength $gem1_bram] $gem1_bram"
puts $mg "GEM1_LUTRAM=[llength $gem1_lutram] $gem1_lutram"
set gem0_ramb36 [get_cells -hier -quiet -filter {NAME =~ u_gem0_endpoint/tx/cdc_fifo/* && REF_NAME =~ RAMB36*}]
set gem0_ramb18 [get_cells -hier -quiet -filter {NAME =~ u_gem0_endpoint/tx/cdc_fifo/* && REF_NAME =~ RAMB18*}]
set gem1_ramb36 [get_cells -hier -quiet -filter {NAME =~ u_gem1_endpoint/tx/cdc_fifo/* && REF_NAME =~ RAMB36*}]
set gem1_ramb18 [get_cells -hier -quiet -filter {NAME =~ u_gem1_endpoint/tx/cdc_fifo/* && REF_NAME =~ RAMB18*}]
puts $mg "GEM0_RAMB36=[llength $gem0_ramb36] $gem0_ramb36"
puts $mg "GEM0_RAMB18=[llength $gem0_ramb18] $gem0_ramb18"
puts $mg "GEM1_RAMB36=[llength $gem1_ramb36] $gem1_ramb36"
puts $mg "GEM1_RAMB18=[llength $gem1_ramb18] $gem1_ramb18"
if {[llength $gem0_xpm_cells] == 0 || [llength $gem1_xpm_cells] == 0 ||
    [llength $gem0_bram] == 0 || [llength $gem1_bram] == 0 ||
    [llength $gem0_lutram] != 0 || [llength $gem1_lutram] != 0} {
  puts $mg "RESULT=FAIL"
  close $mg
  error "07d-5j GEM TX CDC memory mapping guard failed"
}
puts $mg "RESULT=PASS"
close $mg

# 03r port-specific synthesis checkpoint.  Every hierarchy is named and
# checked independently; aggregate count alone is never an acceptance guard.
proc p2_one_cell {name label} {
  set o [get_cells -hier -quiet -filter "NAME == $name"]
  if {[llength $o] != 1} { error "$label expected exactly one named cell $name, got $o" }
  return [lindex $o 0]
}
set p1_temac [get_cells -hier -quiet -filter {(REF_NAME == temac_1 || ORIG_REF_NAME == temac_1) && NAME =~ u_port1*}]
set p0_temac [get_cells -hier -quiet -filter {(REF_NAME == temac_0 || ORIG_REF_NAME == temac_0) && NAME =~ u_port0*}]
if {[llength $p0_temac] != 0 || [llength $p1_temac] != 0} { error "Dual TEMAC removal guard failed: p0=$p0_temac p1=$p1_temac" }
p2_one_cell u_port0_verilog_ethernet/u_mac PORT0_VERILOG_ETHERNET_MAC
p2_one_cell u_port1_verilog_ethernet/u_mac PORT1_VERILOG_ETHERNET_MAC
if {$j10b_loopback_core_source eq ""} {
  p2_one_cell u_port0_verilog_ethernet/u_rgmii_phy_if PORT0_VERILOG_ETHERNET_RGMII
} else {
  p2_one_cell u_port0_verilog_ethernet/u_mac/u_mac/eth_mac_1g_rgmii_inst/rgmii_phy_if_inst PORT0_VERILOG_ETHERNET_RGMII
}
foreach {name label} {
  u_port0_endpoint PORT0_WIDTH_STORE_ENDPOINT u_port1_endpoint PORT1_WIDTH_STORE_ENDPOINT
  u_phy0_reset_timer PORT0_RESET_TIMER u_phy1_reset_timer PORT1_RESET_TIMER
  u_phy0_dp83867_init PORT0_PHY_INIT u_phy1_dp83867_init PORT1_PHY_INIT
  u_phy0_mdio_master PORT0_MDIO_MASTER u_phy1_mdio_master PORT1_MDIO_MASTER
  u_phy0_mdio_iobuf PORT0_MDIO_IOBUF u_phy1_mdio_iobuf PORT1_MDIO_IOBUF
} { p2_one_cell $name $label }
foreach {name label} {
  u_port0_endpoint/g_clock_converter_0.u_rx_clock_converter PORT0_RX_CLOCK_CONVERTER
  u_port1_endpoint/g_clock_converter_1.u_rx_clock_converter PORT1_RX_CLOCK_CONVERTER
} { p2_one_cell $name $label }
foreach port {0 1} {
  foreach child {u_tx_frame_store u_p4fab_reset_sync u_rx_reset_sync u_tx_reset_sync} {
    p2_one_cell u_port${port}_endpoint/$child PORT${port}_$child
  }
}
p2_one_cell u_port0_endpoint/g_rx_store_32.u_rx_frame_store PORT0_RX32_FRAME_STORE
p2_one_cell u_port0_endpoint/g_rx_store_32.u_pause_watermark PORT0_PAUSE_WATERMARK
p2_one_cell u_port1_endpoint/g_rx_store_32.u_rx_frame_store PORT1_RX32_FRAME_STORE
p2_one_cell u_port1_endpoint/g_rx_store_32.u_pause_watermark PORT1_PAUSE_WATERMARK
foreach forbidden {u_rx_frame_buffer u_tx_frame_buffer u_rx_packer u_tx_unpacker} {
  foreach port {0 1} {
    if {[llength [get_cells -hier -quiet -filter "NAME == u_port${port}_endpoint/$forbidden"]] != 0} {
      error "Legacy datapath unexpectedly exists in port $port: $forbidden"
    }
  }
}
set p0_ref [get_property ORIG_REF_NAME [get_cells u_port0_endpoint]]
set p1_ref [get_property ORIG_REF_NAME [get_cells u_port1_endpoint]]
if {$p0_ref ne "p4fab_temac_endpoint_width_store"} { error "Port 0 endpoint type changed: $p0_ref" }
if {$p1_ref ne "p4fab_temac_endpoint_width_store"} { error "Port 1 endpoint type changed: $p1_ref" }

set bram_guard [open [file join $reports_dir width_store_bram_synth.txt] w]
foreach store {u_port0_endpoint/g_rx_store_32.u_rx_frame_store u_port0_endpoint/u_tx_frame_store u_port1_endpoint/g_rx_store_32.u_rx_frame_store u_port1_endpoint/u_tx_frame_store} {
  set rams [get_cells -hier -quiet -filter "NAME =~ $store/* && (REF_NAME =~ RAMB18* || REF_NAME =~ RAMB36*)"]
  puts $bram_guard "$store BLOCK_RAM_COUNT=[llength $rams] CELLS=$rams"
  if {[llength $rams] == 0} { close $bram_guard; error "$store storage was not inferred as block RAM" }
}
close $bram_guard

source [file join $repo_dir tcl vnp4_recirc_integration_guard.tcl]

# PS-to-VNP4 control-path synthesis guard.  The system-facing non-DFX ABI
# retains the 20-bit 1 MiB window; the generated VNP4 XCI consumes its own
# CONFIG.S_AXI_ADDR_WIDTH low bits.
set control_vnp4 [get_cells -hier -quiet -filter {NAME == u_packet_fabric/vnp4_cross_inst}]
if {[llength $control_vnp4] != 1} { error "04f-3 VNP4 control guard: VNP4 instance missing" }
foreach {pin width} {
  s_axi_awaddr __GENERATED__ s_axi_wdata 32 s_axi_wstrb 4 s_axi_bresp 2
  s_axi_araddr __GENERATED__ s_axi_rdata 32 s_axi_rresp 2
} {
  set p [get_pins -quiet $control_vnp4/${pin}\[*\]]
  if {$width eq "__GENERATED__"} { set width $generated_vnp4_width }
  if {[llength $p] != $width} { error "04f-3 VNP4 control pin $pin expected width $width, got [llength $p]" }
}
# Verify actual bit-for-bit connectivity, not just IP port counts.
# The PS BD wrapper exposes the corresponding M_AXI_VNP4 address bus.
foreach channel {awaddr araddr} {
  for {set bit 0} {$bit < $generated_vnp4_width} {incr bit} {
    set src_name [format {u_ps_base/M_AXI_VNP4_%s[%d]} $channel $bit]
    set dst_name [format {%s/s_axi_%s[%d]} $control_vnp4 $channel $bit]
    set src_pin [get_pins -hier -quiet -filter [format {NAME == "%s"} $src_name]]
    set dst_pin [get_pins -hier -quiet -filter [format {NAME == "%s"} $dst_name]]
    if {[llength $src_pin] != 1 || [llength $dst_pin] != 1} {
      error "VNP4 address connectivity guard: missing pin $src_name or $dst_name"
    }
    set src_nets [get_nets -segments -quiet -of_objects $src_pin]
    set dst_nets [get_nets -segments -quiet -of_objects $dst_pin]
    set shared 0
    foreach net $src_nets {
      if {[lsearch -exact $dst_nets $net] >= 0} { set shared 1; break }
    }
    if {!$shared} { error "VNP4 address connectivity guard: $src_name not connected to $dst_name" }
  }
}
puts "VNP4_ADDRESS_CONNECTIVITY=PASS WIDTH=$generated_vnp4_width"
foreach pin {s_axi_aclk s_axi_aresetn s_axi_awvalid s_axi_awready s_axi_wvalid s_axi_wready s_axi_bvalid s_axi_bready s_axi_arvalid s_axi_arready s_axi_rvalid s_axi_rready} {
  if {[llength [get_pins -quiet $control_vnp4/$pin]] != 1} { error "04f-3 VNP4 control scalar pin missing: $pin" }
}
set control_clk_pin [get_pins $control_vnp4/s_axi_aclk]
set control_reset_pin [get_pins $control_vnp4/s_axi_aresetn]
set control_clocks [get_clocks -quiet -of_objects $control_clk_pin]
set control_periods {}
foreach c $control_clocks { lappend control_periods [get_property PERIOD $c] }
if {[lsearch -exact $control_periods 10.000] < 0 && [lsearch -exact $control_periods 10.0] < 0} {
  error "04f-3 VNP4 control clock is not nominal 100 MHz: clocks=$control_clocks periods=$control_periods"
}
set control_ps_clock_pin [get_pins -quiet u_ps_base/stage1g4_ps_usb_gem2_nomdio_i/ps/pl_clk0]
set control_raw_reset_pin [get_pins -quiet u_ps_base/stage1g4_ps_usb_gem2_nomdio_i/ps/pl_resetn0]
set control_peripheral_reset_pin [get_pins -quiet u_ps_base/stage1g4_ps_usb_gem2_nomdio_i/gem0_rst100/peripheral_aresetn]
set control_interconnect_reset_pin [get_pins -quiet u_ps_base/stage1g4_ps_usb_gem2_nomdio_i/gem0_rst100/interconnect_aresetn]
set control_smc_reset_pin [get_pins -quiet u_ps_base/stage1g4_ps_usb_gem2_nomdio_i/vnp4_control_smc/aresetn]
set control_clk_common {}
foreach n [get_nets -segments -of_objects $control_clk_pin] {
  if {[lsearch -exact [get_nets -segments -of_objects $control_ps_clock_pin] $n] >= 0} { lappend control_clk_common $n }
}
set control_reset_common {}
foreach n [get_nets -segments -of_objects $control_reset_pin] {
  if {[lsearch -exact [get_nets -segments -of_objects $control_peripheral_reset_pin] $n] >= 0} { lappend control_reset_common $n }
}
set control_smc_reset_common {}
foreach n [get_nets -segments -of_objects $control_smc_reset_pin] {
  if {[lsearch -exact [get_nets -segments -of_objects $control_interconnect_reset_pin] $n] >= 0} { lappend control_smc_reset_common $n }
}
set raw_reset_overlap {}
foreach n [get_nets -segments -of_objects $control_reset_pin] {
  if {[lsearch -exact [get_nets -segments -of_objects $control_raw_reset_pin] $n] >= 0} { lappend raw_reset_overlap $n }
}
if {[llength $control_clk_common] == 0 || [llength $control_reset_common] == 0 || [llength $control_smc_reset_common] == 0 || [llength $raw_reset_overlap] != 0} {
  error "04f-3 control clock/reset connectivity failed: clock=$control_clk_common reset=$control_reset_common"
}
set control_guard [open [file join $reports_dir vnp4_control_structure_synth.txt] w]
puts $control_guard "RESULT=PASS"
puts $control_guard "PATH=PS_M_AXI_HPM0_FPD->SMARTCONNECT->TOP_AXI4LITE->VNP4_S_AXI"
set vnp4_system_high [expr {$vnp4_phys_base + $vnp4_platform_range - 1}]
puts $control_guard [format "SYSTEM_BASE=0x%08X SYSTEM_HIGH=0x%08X APERTURE=0x%X LOCAL_ADDR_WIDTH=%d DATA_WIDTH=32" $vnp4_phys_base $vnp4_system_high $vnp4_platform_range $generated_vnp4_width]
puts $control_guard "VNP4=$control_vnp4 CLOCK_PIN=$control_clk_pin CLOCKS=$control_clocks PERIODS=$control_periods COMMON_PS_CLOCK_NETS=$control_clk_common"
puts $control_guard "VNP4_RESET_PIN=$control_reset_pin PERIPHERAL_RESET_PIN=$control_peripheral_reset_pin COMMON_PERIPHERAL_RESET_NETS=$control_reset_common RAW_RESET_OVERLAP=$raw_reset_overlap"
puts $control_guard "SMARTCONNECT_RESET_PIN=$control_smc_reset_pin INTERCONNECT_RESET_PIN=$control_interconnect_reset_pin COMMON_INTERCONNECT_RESET_NETS=$control_smc_reset_common"
close $control_guard

assert_no_debug_cores SYNTH [file join $reports_dir no_debug_core_synthesis_guard.txt]
set all_temacs [get_cells -hier -quiet -filter {(REF_NAME == temac_0 || ORIG_REF_NAME == temac_0 || REF_NAME == temac_1 || ORIG_REF_NAME == temac_1)}]
if {[llength $all_temacs] != 0} { error "Expected no TEMAC in final design: $all_temacs" }
set all_iobuf [get_cells -hier -quiet -filter {REF_NAME == IOBUF}]
if {[llength $all_iobuf] != 2} { error "Expected only two explicit MDIO IOBUFs, got $all_iobuf" }

# 04d-1 GEM2 clock/reset shell checkpoint.  The wrapper input must share the
# exact routed clock network used by the existing 125 MHz packet datapath.
set shell_root u_ps_base/stage1g4_ps_usb_gem2_nomdio_i
set shell_clock_pin [get_pins -quiet $shell_root/idle/stable_125m]
set shell_reset_pin [get_pins -quiet $shell_root/idle/async_resetn]
set gem_rx_clock_pin [get_pins -quiet $shell_root/ps/emio_enet2_gmii_rx_clk]
set gem_tx_clock_pin [get_pins -quiet $shell_root/ps/emio_enet2_gmii_tx_clk]
if {[llength $shell_clock_pin] != 1 || [llength $shell_reset_pin] != 1 ||
    [llength $gem_rx_clock_pin] != 1 || [llength $gem_tx_clock_pin] != 1} {
  error "04d-1 clock/reset pins missing: source=$shell_clock_pin reset=$shell_reset_pin rx=$gem_rx_clock_pin tx=$gem_tx_clock_pin"
}
set shell_clock_nets [get_nets -segments -of_objects $shell_clock_pin]
set packet_clock_nets [get_nets -segments -of_objects [get_pins u_packet_fabric/vnp4_cross_inst/s_axis_aclk]]
set shell_clock_common {}
foreach n $shell_clock_nets {
  if {[lsearch -exact $packet_clock_nets $n] >= 0} { lappend shell_clock_common $n }
}
if {[llength $shell_clock_common] == 0} { error "GEM2 shell does not share the stable gtx_clk network" }
foreach {label pin} [list RX $gem_rx_clock_pin TX $gem_tx_clock_pin] {
  set endpoint_nets [get_nets -segments -of_objects $pin]
  set endpoint_common {}
  foreach n $shell_clock_nets {
    if {[lsearch -exact $endpoint_nets $n] >= 0} { lappend endpoint_common $n }
  }
  if {[llength $endpoint_common] == 0} { error "GEM2 $label clock does not reach PS input from stable_125m" }
}
set shell_clocks [get_clocks -quiet -of_objects $shell_clock_pin]
set shell_periods {}
foreach c $shell_clocks { lappend shell_periods [get_property PERIOD $c] }
if {[lsearch -exact $shell_periods 8.000] < 0 && [lsearch -exact $shell_periods 8.0] < 0} {
  error "GEM2 shell 125 MHz guard failed: clocks=$shell_clocks periods=$shell_periods"
}
set gf [open [file join $reports_dir gem2_clock_reset_shell_synth.txt] w]
puts $gf "RESULT=PASS CLOCK_PIN=$shell_clock_pin CLOCKS=$shell_clocks PERIODS=$shell_periods COMMON_GTX_NETS=$shell_clock_common"
puts $gf "GEM2_RX_CLOCK_PIN=$gem_rx_clock_pin NETS=[get_nets -segments -of_objects $gem_rx_clock_pin]"
puts $gf "GEM2_TX_CLOCK_PIN=$gem_tx_clock_pin NETS=[get_nets -segments -of_objects $gem_tx_clock_pin]"
puts $gf "RESET_PIN=$shell_reset_pin RESET_NETS=[get_nets -segments -of_objects $shell_reset_pin]"
puts $gf "RX_BACKEND=RXD_RX_DV_RX_ER SOURCE=rtl/p4fab_gem2_gmii_rx_backend.sv CRS_0_COL_0"
puts $gf "TX_OUTPUTS_EXPOSED=TXD_TX_EN_TX_ER"
close $gf
report_clocks -file [file join $reports_dir clocks_synth.rpt]
report_clock_interaction -delay_type min_max -file [file join $reports_dir clock_interaction_synth.rpt]
report_cdc -details -file [file join $reports_dir cdc_synth.rpt]
check_timing -verbose -file [file join $reports_dir check_timing_synth.rpt]
set sf [open [file join $reports_dir synthesis_checkpoint.txt] w]
puts $sf "RESULT=PASS"
puts $sf "PORT0_MAC=verilog-ethernet@$ve_hash PORT0_TEMAC_COUNT=[llength $p0_temac] PORT1_MAC=verilog-ethernet@$ve_hash PORT1_TEMAC_COUNT=[llength $p1_temac]"
puts $sf "PORT0_ENDPOINT=u_port0_endpoint TYPE=$p0_ref PORT1_ENDPOINT=u_port1_endpoint TYPE=$p1_ref"
puts $sf "PORT0_PHY_ADDR=2 PORT0_RGMIIDCTL=0x0067 TX_DELAY_CODE=6 RX_DELAY_CODE=7"
puts $sf "PORT1_PHY_ADDR=3 PORT1_RGMIIDCTL=0x0067 TX_DELAY_CODE=6 RX_DELAY_CODE=7"
puts $sf "PORT0_RX_CLOCK_CONVERTER=u_port0_endpoint/g_clock_converter_0.u_rx_clock_converter"
puts $sf "PORT1_RX_CLOCK_CONVERTER=u_port1_endpoint/g_clock_converter_1.u_rx_clock_converter"
puts $sf "VNP4_INTEGRATION_GUARD=PASS REPORT=vnp4_integration_structure_synth.txt"
puts $sf "MDIO_IOBUFS=$all_iobuf"
close $sf
close_design
set_property strategy {Performance_ExplorePostRoutePhysOpt} [get_runs impl_1]
set impl_hook [file join $project_root tcl apply_five_port_impl_constraints.tcl]
if {![file exists $impl_hook]} { error "Missing RC2 implementation constraint hook: $impl_hook" }
set_property STEPS.OPT_DESIGN.TCL.PRE $impl_hook [get_runs impl_1]
launch_runs impl_1 -to_step write_bitstream -jobs $build_jobs
wait_on_run impl_1
if {[get_property STATUS [get_runs impl_1]] ne {write_bitstream Complete!}} {error "Implementation failed: [get_property STATUS [get_runs impl_1]]"}
open_run impl_1
assert_no_debug_cores IMPL [file join $reports_dir no_debug_core_impl_guard.txt]
report_timing_summary -delay_type min_max -report_unconstrained -check_timing_verbose -file [file join $reports_dir timing_summary_impl.rpt]
report_cdc -details -file [file join $reports_dir cdc_impl.rpt]
report_drc -file [file join $reports_dir drc_impl.rpt]
report_route_status -file [file join $reports_dir route_status_impl.rpt]
report_bus_skew -file [file join $reports_dir bus_skew_impl.rpt]
check_timing -verbose -file [file join $reports_dir check_timing_impl.rpt]
report_utilization -file [file join $reports_dir utilization_impl.rpt]
report_utilization -hierarchical -hierarchical_depth 6 \
  -file [file join $reports_dir utilization_hierarchical_impl.rpt]
set setup_path [get_timing_paths -quiet -delay_type max -max_paths 1]
set hold_path [get_timing_paths -quiet -delay_type min -max_paths 1]
set setup_slack [get_property SLACK $setup_path]
set hold_slack [get_property SLACK $hold_path]
set error_drc [get_drc_violations -quiet -filter {SEVERITY == Error}]
set route_text [report_route_status -return_string]
set route_errors -1
regexp {# of nets with routing errors[^:]*:\s*([0-9]+)} $route_text -> route_errors
set cdc_file [open [file join $reports_dir cdc_impl.rpt] r]
set cdc_text [read $cdc_file]
close $cdc_file
set lifecycle_cdc10 0
foreach line [split $cdc_text "\n"] {
  if {[string first "CDC-10" $line] >= 0 &&
      [string first "_pause/inst/datapath_meta_reg/D" $line] >= 0} {
    incr lifecycle_cdc10
  }
}
set lifecycle_src [get_cells -hier -quiet -filter {NAME =~ u_gem*_endpoint/life/quiesce_idle_reg}]
set lifecycle_dst [get_cells -hier -quiet -filter {NAME =~ */gem*_pause/inst/datapath_meta_reg}]
set lifecycle_dst2 [get_cells -hier -quiet -filter {NAME =~ */gem*_pause/inst/datapath_sync_reg}]
set cdcg [open [file join $reports_dir lifecycle_pause_cdc_impl_guard.txt] w]
puts $cdcg "SOURCE_REG_COUNT=[llength $lifecycle_src] SOURCES=$lifecycle_src"
puts $cdcg "FIRST_STAGE_COUNT=[llength $lifecycle_dst] FIRST=$lifecycle_dst"
puts $cdcg "SECOND_STAGE_COUNT=[llength $lifecycle_dst2] SECOND=$lifecycle_dst2"
puts $cdcg "LIFECYCLE_PAUSE_CDC10_COUNT=$lifecycle_cdc10"
if {[llength $lifecycle_src] != 2 || [llength $lifecycle_dst] != 2 ||
    [llength $lifecycle_dst2] != 2 || $lifecycle_cdc10 != 0} {
  puts $cdcg "RESULT=FAIL"
  close $cdcg
  error "07d-4n lifecycle/PAUSE CDC structure guard failed"
}
foreach c [concat $lifecycle_dst $lifecycle_dst2] {
  set async_value [string toupper [get_property ASYNC_REG $c]]
  if {$async_value ne "TRUE" && $async_value ne "1"} {
    puts $cdcg "RESULT=FAIL ASYNC_REG_CELL=$c VALUE=[get_property ASYNC_REG $c]"
    close $cdcg
    error "07d-4n lifecycle/PAUSE ASYNC_REG guard failed: $c"
  }
}
puts $cdcg "RESULT=PASS"
close $cdcg
set sg [open [file join $reports_dir signoff_guard.txt] w]
puts $sg "SETUP_SLACK=$setup_slack HOLD_SLACK=$hold_slack ERROR_DRC_COUNT=[llength $error_drc] ROUTING_ERROR_NETS=$route_errors LIFECYCLE_CDC10_COUNT=$lifecycle_cdc10"
if {$setup_slack < 0 || $hold_slack < 0 || [llength $error_drc] != 0 ||
    $route_errors != 0 || $lifecycle_cdc10 != 0} {
  puts $sg "RESULT=FAIL"
  close $sg
  error "07d-4n timing/DRC signoff guard failed"
}
puts $sg "RESULT=PASS"
close $sg
set idir [get_property DIRECTORY [get_runs impl_1]]
file mkdir [file join $build_root artifacts]
file copy -force [file join $idir p4fab_07d4v_top.bit] [file join $build_root artifacts p4fab_five_port.bit]
write_hw_platform -fixed -include_bit -force -file [file join $build_root artifacts p4fab_five_port.xsa]
close_design
close_project
puts "FIVE_PORT_IMPLEMENTATION_PASS generation=$generation_id"
exit 0
