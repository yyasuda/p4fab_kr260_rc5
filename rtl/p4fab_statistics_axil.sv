`timescale 1ns/1ps
module p4fab_statistics_axil #(
  parameter int NUM_PORTS = 3,
  parameter int ADDR_WIDTH = 12
) (
  input  logic                        clk,
  input  logic                        aresetn,

  input  logic [ADDR_WIDTH-1:0]       s_axi_awaddr,
  input  logic                        s_axi_awvalid,
  output logic                        s_axi_awready,
  input  logic [31:0]                 s_axi_wdata,
  input  logic [3:0]                  s_axi_wstrb,
  input  logic                        s_axi_wvalid,
  output logic                        s_axi_wready,
  output logic [1:0]                  s_axi_bresp,
  output logic                        s_axi_bvalid,
  input  logic                        s_axi_bready,

  input  logic [ADDR_WIDTH-1:0]       s_axi_araddr,
  input  logic                        s_axi_arvalid,
  output logic                        s_axi_arready,
  output logic [31:0]                 s_axi_rdata,
  output logic [1:0]                  s_axi_rresp,
  output logic                        s_axi_rvalid,
  input  logic                        s_axi_rready,

  input  logic [NUM_PORTS*64-1:0]     shadow_ingress_packets,
  input  logic [NUM_PORTS*64-1:0]     shadow_ingress_bytes,
  input  logic [NUM_PORTS*64-1:0]     shadow_egress_packets,
  input  logic [NUM_PORTS*64-1:0]     shadow_egress_bytes,
  input  logic [63:0]                 shadow_p4_drop_packets,
  input  logic [63:0]                 shadow_recirc_drop_packets,

  // CONTROL 01: snapshot.  10: clear.  11: snapshot and restart on the same edge.
  output logic                        snapshot_pulse,
  output logic                        clear_pulse,
  output logic                        restart_pulse
);
  logic                  aw_stored;
  logic [ADDR_WIDTH-1:0] awaddr_stored;
  logic                  w_stored;
  logic [31:0]           wdata_stored;
  logic [3:0]            wstrb_stored;

  wire aw_fire = s_axi_awvalid && s_axi_awready;
  wire w_fire  = s_axi_wvalid && s_axi_wready;
  wire have_aw = aw_stored || aw_fire;
  wire have_w  = w_stored || w_fire;
  wire write_commit = !s_axi_bvalid && have_aw && have_w;

  wire [ADDR_WIDTH-1:0] commit_addr = aw_stored ? awaddr_stored : s_axi_awaddr;
  wire [31:0]           commit_data = w_stored ? wdata_stored : s_axi_wdata;
  wire [3:0]            commit_strb = w_stored ? wstrb_stored : s_axi_wstrb;

  assign s_axi_awready = aresetn && !aw_stored && !s_axi_bvalid;
  assign s_axi_wready  = aresetn && !w_stored  && !s_axi_bvalid;
  assign s_axi_bresp   = 2'b00;
  assign s_axi_arready = aresetn && (!s_axi_rvalid || s_axi_rready);
  assign s_axi_rresp   = 2'b00;

  function automatic [31:0] read_register(input logic [ADDR_WIDTH-1:0] addr);
    logic [ADDR_WIDTH-1:0] port_base;
    begin
      read_register = 32'd0;
      for (int p = 0; p < NUM_PORTS; p++) begin
        port_base = 12'h020 + p * 12'h020;
        case (addr - port_base)
          12'h000: if (addr == port_base + 12'h000)
            read_register = shadow_ingress_packets[p*64 +: 32];
          12'h004: if (addr == port_base + 12'h004)
            read_register = shadow_ingress_packets[p*64+32 +: 32];
          12'h008: if (addr == port_base + 12'h008)
            read_register = shadow_ingress_bytes[p*64 +: 32];
          12'h00c: if (addr == port_base + 12'h00c)
            read_register = shadow_ingress_bytes[p*64+32 +: 32];
          12'h010: if (addr == port_base + 12'h010)
            read_register = shadow_egress_packets[p*64 +: 32];
          12'h014: if (addr == port_base + 12'h014)
            read_register = shadow_egress_packets[p*64+32 +: 32];
          12'h018: if (addr == port_base + 12'h018)
            read_register = shadow_egress_bytes[p*64 +: 32];
          12'h01c: if (addr == port_base + 12'h01c)
            read_register = shadow_egress_bytes[p*64+32 +: 32];
          default: ;
        endcase
      end
      case (addr)
        12'h008: read_register = shadow_recirc_drop_packets[31:0];
        12'h00c: read_register = shadow_recirc_drop_packets[63:32];
        12'h010: read_register = shadow_p4_drop_packets[31:0];
        12'h014: read_register = shadow_p4_drop_packets[63:32];
        default: ;
      endcase
    end
  endfunction

  always_ff @(posedge clk or negedge aresetn) begin
    if (!aresetn) begin
      aw_stored     <= 1'b0;
      awaddr_stored <= '0;
      w_stored      <= 1'b0;
      wdata_stored  <= '0;
      wstrb_stored  <= '0;
      s_axi_bvalid  <= 1'b0;
      snapshot_pulse <= 1'b0;
      clear_pulse    <= 1'b0;
      restart_pulse  <= 1'b0;
    end else begin
      snapshot_pulse <= 1'b0;
      clear_pulse    <= 1'b0;
      restart_pulse  <= 1'b0;

      if (s_axi_bvalid && s_axi_bready)
        s_axi_bvalid <= 1'b0;

      if (write_commit) begin
        aw_stored    <= 1'b0;
        w_stored     <= 1'b0;
        s_axi_bvalid <= 1'b1;
        if (commit_addr == '0 && commit_strb[0]) begin
          case (commit_data[1:0])
            2'b01: snapshot_pulse <= 1'b1;
            2'b10: clear_pulse <= 1'b1;
            2'b11: begin
              snapshot_pulse <= 1'b1;
              restart_pulse  <= 1'b1;
            end
            default: ;
          endcase
        end
      end else begin
        if (aw_fire) begin
          aw_stored     <= 1'b1;
          awaddr_stored <= s_axi_awaddr;
        end
        if (w_fire) begin
          w_stored     <= 1'b1;
          wdata_stored <= s_axi_wdata;
          wstrb_stored <= s_axi_wstrb;
        end
      end
    end
  end

  always_ff @(posedge clk or negedge aresetn) begin
    if (!aresetn) begin
      s_axi_rvalid <= 1'b0;
      s_axi_rdata  <= 32'd0;
    end else if (s_axi_arvalid && s_axi_arready) begin
      s_axi_rdata  <= read_register(s_axi_araddr);
      s_axi_rvalid <= 1'b1;
    end else if (s_axi_rvalid && s_axi_rready) begin
      s_axi_rvalid <= 1'b0;
    end
  end
endmodule
