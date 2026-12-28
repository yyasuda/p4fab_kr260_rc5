(* black_box *) module p4fab_vnp4_dfx_rm #(
  parameter integer DFX_ADDR_WIDTH = 13,
  parameter integer VNP4_ADDR_WIDTH = 13
) (
  input stream_clk, stream_resetn, cam_clk, cam_resetn, axil_clk, axil_resetn,
  input [31:0] s_axis_tdata, input [3:0] s_axis_tkeep, input s_axis_tvalid, s_axis_tlast,
  output s_axis_tready, output [31:0] m_axis_tdata, output [3:0] m_axis_tkeep,
  output m_axis_tvalid, m_axis_tlast, input m_axis_tready,
  input [97:0] metadata_in, input metadata_in_valid, output [97:0] metadata_out,
  output metadata_out_valid, input [DFX_ADDR_WIDTH-1:0] axil_awaddr, input axil_awvalid, output axil_awready,
  input [31:0] axil_wdata, input [3:0] axil_wstrb, input axil_wvalid, output axil_wready,
  output [1:0] axil_bresp, output axil_bvalid, input axil_bready, input [DFX_ADDR_WIDTH-1:0] axil_araddr,
  input axil_arvalid, output axil_arready, output [31:0] axil_rdata, output axil_rvalid,
  input axil_rready, output [1:0] axil_rresp);
endmodule
