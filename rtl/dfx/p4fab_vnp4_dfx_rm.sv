module p4fab_vnp4_dfx_rm #(
  parameter integer DFX_ADDR_WIDTH = 13,
  parameter integer VNP4_ADDR_WIDTH = 13
) (
  input logic stream_clk, stream_resetn, cam_clk, cam_resetn, axil_clk, axil_resetn,
  input logic [31:0] s_axis_tdata, input logic [3:0] s_axis_tkeep,
  input logic s_axis_tvalid, s_axis_tlast, output logic s_axis_tready,
  output logic [31:0] m_axis_tdata, output logic [3:0] m_axis_tkeep,
  output logic m_axis_tvalid, m_axis_tlast, input logic m_axis_tready,
  input logic [97:0] metadata_in, input logic metadata_in_valid,
  output logic [97:0] metadata_out, output logic metadata_out_valid,
  input logic [DFX_ADDR_WIDTH-1:0] axil_awaddr, input logic axil_awvalid, output logic axil_awready,
  input logic [31:0] axil_wdata, input logic [3:0] axil_wstrb, input logic axil_wvalid,
  output logic axil_wready, output logic [1:0] axil_bresp, output logic axil_bvalid,
  input logic axil_bready, input logic [DFX_ADDR_WIDTH-1:0] axil_araddr, input logic axil_arvalid,
  output logic axil_arready, output logic [31:0] axil_rdata, output logic axil_rvalid,
  input logic axil_rready, output logic [1:0] axil_rresp);
  logic [1:0] vnp4_bresp, vnp4_rresp;
  // VNP4 drives OKAY responses as constants.  Keep a real combinational cell
  // inside the RM so DFX does not create an unroutable constant boundary pin.
  (* DONT_TOUCH = "yes" *) LUT1 #(.INIT(2'h2)) bresp_buf0 (.I0(vnp4_bresp[0]), .O(axil_bresp[0]));
  (* DONT_TOUCH = "yes" *) LUT1 #(.INIT(2'h2)) bresp_buf1 (.I0(vnp4_bresp[1]), .O(axil_bresp[1]));
  (* DONT_TOUCH = "yes" *) LUT1 #(.INIT(2'h2)) rresp_buf0 (.I0(vnp4_rresp[0]), .O(axil_rresp[0]));
  (* DONT_TOUCH = "yes" *) LUT1 #(.INIT(2'h2)) rresp_buf1 (.I0(vnp4_rresp[1]), .O(axil_rresp[1]));
  vitis_net_p4_core u_vnp4 (
    .s_axis_aclk(stream_clk), .s_axis_aresetn(stream_resetn),
    .cam_mem_aclk(cam_clk), .cam_mem_aresetn(cam_resetn),
    .s_axi_aclk(axil_clk), .s_axi_aresetn(axil_resetn),
    .s_axis_tdata, .s_axis_tkeep, .s_axis_tvalid, .s_axis_tlast, .s_axis_tready,
    .m_axis_tdata, .m_axis_tkeep, .m_axis_tvalid, .m_axis_tlast, .m_axis_tready,
    .user_metadata_in(metadata_in), .user_metadata_in_valid(metadata_in_valid),
    .user_metadata_out(metadata_out), .user_metadata_out_valid(metadata_out_valid),
    .s_axi_awaddr(axil_awaddr[VNP4_ADDR_WIDTH-1:0]), .s_axi_awvalid(axil_awvalid), .s_axi_awready(axil_awready),
    .s_axi_wdata(axil_wdata), .s_axi_wstrb(axil_wstrb), .s_axi_wvalid(axil_wvalid),
    .s_axi_wready(axil_wready), .s_axi_bresp(vnp4_bresp), .s_axi_bvalid(axil_bvalid),
    .s_axi_bready(axil_bready), .s_axi_araddr(axil_araddr[VNP4_ADDR_WIDTH-1:0]), .s_axi_arvalid(axil_arvalid),
    .s_axi_arready(axil_arready), .s_axi_rdata(axil_rdata), .s_axi_rvalid(axil_rvalid),
    .s_axi_rready(axil_rready), .s_axi_rresp(vnp4_rresp));
endmodule
