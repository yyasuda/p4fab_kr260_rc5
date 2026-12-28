`timescale 1ps/1ps
// 06c-4b-5 GEM endpoint, detached from the standalone cross-connect.
// READY controls only this local endpoint lifecycle.
module p4fab_gem1_fabric_endpoint #(
 parameter bit TX_EXTERNAL_COMMIT=0
)(
 input wire global_aresetn,input wire ready,input wire fabric_clk,
 input wire [63:0] global_time_gray,
 input wire gem_rx_clk,input wire gem_rx_w_wr,input wire [7:0] gem_rx_w_data,
 input wire gem_rx_w_sop,input wire gem_rx_w_eop,input wire gem_rx_w_err,
 input wire gem_rx_w_flush,input wire [44:0] gem_rx_w_status,output wire gem_rx_w_overflow,
 input wire gem_tx_clk,input wire gem_tx_r_rd,input wire gem_tx_r_fixed_lat,
 input wire gem_tx_r_dma_tx_end_tog,input wire [3:0] gem_tx_r_status,
 output wire gem_tx_r_data_rdy,output wire [7:0] gem_tx_r_data,output wire gem_tx_r_valid,
 output wire gem_tx_r_sop,output wire gem_tx_r_eop,output wire gem_tx_r_err,
 output wire gem_tx_r_underflow,output wire gem_tx_r_flushed,output wire gem_tx_r_control,
 output wire gem_tx_r_dma_tx_status_tog,
 output wire [31:0] m_axis_tdata,output wire [3:0] m_axis_tkeep,
 output wire m_axis_tvalid,input wire m_axis_tready,output wire m_axis_tlast,
 output wire [79:0] m_axis_tuser,
 input wire [31:0] s_axis_tdata,input wire [3:0] s_axis_tkeep,
 input wire s_axis_tvalid,output wire s_axis_tready,input wire s_axis_tlast,
 input wire tx_mc_reserve,input wire tx_mc_commit,input wire tx_mc_abort,
 output wire tx_mc_reserve_ready,output wire tx_mc_reserved,
 output wire tx_mc_capture_complete,output wire tx_mc_capture_error,
 output wire [5:0] rx_free_banks,output wire [1:0] tx_free_banks,
 output wire traffic_enable,output wire fatal_latched,output wire [2:0] lifecycle_state,
 output wire lifecycle_commit_eligible,
 output wire datapath_idle,output wire [4:0] diag_bridge_async);
 wire ready_fabric;
 // linux_ready is produced in the 100 MHz AXI control domain.  Keep the
 // lifecycle local to the 125 MHz fabric domain, but synchronize the level
 // before it enters the state machine (same contract as the 06c shell).
 p4fab_level_sync ready_to_fabric(.clk(fabric_clk),.aresetn(global_aresetn),
  .async_in(ready),.sync_out(ready_fabric));
 wire datapath_aresetn,flush_request_bridge,flush_request_tx,flush_ack_bridge;
 wire gem_tx_init_done,gem_tx_fault_underflow,gem_tx_fault_status;
 wire gem_tx_init_done_bridge,gem_tx_fault_underflow_bridge,gem_tx_fault_status_bridge;
 wire unused_fu,unused_fs;
 wire traffic_enable_int;
 assign traffic_enable = traffic_enable_int;
 assign lifecycle_commit_eligible = traffic_enable_int && ready_fabric &&
  !gem_tx_fault_underflow_bridge && !gem_tx_fault_status_bridge;
 p4fab_bridge_lifecycle life(.clk(fabric_clk),.global_aresetn,.ready(ready_fabric),
  .tx_init_done(gem_tx_init_done_bridge),.flush_ack(flush_ack_bridge),
  .fault_underflow(gem_tx_fault_underflow_bridge),.fault_status(gem_tx_fault_status_bridge),
  .recover_request(1'b0),.datapath_aresetn,.traffic_enable(traffic_enable_int),.flush_request(flush_request_bridge),
  .fatal_latched,.fatal_underflow_latched(unused_fu),.fatal_status_latched(unused_fs),
  .state(lifecycle_state),.quiesce_idle(datapath_idle));
 wire rx_resetn,tx_resetn;
 p4fab_reset_sync rr(.clk(gem_rx_clk),.async_aresetn(datapath_aresetn),.sync_aresetn(rx_resetn));
 p4fab_reset_sync tr(.clk(gem_tx_clk),.async_aresetn(datapath_aresetn),.sync_aresetn(tx_resetn));
 p4fab_gem_tx_control_cdc ctl(.bridge_clk(fabric_clk),.bridge_aresetn(global_aresetn),
  .flush_request_bridge,.flush_ack_bridge,.tx_init_done_bridge(gem_tx_init_done_bridge),
  .fault_underflow_bridge(gem_tx_fault_underflow_bridge),.fault_status_bridge(gem_tx_fault_status_bridge),
  .tx_clk(gem_tx_clk),.tx_aresetn(global_aresetn),.flush_request_tx,
  .flush_ack_tx(gem_tx_r_flushed),.tx_init_done(gem_tx_init_done),
  .fault_underflow_tx(gem_tx_fault_underflow),.fault_status_tx(gem_tx_fault_status));
 reg run1,run2;always @(posedge gem_rx_clk or negedge datapath_aresetn)
  if(!datapath_aresetn)begin run1<=0;run2<=0;end else begin run1<=traffic_enable_int;run2<=run1;end
 wire [63:0] rx_time;
 p4fab_gray_time_cdc tc(.dst_clk(gem_rx_clk),.dst_aresetn(rx_resetn),
  .src_time_gray(global_time_gray),.dst_time_binary(rx_time));
 wire [31:0] nd;wire [3:0] nk;wire nv,nr,nl;wire [15:0] nlen;wire [63:0] nts;
 wire [31:0] rs[0:11];wire [63:0] bank_states;
 p4fab_gem1_rx_store_endpoint rx(.clk(gem_rx_clk),.aresetn(rx_resetn),
  .rx_w_wr(gem_rx_w_wr&&run2),.rx_w_data(gem_rx_w_data),.rx_w_sop(gem_rx_w_sop),
  .rx_w_eop(gem_rx_w_eop),.rx_w_err(gem_rx_w_err),.rx_w_flush(gem_rx_w_flush),
  .rx_w_status(gem_rx_w_status),.rx_w_overflow(gem_rx_w_overflow),
  .ingress_timestamp(rx_time),.m_axis_tdata(nd),.m_axis_tkeep(nk),
  .m_axis_tvalid(nv),.m_axis_tready(nr),.m_axis_tlast(nl),.m_axis_packet_length(nlen),
  .m_axis_ingress_timestamp(nts),.rx_frames(rs[0]),.rx_bytes(rs[1]),.rx_accepted_frames(rs[2]),
  .rx_busy_drop_frames(rs[3]),.rx_overflow_drop_frames(rs[4]),.rx_bad_frames(rs[5]),
  .current_level_bytes(rs[6]),.max_level_bytes(rs[7]),.committed_frames(),.free_banks(rx_free_banks),
  .bank_states,.stat_flush_events(rs[8]),.stat_error_frames(rs[9]),
  .stat_protocol_errors(rs[10]),.stat_overflow_events(rs[11]));
 axis_clock_converter_06d3_gem_rx cdc(.s_axis_aclk(gem_rx_clk),.s_axis_aresetn(rx_resetn),
  .s_axis_tvalid(nv),.s_axis_tready(nr),.s_axis_tdata(nd),.s_axis_tkeep(nk),.s_axis_tlast(nl),
  .s_axis_tuser({nts,nlen}),.m_axis_aclk(fabric_clk),.m_axis_aresetn(datapath_aresetn),
  .m_axis_tvalid,.m_axis_tready,.m_axis_tdata,.m_axis_tkeep,.m_axis_tlast,.m_axis_tuser);
 wire [31:0] ts[0:10];wire [5:0] txstates;wire [7:0] adiag;wire [12:0] sdiag;
 wire tx_store_ready;
 // Keep VALID and READY symmetric at the lifecycle boundary.  When traffic
 // is disabled the endpoint must not acknowledge a beat that is suppressed
 // before the store.
 assign s_axis_tready = traffic_enable_int && tx_store_ready;
 // 07d-5j: use the same validated 4 KiB XPM/BRAM CDC endpoint as GEM0.
 // GEM1 keeps its own TX clock/reset and native pull signals at this boundary.
 p4fab_gem0_tx_store_endpoint_xpm #(.CDC_DEPTH(4096),.EXTERNAL_COMMIT(TX_EXTERNAL_COMMIT)) tx(
  .bridge_clk(fabric_clk),.bridge_aresetn(datapath_aresetn),
  .s_axis_tdata,.s_axis_tkeep,.s_axis_tvalid(s_axis_tvalid&&traffic_enable_int),.s_axis_tready(tx_store_ready),
  .s_axis_tlast,.mc_reserve(tx_mc_reserve),.mc_commit(tx_mc_commit),.mc_abort(tx_mc_abort),
  .mc_reserve_ready(tx_mc_reserve_ready),.mc_reserved(tx_mc_reserved),
  .mc_capture_complete(tx_mc_capture_complete),.mc_capture_error(tx_mc_capture_error),
  .tx_clk(gem_tx_clk),.tx_aresetn(tx_resetn),.tx_r_data_rdy(gem_tx_r_data_rdy),
  .tx_r_rd(gem_tx_r_rd),.tx_r_data(gem_tx_r_data),.tx_r_valid(gem_tx_r_valid),
  .tx_r_sop(gem_tx_r_sop),.tx_r_eop(gem_tx_r_eop),.tx_r_err(gem_tx_r_err),
  .tx_r_underflow(gem_tx_r_underflow),.tx_r_flushed(gem_tx_r_flushed),
  .tx_r_control(gem_tx_r_control),.tx_r_fixed_lat(gem_tx_r_fixed_lat),
  .tx_r_dma_tx_end_tog(gem_tx_r_dma_tx_end_tog),.tx_r_status(gem_tx_r_status),
  .tx_r_dma_tx_status_tog(gem_tx_r_dma_tx_status_tog),
  .flush_complete(flush_request_tx),.flush_needed(),
  .init_done(gem_tx_init_done),.fault_underflow_sticky(gem_tx_fault_underflow),
  .fault_status_sticky(gem_tx_fault_status),.diag_tx(adiag),.diag_source(sdiag),
  .tx_input_frames(ts[0]),.tx_completed_store_frames(ts[1]),.tx_protocol_error_frames(ts[2]),
  .current_level_bytes(ts[3]),.max_level_bytes(ts[4]),.committed_frames(),.free_banks(tx_free_banks),
  .bank_states(txstates),.cdc_committed_frames(ts[5]),.cdc_completed_frames(ts[6]),
  .stat_requests(ts[7]),.stat_responses(ts[8]),.stat_underflows(),.stat_end_events(ts[9]),
  .stat_status_events(ts[10]),.stat_fixed_lat_rises());
 reg [4:0] diagreg;always @(posedge fabric_clk or negedge global_aresetn)
  if(!global_aresetn)diagreg<=0;else diagreg<={lifecycle_state,fatal_latched,traffic_enable_int};
 assign diag_bridge_async=diagreg;
endmodule
