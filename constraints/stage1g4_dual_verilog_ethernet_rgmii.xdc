# Both DP83867 PHYs use RGMII-ID with RGMIIDCTL=0x0067.
# Port-specific FPGA delays are guarded by apply_impl_constraints.tcl.

create_clock -name j10b_rgmii_rx_clk -period 8.000 [get_ports rgmii_rxc]
create_clock -name j10b_rgmii_rx_virtual -period 8.000
set_input_delay -clock j10b_rgmii_rx_virtual -max -1.000 [get_ports {rgmii_rxd[*] rgmii_rx_ctl}]
set_input_delay -clock j10b_rgmii_rx_virtual -min -2.000 [get_ports {rgmii_rxd[*] rgmii_rx_ctl}]
set_input_delay -clock j10b_rgmii_rx_virtual -clock_fall -max -1.000 -add_delay [get_ports {rgmii_rxd[*] rgmii_rx_ctl}]
set_input_delay -clock j10b_rgmii_rx_virtual -clock_fall -min -2.000 -add_delay [get_ports {rgmii_rxd[*] rgmii_rx_ctl}]
set_false_path -rise_from [get_clocks j10b_rgmii_rx_virtual] -fall_to [get_clocks j10b_rgmii_rx_clk] -setup
set_false_path -fall_from [get_clocks j10b_rgmii_rx_virtual] -rise_to [get_clocks j10b_rgmii_rx_clk] -setup
set_false_path -rise_from [get_clocks j10b_rgmii_rx_virtual] -rise_to [get_clocks j10b_rgmii_rx_clk] -hold
set_false_path -fall_from [get_clocks j10b_rgmii_rx_virtual] -fall_to [get_clocks j10b_rgmii_rx_clk] -hold
set_multicycle_path -from [get_clocks j10b_rgmii_rx_virtual] -to [get_clocks j10b_rgmii_rx_clk] -setup 0
set_multicycle_path -from [get_clocks j10b_rgmii_rx_virtual] -to [get_clocks j10b_rgmii_rx_clk] -hold -1

if {[info exists ::env(P4FAB_J10B_TEMAC_TX_IO)] && $::env(P4FAB_J10B_TEMAC_TX_IO) eq "1"} {
  set j10b_txc_q [get_pins -hier -quiet -filter {NAME == u_port0_verilog_ethernet/g_txc_odelay.u_temac_style_txc_oddr/OQ}]
} elseif {[info exists ::env(P4FAB_J10B_LOOPBACK_CORE_SOURCE)] && $::env(P4FAB_J10B_LOOPBACK_CORE_SOURCE) ne ""} {
  set j10b_txc_q [get_pins -hier -quiet -filter {NAME == u_port0_verilog_ethernet/u_mac/u_mac/eth_mac_1g_rgmii_inst/rgmii_phy_if_inst/clk_oddr_inst/oddr[0].oddr_inst/OQ}]
} else {
  set j10b_txc_q [get_pins -hier -quiet -filter {NAME == u_port0_verilog_ethernet/u_rgmii_phy_if/clk_oddr_inst/oddr[0].oddr_inst/OQ}]
}
if {[llength $j10b_txc_q] != 1} { error "J10B TXC ODDR Q pin missing: $j10b_txc_q" }
create_generated_clock -name j10b_phy_tx_capture_clk \
  -source [get_pins u_clk_wiz/inst/clk_out1] \
  -edges {1 2 3} -edge_shift {1.750 1.750 1.750} [get_ports rgmii_txc]
set_output_delay -clock j10b_phy_tx_capture_clk -max 1.150 [get_ports {rgmii_txd[*] rgmii_tx_ctl}]
set_output_delay -clock j10b_phy_tx_capture_clk -min -0.900 [get_ports {rgmii_txd[*] rgmii_tx_ctl}]
set_output_delay -clock j10b_phy_tx_capture_clk -clock_fall -max 1.150 -add_delay [get_ports {rgmii_txd[*] rgmii_tx_ctl}]
set_output_delay -clock j10b_phy_tx_capture_clk -clock_fall -min -0.900 -add_delay [get_ports {rgmii_txd[*] rgmii_tx_ctl}]

# J10A has independent bank-65 placement and 900 ps RX / 250 ps TXC delay.
create_clock -name j10a_rgmii_rx_clk -period 8.000 [get_ports rgmii1_rxc]
create_clock -name j10a_rgmii_rx_virtual -period 8.000
set_input_delay -clock j10a_rgmii_rx_virtual -max -1.000 [get_ports {rgmii1_rxd[*] rgmii1_rx_ctl}]
set_input_delay -clock j10a_rgmii_rx_virtual -min -2.000 [get_ports {rgmii1_rxd[*] rgmii1_rx_ctl}]
set_input_delay -clock j10a_rgmii_rx_virtual -clock_fall -max -1.000 -add_delay [get_ports {rgmii1_rxd[*] rgmii1_rx_ctl}]
set_input_delay -clock j10a_rgmii_rx_virtual -clock_fall -min -2.000 -add_delay [get_ports {rgmii1_rxd[*] rgmii1_rx_ctl}]
set_false_path -rise_from [get_clocks j10a_rgmii_rx_virtual] -fall_to [get_clocks j10a_rgmii_rx_clk] -setup
set_false_path -fall_from [get_clocks j10a_rgmii_rx_virtual] -rise_to [get_clocks j10a_rgmii_rx_clk] -setup
set_false_path -rise_from [get_clocks j10a_rgmii_rx_virtual] -rise_to [get_clocks j10a_rgmii_rx_clk] -hold
set_false_path -fall_from [get_clocks j10a_rgmii_rx_virtual] -fall_to [get_clocks j10a_rgmii_rx_clk] -hold
set_multicycle_path -from [get_clocks j10a_rgmii_rx_virtual] -to [get_clocks j10a_rgmii_rx_clk] -setup 0
set_multicycle_path -from [get_clocks j10a_rgmii_rx_virtual] -to [get_clocks j10a_rgmii_rx_clk] -hold -1
create_generated_clock -name j10a_phy_tx_capture_clk \
  -source [get_pins u_clk_wiz/inst/clk_out1] \
  -edges {1 2 3} -edge_shift {1.750 1.750 1.750} [get_ports rgmii1_txc]
set_output_delay -clock j10a_phy_tx_capture_clk -max 1.150 [get_ports {rgmii1_txd[*] rgmii1_tx_ctl}]
set_output_delay -clock j10a_phy_tx_capture_clk -min -0.900 [get_ports {rgmii1_txd[*] rgmii1_tx_ctl}]
set_output_delay -clock j10a_phy_tx_capture_clk -clock_fall -max 1.150 -add_delay [get_ports {rgmii1_txd[*] rgmii1_tx_ctl}]
set_output_delay -clock j10a_phy_tx_capture_clk -clock_fall -min -0.900 -add_delay [get_ports {rgmii1_txd[*] rgmii1_tx_ctl}]
