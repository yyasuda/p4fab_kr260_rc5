`timescale 1ns/1ps
module p4fab_pause_watermark_runtime #(
  parameter integer NUM_BANKS = 32
) (
  input wire rx_clk, input wire rx_rst,
  input wire [$clog2(NUM_BANKS+1)-1:0] free_banks,
  input wire [5:0] xoff_occupied,
  input wire [5:0] xon_occupied,
  output reg pause_req_rx
);
  wire [$clog2(NUM_BANKS+1)-1:0] occupied_banks = NUM_BANKS - free_banks;
  always @(posedge rx_clk) begin
    if (rx_rst) pause_req_rx <= 1'b0;
    else if (!pause_req_rx && occupied_banks >= xoff_occupied) pause_req_rx <= 1'b1;
    else if (pause_req_rx && occupied_banks <= xon_occupied) pause_req_rx <= 1'b0;
  end
endmodule
