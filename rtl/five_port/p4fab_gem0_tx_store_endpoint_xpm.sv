module p4fab_gem0_tx_store_endpoint_xpm #(
  parameter int MAX_FRAME_BYTES=2048, STORE_BANKS=3, CDC_DEPTH=8192,
  parameter int COUNTER_WIDTH=32,
  parameter bit EXTERNAL_COMMIT=0
) (
  input logic bridge_clk,input logic bridge_aresetn,
  input logic [31:0] s_axis_tdata,input logic [3:0] s_axis_tkeep,
  input logic s_axis_tvalid,output logic s_axis_tready,input logic s_axis_tlast,
  input logic mc_reserve,input logic mc_commit,input logic mc_abort,
  output logic mc_reserve_ready,output logic mc_reserved,
  output logic mc_capture_complete,output logic mc_capture_error,
  input logic tx_clk,input logic tx_aresetn,output logic tx_r_data_rdy,
  input logic tx_r_rd,output logic [7:0] tx_r_data,output logic tx_r_valid,
  output logic tx_r_sop,output logic tx_r_eop,output logic tx_r_err,
  output logic tx_r_underflow,output logic tx_r_flushed,output logic tx_r_control,
  input logic tx_r_fixed_lat,input logic tx_r_dma_tx_end_tog,input logic [3:0] tx_r_status,
  output logic tx_r_dma_tx_status_tog,input logic flush_complete,output logic flush_needed,
  output logic init_done,output logic fault_underflow_sticky,output logic fault_status_sticky,
  output logic [7:0] diag_tx,output logic [12:0] diag_source,
  output logic [COUNTER_WIDTH-1:0] tx_input_frames,tx_completed_store_frames,
  tx_protocol_error_frames,current_level_bytes,max_level_bytes,
  output logic [$clog2(STORE_BANKS+1)-1:0] committed_frames,free_banks,
  output logic [STORE_BANKS*2-1:0] bank_states,
  output logic [COUNTER_WIDTH-1:0] cdc_committed_frames,cdc_completed_frames,
  stat_requests,stat_responses,stat_underflows,stat_end_events,stat_status_events,
  stat_fixed_lat_rises
);
  logic [7:0] store_data,source_data;
  logic store_valid,store_ready,store_last,source_frame_available,source_pop;
  logic source_sop,source_eop,source_valid;
  assign diag_source={source_data,source_valid,source_sop,source_eop,source_pop,source_frame_available};
  p4fab_tx_frame_store_32to8 #(.MAX_FRAME_BYTES(MAX_FRAME_BYTES),.NUM_BANKS(STORE_BANKS),
    .COUNTER_WIDTH(COUNTER_WIDTH),.EXTERNAL_COMMIT(EXTERNAL_COMMIT)) store(
    .clk(bridge_clk),.aresetn(bridge_aresetn),.s_axis_tdata,.s_axis_tkeep,.s_axis_tvalid,.s_axis_tready,
    .s_axis_tlast,.mc_reserve,.mc_commit,.mc_abort,.mc_reserve_ready,.mc_reserved,
    .mc_capture_complete,.mc_capture_error,
    .tx_tdata(store_data),.tx_tvalid(store_valid),.tx_tready(store_ready),.tx_tlast(store_last),
    .tx_input_frames,.tx_completed_frames(tx_completed_store_frames),.tx_protocol_error_frames,
    .current_level_bytes,.max_level_bytes,.committed_frames,.free_banks,.bank_states);
  p4fab_async_packet_fifo_8_xpm #(.DEPTH(CDC_DEPTH),.COUNTER_WIDTH(COUNTER_WIDTH)) cdc_fifo(
    .wr_clk(bridge_clk),.wr_aresetn(bridge_aresetn),.wr_data(store_data),.wr_valid(store_valid),
    .wr_ready(store_ready),.wr_last(store_last),.rd_clk(tx_clk),.rd_aresetn(tx_aresetn),
    .rd_frame_available(source_frame_available),.rd_pop(source_pop),.rd_data(source_data),
    .rd_sop(source_sop),.rd_eop(source_eop),.rd_valid(source_valid),
    .committed_frames_wr(cdc_committed_frames),.completed_frames_rd(cdc_completed_frames));
  p4fab_gem1_tx_pull_adapter #(.COUNTER_WIDTH(COUNTER_WIDTH)) adapter(
    .tx_clk,.tx_aresetn,.source_frame_available,.source_pop,.source_data,.source_sop,.source_eop,.source_valid,
    .tx_r_data_rdy,.tx_r_rd,.tx_r_data,.tx_r_valid,.tx_r_sop,.tx_r_eop,.tx_r_err,.tx_r_underflow,
    .tx_r_flushed,.tx_r_control,.tx_r_fixed_lat,.tx_r_dma_tx_end_tog,.tx_r_status,.tx_r_dma_tx_status_tog,
    .flush_complete,.flush_needed,.init_done,.fault_underflow_sticky,.fault_status_sticky,.diag_tx,
    .stat_requests,.stat_responses,.stat_underflows,.stat_end_events,.stat_status_events,.stat_fixed_lat_rises);
endmodule
