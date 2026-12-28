`timescale 1ns/1ps
module tb_p4fab_rx_frame_store_timestamp;
  localparam int MAX_FRAME_BYTES = 16;
  localparam int NUM_BANKS = 3;

  logic clk = 0;
  logic aresetn = 0;
  logic [7:0] rx_tdata = 0;
  logic rx_tvalid = 0, rx_tlast = 0, rx_tuser = 0;
  logic [63:0] rx_ingress_timestamp = 0;
  logic [31:0] m_axis_tdata;
  logic [3:0] m_axis_tkeep;
  logic m_axis_tvalid, m_axis_tready = 1, m_axis_tlast;
  logic [15:0] m_axis_packet_length;
  logic [63:0] m_axis_ingress_timestamp;
  logic [31:0] rx_frames, rx_bytes, rx_accepted_frames;
  logic [31:0] rx_busy_drop_frames, rx_overflow_drop_frames, rx_bad_frames;
  logic [31:0] current_level_bytes, max_level_bytes;
  logic [1:0] committed_frames, free_banks;
  logic [5:0] bank_states;

  p4fab_rx_frame_store_8to32 #(
    .MAX_FRAME_BYTES(MAX_FRAME_BYTES), .NUM_BANKS(NUM_BANKS)
  ) dut (.*);

  always #4 clk = ~clk;

  byte expected_bytes[$];
  int expected_lengths[$];
  logic [63:0] expected_timestamps[$];
  int frame_pos = 0;
  int errors = 0;
  int output_frames = 0;
  int level_before;
  logic held_valid, held_ready, held_last;
  logic [31:0] held_data;
  logic [3:0] held_keep;
  logic [15:0] held_length;
  logic [63:0] held_timestamp;
  int discarded_length;
  logic [63:0] discarded_timestamp;

  function automatic [7:0] frame_byte(input int tag, input int index);
    frame_byte = (tag * 8'h29 + index * 8'h0b) & 8'hff;
  endfunction

  task automatic expect_frame(input int len, input int tag,
                              input logic [63:0] timestamp);
    expected_lengths.push_back(len);
    expected_timestamps.push_back(timestamp);
    for (int n = 0; n < len; n++)
      expected_bytes.push_back(frame_byte(tag, n));
  endtask

  task automatic send_frame(input int len, input int tag,
                            input logic [63:0] timestamp,
                            input bit bad, input bit expect_output);
    if (expect_output)
      expect_frame(len, tag, timestamp);
    for (int n = 0; n < len; n++) begin
      @(negedge clk);
      rx_tdata = frame_byte(tag, n);
      rx_tvalid = 1;
      rx_tlast = (n == len-1);
      rx_tuser = bad && (n == len-1);
      rx_ingress_timestamp = timestamp + n; // Only the first value may stick.
    end
    @(negedge clk);
    rx_tvalid = 0;
    rx_tlast = 0;
    rx_tuser = 0;
    rx_ingress_timestamp = 64'hdead_dead_dead_dead;
  endtask

  task automatic apply_reset;
    @(negedge clk);
    aresetn = 0;
    rx_tvalid = 0;
    rx_tlast = 0;
    rx_tuser = 0;
    m_axis_tready = 1;
    expected_bytes.delete();
    expected_lengths.delete();
    expected_timestamps.delete();
    frame_pos = 0;
    repeat (3) @(negedge clk);
    aresetn = 1;
    repeat (2) @(posedge clk);
  endtask

  task automatic wait_empty;
    int guard = 0;
    while ((expected_lengths.size() != 0 || m_axis_tvalid ||
            committed_frames != 0 || current_level_bytes != 0) && guard < 2000) begin
      @(posedge clk);
      guard++;
    end
    if (guard == 2000) begin
      $display("ERROR wait_empty timeout");
      errors++;
    end
    repeat (2) @(posedge clk);
  endtask

  always @(posedge clk) begin
    if (!aresetn) begin
      held_valid <= 0;
      held_ready <= 0;
      held_data <= 0;
      held_keep <= 0;
      held_last <= 0;
      held_length <= 0;
      held_timestamp <= 0;
    end else begin
      if (held_valid && !held_ready &&
          (!m_axis_tvalid || m_axis_tdata !== held_data ||
           m_axis_tkeep !== held_keep || m_axis_tlast !== held_last ||
           m_axis_packet_length !== held_length ||
           m_axis_ingress_timestamp !== held_timestamp)) begin
        $display("ERROR output changed under backpressure");
        errors++;
      end
      held_valid <= m_axis_tvalid;
      held_ready <= m_axis_tready;
      held_data <= m_axis_tdata;
      held_keep <= m_axis_tkeep;
      held_last <= m_axis_tlast;
      held_length <= m_axis_packet_length;
      held_timestamp <= m_axis_ingress_timestamp;

      if (m_axis_tvalid) begin
        if (expected_lengths.size() == 0) begin
          $display("ERROR invalid timestamp/data became visible ts=%h",
                   m_axis_ingress_timestamp);
          errors++;
        end else begin
          if (m_axis_packet_length != expected_lengths[0]) begin
            $display("ERROR length got=%0d expected=%0d",
                     m_axis_packet_length, expected_lengths[0]);
            errors++;
          end
          if (m_axis_ingress_timestamp !== expected_timestamps[0]) begin
            $display("ERROR timestamp got=%h expected=%h",
                     m_axis_ingress_timestamp, expected_timestamps[0]);
            errors++;
          end
        end
      end

      if (m_axis_tvalid && m_axis_tready && expected_lengths.size() != 0) begin
        int valid_bytes;
        case (m_axis_tkeep)
          4'b0001: valid_bytes = 1;
          4'b0011: valid_bytes = 2;
          4'b0111: valid_bytes = 3;
          4'b1111: valid_bytes = 4;
          default: begin valid_bytes = 0; errors++; end
        endcase
        if (!m_axis_tlast && m_axis_tkeep != 4'b1111) begin
          $display("ERROR partial non-final TKEEP=%b", m_axis_tkeep);
          errors++;
        end
        for (int lane = 0; lane < valid_bytes; lane++) begin
          byte expected;
          expected = expected_bytes.pop_front();
          if (m_axis_tdata[8*lane +: 8] !== expected) begin
            $display("ERROR data frame_pos=%0d lane=%0d", frame_pos, lane);
            errors++;
          end
          frame_pos++;
        end
        if (m_axis_tlast !== (frame_pos == expected_lengths[0])) begin
          $display("ERROR TLAST pos=%0d len=%0d", frame_pos, expected_lengths[0]);
          errors++;
        end
        if (m_axis_tlast) begin
          discarded_length = expected_lengths.pop_front();
          discarded_timestamp = expected_timestamps.pop_front();
          frame_pos = 0;
          output_frames++;
        end
      end
    end
  end

  initial begin
    #1000000 $fatal(1, "TIMEOUT");
  end

  initial begin
    apply_reset();

    // Single-beat, multi-beat, and immediate back-to-back frames.
    send_frame(1, 1, 64'h100, 0, 1);
    send_frame(7, 2, 64'h200, 0, 1);
    send_frame(8, 3, 64'h300, 0, 1);
    wait_empty();

    // Three banks retain timestamp/order while output is blocked.  The fourth
    // frame is a busy drop and must never expose its timestamp.
    apply_reset();
    m_axis_tready = 0;
    send_frame(5, 10, 64'h1000, 0, 1);
    send_frame(6, 11, 64'h1100, 0, 1);
    send_frame(7, 12, 64'h1200, 0, 1);
    level_before = current_level_bytes;
    send_frame(4, 13, 64'hbad0, 0, 0);
    if (rx_busy_drop_frames != 1 || current_level_bytes != level_before) begin
      $display("ERROR busy-drop accounting");
      errors++;
    end
    repeat (5) @(negedge clk);
    m_axis_tready = 1;
    wait_empty();

    // Stall in the middle of a packet, while another bank is committed.
    apply_reset();
    m_axis_tready = 0;
    send_frame(15, 20, 64'h2000, 0, 1);
    send_frame(9, 21, 64'h2100, 0, 1);
    wait(m_axis_tvalid && !m_axis_tlast);
    @(negedge clk); m_axis_tready = 1;
    @(negedge clk); m_axis_tready = 0;
    repeat (7) @(negedge clk);
    m_axis_tready = 1;
    wait_empty();

    // Bad and overflow rollback, followed by bank reuse with unique values.
    send_frame(6, 30, 64'hdead0001, 1, 0);
    send_frame(17, 31, 64'hdead0002, 0, 0);
    send_frame(4, 32, 64'h3200, 0, 1);
    send_frame(16, 33, 64'h3300, 0, 1);
    wait_empty();
    if (rx_bad_frames != 1 || rx_overflow_drop_frames != 1) begin
      $display("ERROR rollback counters bad=%0d overflow=%0d",
               rx_bad_frames, rx_overflow_drop_frames);
      errors++;
    end

    // Reset during capture and drain; stale bank metadata must not reappear.
    apply_reset();
    for (int n = 0; n < 5; n++) begin
      @(negedge clk);
      rx_tdata = frame_byte(40, n);
      rx_tvalid = 1;
      rx_tlast = 0;
      rx_ingress_timestamp = 64'hdead0040 + n;
    end
    apply_reset();
    send_frame(5, 41, 64'h4100, 0, 1);
    wait_empty();

    m_axis_tready = 0;
    send_frame(10, 42, 64'h4200, 0, 1);
    wait(m_axis_tvalid);
    apply_reset();
    send_frame(3, 43, 64'h4300, 0, 1);
    wait_empty();

    if (current_level_bytes != 0 || committed_frames != 0 ||
        free_banks != NUM_BANKS || expected_bytes.size() != 0 ||
        expected_lengths.size() != 0 || expected_timestamps.size() != 0) begin
      $display("ERROR final state level=%0d committed=%0d free=%0d",
               current_level_bytes, committed_frames, free_banks);
      errors++;
    end
    if (errors)
      $fatal(1, "04H1_RX_FRAME_STORE_TIMESTAMP_FAIL errors=%0d", errors);
    $display("04H1_RX_FRAME_STORE_TIMESTAMP_PASS frames=%0d", output_frames);
    $finish;
  end
endmodule
