`timescale 1ns/1ps
module p4fab_live_counters #(
  parameter int NUM_PORTS = 3,
  parameter bit EGRESS_COMMIT_MODE = 1'b0
) (
  input  logic                        clk,
  input  logic                        aresetn,
  input  logic                        clear,
  // Start a new interval: the live values restart from the events of this edge instead of from zero.
  // Asserted together with the SNAPSHOT of the ending interval, so every event is in exactly one interval.
  input  logic                        restart,

  input  logic [NUM_PORTS-1:0]        ingress_tvalid,
  input  logic [NUM_PORTS-1:0]        ingress_tready,
  input  logic [NUM_PORTS-1:0]        ingress_tlast,
  input  logic [NUM_PORTS*16-1:0]     ingress_packet_length,

  input  logic [NUM_PORTS-1:0]        egress_tvalid,
  input  logic [NUM_PORTS-1:0]        egress_tready,
  input  logic [NUM_PORTS-1:0]        egress_tlast,
  input  logic [NUM_PORTS*4-1:0]      egress_tkeep,

  input  logic [NUM_PORTS-1:0]        egress_commit_valid,
  input  logic [15:0]                 egress_commit_bytes,

  input  logic                        p4_drop_pulse,
  input  logic                        recirc_drop_pulse,

  output logic [NUM_PORTS*64-1:0]     ingress_packets,
  output logic [NUM_PORTS*64-1:0]     ingress_bytes,
  output logic [NUM_PORTS*64-1:0]     egress_packets,
  output logic [NUM_PORTS*64-1:0]     egress_bytes,
  output logic [63:0]                 p4_drop_packets,
  output logic [63:0]                 recirc_drop_packets
);
  logic [63:0] egress_frame_bytes [0:NUM_PORTS-1];

  function automatic [2:0] keep_byte_count(input logic [3:0] keep);
    keep_byte_count = keep[0] + keep[1] + keep[2] + keep[3];
  endfunction

  // The value that an event of this edge adds to.
  function automatic [63:0] base(input logic [63:0] live);
    base = restart ? 64'd0 : live;
  endfunction

  always_ff @(posedge clk or negedge aresetn) begin
    if (!aresetn) begin
      ingress_packets <= '0;
      ingress_bytes   <= '0;
      egress_packets  <= '0;
      egress_bytes    <= '0;
      p4_drop_packets <= '0;
      recirc_drop_packets <= '0;
      for (int p = 0; p < NUM_PORTS; p++)
        egress_frame_bytes[p] <= '0;
    end else if (clear) begin
      ingress_packets <= '0;
      ingress_bytes   <= '0;
      egress_packets  <= '0;
      egress_bytes    <= '0;
      p4_drop_packets <= '0;
      recirc_drop_packets <= '0;
      for (int p = 0; p < NUM_PORTS; p++)
        egress_frame_bytes[p] <= '0;
    end else begin
      if (restart) begin
        // The events below override these values.  egress_frame_bytes is kept: a frame that is still
        // in progress counts with all its bytes in the interval in which it completes.
        ingress_packets <= '0;
        ingress_bytes   <= '0;
        egress_packets  <= '0;
        egress_bytes    <= '0;
        p4_drop_packets <= '0;
        recirc_drop_packets <= '0;
      end

      for (int p = 0; p < NUM_PORTS; p++) begin
        if (ingress_tvalid[p] && ingress_tready[p] && ingress_tlast[p]) begin
          ingress_packets[p*64 +: 64] <= base(ingress_packets[p*64 +: 64]) + 64'd1;
          ingress_bytes[p*64 +: 64] <= base(ingress_bytes[p*64 +: 64]) +
                                              ingress_packet_length[p*16 +: 16];
        end

        if (EGRESS_COMMIT_MODE && egress_commit_valid[p]) begin
          egress_packets[p*64 +: 64] <= base(egress_packets[p*64 +: 64]) + 64'd1;
          egress_bytes[p*64 +: 64] <= base(egress_bytes[p*64 +: 64]) +
                                      egress_commit_bytes;
          egress_frame_bytes[p] <= '0;
        end else if (!EGRESS_COMMIT_MODE && egress_tvalid[p] && egress_tready[p]) begin
          if (egress_tlast[p]) begin
            egress_packets[p*64 +: 64] <= base(egress_packets[p*64 +: 64]) + 64'd1;
            egress_bytes[p*64 +: 64] <= base(egress_bytes[p*64 +: 64]) +
                                        egress_frame_bytes[p] +
                                        keep_byte_count(egress_tkeep[p*4 +: 4]);
            egress_frame_bytes[p] <= '0;
          end else begin
            egress_frame_bytes[p] <= egress_frame_bytes[p] +
                                      keep_byte_count(egress_tkeep[p*4 +: 4]);
          end
        end
      end

      if (p4_drop_pulse)
        p4_drop_packets <= base(p4_drop_packets) + 64'd1;
      if (recirc_drop_pulse)
        recirc_drop_packets <= base(recirc_drop_packets) + 64'd1;
    end
  end
endmodule
