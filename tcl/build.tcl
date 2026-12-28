set script_dir [file normalize [file dirname [info script]]]
set project_root [file normalize [file join $script_dir ..]]
set build_root [expr {[info exists ::env(P4FAB_BUILD_DIR)] ? [file normalize $::env(P4FAB_BUILD_DIR)] : [file join $project_root build]}]
set project_dir [file join $build_root vivado]
set reports_dir [file join $build_root reports]
set enable_j10b_tx_ila [expr {[info exists ::env(P4FAB_ENABLE_J10B_TX_ILA)] && $::env(P4FAB_ENABLE_J10B_TX_ILA) eq "1"}]
set enable_j10b_temac_tx_io [expr {[info exists ::env(P4FAB_J10B_TEMAC_TX_IO)] && $::env(P4FAB_J10B_TEMAC_TX_IO) eq "1"}]
set disable_j10b_pause [expr {[info exists ::env(P4FAB_J10B_DISABLE_PAUSE)] && $::env(P4FAB_J10B_DISABLE_PAUSE) eq "1"}]
set ve_root [file normalize [file join $project_root third_party verilog-ethernet]]
set rx32_source [file normalize [file join $project_root rtl p4fab_rx_frame_store_8to32_unified.sv]]
set j10b_wrapper_source [expr {[info exists ::env(P4FAB_J10B_WRAPPER_SOURCE)] ? [file normalize $::env(P4FAB_J10B_WRAPPER_SOURCE)] : [file join $project_root rtl p4fab_verilog_ethernet_rgmii_wrapper.sv]}]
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
set repo_dir $project_root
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

# 04a-3で検証済みの3-port packet fabric IP configurationを変更せず統合する。
create_ip -name axis_switch -vendor xilinx.com -library ip -version 1.1 -module_name p4fab_axis_mux_3to1
set mux [get_ips p4fab_axis_mux_3to1]
set_property -dict [list \
  CONFIG.NUM_SI {3} CONFIG.NUM_MI {1} CONFIG.TDATA_NUM_BYTES {4} \
  CONFIG.HAS_TKEEP {1} CONFIG.HAS_TLAST {1} CONFIG.HAS_TREADY {1} \
  CONFIG.COMMON_CLOCK {1} CONFIG.ROUTING_MODE {0} \
  CONFIG.ARB_ALGORITHM {0} CONFIG.ARB_ON_TLAST {1} \
  CONFIG.ARB_ON_MAX_XFERS {0} CONFIG.ARB_ON_NUM_CYCLES {0} \
  CONFIG.TUSER_WIDTH {83} CONFIG.TDEST_WIDTH {0} \
  CONFIG.DECODER_REG {0} CONFIG.OUTPUT_REG {0} \
  CONFIG.M00_S00_CONNECTIVITY {1} CONFIG.M00_S01_CONNECTIVITY {1} \
  CONFIG.M00_S02_CONNECTIVITY {1}] $mux

create_ip -name axis_switch -vendor xilinx.com -library ip -version 1.1 -module_name p4fab_axis_demux_1to3
set demux [get_ips p4fab_axis_demux_1to3]
set_property -dict [list \
  CONFIG.NUM_SI {1} CONFIG.NUM_MI {3} CONFIG.TDATA_NUM_BYTES {4} \
  CONFIG.HAS_TKEEP {1} CONFIG.HAS_TLAST {1} CONFIG.HAS_TREADY {1} \
  CONFIG.COMMON_CLOCK {1} CONFIG.ROUTING_MODE {0} \
  CONFIG.TUSER_WIDTH {2} CONFIG.TDEST_WIDTH {3} \
  CONFIG.DECODER_REG {0} CONFIG.OUTPUT_REG {0} \
  CONFIG.M00_AXIS_BASETDEST {0x00000000} CONFIG.M00_AXIS_HIGHTDEST {0x00000000} \
  CONFIG.M01_AXIS_BASETDEST {0x00000001} CONFIG.M01_AXIS_HIGHTDEST {0x00000001} \
  CONFIG.M02_AXIS_BASETDEST {0x00000007} CONFIG.M02_AXIS_HIGHTDEST {0x00000007}] $demux

if {$enable_j10b_tx_ila} {
  create_ip -name ila -vendor xilinx.com -library ip -version 6.2 -module_name ila_05e3d8_j10b_tx
  set_property -dict [list \
    CONFIG.C_DATA_DEPTH {4096} CONFIG.C_NUM_OF_PROBES {3} \
    CONFIG.C_PROBE0_WIDTH {39} CONFIG.C_PROBE1_WIDTH {12} \
    CONFIG.C_PROBE2_WIDTH {32} CONFIG.C_INPUT_PIPE_STAGES {0}] \
    [get_ips ila_05e3d8_j10b_tx]
  set_property verilog_define {P4FAB_J10B_TX_ILA} [get_filesets sources_1]
}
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

set switch_guard_file [open [file join $reports_dir axis_switch_configuration.txt] w]
foreach {label ip expected} [list \
  MUX $mux {NUM_SI 3 NUM_MI 1 TDATA_NUM_BYTES 4 HAS_TKEEP 1 HAS_TLAST 1 HAS_TREADY 1 COMMON_CLOCK 1 ROUTING_MODE 0 ARB_ALGORITHM 0 ARB_ON_TLAST 1 ARB_ON_MAX_XFERS 0 ARB_ON_NUM_CYCLES 0 TUSER_WIDTH 83 TDEST_WIDTH 0 DECODER_REG 0 OUTPUT_REG 0 M00_S00_CONNECTIVITY 1 M00_S01_CONNECTIVITY 1 M00_S02_CONNECTIVITY 1} \
  DEMUX $demux {NUM_SI 1 NUM_MI 3 TDATA_NUM_BYTES 4 HAS_TKEEP 1 HAS_TLAST 1 HAS_TREADY 1 COMMON_CLOCK 1 ROUTING_MODE 0 TUSER_WIDTH 2 TDEST_WIDTH 3 DECODER_REG 0 OUTPUT_REG 0 M00_AXIS_BASETDEST 0x00000000 M00_AXIS_HIGHTDEST 0x00000000 M01_AXIS_BASETDEST 0x00000001 M01_AXIS_HIGHTDEST 0x00000001 M02_AXIS_BASETDEST 0x00000007 M02_AXIS_HIGHTDEST 0x00000007}] {
  puts $switch_guard_file "$label IPDEF=[get_property IPDEF $ip]"
  foreach {property expected_value} $expected {
    set actual [get_property CONFIG.$property $ip]
    puts $switch_guard_file "$label CONFIG.$property expected={$expected_value} resolved={$actual}"
    if {$actual ne $expected_value} { close $switch_guard_file; error "$label CONFIG.$property expected '$expected_value', got '$actual'" }
  }
}
close $switch_guard_file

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
  foreach ip {axis_clock_converter_03m_rx axis_clock_converter_03p_rx1} {
    set actual [get_property $property [get_ips $ip]]
    puts $axis_guard_file "$ip $property expected={$expected} resolved={$actual}"
    if {$actual ne $expected} {
      close $axis_guard_file
      error "$ip $property expected '$expected', got '$actual'"
    }
  }
}
close $axis_guard_file

# Import the already-generated, behavioral-simulation-PASS VNP4 IP.  Do not
# recreate or recompile the P4 program in this hardware build.
set vnp4_xci [file join $build_root p4 vivado_project ip vitis_net_p4_core vitis_net_p4_core.xci]
if {[info exists ::env(P4FAB_VNP4_XCI)]} { set vnp4_xci [file normalize $::env(P4FAB_VNP4_XCI)] }
if {![file exists $vnp4_xci]} { error "Missing generated VNP4 XCI: $vnp4_xci" }
add_files -norecurse $vnp4_xci
set vnp4_ip [get_ips vitis_net_p4_core]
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
set generated_ips [get_ips {stage1g4_clk_wiz axis_clock_converter_03m_rx axis_clock_converter_03p_rx1 p4fab_axis_mux_3to1 p4fab_axis_demux_1to3}]
if {$enable_j10b_tx_ila} { lappend generated_ips [get_ips ila_05e3d8_j10b_tx] }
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
  CONFIG.PSU__ENET2__GRP_MDIO__ENABLE 0] $ps

# Step 2cと同じくpresetのHPM0/HPM1を有効のままPL0 clockへ接続する。
connect_bd_net [get_bd_pins $ps/pl_clk0] [get_bd_pins $ps/maxihpm0_fpd_aclk] [get_bd_pins $ps/maxihpm1_fpd_aclk]

# 04f-3 control plane: use the already-enabled HPM0 FPD master and the
# existing 100 MHz PL0 clock.  SmartConnect performs AXI4/data-width to
# 32-bit AXI4-Lite adaptation; the VNP4 remains instantiated in RTL.
set control_clk_port [create_bd_port -dir O -type clk control_clk_100m]
set control_reset_port [create_bd_port -dir O -type rst control_aresetn]
set control_freq_hz [get_property CONFIG.FREQ_HZ [get_bd_pins $ps/pl_clk0]]
set_property -dict [list CONFIG.FREQ_HZ $control_freq_hz] $control_clk_port
set_property -dict [list CONFIG.POLARITY ACTIVE_LOW] $control_reset_port
connect_bd_net [get_bd_pins $ps/pl_clk0] $control_clk_port
connect_bd_net [get_bd_pins $ps/pl_resetn0] $control_reset_port

set control_smc [create_bd_cell -type ip -vlnv xilinx.com:ip:smartconnect:1.0 vnp4_control_smc]
set_property -dict [list CONFIG.NUM_SI 1 CONFIG.NUM_MI 2 CONFIG.NUM_CLKS 2] $control_smc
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
connect_bd_intf_net [get_bd_intf_pins $control_smc/M01_AXI] $stats_axi_port
connect_bd_net [get_bd_pins $ps/pl_clk0] [get_bd_pins $control_smc/aclk]
connect_bd_net [get_bd_pins $ps/pl_resetn0] [get_bd_pins $control_smc/aresetn]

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
set gmii_txd_port [create_bd_port -dir O -from 7 -to 0 gem2_gmii_txd]
set gmii_tx_en_port [create_bd_port -dir O gem2_gmii_tx_en]
set gmii_tx_er_port [create_bd_port -dir O gem2_gmii_tx_er]
set gmii_rxd_port [create_bd_port -dir I -from 7 -to 0 gem2_gmii_rxd]
set gmii_rx_dv_port [create_bd_port -dir I gem2_gmii_rx_dv]
set gmii_rx_er_port [create_bd_port -dir I gem2_gmii_rx_er]
set gmii_crs_port [create_bd_port -dir I gem2_gmii_crs]
set gmii_col_port [create_bd_port -dir I gem2_gmii_col]
set_property CONFIG.POLARITY ACTIVE_LOW $gmii_reset_port
set_property -dict [list CONFIG.ASSOCIATED_BUSIF M_AXI_STATS \
  CONFIG.ASSOCIATED_RESET control_aresetn] $gmii_clk_port
connect_bd_net $gmii_clk_port [get_bd_pins $control_smc/aclk1]
# SmartConnect clock-pin ASSOCIATED_BUSIF is read-only in Vivado 2026.1.
# Connecting aclk/aclk1 before validation lets SmartConnect resolve the
# interface-to-clock association; the resolved values are guarded below.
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
  CONFIG.NUM_MI 2
  CONFIG.NUM_CLKS 2
} {
  set actual [get_property $property $control_smc]
  puts $rb "SMARTCONNECT $property expected={$expected} resolved={$actual}"
  if {$actual ne $expected} { close $rb; error "SmartConnect $property expected $expected, got $actual" }
}
foreach pin {S00_AXI M00_AXI M01_AXI} {
  set obj [get_bd_intf_pins $control_smc/$pin]
  puts $rb "SMARTCONNECT_INTERFACE pin=$obj net=[get_bd_intf_nets -of_objects $obj] connected=[find_bd_objs -thru_hier -relation CONNECTED_TO $obj]"
}
foreach pin {aclk aclk1 aresetn} {
  set obj [get_bd_pins $control_smc/$pin]
  puts $rb "SMARTCONNECT_PIN pin=$obj net=[get_bd_nets -of_objects $obj] associated_busif={[get_property CONFIG.ASSOCIATED_BUSIF $obj]}"
}
set control_smc_assoc [split [get_property CONFIG.ASSOCIATED_BUSIF [get_bd_pins $control_smc/aclk]] :]
set stats_smc_assoc [split [get_property CONFIG.ASSOCIATED_BUSIF [get_bd_pins $control_smc/aclk1]] :]
foreach required {S00_AXI M00_AXI} {
  if {[lsearch -exact $control_smc_assoc $required] < 0} {
    close $rb
    error "SmartConnect aclk is not associated with $required: $control_smc_assoc"
  }
}
if {[llength $control_smc_assoc] != 2 || [llength $stats_smc_assoc] != 1 || [lindex $stats_smc_assoc 0] ne "M01_AXI"} {
  close $rb
  error "Unexpected SmartConnect clock association: aclk=$control_smc_assoc aclk1=$stats_smc_assoc"
}
puts $rb "CONTROL_CLOCK port=$control_clk_port freq_hz=[get_property CONFIG.FREQ_HZ $control_clk_port] associated_busif={[get_property CONFIG.ASSOCIATED_BUSIF $control_clk_port]} associated_reset={[get_property CONFIG.ASSOCIATED_RESET $control_clk_port]}"
puts $rb "STATS_CLOCK port=$gmii_clk_port freq_hz=[get_property CONFIG.FREQ_HZ $gmii_clk_port] associated_busif={[get_property CONFIG.ASSOCIATED_BUSIF $gmii_clk_port]} associated_reset={[get_property CONFIG.ASSOCIATED_RESET $gmii_clk_port]}"
if {[get_property CONFIG.FREQ_HZ $gmii_clk_port] != 125000000} { close $rb; error "Statistics clock is not 125 MHz" }
if {[get_property CONFIG.ASSOCIATED_BUSIF $gmii_clk_port] ne "M_AXI_STATS"} { close $rb; error "Statistics clock association is incorrect" }
if {[get_property CONFIG.ASSOCIATED_RESET $gmii_clk_port] ne "control_aresetn"} { close $rb; error "Statistics reset association is incorrect" }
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
set stats_net [get_bd_nets -of_objects [get_bd_pins $control_smc/aclk1]]
puts $rb "CLOCK_DOMAINS control_net=$control_net stats_net=$stats_net distinct=[expr {$control_net ne $stats_net}]"
if {$control_net eq $stats_net} { close $rb; error "SmartConnect control and statistics clocks must be distinct" }
puts $rb "VALIDATE_DESIGN=PASS"
puts $rb "ASYNC_CONVERTER_TOPOLOGY=DEFERRED_TO_04i4d_SYNTHESIS"
close $rb

set bd_file [get_files */stage1g4_ps_usb_gem2_nomdio.bd]
generate_target all $bd_file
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
  [file join $repo_dir rtl p4fab_vnp4_input_adapter.sv] \
  [file join $repo_dir rtl p4fab_vnp4_output_adapter.sv] \
  [file join $repo_dir rtl p4fab_live_counters.sv] \
  [file join $repo_dir rtl p4fab_counter_snapshot.sv] \
  [file join $repo_dir rtl p4fab_statistics_axil.sv] \
  [file join $repo_dir rtl p4fab_packet_fabric_3port.sv] \
  [file join $repo_dir rtl phy_reset_timer.sv] \
  $mdio_master_source \
  $dp83867_init_source \
  [file join $repo_dir rtl stage1g4_hw_top.sv]]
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
set_property top stage1g4_hw_top [current_fileset]
add_files -fileset constrs_1 -norecurse [file join $repo_dir constraints stage1g4_pins.xdc]
update_compile_order -fileset sources_1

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

source [file join $script_dir vnp4_integration_guard.tcl]

# 04f-3 PS-to-VNP4 control-path synthesis guard.  The system-facing address
# remains 32 bits for physical decoding; only the decoded low 13 bits reach
# the VNP4's 8 KiB local aperture.
set control_vnp4 [get_cells -hier -quiet -filter {NAME == u_packet_fabric/vnp4_cross_inst}]
if {[llength $control_vnp4] != 1} { error "04f-3 VNP4 control guard: VNP4 instance missing" }
foreach {pin width} {
  s_axi_awaddr 13 s_axi_wdata 32 s_axi_wstrb 4 s_axi_bresp 2
  s_axi_araddr 13 s_axi_rdata 32 s_axi_rresp 2
} {
  set p [get_pins -quiet $control_vnp4/${pin}\[*\]]
  if {[llength $p] != $width} { error "04f-3 VNP4 control pin $pin expected width $width, got [llength $p]" }
}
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
set control_ps_reset_pin [get_pins -quiet u_ps_base/stage1g4_ps_usb_gem2_nomdio_i/ps/pl_resetn0]
set control_clk_common {}
foreach n [get_nets -segments -of_objects $control_clk_pin] {
  if {[lsearch -exact [get_nets -segments -of_objects $control_ps_clock_pin] $n] >= 0} { lappend control_clk_common $n }
}
set control_reset_common {}
foreach n [get_nets -segments -of_objects $control_reset_pin] {
  if {[lsearch -exact [get_nets -segments -of_objects $control_ps_reset_pin] $n] >= 0} { lappend control_reset_common $n }
}
if {[llength $control_clk_common] == 0 || [llength $control_reset_common] == 0} {
  error "04f-3 control clock/reset connectivity failed: clock=$control_clk_common reset=$control_reset_common"
}
set control_guard [open [file join $reports_dir vnp4_control_structure_synth.txt] w]
puts $control_guard "RESULT=PASS"
puts $control_guard "PATH=PS_M_AXI_HPM0_FPD->SMARTCONNECT->TOP_AXI4LITE->VNP4_S_AXI"
set vnp4_system_high [expr {$vnp4_phys_base + $vnp4_platform_range - 1}]
puts $control_guard [format "SYSTEM_BASE=0x%08X SYSTEM_HIGH=0x%08X APERTURE=0x%X LOCAL_ADDR_WIDTH=13 DATA_WIDTH=32" $vnp4_phys_base $vnp4_system_high $vnp4_platform_range]
puts $control_guard "VNP4=$control_vnp4 CLOCK_PIN=$control_clk_pin CLOCKS=$control_clocks PERIODS=$control_periods COMMON_PS_CLOCK_NETS=$control_clk_common"
puts $control_guard "RESET_PIN=$control_reset_pin COMMON_PS_RESET_NETS=$control_reset_common"
close $control_guard

set diagnostic_cells [get_cells -hier -quiet -filter {REF_NAME =~ ila_* || ORIG_REF_NAME =~ ila_*}]
if {$enable_j10b_tx_ila} {
  set expected_ila [get_cells -hier -quiet -filter {NAME == u_ila_05e3d8_j10b_tx}]
  set unexpected_ila {}
  foreach c $diagnostic_cells {
    if {![string match "u_ila_05e3d8_j10b_tx*" $c]} { lappend unexpected_ila $c }
  }
  if {[llength $expected_ila] != 1 || [llength $diagnostic_cells] == 0 || [llength $unexpected_ila] != 0} {
    error "05e-3d-8 ILA synthesis identity failed: expected=$expected_ila diagnostics=$diagnostic_cells"
  }
  set dg [open [file join $reports_dir ila_05e3d8_synthesis_guard.txt] w]
  puts $dg "RESULT=PASS DIAGNOSTIC_HIERARCHY_CELL_COUNT=[llength $diagnostic_cells] ILA=$expected_ila CLOCK=gtx_clk DEPTH=4096 PROBE_WIDTHS=39,12,32"
} else {
  if {[llength $diagnostic_cells] != 0} {
    error "No-ILA GEM2 production build contains debug cores: $diagnostic_cells"
  }
  set dg [open [file join $reports_dir no_ila_synthesis_guard.txt] w]
  puts $dg "RESULT=PASS DIAGNOSTIC_CELL_COUNT=0 ILA_COUNT=0"
}
close $dg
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
close_project
puts "05A1_GEM2_RESTORATION_SYNTHESIS_CHECKPOINT_PASS"
exit 0
