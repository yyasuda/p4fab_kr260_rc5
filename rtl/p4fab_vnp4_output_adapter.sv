module p4fab_vnp4_output_adapter (
  input  logic        aclk,
  input  logic        aresetn,
  input  logic [31:0] s_axis_tdata,
  input  logic [3:0]  s_axis_tkeep,
  input  logic        s_axis_tvalid,
  output logic        s_axis_tready,
  input  logic        s_axis_tlast,
  input  logic [97:0] user_metadata_in,
  input  logic        user_metadata_in_valid,
  output logic [31:0] m_axis_tdata,
  output logic [3:0]  m_axis_tkeep,
  output logic        m_axis_tvalid,
  input  logic        m_axis_tready,
  output logic        m_axis_tlast,
  output logic [2:0]  m_axis_tdest,
  output logic        invalid_egress_pulse,
  output logic        p4_drop_pulse
);
  logic in_packet;
  logic drop_packet;
  logic [2:0] selected_egress;
  logic first_route_valid;
  logic first_route_drop;
  logic [2:0] first_route_egress;
  logic effective_drop;
  logic route_available;

  always_comb begin
    first_route_valid = 1'b1;
    first_route_drop = 1'b0;
    first_route_egress = 3'd0;
    case (user_metadata_in[33:25])
      9'd0: first_route_egress = 3'd0; // J10B
      9'd1: first_route_egress = 3'd1; // J10A
      9'd7: first_route_egress = 3'd7; // CPU / GEM2
      default: begin
        first_route_valid = 1'b0;
        first_route_drop = 1'b1;
      end
    endcase
  end

  assign route_available = in_packet || user_metadata_in_valid;
  assign effective_drop = in_packet ? drop_packet : first_route_drop;
  assign m_axis_tdest = in_packet ? selected_egress : first_route_egress;
  assign m_axis_tdata = s_axis_tdata;
  assign m_axis_tkeep = s_axis_tkeep;
  assign m_axis_tlast = s_axis_tlast;
  assign m_axis_tvalid = s_axis_tvalid && route_available && !effective_drop;
  assign s_axis_tready = route_available &&
                         (effective_drop ? 1'b1 : m_axis_tready);

  always_ff @(posedge aclk or negedge aresetn) begin
    if (!aresetn) begin
      in_packet <= 1'b0;
      drop_packet <= 1'b0;
      selected_egress <= 3'd0;
      invalid_egress_pulse <= 1'b0;
      p4_drop_pulse <= 1'b0;
    end else begin
      invalid_egress_pulse <= 1'b0;
      p4_drop_pulse <= 1'b0;
      if (s_axis_tvalid && s_axis_tready) begin
        if (!in_packet) begin
          selected_egress <= first_route_egress;
          drop_packet <= first_route_drop;
          if (!first_route_valid)
            invalid_egress_pulse <= 1'b1;
          if (user_metadata_in[33:25] == 9'd511)
            p4_drop_pulse <= 1'b1;
          in_packet <= !s_axis_tlast;
        end else if (s_axis_tlast) begin
          in_packet <= 1'b0;
          drop_packet <= 1'b0;
        end
      end
    end
  end
endmodule
