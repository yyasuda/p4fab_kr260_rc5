`timescale 1ns/1ps
module p4fab_pause_status_csr (
 input wire s_axi_aclk,input wire s_axi_aresetn,
 input wire [11:0] s_axi_awaddr,input wire s_axi_awvalid,output wire s_axi_awready,
 input wire [31:0] s_axi_wdata,input wire [3:0] s_axi_wstrb,input wire s_axi_wvalid,output wire s_axi_wready,
 output reg [1:0] s_axi_bresp,output reg s_axi_bvalid,input wire s_axi_bready,
 input wire [11:0] s_axi_araddr,input wire s_axi_arvalid,output wire s_axi_arready,
 output reg [31:0] s_axi_rdata,output reg [1:0] s_axi_rresp,output reg s_axi_rvalid,input wire s_axi_rready,
 input wire desired_congested,input wire confirmed_valid,input wire confirmed_congested,
 input wire policy_armed,input wire fault_latched,input wire ctrl_idle,input wire ctrl_alive,
 input wire [4:0] state_debug,input wire [31:0] xoff_issue_count,input wire [31:0] xon_issue_count,
 input wire [31:0] refresh_issue_count,input wire [31:0] tx_confirm_count,
 input wire [31:0] axi_error_count,input wire [31:0] axi_timeout_count,
 input wire [31:0] completion_timeout_count,input wire [31:0] unexpected_count_value_count,
 input wire [31:0] desired_overwrite_count,input wire [31:0] baseline_nonzero_count);
 assign s_axi_awready=!s_axi_bvalid; assign s_axi_wready=!s_axi_bvalid;
 assign s_axi_arready=!s_axi_rvalid;
 always @(posedge s_axi_aclk) begin
  if(!s_axi_aresetn) begin s_axi_bvalid<=0;s_axi_bresp<=0;s_axi_rvalid<=0;s_axi_rresp<=0;s_axi_rdata<=0;end
  else begin
   if(s_axi_awvalid&&s_axi_wvalid&&s_axi_awready) begin s_axi_bvalid<=1;s_axi_bresp<=2'b10;end
   else if(s_axi_bvalid&&s_axi_bready)s_axi_bvalid<=0;
   if(s_axi_arvalid&&s_axi_arready) begin
    s_axi_rvalid<=1;s_axi_rresp<=0;
    case(s_axi_araddr[7:2])
     0:s_axi_rdata<={19'd0,state_debug,ctrl_alive,ctrl_idle,fault_latched,policy_armed,confirmed_congested,confirmed_valid,desired_congested};
     1:s_axi_rdata<=xoff_issue_count; 2:s_axi_rdata<=xon_issue_count; 3:s_axi_rdata<=refresh_issue_count;
     4:s_axi_rdata<=tx_confirm_count; 5:s_axi_rdata<=axi_error_count; 6:s_axi_rdata<=axi_timeout_count;
     7:s_axi_rdata<=completion_timeout_count; 8:s_axi_rdata<=unexpected_count_value_count;
     9:s_axi_rdata<=desired_overwrite_count; 10:s_axi_rdata<=baseline_nonzero_count;
     default:begin s_axi_rdata<=0;s_axi_rresp<=2'b10;end
    endcase
   end else if(s_axi_rvalid&&s_axi_rready)s_axi_rvalid<=0;
  end
 end
endmodule
