`timescale 1ns/1ps
module p4fab_counter_snapshot #(
  parameter int NUM_PORTS = 3
) (
  input  logic                        clk,
  input  logic                        aresetn,
  input  logic                        snapshot,

  input  logic [NUM_PORTS*64-1:0]     live_ingress_packets,
  input  logic [NUM_PORTS*64-1:0]     live_ingress_bytes,
  input  logic [NUM_PORTS*64-1:0]     live_egress_packets,
  input  logic [NUM_PORTS*64-1:0]     live_egress_bytes,
  input  logic [63:0]                 live_p4_drop_packets,
  input  logic [63:0]                 live_recirc_drop_packets,

  output logic [NUM_PORTS*64-1:0]     shadow_ingress_packets,
  output logic [NUM_PORTS*64-1:0]     shadow_ingress_bytes,
  output logic [NUM_PORTS*64-1:0]     shadow_egress_packets,
  output logic [NUM_PORTS*64-1:0]     shadow_egress_bytes,
  output logic [63:0]                 shadow_p4_drop_packets,
  output logic [63:0]                 shadow_recirc_drop_packets
);
  always_ff @(posedge clk or negedge aresetn) begin
    if (!aresetn) begin
      shadow_ingress_packets <= '0;
      shadow_ingress_bytes   <= '0;
      shadow_egress_packets  <= '0;
      shadow_egress_bytes    <= '0;
      shadow_p4_drop_packets <= '0;
      shadow_recirc_drop_packets <= '0;
    end else if (snapshot) begin
      shadow_ingress_packets <= live_ingress_packets;
      shadow_ingress_bytes   <= live_ingress_bytes;
      shadow_egress_packets  <= live_egress_packets;
      shadow_egress_bytes    <= live_egress_bytes;
      shadow_p4_drop_packets <= live_p4_drop_packets;
      shadow_recirc_drop_packets <= live_recirc_drop_packets;
    end
  end
endmodule
