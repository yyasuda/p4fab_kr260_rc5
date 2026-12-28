module p4fab_vnp4_output_adapter_5port (
  input  logic        aclk,
  input  logic        aresetn,
  input  logic [31:0] s_axis_tdata,
  input  logic [3:0]  s_axis_tkeep,
  input  logic        s_axis_tvalid,
  output logic        s_axis_tready,
  input  logic        s_axis_tlast,
  input  logic [105:0] user_metadata_in,
  input  logic        user_metadata_in_valid,
  output logic [31:0] m_axis_tdata,
  output logic [3:0]  m_axis_tkeep,
  output logic        m_axis_tvalid,
  input  logic        m_axis_tready,
  output logic        m_axis_tlast,
  output logic [8:0]  m_axis_egress_mask,
  output logic        invalid_egress_pulse,
  output logic        p4_drop_pulse
);
  logic in_packet;
  logic [8:0] selected_mask;
  logic first_mask_valid;
  logic first_mask_drop;
  logic route_available;

  always_comb begin
    // Multi-hot masks are valid multicast requests.  Bits 4-7 remain
    // unsupported and are reported, but the atomic controller may still use
    // any implemented bits which accompany them.
    first_mask_valid = !(|user_metadata_in[32:29]);
    first_mask_drop = (user_metadata_in[33:25] == 9'h000);
  end

  assign route_available = in_packet || user_metadata_in_valid;
  assign m_axis_egress_mask = in_packet ? selected_mask : user_metadata_in[33:25];
  assign m_axis_tdata = s_axis_tdata;
  assign m_axis_tkeep = s_axis_tkeep;
  assign m_axis_tlast = s_axis_tlast;
  assign m_axis_tvalid = s_axis_tvalid && route_available;
  assign s_axis_tready = route_available && m_axis_tready;

  always_ff @(posedge aclk or negedge aresetn) begin
    if (!aresetn) begin
      in_packet <= 1'b0;
      selected_mask <= 9'h000;
      invalid_egress_pulse <= 1'b0;
      p4_drop_pulse <= 1'b0;
    end else begin
      invalid_egress_pulse <= 1'b0;
      p4_drop_pulse <= 1'b0;
      if (s_axis_tvalid && s_axis_tready) begin
        if (!in_packet) begin
          selected_mask <= user_metadata_in[33:25];
          if (!first_mask_valid)
            invalid_egress_pulse <= 1'b1;
          if (first_mask_drop)
            p4_drop_pulse <= 1'b1;
          in_packet <= !s_axis_tlast;
        end else if (s_axis_tlast) begin
          in_packet <= 1'b0;
        end
      end
    end
  end
endmodule
