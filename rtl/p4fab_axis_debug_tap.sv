module p4fab_axis_debug_tap (
  (* X_INTERFACE_PARAMETER = "ASSOCIATED_BUSIF s_axis:m_axis, ASSOCIATED_RESET packet_aresetn" *)
  (* X_INTERFACE_INFO = "xilinx.com:signal:clock:1.0 aclk CLK" *)
  input  logic        aclk,
  input  logic        packet_aresetn,
  input  logic [31:0] s_axis_tdata,
  input  logic [3:0]  s_axis_tkeep,
  input  logic        s_axis_tvalid,
  output logic        s_axis_tready,
  input  logic        s_axis_tlast,
  output logic [31:0] m_axis_tdata,
  output logic [3:0]  m_axis_tkeep,
  output logic        m_axis_tvalid,
  input  logic        m_axis_tready,
  output logic        m_axis_tlast,
  output logic [31:0] obs_data,
  output logic [3:0]  obs_keep,
  output logic        obs_valid,
  output logic        obs_ready,
  output logic        obs_last,
  output logic        obs_reset_state
);
  // Diagnostic-only transparent tap: no state and no protocol conversion.
  assign m_axis_tdata = s_axis_tdata;
  assign m_axis_tkeep = s_axis_tkeep;
  assign m_axis_tvalid = s_axis_tvalid;
  assign s_axis_tready = m_axis_tready;
  assign m_axis_tlast = s_axis_tlast;
  assign obs_data = s_axis_tdata;
  assign obs_keep = s_axis_tkeep;
  assign obs_valid = s_axis_tvalid;
  assign obs_ready = m_axis_tready;
  assign obs_last = s_axis_tlast;
  assign obs_reset_state = packet_aresetn;
endmodule
