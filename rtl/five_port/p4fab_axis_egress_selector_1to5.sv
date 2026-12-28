`timescale 1ns/1ps
module p4fab_axis_egress_selector_1to5 (
  input  logic         aclk,
  input  logic         aresetn,
  input  logic [31:0]  s_axis_tdata,
  input  logic [3:0]   s_axis_tkeep,
  input  logic         s_axis_tvalid,
  output logic         s_axis_tready,
  input  logic         s_axis_tlast,
  input  logic [8:0]   s_axis_egress_mask,
  input  logic         gem1_traffic_enable,
  input  logic         gem0_traffic_enable,
  output logic [4:0]   m_axis_tvalid,
  input  logic [4:0]   m_axis_tready,
  output logic [159:0] m_axis_tdata,
  output logic [19:0]  m_axis_tkeep,
  output logic [4:0]   m_axis_tlast,
  output logic [9:0]   m_axis_tuser,
  output logic [14:0]  m_axis_tdest
);
  logic in_frame;
  logic [8:0] selected_mask;
  logic [8:0] admission_mask;
  logic [8:0] active_mask;
  logic [4:0] active_lane;
  logic active_drop;

  always_comb begin
    admission_mask = s_axis_egress_mask;
    if (!gem1_traffic_enable)
      admission_mask[2] = 1'b0;
    if (!gem0_traffic_enable)
      admission_mask[3] = 1'b0;

    active_mask = in_frame ? selected_mask : admission_mask;
    active_lane = 5'b00000;
    active_drop = 1'b0;
    case (active_mask)
      9'h001: active_lane = 5'b00010; // MI1: J10A
      9'h002: active_lane = 5'b00001; // MI0: J10B
      9'h004: active_lane = 5'b01000; // MI3: J10C / GEM1
      9'h008: active_lane = 5'b10000; // MI4: J10D / GEM0
      9'h100: active_lane = 5'b00100; // MI2: CPU / GEM2
      default: active_drop = 1'b1;
    endcase

    m_axis_tvalid = active_lane & {5{s_axis_tvalid}};
    s_axis_tready = active_drop | (|(active_lane & m_axis_tready));
    m_axis_tdata = {5{s_axis_tdata}};
    m_axis_tkeep = {5{s_axis_tkeep}};
    m_axis_tlast = active_lane & {5{s_axis_tlast}};
    m_axis_tuser = 10'b0;
    m_axis_tdest = 15'b0;
  end

  always_ff @(posedge aclk or negedge aresetn) begin
    if (!aresetn) begin
      in_frame <= 1'b0;
      selected_mask <= 9'h000;
    end else if (s_axis_tvalid && s_axis_tready) begin
      if (!in_frame) begin
        selected_mask <= admission_mask;
        in_frame <= !s_axis_tlast;
      end else if (s_axis_tlast) begin
        in_frame <= 1'b0;
      end
    end
  end
endmodule
