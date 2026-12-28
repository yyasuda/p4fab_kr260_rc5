`timescale 1ps/1ps
module stage1g4_hw_top (
  input wire som240_1_connector_hpa_clk0p_clk,
  output wire [3:0] rgmii_txd, output wire rgmii_tx_ctl, output wire rgmii_txc,
  input wire [3:0] rgmii_rxd, input wire rgmii_rx_ctl, input wire rgmii_rxc,
  output wire phy_reset_n, output wire phy_mdc, inout wire phy_mdio,
  output wire [3:0] rgmii1_txd, output wire rgmii1_tx_ctl, output wire rgmii1_txc,
  input wire [3:0] rgmii1_rxd, input wire rgmii1_rx_ctl, input wire rgmii1_rxc,
  output wire phy1_reset_n, output wire phy1_mdc, inout wire phy1_mdio
);
  wire gtx_clk, refclk, clocks_locked;
  reg [7:0] reset_count = 0; reg resetn = 0;
  stage1g4_clk_wiz u_clk_wiz (.clk_in1(som240_1_connector_hpa_clk0p_clk),
    .clk_out1(gtx_clk), .clk_out2(refclk), .locked(clocks_locked));
  always @(posedge gtx_clk or negedge clocks_locked) begin
    if (!clocks_locked) begin reset_count <= 0; resetn <= 0; end
    else if (!resetn) begin reset_count <= reset_count + 1'b1; if (&reset_count) resetn <= 1; end
  end
  wire [63:0] global_time_binary, global_time_gray;
  p4fab_global_timebase u_global_timebase (
    .clk(gtx_clk), .aresetn(resetn),
    .time_binary(global_time_binary), .time_gray(global_time_gray));
  wire [7:0] gem2_gmii_txd;
  wire gem2_gmii_tx_en, gem2_gmii_tx_er;
  wire [7:0] gem2_gmii_rxd;
  wire gem2_gmii_rx_dv, gem2_gmii_rx_er, gem2_gmii_crs, gem2_gmii_col;
  wire control_clk_100m, control_aresetn;
  wire [31:0] vnp4_axi_awaddr, vnp4_axi_araddr;
  wire vnp4_axi_awvalid, vnp4_axi_awready;
  wire [31:0] vnp4_axi_wdata, vnp4_axi_rdata;
  wire [3:0] vnp4_axi_wstrb;
  wire vnp4_axi_wvalid, vnp4_axi_wready;
  wire [1:0] vnp4_axi_bresp, vnp4_axi_rresp;
  wire vnp4_axi_bvalid, vnp4_axi_bready;
  wire vnp4_axi_arvalid, vnp4_axi_arready;
  wire vnp4_axi_rvalid, vnp4_axi_rready;
  wire [31:0] stats_axi_awaddr, stats_axi_araddr;
  wire stats_axi_awvalid, stats_axi_awready;
  wire [31:0] stats_axi_wdata, stats_axi_rdata;
  wire [3:0] stats_axi_wstrb;
  wire stats_axi_wvalid, stats_axi_wready;
  wire [1:0] stats_axi_bresp, stats_axi_rresp;
  wire stats_axi_bvalid, stats_axi_bready;
  wire stats_axi_arvalid, stats_axi_arready;
  wire stats_axi_rvalid, stats_axi_rready;
  stage1g4_ps_usb_gem2_nomdio_wrapper u_ps_base (
    .M_AXI_VNP4_awaddr(vnp4_axi_awaddr),
    .M_AXI_VNP4_awvalid(vnp4_axi_awvalid),
    .M_AXI_VNP4_awready(vnp4_axi_awready),
    .M_AXI_VNP4_wdata(vnp4_axi_wdata),
    .M_AXI_VNP4_wstrb(vnp4_axi_wstrb),
    .M_AXI_VNP4_wvalid(vnp4_axi_wvalid),
    .M_AXI_VNP4_wready(vnp4_axi_wready),
    .M_AXI_VNP4_bresp(vnp4_axi_bresp),
    .M_AXI_VNP4_bvalid(vnp4_axi_bvalid),
    .M_AXI_VNP4_bready(vnp4_axi_bready),
    .M_AXI_VNP4_araddr(vnp4_axi_araddr),
    .M_AXI_VNP4_arvalid(vnp4_axi_arvalid),
    .M_AXI_VNP4_arready(vnp4_axi_arready),
    .M_AXI_VNP4_rdata(vnp4_axi_rdata),
    .M_AXI_VNP4_rresp(vnp4_axi_rresp),
    .M_AXI_VNP4_rvalid(vnp4_axi_rvalid),
    .M_AXI_VNP4_rready(vnp4_axi_rready),
    .M_AXI_STATS_awaddr(stats_axi_awaddr),
    .M_AXI_STATS_awvalid(stats_axi_awvalid),
    .M_AXI_STATS_awready(stats_axi_awready),
    .M_AXI_STATS_wdata(stats_axi_wdata),
    .M_AXI_STATS_wstrb(stats_axi_wstrb),
    .M_AXI_STATS_wvalid(stats_axi_wvalid),
    .M_AXI_STATS_wready(stats_axi_wready),
    .M_AXI_STATS_bresp(stats_axi_bresp),
    .M_AXI_STATS_bvalid(stats_axi_bvalid),
    .M_AXI_STATS_bready(stats_axi_bready),
    .M_AXI_STATS_araddr(stats_axi_araddr),
    .M_AXI_STATS_arvalid(stats_axi_arvalid),
    .M_AXI_STATS_arready(stats_axi_arready),
    .M_AXI_STATS_rdata(stats_axi_rdata),
    .M_AXI_STATS_rresp(stats_axi_rresp),
    .M_AXI_STATS_rvalid(stats_axi_rvalid),
    .M_AXI_STATS_rready(stats_axi_rready),
    .control_clk_100m(control_clk_100m),
    .control_aresetn(control_aresetn),
    .gem2_gmii_clk_125m(gtx_clk),
    .gem2_gmii_async_resetn(resetn),
    .gem2_gmii_rxd(gem2_gmii_rxd),
    .gem2_gmii_rx_dv(gem2_gmii_rx_dv),
    .gem2_gmii_rx_er(gem2_gmii_rx_er),
    .gem2_gmii_crs(gem2_gmii_crs),
    .gem2_gmii_col(gem2_gmii_col),
    .gem2_gmii_txd(gem2_gmii_txd),
    .gem2_gmii_tx_en(gem2_gmii_tx_en),
    .gem2_gmii_tx_er(gem2_gmii_tx_er));

  // Statistics AXI protocol state follows the PS/control reset, with
  // asynchronous assertion and gtx_clk-synchronous deassertion.  Packet
  // measurement state continues to use the independent datapath resetn.
  wire stats_axi_aresetn;
  p4fab_reset_sync u_stats_axi_reset_sync (
    .clk(gtx_clk), .async_aresetn(control_aresetn),
    .sync_aresetn(stats_axi_aresetn));

  // 04d-6 CPU ingress.  GEM2 TX, front-end, store and packet fabric all use
  // the exact same gtx_clk/resetn domain; no CPU ingress CDC is required.
  wire [7:0] cpu_rx_byte;
  wire cpu_rx_byte_valid, cpu_rx_byte_last, cpu_rx_byte_user;
  wire [31:0] cpu_rx_data;
  wire [3:0] cpu_rx_keep;
  wire cpu_rx_valid, cpu_rx_ready, cpu_rx_last;
  wire [15:0] cpu_rx_packet_length;
  wire [63:0] cpu_rx_ingress_timestamp;
  wire [31:0] cpu_fe_accepted_frames, cpu_fe_dropped_bad_preamble;
  wire [31:0] cpu_fe_dropped_runt, cpu_fe_tx_er_frames;
  wire [31:0] cpu_store_rx_frames, cpu_store_rx_bytes;
  wire [31:0] cpu_store_accepted_frames, cpu_store_busy_drop_frames;
  wire [31:0] cpu_store_overflow_drop_frames, cpu_store_bad_frames;
  wire [31:0] cpu_store_current_level_bytes, cpu_store_max_level_bytes;
  wire [1:0] cpu_store_committed_frames, cpu_store_free_banks;
  wire [5:0] cpu_store_bank_states;

  (* keep_hierarchy = "yes" *)
  p4fab_gem2_gmii_rx_frontend u_cpu_rx_frontend (
    .gmii_tx_clk(gtx_clk), .aresetn(resetn),
    .gmii_txd(gem2_gmii_txd), .gmii_tx_en(gem2_gmii_tx_en),
    .gmii_tx_er(gem2_gmii_tx_er),
    .rx_tdata(cpu_rx_byte), .rx_tvalid(cpu_rx_byte_valid),
    .rx_tlast(cpu_rx_byte_last), .rx_tuser(cpu_rx_byte_user),
    .accepted_frames(cpu_fe_accepted_frames),
    .dropped_bad_preamble(cpu_fe_dropped_bad_preamble),
    .dropped_runt(cpu_fe_dropped_runt), .tx_er_frames(cpu_fe_tx_er_frames));

  (* keep_hierarchy = "yes" *)
  p4fab_rx_frame_store_8to32 u_cpu_rx_frame_store (
    .clk(gtx_clk), .aresetn(resetn),
    .rx_tdata(cpu_rx_byte), .rx_tvalid(cpu_rx_byte_valid),
    .rx_tlast(cpu_rx_byte_last), .rx_tuser(cpu_rx_byte_user),
    .rx_ingress_timestamp(global_time_binary),
    .m_axis_tdata(cpu_rx_data), .m_axis_tkeep(cpu_rx_keep),
    .m_axis_tvalid(cpu_rx_valid), .m_axis_tready(cpu_rx_ready),
    .m_axis_tlast(cpu_rx_last), .m_axis_packet_length(cpu_rx_packet_length),
    .m_axis_ingress_timestamp(cpu_rx_ingress_timestamp),
    .rx_frames(cpu_store_rx_frames), .rx_bytes(cpu_store_rx_bytes),
    .rx_accepted_frames(cpu_store_accepted_frames),
    .rx_busy_drop_frames(cpu_store_busy_drop_frames),
    .rx_overflow_drop_frames(cpu_store_overflow_drop_frames),
    .rx_bad_frames(cpu_store_bad_frames),
    .current_level_bytes(cpu_store_current_level_bytes),
    .max_level_bytes(cpu_store_max_level_bytes),
    .committed_frames(cpu_store_committed_frames),
    .free_banks(cpu_store_free_banks), .bank_states(cpu_store_bank_states));

  wire [1:0] init_start, init_busy, init_done, init_error, link_1000_full;
  wire [2:0] init_error_code [0:1];
  wire [1:0] m_start, m_rnw, m_busy, m_done, m_error, m_i, m_o, m_oe;
  wire [4:0] m_phy [0:1], m_reg [0:1]; wire [15:0] m_wdata [0:1], m_rdata [0:1];
  wire unused_ready0, unused_ready1;

  (* keep_hierarchy="yes", dont_touch="yes" *) phy_reset_timer #(
    .RESET_LOW_CYCLES(125), .POST_RESET_GUARD_CYCLES(24375), .POWERUP_GUARD_CYCLES(25000000))
    u_phy0_reset_timer (.clk(gtx_clk), .reset(!resetn), .phy_reset_n(phy_reset_n),
      .init_start(init_start[0]), .ready(unused_ready0));
  (* keep_hierarchy="yes", dont_touch="yes" *) dp83867_init #(
    .PHY_ADDR(5'd2), .RGMIIDCTL_VALUE(16'h0067),
    .SOFT_RESET_WAIT_CYCLES(2500), .AN_POLL_LIMIT(160000))
    u_phy0_dp83867_init (.clk(gtx_clk), .reset(!resetn), .init_start(init_start[0]),
      .init_busy(init_busy[0]), .init_done(init_done[0]), .init_error(init_error[0]),
      .error_code(init_error_code[0]), .link_1000_full(link_1000_full[0]),
      .mdio_start(m_start[0]), .mdio_read_not_write(m_rnw[0]), .mdio_phy_addr(m_phy[0]),
      .mdio_reg_addr(m_reg[0]), .mdio_write_data(m_wdata[0]), .mdio_read_data(m_rdata[0]),
      .mdio_busy(m_busy[0]), .mdio_done(m_done[0]), .mdio_error(m_error[0]));
  (* keep_hierarchy="yes", dont_touch="yes" *) mdio_clause22_master #(.CLK_DIV(32))
    u_phy0_mdio_master (.clk(gtx_clk), .reset(!resetn), .start(m_start[0]),
      .read_not_write(m_rnw[0]), .phy_addr(m_phy[0]), .reg_addr(m_reg[0]),
      .write_data(m_wdata[0]), .read_data(m_rdata[0]), .busy(m_busy[0]),
      .done(m_done[0]), .error(m_error[0]), .mdc(phy_mdc), .mdio_i(m_i[0]),
      .mdio_o(m_o[0]), .mdio_oe(m_oe[0]));
  IOBUF u_phy0_mdio_iobuf (.I(m_o[0]), .O(m_i[0]), .T(!m_oe[0]), .IO(phy_mdio));

  (* keep_hierarchy="yes", dont_touch="yes" *) phy_reset_timer #(
    .RESET_LOW_CYCLES(125), .POST_RESET_GUARD_CYCLES(24375), .POWERUP_GUARD_CYCLES(25000000))
    u_phy1_reset_timer (.clk(gtx_clk), .reset(!resetn), .phy_reset_n(phy1_reset_n),
      .init_start(init_start[1]), .ready(unused_ready1));
  (* keep_hierarchy="yes", dont_touch="yes" *) dp83867_init #(
    .PHY_ADDR(5'd3), .RGMIIDCTL_VALUE(16'h0067),
    .SOFT_RESET_WAIT_CYCLES(2500), .AN_POLL_LIMIT(160000))
    u_phy1_dp83867_init (.clk(gtx_clk), .reset(!resetn), .init_start(init_start[1]),
      .init_busy(init_busy[1]), .init_done(init_done[1]), .init_error(init_error[1]),
      .error_code(init_error_code[1]), .link_1000_full(link_1000_full[1]),
      .mdio_start(m_start[1]), .mdio_read_not_write(m_rnw[1]), .mdio_phy_addr(m_phy[1]),
      .mdio_reg_addr(m_reg[1]), .mdio_write_data(m_wdata[1]), .mdio_read_data(m_rdata[1]),
      .mdio_busy(m_busy[1]), .mdio_done(m_done[1]), .mdio_error(m_error[1]));
  (* keep_hierarchy="yes", dont_touch="yes" *) mdio_clause22_master #(.CLK_DIV(32))
    u_phy1_mdio_master (.clk(gtx_clk), .reset(!resetn), .start(m_start[1]),
      .read_not_write(m_rnw[1]), .phy_addr(m_phy[1]), .reg_addr(m_reg[1]),
      .write_data(m_wdata[1]), .read_data(m_rdata[1]), .busy(m_busy[1]),
      .done(m_done[1]), .error(m_error[1]), .mdc(phy1_mdc), .mdio_i(m_i[1]),
      .mdio_o(m_o[1]), .mdio_oe(m_oe[1]));
  IOBUF u_phy1_mdio_iobuf (.I(m_o[1]), .O(m_i[1]), .T(!m_oe[1]), .IO(phy1_mdio));

  wire [7:0] rx_data [0:1], tx_data [0:1];
  wire [1:0] rx_valid, rx_last, rx_user, rx_clk, rx_rst;
  wire [1:0] tx_valid, tx_last, tx_user, tx_ready, tx_clk, tx_rst;
  wire [1:0] rx_stat_mcf, tx_lfc_req;
  wire [1:0] stat_rx_lfc_pkt, stat_rx_lfc_xon, stat_rx_lfc_xoff;
  wire [1:0] stat_tx_lfc_pkt, stat_tx_lfc_xon, stat_tx_lfc_xoff;
  wire [31:0] tx_stats [0:1]; wire [1:0] tx_stats_valid;
  wire [31:0] p4_rx_data [0:1]; wire [3:0] p4_rx_keep [0:1];
  wire [1:0] p4_rx_valid, p4_rx_ready, p4_rx_last;
  wire [15:0] p4_rx_packet_length [0:1];
  wire [63:0] p4_rx_ingress_timestamp [0:1];
  wire [31:0] p4_tx_data [0:1]; wire [3:0] p4_tx_keep [0:1];
  wire [1:0] p4_tx_valid, p4_tx_ready, p4_tx_last;
  wire [1:0] p4_rstn, rx_path_rstn, tx_path_rstn;
  wire [63:0] physical_rx_time [0:1];
  wire [31:0] rx_frames [0:1], rx_bytes [0:1], rx_accepted_frames [0:1];
  wire [31:0] rx_busy_drop_frames [0:1], rx_overflow_drop_frames [0:1], rx_bad_frames [0:1];
  wire [31:0] rx_current_level_bytes [0:1], rx_max_level_bytes [0:1];
  wire [1:0] rx_committed_frames [0:1], rx_free_banks [0:1];
  wire [5:0] rx_bank_states [0:1];
  wire [31:0] tx_input_frames [0:1], tx_completed_frames [0:1], tx_protocol_error_frames [0:1];
  wire [31:0] tx_current_level_bytes [0:1], tx_max_level_bytes [0:1];
  wire [1:0] tx_committed_frames [0:1], tx_free_banks [0:1];
  wire [5:0] tx_bank_states [0:1];
  wire [31:0] j10b_tx_debug, j10a_tx_debug;

  p4fab_verilog_ethernet_rgmii_wrapper u_port0_verilog_ethernet (
    .gtx_clk(gtx_clk), .refclk(refclk), .glbl_rstn(resetn), .tx_lfc_req(tx_lfc_req[0]),
    .rx_axis_mac_tdata(rx_data[0]), .rx_axis_mac_tvalid(rx_valid[0]), .rx_axis_mac_tlast(rx_last[0]),
    .rx_axis_mac_tuser(rx_user[0]), .rx_mac_aclk(rx_clk[0]), .rx_reset(rx_rst[0]),
    .tx_axis_mac_tdata(tx_data[0]), .tx_axis_mac_tvalid(tx_valid[0]), .tx_axis_mac_tlast(tx_last[0]),
    .tx_axis_mac_tuser(tx_user[0]), .tx_axis_mac_tready(tx_ready[0]), .tx_mac_aclk(tx_clk[0]),
    .tx_reset(tx_rst[0]), .stat_rx_mcf(rx_stat_mcf[0]),
    .stat_rx_lfc_pkt(stat_rx_lfc_pkt[0]), .stat_rx_lfc_xon(stat_rx_lfc_xon[0]),
    .stat_rx_lfc_xoff(stat_rx_lfc_xoff[0]), .stat_tx_lfc_pkt(stat_tx_lfc_pkt[0]),
    .stat_tx_lfc_xon(stat_tx_lfc_xon[0]), .stat_tx_lfc_xoff(stat_tx_lfc_xoff[0]),
    .debug_tx(j10b_tx_debug),
    .rgmii_txd(rgmii_txd), .rgmii_tx_ctl(rgmii_tx_ctl), .rgmii_txc(rgmii_txc),
    .rgmii_rxd(rgmii_rxd), .rgmii_rx_ctl(rgmii_rx_ctl), .rgmii_rxc(rgmii_rxc));
  assign tx_stats[0] = 32'b0;
  assign tx_stats_valid[0] = 1'b0;
  p4fab_verilog_ethernet_rgmii_wrapper #(
    .RX_IDELAY_PS(900), .TXC_ODELAY_PS(250),
    .PAUSE_SOURCE_MAC(48'h020000000002)
  ) u_port1_verilog_ethernet (
    .gtx_clk(gtx_clk), .refclk(refclk), .glbl_rstn(resetn), .tx_lfc_req(tx_lfc_req[1]),
    .rx_axis_mac_tdata(rx_data[1]), .rx_axis_mac_tvalid(rx_valid[1]), .rx_axis_mac_tlast(rx_last[1]),
    .rx_axis_mac_tuser(rx_user[1]), .rx_mac_aclk(rx_clk[1]), .rx_reset(rx_rst[1]),
    .tx_axis_mac_tdata(tx_data[1]), .tx_axis_mac_tvalid(tx_valid[1]), .tx_axis_mac_tlast(tx_last[1]),
    .tx_axis_mac_tuser(tx_user[1]), .tx_axis_mac_tready(tx_ready[1]), .tx_mac_aclk(tx_clk[1]),
    .tx_reset(tx_rst[1]), .stat_rx_mcf(rx_stat_mcf[1]),
    .stat_rx_lfc_pkt(stat_rx_lfc_pkt[1]), .stat_rx_lfc_xon(stat_rx_lfc_xon[1]),
    .stat_rx_lfc_xoff(stat_rx_lfc_xoff[1]), .stat_tx_lfc_pkt(stat_tx_lfc_pkt[1]),
    .stat_tx_lfc_xon(stat_tx_lfc_xon[1]), .stat_tx_lfc_xoff(stat_tx_lfc_xoff[1]),
    .debug_tx(j10a_tx_debug),
    .rgmii_txd(rgmii1_txd), .rgmii_tx_ctl(rgmii1_tx_ctl), .rgmii_txc(rgmii1_txc),
    .rgmii_rxd(rgmii1_rxd), .rgmii_rx_ctl(rgmii1_rx_ctl), .rgmii_rxc(rgmii1_rxc));
  assign tx_stats[1] = 32'b0;
  assign tx_stats_valid[1] = 1'b0;

  p4fab_gray_time_cdc u_port0_time_cdc (
    .dst_clk(rx_clk[0]), .dst_aresetn(rx_path_rstn[0]),
    .src_time_gray(global_time_gray), .dst_time_binary(physical_rx_time[0]));
  p4fab_gray_time_cdc u_port1_time_cdc (
    .dst_clk(rx_clk[1]), .dst_aresetn(rx_path_rstn[1]),
    .src_time_gray(global_time_gray), .dst_time_binary(physical_rx_time[1]));

  (* keep_hierarchy = "yes" *)
  p4fab_temac_endpoint_width_store #(
    .CLOCK_CONVERTER_ID(0), .USE_UNIFIED_RX_32(1)
  ) u_port0_endpoint (
    .global_aresetn(resetn), .p4fab_clk(gtx_clk), .rx_mac_aclk(rx_clk[0]), .rx_reset(rx_rst[0]), .tx_reset(tx_rst[0]),
    .rx_axis_mac_tdata(rx_data[0]), .rx_axis_mac_tvalid(rx_valid[0]), .rx_axis_mac_tlast(rx_last[0]), .rx_axis_mac_tuser(rx_user[0]), .rx_stat_mcf(rx_stat_mcf[0]),
    .rx_ingress_timestamp(physical_rx_time[0]),
    .p4fab_rx_tdata(p4_rx_data[0]), .p4fab_rx_tkeep(p4_rx_keep[0]), .p4fab_rx_tvalid(p4_rx_valid[0]), .p4fab_rx_tready(p4_rx_ready[0]), .p4fab_rx_tlast(p4_rx_last[0]),
    .p4fab_rx_tuser_packet_length(p4_rx_packet_length[0]),
    .p4fab_rx_tuser_ingress_timestamp(p4_rx_ingress_timestamp[0]),
    .p4fab_tx_tdata(p4_tx_data[0]), .p4fab_tx_tkeep(p4_tx_keep[0]), .p4fab_tx_tvalid(p4_tx_valid[0]), .p4fab_tx_tready(p4_tx_ready[0]), .p4fab_tx_tlast(p4_tx_last[0]),
    .tx_axis_mac_tdata(tx_data[0]), .tx_axis_mac_tvalid(tx_valid[0]), .tx_axis_mac_tready(tx_ready[0]), .tx_axis_mac_tlast(tx_last[0]), .tx_axis_mac_tuser(tx_user[0]), .tx_lfc_req(tx_lfc_req[0]),
    .p4fab_aresetn(p4_rstn[0]), .rx_path_aresetn(rx_path_rstn[0]), .tx_path_aresetn(tx_path_rstn[0]),
    .rx_frames(rx_frames[0]), .rx_bytes(rx_bytes[0]), .rx_accepted_frames(rx_accepted_frames[0]),
    .rx_busy_drop_frames(rx_busy_drop_frames[0]), .rx_overflow_drop_frames(rx_overflow_drop_frames[0]),
    .rx_bad_frames(rx_bad_frames[0]), .rx_current_level_bytes(rx_current_level_bytes[0]),
    .rx_max_level_bytes(rx_max_level_bytes[0]), .rx_committed_frames(rx_committed_frames[0]),
    .rx_free_banks(rx_free_banks[0]), .rx_bank_states(rx_bank_states[0]),
    .tx_input_frames(tx_input_frames[0]), .tx_completed_frames(tx_completed_frames[0]),
    .tx_protocol_error_frames(tx_protocol_error_frames[0]),
    .tx_current_level_bytes(tx_current_level_bytes[0]), .tx_max_level_bytes(tx_max_level_bytes[0]),
    .tx_committed_frames(tx_committed_frames[0]), .tx_free_banks(tx_free_banks[0]),
    .tx_bank_states(tx_bank_states[0]));
  (* keep_hierarchy = "yes" *)
  p4fab_temac_endpoint_width_store #(
    .CLOCK_CONVERTER_ID(1), .USE_UNIFIED_RX_32(1)
  ) u_port1_endpoint (
    .global_aresetn(resetn), .p4fab_clk(gtx_clk), .rx_mac_aclk(rx_clk[1]), .rx_reset(rx_rst[1]), .tx_reset(tx_rst[1]),
    .rx_axis_mac_tdata(rx_data[1]), .rx_axis_mac_tvalid(rx_valid[1]), .rx_axis_mac_tlast(rx_last[1]), .rx_axis_mac_tuser(rx_user[1]), .rx_stat_mcf(rx_stat_mcf[1]),
    .rx_ingress_timestamp(physical_rx_time[1]),
    .p4fab_rx_tdata(p4_rx_data[1]), .p4fab_rx_tkeep(p4_rx_keep[1]), .p4fab_rx_tvalid(p4_rx_valid[1]), .p4fab_rx_tready(p4_rx_ready[1]), .p4fab_rx_tlast(p4_rx_last[1]),
    .p4fab_rx_tuser_packet_length(p4_rx_packet_length[1]),
    .p4fab_rx_tuser_ingress_timestamp(p4_rx_ingress_timestamp[1]),
    .p4fab_tx_tdata(p4_tx_data[1]), .p4fab_tx_tkeep(p4_tx_keep[1]), .p4fab_tx_tvalid(p4_tx_valid[1]), .p4fab_tx_tready(p4_tx_ready[1]), .p4fab_tx_tlast(p4_tx_last[1]),
    .tx_axis_mac_tdata(tx_data[1]), .tx_axis_mac_tvalid(tx_valid[1]), .tx_axis_mac_tready(tx_ready[1]), .tx_axis_mac_tlast(tx_last[1]), .tx_axis_mac_tuser(tx_user[1]), .tx_lfc_req(tx_lfc_req[1]),
    .p4fab_aresetn(p4_rstn[1]), .rx_path_aresetn(rx_path_rstn[1]), .tx_path_aresetn(tx_path_rstn[1]),
    .rx_frames(rx_frames[1]), .rx_bytes(rx_bytes[1]), .rx_accepted_frames(rx_accepted_frames[1]),
    .rx_busy_drop_frames(rx_busy_drop_frames[1]), .rx_overflow_drop_frames(rx_overflow_drop_frames[1]),
    .rx_bad_frames(rx_bad_frames[1]), .rx_current_level_bytes(rx_current_level_bytes[1]),
    .rx_max_level_bytes(rx_max_level_bytes[1]), .rx_committed_frames(rx_committed_frames[1]),
    .rx_free_banks(rx_free_banks[1]), .rx_bank_states(rx_bank_states[1]),
    .tx_input_frames(tx_input_frames[1]), .tx_completed_frames(tx_completed_frames[1]),
    .tx_protocol_error_frames(tx_protocol_error_frames[1]),
    .tx_current_level_bytes(tx_current_level_bytes[1]), .tx_max_level_bytes(tx_max_level_bytes[1]),
    .tx_committed_frames(tx_committed_frames[1]), .tx_free_banks(tx_free_banks[1]),
    .tx_bank_states(tx_bank_states[1]));

  // RC2: physical slot 0 is J10B (fabric ID 0), physical slot 1 is J10A
  // (fabric ID 1). SI2/MI2 remain the CPU statistics/endpoint slot, while
  // the CPU fabric ID carried in packet metadata is 7.
  wire [2:0] fabric_s_ready;
  wire [2:0] fabric_m_valid, fabric_m_ready, fabric_m_last;
  wire [95:0] fabric_m_data;
  wire [11:0] fabric_m_keep;
  wire [5:0] fabric_m_user;
  wire [8:0] fabric_m_dest;
  wire fabric_reserved_destination_error;

  assign p4_rx_ready = fabric_s_ready[1:0];
  assign cpu_rx_ready = fabric_s_ready[2];
  wire [7:0] cpu_tx_byte;
  wire cpu_tx_byte_valid, cpu_tx_byte_ready, cpu_tx_byte_last;
  wire cpu_tx_store_ready;
  wire [31:0] cpu_tx_input_frames, cpu_tx_completed_frames;
  wire [31:0] cpu_tx_protocol_error_frames, cpu_tx_current_level_bytes;
  wire [31:0] cpu_tx_max_level_bytes;
  wire [1:0] cpu_tx_committed_frames, cpu_tx_free_banks;
  wire [5:0] cpu_tx_bank_states;

  assign fabric_m_ready = {cpu_tx_store_ready, p4_tx_ready[1], p4_tx_ready[0]};
  assign p4_tx_valid[0] = fabric_m_valid[0];
  assign p4_tx_data[0]  = fabric_m_data[31:0];
  assign p4_tx_keep[0]  = fabric_m_keep[3:0];
  assign p4_tx_last[0]  = fabric_m_last[0];
  assign p4_tx_valid[1] = fabric_m_valid[1];
  assign p4_tx_data[1]  = fabric_m_data[63:32];
  assign p4_tx_keep[1]  = fabric_m_keep[7:4];
  assign p4_tx_last[1]  = fabric_m_last[1];

`ifdef P4FAB_J10B_TX_ILA
  // 05e-3d-8 diagnostic-only ILA.  All probes are passive and synchronous to
  // the existing 125 MHz gtx_clk datapath.
  wire [38:0] ila_j10b_tx_store_in = {
    p4_tx_data[0], p4_tx_keep[0], p4_tx_valid[0], p4_tx_ready[0], p4_tx_last[0]
  };
  wire [11:0] ila_j10b_tx_store_out = {
    tx_data[0], tx_valid[0], tx_ready[0], tx_last[0], tx_rst[0]
  };
  ila_05e3d8_j10b_tx u_ila_05e3d8_j10b_tx (
    .clk(gtx_clk),
    .probe0(ila_j10b_tx_store_in),
    .probe1(ila_j10b_tx_store_out),
    .probe2(j10b_tx_debug)
  );
`endif

  (* keep_hierarchy = "yes" *)
  p4fab_tx_frame_store_32to8 u_cpu_tx_frame_store (
    .clk(gtx_clk), .aresetn(resetn),
    .s_axis_tdata(fabric_m_data[95:64]),
    .s_axis_tkeep(fabric_m_keep[11:8]),
    .s_axis_tvalid(fabric_m_valid[2]),
    .s_axis_tready(cpu_tx_store_ready),
    .s_axis_tlast(fabric_m_last[2]),
    .tx_tdata(cpu_tx_byte), .tx_tvalid(cpu_tx_byte_valid),
    .tx_tready(cpu_tx_byte_ready), .tx_tlast(cpu_tx_byte_last),
    .tx_input_frames(cpu_tx_input_frames),
    .tx_completed_frames(cpu_tx_completed_frames),
    .tx_protocol_error_frames(cpu_tx_protocol_error_frames),
    .current_level_bytes(cpu_tx_current_level_bytes),
    .max_level_bytes(cpu_tx_max_level_bytes),
    .committed_frames(cpu_tx_committed_frames),
    .free_banks(cpu_tx_free_banks), .bank_states(cpu_tx_bank_states));

  (* keep_hierarchy = "yes" *)
  p4fab_gem2_gmii_rx_backend u_cpu_tx_backend (
    .clk(gtx_clk), .aresetn(resetn),
    .tx_tdata(cpu_tx_byte), .tx_tvalid(cpu_tx_byte_valid),
    .tx_tready(cpu_tx_byte_ready), .tx_tlast(cpu_tx_byte_last),
    .gmii_rxd(gem2_gmii_rxd), .gmii_rx_dv(gem2_gmii_rx_dv),
    .gmii_rx_er(gem2_gmii_rx_er), .gmii_crs(gem2_gmii_crs),
    .gmii_col(gem2_gmii_col));

  p4fab_packet_fabric_3port u_packet_fabric (
    .aclk(gtx_clk), .aresetn(resetn),
    .s_axi_aclk(control_clk_100m), .s_axi_aresetn(control_aresetn),
    .s_axi_awaddr(vnp4_axi_awaddr[12:0]), .s_axi_awvalid(vnp4_axi_awvalid),
    .s_axi_awready(vnp4_axi_awready), .s_axi_wdata(vnp4_axi_wdata),
    .s_axi_wstrb(vnp4_axi_wstrb), .s_axi_wvalid(vnp4_axi_wvalid),
    .s_axi_wready(vnp4_axi_wready), .s_axi_bresp(vnp4_axi_bresp),
    .s_axi_bvalid(vnp4_axi_bvalid), .s_axi_bready(vnp4_axi_bready),
    .s_axi_araddr(vnp4_axi_araddr[12:0]), .s_axi_arvalid(vnp4_axi_arvalid),
    .s_axi_arready(vnp4_axi_arready), .s_axi_rdata(vnp4_axi_rdata),
    .s_axi_rresp(vnp4_axi_rresp), .s_axi_rvalid(vnp4_axi_rvalid),
    .s_axi_rready(vnp4_axi_rready),
    .s_axis_tvalid({cpu_rx_valid, p4_rx_valid[1], p4_rx_valid[0]}),
    .s_axis_tready(fabric_s_ready),
    .s_axis_tdata({cpu_rx_data, p4_rx_data[1], p4_rx_data[0]}),
    .s_axis_tkeep({cpu_rx_keep, p4_rx_keep[1], p4_rx_keep[0]}),
    .s_axis_tlast({cpu_rx_last, p4_rx_last[1], p4_rx_last[0]}),
    .s_axis_tuser({{3'd7, cpu_rx_ingress_timestamp, cpu_rx_packet_length},
                  {3'd1, p4_rx_ingress_timestamp[1], p4_rx_packet_length[1]},
                  {3'd0, p4_rx_ingress_timestamp[0], p4_rx_packet_length[0]}}),
    .m_axis_tvalid(fabric_m_valid), .m_axis_tready(fabric_m_ready),
    .m_axis_tdata(fabric_m_data), .m_axis_tkeep(fabric_m_keep),
    .m_axis_tlast(fabric_m_last),
    .m_axis_tuser_ingress_port(fabric_m_user),
    .m_axis_tdest_egress_port(fabric_m_dest),
    .reserved_destination_error(fabric_reserved_destination_error),
    .stats_axi_aresetn(stats_axi_aresetn),
    .stats_axi_awaddr(stats_axi_awaddr[11:0]),
    .stats_axi_awvalid(stats_axi_awvalid),
    .stats_axi_awready(stats_axi_awready),
    .stats_axi_wdata(stats_axi_wdata),
    .stats_axi_wstrb(stats_axi_wstrb),
    .stats_axi_wvalid(stats_axi_wvalid),
    .stats_axi_wready(stats_axi_wready),
    .stats_axi_bresp(stats_axi_bresp),
    .stats_axi_bvalid(stats_axi_bvalid),
    .stats_axi_bready(stats_axi_bready),
    .stats_axi_araddr(stats_axi_araddr[11:0]),
    .stats_axi_arvalid(stats_axi_arvalid),
    .stats_axi_arready(stats_axi_arready),
    .stats_axi_rdata(stats_axi_rdata),
    .stats_axi_rresp(stats_axi_rresp),
    .stats_axi_rvalid(stats_axi_rvalid),
    .stats_axi_rready(stats_axi_rready));

endmodule
