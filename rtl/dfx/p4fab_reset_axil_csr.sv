`timescale 1ns/1ps
module p4fab_reset_axil_csr #(
  parameter logic [31:0] GENERATION = 32'h07d60001,
  parameter logic [31:0] CSR_ABI = 32'h52535431
) (
  input logic s_axi_aclk, input logic s_axi_aresetn,
  input logic [11:0] s_axi_awaddr, input logic s_axi_awvalid, output logic s_axi_awready,
  input logic [31:0] s_axi_wdata, input logic [3:0] s_axi_wstrb,
  input logic s_axi_wvalid, output logic s_axi_wready,
  output logic [1:0] s_axi_bresp, output logic s_axi_bvalid, input logic s_axi_bready,
  input logic [11:0] s_axi_araddr, input logic s_axi_arvalid, output logic s_axi_arready,
  output logic [31:0] s_axi_rdata, output logic [1:0] s_axi_rresp,
  output logic s_axi_rvalid, input logic s_axi_rready,
  input logic done_toggle_async, input logic [31:0] sequence_gray_async,
  output logic request_toggle
);
  logic aw_stored, w_stored;
  logic [11:0] awaddr_stored;
  logic [31:0] wdata_stored;
  logic [3:0] wstrb_stored;
  (* ASYNC_REG = "TRUE" *) logic done_sync1, done_sync2;
  (* ASYNC_REG = "TRUE" *) logic [31:0] seq_gray_sync1, seq_gray_sync2;
  logic [31:0] sequence_binary;

  wire busy = request_toggle != done_sync2;
  wire aw_fire = s_axi_awvalid && s_axi_awready;
  wire w_fire = s_axi_wvalid && s_axi_wready;
  wire write_commit = !s_axi_bvalid && (aw_stored || aw_fire) && (w_stored || w_fire);
  wire [11:0] commit_addr = aw_stored ? awaddr_stored : s_axi_awaddr;
  wire [31:0] commit_data = w_stored ? wdata_stored : s_axi_wdata;
  wire [3:0] commit_strb = w_stored ? wstrb_stored : s_axi_wstrb;

  assign s_axi_awready = s_axi_aresetn && !aw_stored && !s_axi_bvalid;
  assign s_axi_wready = s_axi_aresetn && !w_stored && !s_axi_bvalid;
  assign s_axi_bresp = 2'b00;
  assign s_axi_arready = s_axi_aresetn && (!s_axi_rvalid || s_axi_rready);
  assign s_axi_rresp = 2'b00;

  function automatic [31:0] gray_to_binary(input [31:0] gray);
    integer i;
    begin
      gray_to_binary[31] = gray[31];
      for (i=30; i>=0; i=i-1) gray_to_binary[i] = gray_to_binary[i+1] ^ gray[i];
    end
  endfunction

  always_ff @(posedge s_axi_aclk) begin
    done_sync1 <= done_toggle_async; done_sync2 <= done_sync1;
    seq_gray_sync1 <= sequence_gray_async; seq_gray_sync2 <= seq_gray_sync1;
    sequence_binary <= gray_to_binary(seq_gray_sync2);
    if (!s_axi_aresetn) begin
      aw_stored <= 0; w_stored <= 0; s_axi_bvalid <= 0; request_toggle <= 0;
      s_axi_rvalid <= 0; s_axi_rdata <= 0;
    end else begin
      if (s_axi_bvalid && s_axi_bready) s_axi_bvalid <= 0;
      if (write_commit) begin
        aw_stored <= 0; w_stored <= 0; s_axi_bvalid <= 1;
        if (commit_addr == 12'h000 && commit_strb[0] && commit_data[0] && !busy)
          request_toggle <= ~request_toggle;
      end else begin
        if (aw_fire) begin aw_stored <= 1; awaddr_stored <= s_axi_awaddr; end
        if (w_fire) begin w_stored <= 1; wdata_stored <= s_axi_wdata; wstrb_stored <= s_axi_wstrb; end
      end
      if (s_axi_arvalid && s_axi_arready) begin
        case (s_axi_araddr)
          12'h004: s_axi_rdata <= {29'd0, !busy, busy, 1'b0};
          12'h008: s_axi_rdata <= sequence_binary;
          12'h00c: s_axi_rdata <= GENERATION;
          12'h010: s_axi_rdata <= CSR_ABI;
          default: s_axi_rdata <= 0;
        endcase
        s_axi_rvalid <= 1;
      end else if (s_axi_rvalid && s_axi_rready) s_axi_rvalid <= 0;
    end
  end
endmodule
