`timescale 1ns/1ps
// Source-held mailbox.  src_bundle must remain stable from src_send until
// src_done.  The destination deliberately waits one extra clock after the
// synchronized request edge before capturing the bundled data.
module p4fab_pause_config_cdc #(
  parameter integer WIDTH = 12,
  parameter [WIDTH-1:0] RESET_VALUE = {WIDTH{1'b0}}
) (
  input  wire             src_clk,
  input  wire             src_resetn,
  input  wire [WIDTH-1:0] src_bundle,
  input  wire             src_send,
  output wire             src_busy,
  output reg              src_done,
  input  wire             dst_clk,
  input  wire             dst_resetn,
  output reg  [WIDTH-1:0] dst_bundle,
  output reg              dst_update
);
  reg req_toggle;
  reg ack_toggle;
  reg [WIDTH-1:0] held_bundle;
  (* ASYNC_REG = "TRUE" *) reg req_meta, req_sync;
  (* ASYNC_REG = "TRUE" *) reg ack_meta, ack_sync;
  reg ack_seen;
  reg req_seen;
  reg capture_pending;

  assign src_busy = req_toggle != ack_sync;

  always @(posedge src_clk) begin
    if (!src_resetn) begin
      req_toggle <= 1'b0;
      held_bundle <= RESET_VALUE;
      ack_meta <= 1'b0;
      ack_sync <= 1'b0;
      ack_seen <= 1'b0;
      src_done <= 1'b0;
    end else begin
      ack_meta <= ack_toggle;
      ack_sync <= ack_meta;
      src_done <= 1'b0;
      if (src_send && !src_busy) begin
        held_bundle <= src_bundle;
        req_toggle <= ~req_toggle;
      end
      if (ack_sync != ack_seen) begin
        ack_seen <= ack_sync;
        src_done <= 1'b1;
      end
    end
  end

  always @(posedge dst_clk) begin
    if (!dst_resetn) begin
      req_meta <= 1'b0;
      req_sync <= 1'b0;
      req_seen <= 1'b0;
      capture_pending <= 1'b0;
      ack_toggle <= 1'b0;
      dst_bundle <= RESET_VALUE;
      dst_update <= 1'b0;
    end else begin
      req_meta <= req_toggle;
      req_sync <= req_meta;
      dst_update <= 1'b0;
      if (!capture_pending && req_sync != req_seen) begin
        capture_pending <= 1'b1;
      end else if (capture_pending) begin
        dst_bundle <= held_bundle;
        dst_update <= 1'b1;
        req_seen <= req_sync;
        ack_toggle <= req_sync;
        capture_pending <= 1'b0;
      end
    end
  end
endmodule
