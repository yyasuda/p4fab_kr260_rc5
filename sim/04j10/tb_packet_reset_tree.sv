`timescale 1ns/1ps
module tb_packet_reset_tree;
  logic clk100 = 0;
  logic clk125 = 0;
  logic software_reset = 0;
  logic top_reset_request = 0;
  logic reset_request;
  wire resetn100;
  wire resetn125;
  int errors = 0;

  always #5 clk100 = ~clk100;
  always #4 clk125 = ~clk125;
  assign reset_request = software_reset | top_reset_request;

  packet_rst_100m_model u_reset100 (
    .slowest_sync_clk(clk100),
    .ext_reset_in(reset_request),
    .aux_reset_in(1'b1),
    .mb_debug_sys_rst(1'b0),
    .dcm_locked(1'b1),
    .peripheral_aresetn(resetn100));

  packet_rst_125m_model u_reset125 (
    .slowest_sync_clk(clk125),
    .ext_reset_in(reset_request),
    .aux_reset_in(1'b1),
    .mb_debug_sys_rst(1'b0),
    .dcm_locked(1'b1),
    .peripheral_aresetn(resetn125));

  task automatic expect_reset(input logic expected, input string phase);
    begin
      if (resetn100 !== expected || resetn125 !== expected) begin
        $display("ERROR phase=%s expected=%0b resetn100=%b resetn125=%b",
                 phase, expected, resetn100, resetn125);
        errors++;
      end
    end
  endtask

  initial begin
    // proc_sys_reset includes power-on and synchronized-release latency.
    repeat (128) @(posedge clk100);
    expect_reset(1'b1, "normal-release");

    software_reset = 1'b1;
    repeat (32) @(posedge clk100);
    expect_reset(1'b0, "software-assert");

    software_reset = 1'b0;
    repeat (128) @(posedge clk100);
    expect_reset(1'b1, "software-deassert-release");

    if (errors)
      $fatal(1, "04J10_PACKET_RESET_TREE_FAIL errors=%0d", errors);
    $display("04J10_PACKET_RESET_TREE_PASS");
    $finish;
  end

  initial begin
    #10000;
    $fatal(1, "04J10_PACKET_RESET_TREE_TIMEOUT");
  end
endmodule
