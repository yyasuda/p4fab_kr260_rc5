`timescale 1ns/1ps
module p4fab_packet_fabric_5port #(
  // Production build supplies CONFIG.S_AXI_ADDR_WIDTH from the generated XCI.
  // Default retained for existing standalone testbenches.
  parameter integer VNP4_ADDR_WIDTH = 15
) (
  input  logic        aclk,
  input  logic        aresetn,
  input  logic [63:0] recirc_timestamp_now,
  input  logic        s_axi_aclk,
  input  logic        s_axi_aresetn,
  input  logic [19:0] s_axi_awaddr,
  input  logic        s_axi_awvalid,
  output logic        s_axi_awready,
  input  logic [31:0] s_axi_wdata,
  input  logic [3:0]  s_axi_wstrb,
  input  logic        s_axi_wvalid,
  output logic        s_axi_wready,
  output logic [1:0]  s_axi_bresp,
  output logic        s_axi_bvalid,
  input  logic        s_axi_bready,
  input  logic [19:0] s_axi_araddr,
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
  input  logic [499:0] s_axis_tuser,
  output logic [4:0]  m_axis_tvalid,
  input  logic [4:0]  m_axis_tready,
  output logic [159:0] m_axis_tdata,
  output logic [19:0] m_axis_tkeep,
  output logic [4:0]  m_axis_tlast,
  output logic [9:0]  m_axis_tuser_ingress_port,
  output logic [14:0]  m_axis_tdest_egress_port,
  output logic        reserved_destination_error,
  input  logic        gem0_traffic_enable,
  input  logic        gem1_traffic_enable,
  input  logic        gem0_commit_eligible,
  input  logic        gem1_commit_eligible,
  output logic [4:0]  tx_mc_reserve,
  output logic [4:0]  tx_mc_commit,
  output logic [4:0]  tx_mc_abort,
  input  logic [4:0]  tx_mc_reserve_ready,
  input  logic [4:0]  tx_mc_reserved,
  input  logic [4:0]  tx_mc_capture_complete,
  input  logic [4:0]  tx_mc_capture_error,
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
  // The external ABI is 20-bit; the production build supplies the XCI width.
  generate
    if (VNP4_ADDR_WIDTH < 1 || VNP4_ADDR_WIDTH > 20) begin : g_vnp4_width_invalid
      initial $error("VNP4_ADDR_WIDTH outside 1..20: %0d", VNP4_ADDR_WIDTH);
    end
  endgenerate
  logic mux_valid, mux_ready, mux_last, mux_locked;
  logic [31:0] mux_data;
  logic [3:0] mux_keep;
  logic [99:0] mux_user;
  logic [599:0] mux_users;
  logic [191:0] mux_datas; logic [23:0] mux_keeps; logic [5:0] mux_valids, mux_lasts, mux_readys;
  logic [31:0] recirc_data, recirc_tx_data; logic [3:0] recirc_keep, recirc_tx_keep; logic recirc_valid, recirc_tx_valid, recirc_last, recirc_tx_last, recirc_ready, recirc_tx_ready;
  logic recirc_reserve, recirc_commit, recirc_abort, recirc_reserve_ready, recirc_reserved, recirc_complete, recirc_error;
  logic ia_valid, ia_ready, ia_last;
  logic [31:0] ia_data;
  logic [3:0] ia_keep;
  logic [105:0] metadata_in, metadata_out;
  logic metadata_in_valid, metadata_out_valid;
  logic core_valid, core_ready, core_last;
  logic [31:0] core_data;
  logic [3:0] core_keep;
  logic out_valid, out_ready, out_last;
  logic [31:0] out_data;
  logic [3:0] out_keep;
  logic [8:0] out_mask; logic [7:0] out_recirc_count; logic [8:0] out_ingress_port;
  logic [16:0] recirc_meta_in, recirc_meta_out;
  logic [15:0] recirc_packet_length;
  logic [63:0] recirc_timestamp;
  logic invalid_egress_pulse, p4_drop_pulse;
  logic snapshot_pulse, clear_pulse, restart_pulse;
  logic [79:0] ingress_packet_length;
  logic [319:0] live_ingress_packets, live_ingress_bytes;
  logic [319:0] live_egress_packets, live_egress_bytes;
  logic [63:0] live_p4_drop_packets, live_recirc_drop_packets;
  logic [4:0] egress_commit_vector;
  logic [5:0] atomic_commit_vector;

  logic [15:0] egress_commit_bytes;
  logic atomic_abort_pulse, effective_drop_pulse, recirc_drop_pulse;
  logic [319:0] shadow_ingress_packets, shadow_ingress_bytes;
  logic [319:0] shadow_egress_packets, shadow_egress_bytes;
  logic [63:0] shadow_p4_drop_packets, shadow_recirc_drop_packets;

  assign reserved_destination_error = invalid_egress_pulse;
  assign m_axis_tuser_ingress_port = 10'b0;
  assign m_axis_tdest_egress_port = 15'b0;
  assign ingress_packet_length = {
    s_axis_tuser[4*100 +: 16],
    s_axis_tuser[3*100 +: 16],
    s_axis_tuser[2*100 +: 16],
    s_axis_tuser[1*100 +: 16],
    s_axis_tuser[0*100 +: 16]
  };

  assign mux_datas = {recirc_data,s_axis_tdata};
  assign mux_keeps = {recirc_keep,s_axis_tkeep};
  assign mux_valids = {recirc_valid,s_axis_tvalid};
  assign mux_lasts = {recirc_last,s_axis_tlast};
  // Recirc user sideband: marker 7, original ingress port, and count.
  assign recirc_meta_in = {out_ingress_port, (out_recirc_count == 8'hff) ? 8'hff : ((out_recirc_count == 8'hfd) ? 8'hfe : out_recirc_count + 1'b1)};
  // Recirc sideband: marker, ingress, count, capture timestamp, length.
  // 3 + 9 + 8 + 64 + 16 = 100 bits.
  assign mux_users = {3'd7,recirc_meta_out[16:8],recirc_meta_out[7:0],recirc_timestamp,recirc_packet_length, s_axis_tuser};
  assign recirc_ready = mux_readys[5];
  (* keep_hierarchy = "yes" *) p4fab_axis_mux_6to1_recirc mux_inst (
    .clk(aclk),.rstn(aresetn),
    .s_tvalid(mux_valids),.s_tready(mux_readys),.s_tdata(mux_datas),.s_tkeep(mux_keeps),.s_tuser(mux_users),.s_tlast(mux_lasts),
    .m_tvalid(mux_valid),.m_tready(mux_ready),.m_tdata(mux_data),.m_tkeep(mux_keep),.m_tuser(mux_user),.m_tlast(mux_last),.locked(mux_locked));
  assign s_axis_tready = mux_readys[4:0];

  p4fab_vnp4_input_adapter_6lane input_adapter_inst (
    .aclk(aclk), .aresetn(aresetn),
    .s_axis_tvalid(mux_valid),.s_axis_tready(mux_ready),
    .s_axis_tdata(mux_data),.s_axis_tkeep(mux_keep),.s_axis_tlast(mux_last),
    .s_axis_tuser(mux_user),
    .recirc_timestamp_in(recirc_timestamp_now),
    .m_axis_tvalid(ia_valid),.m_axis_tready(ia_ready),
    .m_axis_tdata(ia_data),.m_axis_tkeep(ia_keep),.m_axis_tlast(ia_last),
    .user_metadata_out(metadata_in),
    .user_metadata_out_valid(metadata_in_valid));

  (* keep_hierarchy = "yes" *) vitis_net_p4_core vnp4_cross_inst (
    .s_axis_aclk(aclk), .s_axis_aresetn(aresetn),
    .cam_mem_aclk(aclk), .cam_mem_aresetn(aresetn),
    .s_axi_aclk(s_axi_aclk), .s_axi_aresetn(s_axi_aresetn),
    .s_axi_awaddr(s_axi_awaddr[VNP4_ADDR_WIDTH-1:0]), .s_axi_awvalid(s_axi_awvalid),
    .s_axi_awready(s_axi_awready), .s_axi_wdata(s_axi_wdata),
    .s_axi_wstrb(s_axi_wstrb), .s_axi_wvalid(s_axi_wvalid),
    .s_axi_wready(s_axi_wready), .s_axi_bresp(s_axi_bresp),
    .s_axi_bvalid(s_axi_bvalid), .s_axi_bready(s_axi_bready),
    .s_axi_araddr(s_axi_araddr[VNP4_ADDR_WIDTH-1:0]), .s_axi_arvalid(s_axi_arvalid),
    .s_axi_arready(s_axi_arready), .s_axi_rdata(s_axi_rdata),
    .s_axi_rresp(s_axi_rresp), .s_axi_rvalid(s_axi_rvalid),
    .s_axi_rready(s_axi_rready),
    .user_metadata_in(metadata_in),
    .user_metadata_in_valid(metadata_in_valid),
    .user_metadata_out(metadata_out),
    .user_metadata_out_valid(metadata_out_valid),
    .s_axis_tdata(ia_data), .s_axis_tkeep(ia_keep),
    .s_axis_tlast(ia_last), .s_axis_tvalid(ia_valid),
    .s_axis_tready(ia_ready),
    .m_axis_tdata(core_data), .m_axis_tkeep(core_keep),
    .m_axis_tlast(core_last), .m_axis_tvalid(core_valid),
    .m_axis_tready(core_ready));

  p4fab_vnp4_output_adapter_6lane output_adapter_inst (
    .aclk(aclk), .aresetn(aresetn),
    .s_axis_tdata(core_data), .s_axis_tkeep(core_keep),
    .s_axis_tvalid(core_valid), .s_axis_tready(core_ready),
    .s_axis_tlast(core_last), .user_metadata_in(metadata_out),
    .user_metadata_in_valid(metadata_out_valid),
    .m_axis_tdata(out_data), .m_axis_tkeep(out_keep),
    .m_axis_tvalid(out_valid), .m_axis_tready(out_ready),
    .m_axis_tlast(out_last), .m_axis_egress_mask(out_mask),
    .m_axis_recirc_count(out_recirc_count), .m_axis_ingress_port(out_ingress_port),
    .invalid_egress_pulse(invalid_egress_pulse),
    .p4_drop_pulse(p4_drop_pulse));

  (* keep_hierarchy = "yes" *) p4fab_axis_atomic_multicast_1to6_recirc egress_selector_inst (
    .aclk(aclk),.aresetn(aresetn),
    .s_axis_tvalid(out_valid),.s_axis_tready(out_ready),
    .s_axis_tdata(out_data),.s_axis_tkeep(out_keep),.s_axis_tlast(out_last),
    .s_axis_egress_mask(out_mask), .recirc_count_in(out_recirc_count),
    .gem1_traffic_enable(gem1_traffic_enable),
    .gem0_traffic_enable(gem0_traffic_enable),
    .gem1_commit_eligible(gem1_commit_eligible),
    .gem0_commit_eligible(gem0_commit_eligible),
    .m_axis_tvalid({recirc_tx_valid,m_axis_tvalid}),.m_axis_tready({recirc_tx_ready,m_axis_tready}),
    .m_axis_tdata({recirc_tx_data,m_axis_tdata}),.m_axis_tkeep({recirc_tx_keep,m_axis_tkeep}),
    .m_axis_tlast({recirc_tx_last,m_axis_tlast}),
    .mc_reserve({recirc_reserve,tx_mc_reserve}),.mc_commit({recirc_commit,tx_mc_commit}),.mc_abort({recirc_abort,tx_mc_abort}),
    .mc_reserve_ready({recirc_reserve_ready,tx_mc_reserve_ready}),.mc_reserved({recirc_reserved,tx_mc_reserved}),
    .mc_capture_complete({recirc_complete,tx_mc_capture_complete}),.mc_capture_error({recirc_error,tx_mc_capture_error}),
    .commit_vector(atomic_commit_vector),.commit_frame_bytes(egress_commit_bytes),
    .recirc_count_next(),
    .atomic_abort_pulse(atomic_abort_pulse),.effective_drop_pulse(effective_drop_pulse),
    .recirc_drop_pulse(recirc_drop_pulse));
  assign egress_commit_vector = atomic_commit_vector[4:0];

  (* keep_hierarchy = "yes" *) p4fab_recirc_frame_store_32 recirc_store_inst (
    .clk(aclk),.aresetn(aresetn),.s_tdata(recirc_tx_data),.s_tkeep(recirc_tx_keep),.s_tvalid(recirc_tx_valid),.s_tready(recirc_tx_ready),.s_tlast(recirc_tx_last),
    .mc_reserve(recirc_reserve),.mc_reserve_ready(recirc_reserve_ready),.mc_reserved(recirc_reserved),.mc_commit(recirc_commit),.mc_abort(recirc_abort),
    .mc_capture_complete(recirc_complete),.mc_capture_error(recirc_error),.s_meta(recirc_meta_in),.s_timestamp(recirc_timestamp_now),.m_meta(recirc_meta_out),
    .m_packet_length(recirc_packet_length),.m_timestamp(recirc_timestamp),
    .m_tdata(recirc_data),.m_tkeep(recirc_keep),.m_tvalid(recirc_valid),.m_tready(recirc_ready),.m_tlast(recirc_last));

  p4fab_live_counters #(.NUM_PORTS(5),.EGRESS_COMMIT_MODE(1'b1)) live_counters_inst (
    .clk(aclk), .aresetn(aresetn), .clear(clear_pulse), .restart(restart_pulse),
    .ingress_tvalid(s_axis_tvalid), .ingress_tready(s_axis_tready),
    .ingress_tlast(s_axis_tlast),
    .ingress_packet_length(ingress_packet_length),
    .egress_tvalid(m_axis_tvalid), .egress_tready(m_axis_tready),
    .egress_tlast(m_axis_tlast), .egress_tkeep(m_axis_tkeep),
    .egress_commit_valid(egress_commit_vector),
    .egress_commit_bytes(egress_commit_bytes),
    .p4_drop_pulse(p4_drop_pulse),
    .recirc_drop_pulse(recirc_drop_pulse),
    .ingress_packets(live_ingress_packets),
    .ingress_bytes(live_ingress_bytes),
    .egress_packets(live_egress_packets),
    .egress_bytes(live_egress_bytes),
    .p4_drop_packets(live_p4_drop_packets),
    .recirc_drop_packets(live_recirc_drop_packets));

  p4fab_counter_snapshot #(.NUM_PORTS(5)) counter_snapshot_inst (
    .clk(aclk), .aresetn(aresetn), .snapshot(snapshot_pulse),
    .live_ingress_packets(live_ingress_packets),
    .live_ingress_bytes(live_ingress_bytes),
    .live_egress_packets(live_egress_packets),
    .live_egress_bytes(live_egress_bytes),
    .live_p4_drop_packets(live_p4_drop_packets),
    .live_recirc_drop_packets(live_recirc_drop_packets),
    .shadow_ingress_packets(shadow_ingress_packets),
    .shadow_ingress_bytes(shadow_ingress_bytes),
    .shadow_egress_packets(shadow_egress_packets),
    .shadow_egress_bytes(shadow_egress_bytes),
    .shadow_p4_drop_packets(shadow_p4_drop_packets),
    .shadow_recirc_drop_packets(shadow_recirc_drop_packets));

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
    .shadow_p4_drop_packets(shadow_p4_drop_packets),
    .shadow_recirc_drop_packets(shadow_recirc_drop_packets),
    .snapshot_pulse(snapshot_pulse), .clear_pulse(clear_pulse),
    .restart_pulse(restart_pulse));
endmodule
