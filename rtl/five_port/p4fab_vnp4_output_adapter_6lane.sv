module p4fab_vnp4_output_adapter_6lane (
  input logic aclk,input logic aresetn,input logic [31:0] s_axis_tdata,input logic [3:0] s_axis_tkeep,
  input logic s_axis_tvalid,output logic s_axis_tready,input logic s_axis_tlast,input logic [105:0] user_metadata_in,
  input logic user_metadata_in_valid,output logic [31:0] m_axis_tdata,output logic [3:0] m_axis_tkeep,
  output logic m_axis_tvalid,input logic m_axis_tready,output logic m_axis_tlast,output logic [8:0] m_axis_egress_mask,
  output logic [7:0] m_axis_recirc_count, output logic [8:0] m_axis_ingress_port,
  output logic invalid_egress_pulse,output logic p4_drop_pulse);
  logic [8:0] selected_ingress;
  logic in_packet; logic [8:0] selected_mask; logic [7:0] selected_count; logic route_available;
  assign route_available=in_packet||user_metadata_in_valid;
  assign m_axis_egress_mask=in_packet?selected_mask:user_metadata_in[33:25];
  assign m_axis_recirc_count=in_packet?selected_count:user_metadata_in[41:34];
  assign m_axis_ingress_port=in_packet?selected_ingress:user_metadata_in[24:16];
  assign m_axis_tdata=s_axis_tdata; assign m_axis_tkeep=s_axis_tkeep; assign m_axis_tlast=s_axis_tlast;
  assign m_axis_tvalid=s_axis_tvalid&&route_available; assign s_axis_tready=route_available&&m_axis_tready;
  always_ff @(posedge aclk or negedge aresetn) begin
    if(!aresetn) begin in_packet<=0; selected_mask<=0; selected_count<=0; selected_ingress<=0; invalid_egress_pulse<=0; p4_drop_pulse<=0; end
    else begin
      invalid_egress_pulse<=0; p4_drop_pulse<=0;
      if(s_axis_tvalid&&s_axis_tready) begin
        if(!in_packet) begin
          selected_mask<=user_metadata_in[33:25]; selected_count<=user_metadata_in[41:34]; selected_ingress<=user_metadata_in[24:16];
          if((user_metadata_in[24:16]==9'h1ff)||(|user_metadata_in[31:29])) invalid_egress_pulse<=1;
          if(user_metadata_in[33:25]==0) p4_drop_pulse<=1;
          in_packet<=!s_axis_tlast;
        end else if(s_axis_tlast) in_packet<=0;
      end
    end
  end
endmodule
