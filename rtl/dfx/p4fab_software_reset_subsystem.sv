`timescale 1ns/1ps
module p4fab_software_reset_subsystem #(
  parameter int HOLD_CYCLES=256,
  parameter logic [31:0] GENERATION=32'h07d60001
) (
  input logic control_clk, input logic control_aresetn,
  input logic dataplane_clk, input logic clocks_locked,
  input logic [11:0] s_axi_awaddr, input logic s_axi_awvalid, output logic s_axi_awready,
  input logic [31:0] s_axi_wdata, input logic [3:0] s_axi_wstrb,
  input logic s_axi_wvalid, output logic s_axi_wready,
  output logic [1:0] s_axi_bresp, output logic s_axi_bvalid, input logic s_axi_bready,
  input logic [11:0] s_axi_araddr, input logic s_axi_arvalid, output logic s_axi_arready,
  output logic [31:0] s_axi_rdata, output logic [1:0] s_axi_rresp,
  output logic s_axi_rvalid, input logic s_axi_rready,
  output logic dataplane_resetn
);
  logic request_toggle, done_toggle;
  logic [31:0] sequence_gray;
  p4fab_reset_axil_csr #(.GENERATION(GENERATION)) csr (
    .s_axi_aclk(control_clk), .s_axi_aresetn(control_aresetn),
    .s_axi_awaddr, .s_axi_awvalid, .s_axi_awready,
    .s_axi_wdata, .s_axi_wstrb, .s_axi_wvalid, .s_axi_wready,
    .s_axi_bresp, .s_axi_bvalid, .s_axi_bready,
    .s_axi_araddr, .s_axi_arvalid, .s_axi_arready,
    .s_axi_rdata, .s_axi_rresp, .s_axi_rvalid, .s_axi_rready,
    .done_toggle_async(done_toggle), .sequence_gray_async(sequence_gray),
    .request_toggle);
  p4fab_dataplane_reset_controller #(.HOLD_CYCLES(HOLD_CYCLES)) controller (
    .dataplane_clk, .clocks_locked, .request_toggle_async(request_toggle),
    .dataplane_resetn, .done_toggle, .sequence_gray);
endmodule
