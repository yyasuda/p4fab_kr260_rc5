module p4fab_gem1_rx_store_endpoint #(
  parameter int COUNTER_WIDTH = 32
) (
  input  logic clk,
  input  logic aresetn,
  input  logic        rx_w_wr,
  input  logic [7:0]  rx_w_data,
  input  logic        rx_w_sop,
  input  logic        rx_w_eop,
  input  logic        rx_w_err,
  input  logic        rx_w_flush,
  input  logic [44:0] rx_w_status,
  output logic        rx_w_overflow,
  input  logic [63:0] ingress_timestamp,
  output logic [31:0] m_axis_tdata,
  output logic [3:0]  m_axis_tkeep,
  output logic        m_axis_tvalid,
  input  logic        m_axis_tready,
  output logic        m_axis_tlast,
  output logic [15:0] m_axis_packet_length,
  output logic [63:0] m_axis_ingress_timestamp,
  output logic [COUNTER_WIDTH-1:0] rx_frames,
  output logic [COUNTER_WIDTH-1:0] rx_bytes,
  output logic [COUNTER_WIDTH-1:0] rx_accepted_frames,
  output logic [COUNTER_WIDTH-1:0] rx_busy_drop_frames,
  output logic [COUNTER_WIDTH-1:0] rx_overflow_drop_frames,
  output logic [COUNTER_WIDTH-1:0] rx_bad_frames,
  output logic [COUNTER_WIDTH-1:0] current_level_bytes,
  output logic [COUNTER_WIDTH-1:0] max_level_bytes,
  output logic [5:0] committed_frames,
  output logic [5:0] free_banks,
  output logic [63:0] bank_states,
  output logic [COUNTER_WIDTH-1:0] stat_flush_events,
  output logic [COUNTER_WIDTH-1:0] stat_error_frames,
  output logic [COUNTER_WIDTH-1:0] stat_protocol_errors,
  output logic [COUNTER_WIDTH-1:0] stat_overflow_events
);
  logic [7:0] store_tdata;
  logic store_tvalid, store_tlast, store_tuser;
  logic store_full;
  logic [63:0] store_ingress_timestamp;

  // Registered allocation guard.  It becomes full on the clock edge that
  // consumes the last free bank, so a back-to-back following SOP is rejected.
  // It clears only after the store returns a draining bank.
  always_ff @(posedge clk or negedge aresetn) begin
    if (!aresetn)
      store_full <= 1'b0;
    else if (m_axis_tvalid && m_axis_tready && m_axis_tlast)
      store_full <= 1'b0;
    else if (rx_w_wr && rx_w_sop && free_banks <= 1)
      store_full <= 1'b1;
    else
      store_full <= (free_banks == 0);
  end

  p4fab_gem1_rx_push_adapter #(.COUNTER_WIDTH(COUNTER_WIDTH)) adapter (
    .clk, .aresetn, .rx_w_wr, .rx_w_data, .rx_w_sop, .rx_w_eop,
    .rx_w_err, .rx_w_flush, .rx_w_status, .rx_w_overflow,
    .store_full, .ingress_timestamp,
    .store_tdata, .store_tvalid, .store_tlast, .store_tuser,
    .store_ingress_timestamp, .stat_flush_events, .stat_error_frames,
    .stat_protocol_errors, .stat_overflow_events
  );

  p4fab_rx_frame_store_8to32_unified #(
    .MAX_FRAME_BYTES(2048), .NUM_BANKS(32), .COUNTER_WIDTH(COUNTER_WIDTH)
  ) store (
    .clk, .aresetn,
    .rx_tdata(store_tdata), .rx_tvalid(store_tvalid),
    .rx_tlast(store_tlast), .rx_tuser(store_tuser),
    .rx_ingress_timestamp(store_ingress_timestamp),
    .m_axis_tdata, .m_axis_tkeep, .m_axis_tvalid, .m_axis_tready,
    .m_axis_tlast, .m_axis_packet_length, .m_axis_ingress_timestamp,
    .rx_frames, .rx_bytes, .rx_accepted_frames, .rx_busy_drop_frames,
    .rx_overflow_drop_frames, .rx_bad_frames, .current_level_bytes,
    .max_level_bytes, .committed_frames, .free_banks, .bank_states
  );
endmodule
