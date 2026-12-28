module p4fab_async_packet_fifo_8_xpm #(
  parameter int DEPTH = 8192,
  parameter int COUNTER_WIDTH = 32
) (
  input logic wr_clk, input logic wr_aresetn,
  input logic [7:0] wr_data, input logic wr_valid,
  output logic wr_ready, input logic wr_last,
  input logic rd_clk, input logic rd_aresetn,
  output logic rd_frame_available, input logic rd_pop,
  output logic [7:0] rd_data, output logic rd_sop,
  output logic rd_eop, output logic rd_valid,
  output logic [COUNTER_WIDTH-1:0] committed_frames_wr,
  output logic [COUNTER_WIDTH-1:0] completed_frames_rd
);
  localparam int FRAME_PTR_W = $clog2(DEPTH) + 1;
  localparam int DATA_COUNT_W = $clog2(DEPTH) + 1;
  logic wr_in_frame;
  logic [FRAME_PTR_W-1:0] frame_wr_bin, frame_wr_gray;
  logic [FRAME_PTR_W-1:0] frame_rd_bin, frame_rd_gray;
  (* async_reg = "true" *) logic [FRAME_PTR_W-1:0] frame_wr_gray_r1;
  (* async_reg = "true" *) logic [FRAME_PTR_W-1:0] frame_wr_gray_r2;
  logic [9:0] fifo_din, fifo_dout;
  logic fifo_full, fifo_empty, fifo_overflow, fifo_underflow;
  logic fifo_wr_ack, fifo_data_valid, wr_rst_busy, rd_rst_busy;
  logic [DATA_COUNT_W-1:0] fifo_wr_data_count, fifo_rd_data_count;
  logic wr_fire, rd_fire;
  logic response_eop;
  logic [FRAME_PTR_W-1:0] frame_rd_gray_after_eop;

  function automatic [FRAME_PTR_W-1:0] bin_to_gray(
    input [FRAME_PTR_W-1:0] value);
    bin_to_gray = (value >> 1) ^ value;
  endfunction

  initial begin
    if (DEPTH != 8192 && DEPTH != 4096)
      $error("07d-5b evaluation FIFO requires DEPTH=8192 or 4096");
    if ((1 << $clog2(DEPTH)) != DEPTH)
      $error("07d-5b evaluation FIFO DEPTH must be a power of two");
  end

  assign fifo_din = {!wr_in_frame, wr_last, wr_data};
  assign wr_ready = !fifo_full && !wr_rst_busy && wr_aresetn;
  assign wr_fire = wr_valid && wr_ready;
  // XPM empty describes byte availability.  It is deliberately not exposed
  // as frame availability: only the separately synchronized EOP token does.
  // READ_MODE="std" returns the EOP one cycle after the request that consumed
  // it.  During that response cycle a held-high GEM RD is a request for the
  // successor frame, not the just-completed frame.  Qualify that request with
  // the post-EOP token so an unsynchronized/nonexistent successor is retained
  // by the pull adapter's boundary_read_pending state instead of over-read.
  assign response_eop = fifo_data_valid && fifo_dout[8];
  assign frame_rd_gray_after_eop = bin_to_gray(frame_rd_bin + 1'b1);
  assign rd_frame_available = ((response_eop ? frame_rd_gray_after_eop
                                             : frame_rd_gray) != frame_wr_gray_r2) &&
                              !fifo_empty && !rd_rst_busy && rd_aresetn;
  assign rd_fire = rd_pop && rd_frame_available && !fifo_empty;
  assign rd_data = fifo_dout[7:0];
  assign rd_eop = fifo_dout[8];
  assign rd_sop = fifo_dout[9];
  assign rd_valid = fifo_data_valid;

  // XPM reset is synchronous to wr_clk.  wr_aresetn is the fabric-domain
  // lifecycle reset and therefore is the authoritative FIFO reset.  Both
  // ports remain externally gated until XPM's domain-local reset-busy drops.
  xpm_fifo_async #(
    .FIFO_MEMORY_TYPE("block"), .ECC_MODE("no_ecc"),
    .RELATED_CLOCKS(0), .SIM_ASSERT_CHK(1), .CASCADE_HEIGHT(0),
    .FIFO_WRITE_DEPTH(DEPTH), .WRITE_DATA_WIDTH(10),
    .WR_DATA_COUNT_WIDTH(DATA_COUNT_W), .PROG_FULL_THRESH(DEPTH-4),
    .FULL_RESET_VALUE(0), .USE_ADV_FEATURES("1707"),
    .READ_MODE("std"), .FIFO_READ_LATENCY(1),
    .READ_DATA_WIDTH(10), .RD_DATA_COUNT_WIDTH(DATA_COUNT_W),
    .PROG_EMPTY_THRESH(4), .DOUT_RESET_VALUE("0"),
    .CDC_SYNC_STAGES(2), .WAKEUP_TIME(0)
  ) xpm_fifo (
    .sleep(1'b0), .rst(!wr_aresetn),
    .wr_clk, .wr_en(wr_fire), .din(fifo_din), .full(fifo_full),
    .prog_full(), .wr_data_count(fifo_wr_data_count), .overflow(fifo_overflow),
    .wr_rst_busy, .almost_full(), .wr_ack(fifo_wr_ack),
    .rd_clk, .rd_en(rd_fire), .dout(fifo_dout), .empty(fifo_empty),
    .prog_empty(), .rd_data_count(fifo_rd_data_count), .underflow(fifo_underflow),
    .rd_rst_busy, .almost_empty(), .data_valid(fifo_data_valid),
    .injectsbiterr(1'b0), .injectdbiterr(1'b0), .sbiterr(), .dbiterr()
  );

  always_ff @(posedge wr_clk or negedge wr_aresetn) begin
    if (!wr_aresetn) begin
      wr_in_frame <= 1'b0;
      frame_wr_bin <= '0;
      frame_wr_gray <= '0;
      committed_frames_wr <= '0;
    end else if (wr_fire) begin
      wr_in_frame <= !wr_last;
      if (wr_last) begin
        frame_wr_bin <= frame_wr_bin + 1'b1;
        frame_wr_gray <= bin_to_gray(frame_wr_bin + 1'b1);
        committed_frames_wr <= committed_frames_wr + 1'b1;
      end
    end
  end

  always_ff @(posedge rd_clk or negedge rd_aresetn) begin
    if (!rd_aresetn) begin
      frame_wr_gray_r1 <= '0;
      frame_wr_gray_r2 <= '0;
      frame_rd_bin <= '0;
      frame_rd_gray <= '0;
      completed_frames_rd <= '0;
    end else begin
      frame_wr_gray_r1 <= frame_wr_gray;
      frame_wr_gray_r2 <= frame_wr_gray_r1;
      if (fifo_data_valid && fifo_dout[8]) begin
        frame_rd_bin <= frame_rd_bin + 1'b1;
        frame_rd_gray <= bin_to_gray(frame_rd_bin + 1'b1);
        completed_frames_rd <= completed_frames_rd + 1'b1;
      end
    end
  end

`ifndef SYNTHESIS
  always_ff @(posedge wr_clk) if (wr_aresetn) begin
    assert (!fifo_overflow) else $fatal(1, "XPM FIFO overflow");
  end
  always_ff @(posedge rd_clk) if (rd_aresetn) begin
    assert (!fifo_underflow) else $fatal(1, "XPM FIFO underflow");
    assert (!(rd_pop && !rd_frame_available))
      else $fatal(1, "XPM packet FIFO pop without a complete frame");
  end
`endif
endmodule
