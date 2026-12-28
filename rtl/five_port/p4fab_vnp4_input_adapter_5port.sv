module p4fab_vnp4_input_adapter_5port (
  input  logic        aclk,
  input  logic        aresetn,
  input  logic [31:0] s_axis_tdata,
  input  logic [3:0]  s_axis_tkeep,
  input  logic        s_axis_tvalid,
  output logic        s_axis_tready,
  input  logic        s_axis_tlast,
  input  logic [82:0] s_axis_tuser,
  output logic [31:0] m_axis_tdata,
  output logic [3:0]  m_axis_tkeep,
  output logic        m_axis_tvalid,
  input  logic        m_axis_tready,
  output logic        m_axis_tlast,
  output logic [105:0] user_metadata_out,
  output logic        user_metadata_out_valid
);
  logic in_packet;
  logic [8:0] ingress_port;

  always_comb begin
    case (s_axis_tuser[82:80])
      3'd0: ingress_port = 9'd0; // J10B
      3'd1: ingress_port = 9'd1; // J10A
      3'd2: ingress_port = 9'd2; // J10C / GEM1
      3'd3: ingress_port = 9'd3; // J10D / GEM0
      3'd7: ingress_port = 9'd7; // CPU / GEM2
      default: ingress_port = 9'h1ff; // reserved, never alias a valid port
    endcase
  end

  assign s_axis_tready = m_axis_tready;
  assign m_axis_tdata = s_axis_tdata;
  assign m_axis_tkeep = s_axis_tkeep;
  assign m_axis_tvalid = s_axis_tvalid;
  assign m_axis_tlast = s_axis_tlast;

  // 106-bit VNP4 metadata: timestamp, recirc_count, egress mask,
  // ingress port, packet length. External ingress starts at count zero.
  assign user_metadata_out = {s_axis_tuser[79:16], 8'd0, 9'd0,
                              ingress_port, s_axis_tuser[15:0]};
  assign user_metadata_out_valid = s_axis_tvalid && !in_packet;

  always_ff @(posedge aclk or negedge aresetn) begin
    if (!aresetn) begin
      in_packet <= 1'b0;
    end else if (s_axis_tvalid && s_axis_tready) begin
      if (!in_packet)
        in_packet <= !s_axis_tlast;
      else if (s_axis_tlast)
        in_packet <= 1'b0;
    end
  end
endmodule
