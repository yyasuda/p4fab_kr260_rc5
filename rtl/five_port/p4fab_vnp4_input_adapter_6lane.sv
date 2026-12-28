module p4fab_vnp4_input_adapter_6lane (
  input logic aclk,input logic aresetn,input logic [31:0] s_axis_tdata,input logic [3:0] s_axis_tkeep,
  input logic s_axis_tvalid,output logic s_axis_tready,input logic s_axis_tlast,input logic [99:0] s_axis_tuser,
  input logic [63:0] recirc_timestamp_in,
  output logic [31:0] m_axis_tdata,output logic [3:0] m_axis_tkeep,output logic m_axis_tvalid,input logic m_axis_tready,
  output logic m_axis_tlast,output logic [105:0] user_metadata_out,output logic user_metadata_out_valid);
  logic in_packet; logic [8:0] ingress_port;
  logic is_recirc;
  logic [7:0] recirc_count;
  always @* begin
    is_recirc = (s_axis_tuser[99:97] == 3'd7);
    recirc_count = is_recirc ? s_axis_tuser[87:80] : 8'd0;
    ingress_port = s_axis_tuser[96:88];
  end
  assign s_axis_tready=m_axis_tready; assign m_axis_tdata=s_axis_tdata; assign m_axis_tkeep=s_axis_tkeep;
  assign m_axis_tvalid=s_axis_tvalid; assign m_axis_tlast=s_axis_tlast;
  // The 100-bit fabric TUSER carries one common timestamp field for normal
  // ingress and Recirculation.  The 106-bit VNP4 contract remains unchanged;
  // output adapters use [33:25] for egress mask and [24:16] for ingress port.
  assign user_metadata_out={s_axis_tuser[79:16],recirc_count,9'd0,ingress_port,s_axis_tuser[15:0]};
  assign user_metadata_out_valid=s_axis_tvalid&&!in_packet;
  always_ff @(posedge aclk or negedge aresetn) begin
    if(!aresetn) in_packet<=1'b0;
    else if(s_axis_tvalid&&s_axis_tready) begin
      if(!in_packet) in_packet<=!s_axis_tlast; else if(s_axis_tlast) in_packet<=1'b0;
    end
  end
endmodule
