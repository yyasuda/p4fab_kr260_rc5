`timescale 1ns/1ps
module p4fab_dataplane_reset_controller #(
  parameter int HOLD_CYCLES = 256,
  parameter int COUNTER_WIDTH = $clog2(HOLD_CYCLES)
) (
  input  logic        dataplane_clk,
  input  logic        clocks_locked,
  input  logic        request_toggle_async,
  output logic        dataplane_resetn,
  output logic        done_toggle,
  output logic [31:0] sequence_gray
);
  (* ASYNC_REG = "TRUE" *) logic request_sync1, request_sync2;
  logic request_seen;
  logic [COUNTER_WIDTH-1:0] hold_count;
  logic [31:0] sequence_binary;

  initial begin
    request_sync1 = 0; request_sync2 = 0; request_seen = 0;
    dataplane_resetn = 0; done_toggle = 0; hold_count = 0;
    sequence_binary = 0; sequence_gray = 0;
  end

  always_ff @(posedge dataplane_clk) begin
    request_sync1 <= request_toggle_async;
    request_sync2 <= request_sync1;
  end

  always_ff @(posedge dataplane_clk or negedge clocks_locked) begin
    if (!clocks_locked) begin
      dataplane_resetn <= 1'b0;
      hold_count <= '0;
    end else begin
      if (request_sync2 != request_seen) begin
        request_seen <= request_sync2;
        dataplane_resetn <= 1'b0;
        hold_count <= '0;
      end else if (!dataplane_resetn) begin
        if (hold_count == HOLD_CYCLES-1) begin
          dataplane_resetn <= 1'b1;
          done_toggle <= request_seen;
          sequence_binary <= sequence_binary + 1'b1;
          sequence_gray <= ((sequence_binary + 1'b1) >> 1) ^ (sequence_binary + 1'b1);
        end else begin
          hold_count <= hold_count + 1'b1;
        end
      end
    end
  end
endmodule
