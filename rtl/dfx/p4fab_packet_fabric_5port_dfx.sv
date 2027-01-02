`timescale 1ns/1ps
module p4fab_packet_fabric_5port_dfx #(
  parameter integer DFX_ADDR_WIDTH = 13,
  parameter integer VNP4_ADDR_WIDTH = 13
) (
  input  logic        aclk,
  input  logic        aresetn,
  input  logic        s_axi_aclk,
  input  logic        s_axi_aresetn,
  input  logic [DFX_ADDR_WIDTH-1:0] s_axi_awaddr,
  input  logic        s_axi_awvalid,
  output logic        s_axi_awready,
  input  logic [31:0] s_axi_wdata,
  input  logic [3:0]  s_axi_wstrb,
  input  logic        s_axi_wvalid,
  output logic        s_axi_wready,
  output logic [1:0]  s_axi_bresp,
  output logic        s_axi_bvalid,
  input  logic        s_axi_bready,
  input  logic [DFX_ADDR_WIDTH-1:0] s_axi_araddr,
  input  logic        s_axi_arvalid,
  output logic        s_axi_arready,
  output logic [31:0] s_axi_rdata,
  output logic [1:0]  s_axi_rresp,
  output logic        s_axi_rvalid,
  input  logic        s_axi_rready,
  input  logic [4:0]  s_axis_tvalid,
  output logic [4:0]  s_axis_tready,
  input  logic [159:0] s_axis_tdata,
  input  logic [19:0] s_axis_tkeep,
  input  logic [4:0]  s_axis_tlast,
  input  logic [414:0] s_axis_tuser,
  input  logic        gem1_traffic_enable,
  input  logic        gem0_traffic_enable,
  output logic [4:0]  m_axis_tvalid,
  input  logic [4:0]  m_axis_tready,
  output logic [159:0] m_axis_tdata,
  output logic [19:0] m_axis_tkeep,
  output logic [4:0]  m_axis_tlast,
  output logic [9:0]  m_axis_tuser_ingress_port,
  output logic [14:0]  m_axis_tdest_egress_port,
  output logic        reserved_destination_error,
  input  logic        stats_axi_aresetn,
  input  logic [11:0] stats_axi_awaddr,
  input  logic        stats_axi_awvalid,
  output logic        stats_axi_awready,
  input  logic [31:0] stats_axi_wdata,
  input  logic [3:0]  stats_axi_wstrb,
  input  logic        stats_axi_wvalid,
  output logic        stats_axi_wready,
  output logic [1:0]  stats_axi_bresp,
  output logic        stats_axi_bvalid,
  input  logic        stats_axi_bready,
  input  logic [11:0] stats_axi_araddr,
  input  logic        stats_axi_arvalid,
  output logic        stats_axi_arready,
  output logic [31:0] stats_axi_rdata,
  output logic [1:0]  stats_axi_rresp,
  output logic        stats_axi_rvalid,
  input  logic        stats_axi_rready
);
  logic mux_valid, mux_ready, mux_last;
  logic [31:0] mux_data;
  logic [3:0] mux_keep;
  logic [82:0] mux_user;
  logic ia_valid, ia_ready, ia_last;
  logic [31:0] ia_data;
  logic [3:0] ia_keep;
  logic [97:0] metadata_in, metadata_out;
  logic metadata_in_valid, metadata_out_valid;
  logic core_valid, core_ready, core_last;
  logic [31:0] core_data;
  logic [3:0] core_keep;
  logic out_valid, out_ready, out_last;
  logic [31:0] out_data;
  logic [3:0] out_keep;
  logic [8:0] out_mask;
  logic invalid_egress_pulse, p4_drop_pulse;
  logic [4:0] raw_m_axis_tvalid, raw_m_axis_tready, raw_m_axis_tlast;
  logic [159:0] raw_m_axis_tdata;
  logic [19:0] raw_m_axis_tkeep;
  logic [9:0] raw_m_axis_tuser_ingress_port;
  logic [14:0] raw_m_axis_tdest_egress_port;
  logic gem1_drop_frame_pulse, gem0_drop_frame_pulse;
  logic snapshot_pulse, clear_pulse, restart_pulse;
  logic [79:0] ingress_packet_length;
  logic [319:0] live_ingress_packets, live_ingress_bytes;
  logic [319:0] live_egress_packets, live_egress_bytes;
  logic [63:0] live_p4_drop_packets;
  logic [319:0] shadow_ingress_packets, shadow_ingress_bytes;
  logic [319:0] shadow_egress_packets, shadow_egress_bytes;
  logic [63:0] shadow_p4_drop_packets;

  assign reserved_destination_error = invalid_egress_pulse;
  assign ingress_packet_length = {
    s_axis_tuser[4*83 +: 16],
    s_axis_tuser[3*83 +: 16],
    s_axis_tuser[2*83 +: 16],
    s_axis_tuser[1*83 +: 16],
    s_axis_tuser[0*83 +: 16]
  };

  p4fab_axis_mux_5to1 mux_inst (
    .aclk(aclk),.aresetn(aresetn),
    .s_axis_tvalid(s_axis_tvalid),.s_axis_tready(s_axis_tready),
    .s_axis_tdata(s_axis_tdata),.s_axis_tkeep(s_axis_tkeep),
    .s_axis_tlast(s_axis_tlast),.s_axis_tuser(s_axis_tuser),
    .m_axis_tvalid(mux_valid),.m_axis_tready(mux_ready),
    .m_axis_tdata(mux_data),.m_axis_tkeep(mux_keep),
    .m_axis_tlast(mux_last),.m_axis_tuser(mux_user),
    .s_req_suppress(5'b00000),.s_decode_err());

  p4fab_vnp4_input_adapter_5port input_adapter_inst (
    .aclk(aclk), .aresetn(aresetn),
    .s_axis_tvalid(mux_valid),.s_axis_tready(mux_ready),
    .s_axis_tdata(mux_data),.s_axis_tkeep(mux_keep),.s_axis_tlast(mux_last),
    .s_axis_tuser(mux_user),
    .m_axis_tvalid(ia_valid),.m_axis_tready(ia_ready),
    .m_axis_tdata(ia_data),.m_axis_tkeep(ia_keep),.m_axis_tlast(ia_last),
    .user_metadata_out(metadata_in),
    .user_metadata_out_valid(metadata_in_valid));

  (* keep_hierarchy = "yes" *) p4fab_vnp4_dfx_rm #(
    .DFX_ADDR_WIDTH(DFX_ADDR_WIDTH),
    .VNP4_ADDR_WIDTH(VNP4_ADDR_WIDTH)
  ) u_vnp4_rp (
    .stream_clk(aclk), .stream_resetn(aresetn),
    .cam_clk(aclk), .cam_resetn(aresetn),
    .axil_clk(s_axi_aclk), .axil_resetn(s_axi_aresetn),
    .axil_awaddr(s_axi_awaddr), .axil_awvalid(s_axi_awvalid),
    .axil_awready(s_axi_awready), .axil_wdata(s_axi_wdata),
    .axil_wstrb(s_axi_wstrb), .axil_wvalid(s_axi_wvalid),
    .axil_wready(s_axi_wready), .axil_bresp(s_axi_bresp),
    .axil_bvalid(s_axi_bvalid), .axil_bready(s_axi_bready),
    .axil_araddr(s_axi_araddr), .axil_arvalid(s_axi_arvalid),
    .axil_arready(s_axi_arready), .axil_rdata(s_axi_rdata),
    .axil_rresp(s_axi_rresp), .axil_rvalid(s_axi_rvalid),
    .axil_rready(s_axi_rready),
    .metadata_in(metadata_in),
    .metadata_in_valid(metadata_in_valid),
    .metadata_out(metadata_out),
    .metadata_out_valid(metadata_out_valid),
    .s_axis_tdata(ia_data), .s_axis_tkeep(ia_keep),
    .s_axis_tlast(ia_last), .s_axis_tvalid(ia_valid),
    .s_axis_tready(ia_ready),
    .m_axis_tdata(core_data), .m_axis_tkeep(core_keep),
    .m_axis_tlast(core_last), .m_axis_tvalid(core_valid),
    .m_axis_tready(core_ready));

  p4fab_vnp4_output_adapter_5port output_adapter_inst (
    .aclk(aclk), .aresetn(aresetn),
    .s_axis_tdata(core_data), .s_axis_tkeep(core_keep),
    .s_axis_tvalid(core_valid), .s_axis_tready(core_ready),
    .s_axis_tlast(core_last), .user_metadata_in(metadata_out),
    .user_metadata_in_valid(metadata_out_valid),
    .m_axis_tdata(out_data), .m_axis_tkeep(out_keep),
    .m_axis_tvalid(out_valid), .m_axis_tready(out_ready),
    .m_axis_tlast(out_last), .m_axis_egress_mask(out_mask),
    .invalid_egress_pulse(invalid_egress_pulse),
    .p4_drop_pulse(p4_drop_pulse));

  p4fab_axis_egress_selector_1to5 egress_selector_inst (
    .aclk(aclk),.aresetn(aresetn),
    .s_axis_tvalid(out_valid),.s_axis_tready(out_ready),
    .s_axis_tdata(out_data),.s_axis_tkeep(out_keep),.s_axis_tlast(out_last),
    .s_axis_egress_mask(out_mask),
    .gem1_traffic_enable(gem1_traffic_enable),
    .gem0_traffic_enable(gem0_traffic_enable),
    .m_axis_tvalid(raw_m_axis_tvalid),.m_axis_tready(raw_m_axis_tready),
    .m_axis_tdata(raw_m_axis_tdata),.m_axis_tkeep(raw_m_axis_tkeep),
    .m_axis_tlast(raw_m_axis_tlast),.m_axis_tuser(raw_m_axis_tuser_ingress_port),
    .m_axis_tdest(raw_m_axis_tdest_egress_port));

  // J10B, J10A and CPU keep the validated direct path.  J10C (MI3) and
  // J10D (MI4) drain complete frames while their GEM lifecycle is non-RUN.
  assign m_axis_tvalid[2:0] = raw_m_axis_tvalid[2:0];
  assign raw_m_axis_tready[2:0] = m_axis_tready[2:0];
  assign m_axis_tdata[95:0] = raw_m_axis_tdata[95:0];
  assign m_axis_tkeep[11:0] = raw_m_axis_tkeep[11:0];
  assign m_axis_tlast[2:0] = raw_m_axis_tlast[2:0];
  assign m_axis_tuser_ingress_port[5:0] = raw_m_axis_tuser_ingress_port[5:0];
  assign m_axis_tdest_egress_port[8:0] = raw_m_axis_tdest_egress_port[8:0];

  p4fab_axis_frame_drop_on_disable j10c_drop_inst (
    .aclk(aclk), .aresetn(aresetn), .enabled(gem1_traffic_enable),
    .s_axis_tdata(raw_m_axis_tdata[127:96]),
    .s_axis_tkeep(raw_m_axis_tkeep[15:12]),
    .s_axis_tvalid(raw_m_axis_tvalid[3]),
    .s_axis_tready(raw_m_axis_tready[3]),
    .s_axis_tlast(raw_m_axis_tlast[3]),
    .s_axis_tuser(raw_m_axis_tuser_ingress_port[7:6]),
    .s_axis_tdest(raw_m_axis_tdest_egress_port[11:9]),
    .m_axis_tdata(m_axis_tdata[127:96]),
    .m_axis_tkeep(m_axis_tkeep[15:12]),
    .m_axis_tvalid(m_axis_tvalid[3]),
    .m_axis_tready(m_axis_tready[3]),
    .m_axis_tlast(m_axis_tlast[3]),
    .m_axis_tuser(m_axis_tuser_ingress_port[7:6]),
    .m_axis_tdest(m_axis_tdest_egress_port[11:9]),
    .drop_frame_pulse(gem1_drop_frame_pulse));

  p4fab_axis_frame_drop_on_disable j10d_drop_inst (
    .aclk(aclk), .aresetn(aresetn), .enabled(gem0_traffic_enable),
    .s_axis_tdata(raw_m_axis_tdata[159:128]),
    .s_axis_tkeep(raw_m_axis_tkeep[19:16]),
    .s_axis_tvalid(raw_m_axis_tvalid[4]),
    .s_axis_tready(raw_m_axis_tready[4]),
    .s_axis_tlast(raw_m_axis_tlast[4]),
    .s_axis_tuser(raw_m_axis_tuser_ingress_port[9:8]),
    .s_axis_tdest(raw_m_axis_tdest_egress_port[14:12]),
    .m_axis_tdata(m_axis_tdata[159:128]),
    .m_axis_tkeep(m_axis_tkeep[19:16]),
    .m_axis_tvalid(m_axis_tvalid[4]),
    .m_axis_tready(m_axis_tready[4]),
    .m_axis_tlast(m_axis_tlast[4]),
    .m_axis_tuser(m_axis_tuser_ingress_port[9:8]),
    .m_axis_tdest(m_axis_tdest_egress_port[14:12]),
    .drop_frame_pulse(gem0_drop_frame_pulse));

  p4fab_live_counters #(.NUM_PORTS(5)) live_counters_inst (
    .clk(aclk), .aresetn(aresetn), .clear(clear_pulse), .restart(restart_pulse),
    .ingress_tvalid(s_axis_tvalid), .ingress_tready(s_axis_tready),
    .ingress_tlast(s_axis_tlast),
    .ingress_packet_length(ingress_packet_length),
    .egress_tvalid(m_axis_tvalid), .egress_tready(m_axis_tready),
    .egress_tlast(m_axis_tlast), .egress_tkeep(m_axis_tkeep),
    .p4_drop_pulse(p4_drop_pulse), .recirc_drop_pulse(1'b0),
    .ingress_packets(live_ingress_packets),
    .ingress_bytes(live_ingress_bytes),
    .egress_packets(live_egress_packets),
    .egress_bytes(live_egress_bytes),
    .p4_drop_packets(live_p4_drop_packets), .recirc_drop_packets());

  p4fab_counter_snapshot #(.NUM_PORTS(5)) counter_snapshot_inst (
    .clk(aclk), .aresetn(aresetn), .snapshot(snapshot_pulse),
    .live_ingress_packets(live_ingress_packets),
    .live_ingress_bytes(live_ingress_bytes),
    .live_egress_packets(live_egress_packets),
    .live_egress_bytes(live_egress_bytes),
    .live_p4_drop_packets(live_p4_drop_packets), .live_recirc_drop_packets(64'd0),
    .shadow_ingress_packets(shadow_ingress_packets),
    .shadow_ingress_bytes(shadow_ingress_bytes),
    .shadow_egress_packets(shadow_egress_packets),
    .shadow_egress_bytes(shadow_egress_bytes),
    .shadow_p4_drop_packets(shadow_p4_drop_packets), .shadow_recirc_drop_packets());

  p4fab_statistics_axil #(.NUM_PORTS(5), .ADDR_WIDTH(12)) statistics_axil_inst (
    .clk(aclk), .aresetn(stats_axi_aresetn),
    .s_axi_awaddr(stats_axi_awaddr), .s_axi_awvalid(stats_axi_awvalid),
    .s_axi_awready(stats_axi_awready), .s_axi_wdata(stats_axi_wdata),
    .s_axi_wstrb(stats_axi_wstrb), .s_axi_wvalid(stats_axi_wvalid),
    .s_axi_wready(stats_axi_wready), .s_axi_bresp(stats_axi_bresp),
    .s_axi_bvalid(stats_axi_bvalid), .s_axi_bready(stats_axi_bready),
    .s_axi_araddr(stats_axi_araddr), .s_axi_arvalid(stats_axi_arvalid),
    .s_axi_arready(stats_axi_arready), .s_axi_rdata(stats_axi_rdata),
    .s_axi_rresp(stats_axi_rresp), .s_axi_rvalid(stats_axi_rvalid),
    .s_axi_rready(stats_axi_rready),
    .shadow_ingress_packets(shadow_ingress_packets),
    .shadow_ingress_bytes(shadow_ingress_bytes),
    .shadow_egress_packets(shadow_egress_packets),
    .shadow_egress_bytes(shadow_egress_bytes),
    .shadow_p4_drop_packets(shadow_p4_drop_packets), .shadow_recirc_drop_packets(64'd0),
    .snapshot_pulse(snapshot_pulse), .clear_pulse(clear_pulse),
    .restart_pulse(restart_pulse));
endmodule
