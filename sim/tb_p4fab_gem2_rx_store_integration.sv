`timescale 1ns/1ps

module tb_p4fab_gem2_rx_store_integration;
  localparam int MAX_FRAME_BYTES = 80;

  logic clk = 1'b0;
  logic aresetn = 1'b0;
  logic [7:0] gmii_txd = '0;
  logic gmii_tx_en = 1'b0;
  logic gmii_tx_er = 1'b0;

  logic [7:0] fe_tdata;
  logic fe_tvalid;
  logic fe_tlast;
  logic fe_tuser;
  logic [31:0] fe_accepted_frames;
  logic [31:0] fe_dropped_bad_preamble;
  logic [31:0] fe_dropped_runt;
  logic [31:0] fe_tx_er_frames;

  logic [31:0] m_axis_tdata;
  logic [3:0] m_axis_tkeep;
  logic m_axis_tvalid;
  logic m_axis_tready = 1'b1;
  logic m_axis_tlast;
  logic [15:0] m_axis_packet_length;
  logic [63:0] m_axis_ingress_timestamp;
  logic [63:0] ingress_timestamp = 64'h0123_4567_89ab_cdef;

  logic [31:0] store_rx_frames;
  logic [31:0] store_rx_bytes;
  logic [31:0] store_accepted_frames;
  logic [31:0] store_busy_drop_frames;
  logic [31:0] store_overflow_drop_frames;
  logic [31:0] store_bad_frames;
  logic [31:0] current_level_bytes;
  logic [31:0] max_level_bytes;
  logic [1:0] committed_frames;
  logic [1:0] free_banks;
  logic [5:0] bank_states;

  logic [7:0] axis_bytes [0:15][0:255];
  integer axis_lengths [0:15];
  integer axis_beats [0:15];
  logic [3:0] axis_final_keep [0:15];
  integer axis_packet_length [0:15];
  integer axis_frame_count = 0;
  integer axis_current_bytes = 0;
  integer axis_current_beats = 0;
  integer axis_current_packet_length = 0;
  integer monitor_failures = 0;
  integer failures = 0;

  always #4 clk = ~clk;

  p4fab_gem2_gmii_rx_frontend u_frontend (
    .gmii_tx_clk(clk), .aresetn,
    .gmii_txd, .gmii_tx_en, .gmii_tx_er,
    .rx_tdata(fe_tdata), .rx_tvalid(fe_tvalid),
    .rx_tlast(fe_tlast), .rx_tuser(fe_tuser),
    .accepted_frames(fe_accepted_frames),
    .dropped_bad_preamble(fe_dropped_bad_preamble),
    .dropped_runt(fe_dropped_runt), .tx_er_frames(fe_tx_er_frames)
  );

  p4fab_rx_frame_store_8to32 #(
    .MAX_FRAME_BYTES(MAX_FRAME_BYTES), .NUM_BANKS(3), .COUNTER_WIDTH(32)
  ) u_store (
    .clk, .aresetn,
    .rx_tdata(fe_tdata), .rx_tvalid(fe_tvalid),
    .rx_tlast(fe_tlast), .rx_tuser(fe_tuser),
    .rx_ingress_timestamp(ingress_timestamp),
    .m_axis_tdata, .m_axis_tkeep, .m_axis_tvalid, .m_axis_tready,
    .m_axis_tlast, .m_axis_packet_length, .m_axis_ingress_timestamp,
    .rx_frames(store_rx_frames), .rx_bytes(store_rx_bytes),
    .rx_accepted_frames(store_accepted_frames),
    .rx_busy_drop_frames(store_busy_drop_frames),
    .rx_overflow_drop_frames(store_overflow_drop_frames),
    .rx_bad_frames(store_bad_frames),
    .current_level_bytes, .max_level_bytes,
    .committed_frames, .free_banks, .bank_states
  );

  always @(posedge clk) begin
    if (aresetn && m_axis_tvalid && m_axis_tready) begin
      if (axis_current_beats == 0)
        axis_current_packet_length = m_axis_packet_length;
      else if (m_axis_packet_length != axis_current_packet_length) begin
        $error("packet_length changed within frame: %0d -> %0d",
               axis_current_packet_length, m_axis_packet_length);
        monitor_failures = monitor_failures + 1;
      end

      if (!m_axis_tlast && m_axis_tkeep != 4'b1111) begin
        $error("non-final TKEEP=%b", m_axis_tkeep);
        monitor_failures = monitor_failures + 1;
      end

      for (integer lane = 0; lane < 4; lane++) begin
        if (m_axis_tkeep[lane]) begin
          axis_bytes[axis_frame_count][axis_current_bytes] =
            m_axis_tdata[8*lane +: 8];
          axis_current_bytes = axis_current_bytes + 1;
        end
      end
      axis_current_beats = axis_current_beats + 1;

      if (m_axis_tlast) begin
        axis_lengths[axis_frame_count] = axis_current_bytes;
        axis_beats[axis_frame_count] = axis_current_beats;
        axis_final_keep[axis_frame_count] = m_axis_tkeep;
        axis_packet_length[axis_frame_count] = axis_current_packet_length;
        axis_frame_count = axis_frame_count + 1;
        axis_current_bytes = 0;
        axis_current_beats = 0;
        axis_current_packet_length = 0;
      end
    end
  end

  task automatic drive_byte(input logic [7:0] data, input logic er);
    @(negedge clk);
    gmii_txd = data;
    gmii_tx_en = 1'b1;
    gmii_tx_er = er;
  endtask

  task automatic end_frame;
    @(negedge clk);
    gmii_txd = 8'h00;
    gmii_tx_en = 1'b0;
    gmii_tx_er = 1'b0;
    repeat (3) @(negedge clk);
  endtask

  task automatic strict_header;
    for (integer i = 0; i < 7; i++)
      drive_byte(8'h55, 1'b0);
    drive_byte(8'hd5, 1'b0);
  endtask

  task automatic reset_dut;
    @(negedge clk);
    aresetn = 1'b0;
    gmii_txd = '0;
    gmii_tx_en = 1'b0;
    gmii_tx_er = 1'b0;
    @(negedge clk);
    m_axis_tready = 1'b1;
    repeat (3) @(negedge clk);
    axis_frame_count = 0;
    axis_current_bytes = 0;
    axis_current_beats = 0;
    axis_current_packet_length = 0;
    monitor_failures = 0;
    aresetn = 1'b1;
    repeat (3) @(negedge clk);
  endtask

  task automatic send_pattern_frame(
    input integer body_length,
    input logic [7:0] base,
    input integer tx_er_body_index
  );
    strict_header();
    for (integer i = 0; i < body_length; i++)
      drive_byte(base + i[7:0], i == tx_er_body_index);
    drive_byte(8'h11, 1'b0);
    drive_byte(8'h22, 1'b0);
    drive_byte(8'h33, 1'b0);
    drive_byte(8'h44, 1'b0);
    end_frame();
  endtask

  task automatic wait_for_frames(input integer expected);
    integer timeout;
    timeout = 0;
    while (axis_frame_count < expected && timeout < 4000) begin
      @(posedge clk);
      timeout = timeout + 1;
    end
    if (axis_frame_count != expected) begin
      $error("frame wait timeout: got=%0d expected=%0d", axis_frame_count, expected);
      failures = failures + 1;
    end
    repeat (3) @(posedge clk);
  endtask

  task automatic check_integer(
    input string label, input integer actual, input integer expected
  );
    if (actual != expected) begin
      $error("%s: actual=%0d expected=%0d", label, actual, expected);
      failures = failures + 1;
    end
  endtask

  function automatic [3:0] expected_keep(input integer length);
    case (length % 4)
      1: expected_keep = 4'b0001;
      2: expected_keep = 4'b0011;
      3: expected_keep = 4'b0111;
      default: expected_keep = 4'b1111;
    endcase
  endfunction

  task automatic check_pattern_axis_frame(
    input integer frame_index,
    input integer body_length,
    input logic [7:0] base
  );
    check_integer("axis byte length", axis_lengths[frame_index], body_length);
    check_integer("axis beat count", axis_beats[frame_index], (body_length + 3) / 4);
    check_integer("axis packet_length", axis_packet_length[frame_index], body_length);
    if (axis_final_keep[frame_index] !== expected_keep(body_length)) begin
      $error("frame %0d final keep=%b expected=%b", frame_index,
             axis_final_keep[frame_index], expected_keep(body_length));
      failures = failures + 1;
    end
    for (integer i = 0; i < body_length; i++) begin
      if (axis_bytes[frame_index][i] !== (base + i[7:0])) begin
        $error("frame %0d byte %0d=%02x expected=%02x", frame_index, i,
               axis_bytes[frame_index][i], base + i[7:0]);
        failures = failures + 1;
      end
    end
  endtask

  task automatic check_no_axis_frame(input string label);
    repeat (20) @(posedge clk);
    check_integer(label, axis_frame_count, 0);
  endtask

  initial begin
    logic [7:0] golden_body [0:59];
    logic [31:0] stalled_data;
    logic [3:0] stalled_keep;
    logic stalled_last;
    logic [15:0] stalled_length;

    // Test 1: exact 04d-2 captured stream through both production blocks.
    golden_body[0]  = 8'hff; golden_body[1]  = 8'hff;
    golden_body[2]  = 8'hff; golden_body[3]  = 8'hff;
    golden_body[4]  = 8'hff; golden_body[5]  = 8'hff;
    golden_body[6]  = 8'h00; golden_body[7]  = 8'h0a;
    golden_body[8]  = 8'h35; golden_body[9]  = 8'h29;
    golden_body[10] = 8'h1e; golden_body[11] = 8'h69;
    golden_body[12] = 8'h88; golden_body[13] = 8'hb5;
    golden_body[14] = 8'h5f; golden_body[15] = 8'h5f;
    golden_body[16] = 8'h53; golden_body[17] = 8'h45;
    golden_body[18] = 8'h51; golden_body[19] = 8'h3d;
    golden_body[20] = 8'h30; golden_body[21] = 8'h30;
    golden_body[22] = 8'h34; golden_body[23] = 8'h32;
    golden_body[24] = 8'h20; golden_body[25] = 8'h4c;
    golden_body[26] = 8'h45; golden_body[27] = 8'h4e;
    golden_body[28] = 8'h3d; golden_body[29] = 8'h30;
    golden_body[30] = 8'h30; golden_body[31] = 8'h34;
    golden_body[32] = 8'h32; golden_body[33] = 8'h20;
    for (integer i = 34; i < 42; i++) golden_body[i] = 8'h2a;
    for (integer i = 42; i < 60; i++) golden_body[i] = 8'h00;

    reset_dut();
    strict_header();
    for (integer i = 0; i < 60; i++) drive_byte(golden_body[i], 1'b0);
    drive_byte(8'hba, 1'b0); drive_byte(8'hb4, 1'b0);
    drive_byte(8'hc1, 1'b0); drive_byte(8'h96, 1'b0);
    end_frame();
    wait_for_frames(1);
    check_integer("golden length", axis_lengths[0], 60);
    check_integer("golden beats", axis_beats[0], 15);
    check_integer("golden packet_length", axis_packet_length[0], 60);
    if (axis_final_keep[0] !== 4'b1111) begin
      $error("golden final keep=%b", axis_final_keep[0]); failures = failures + 1;
    end
    for (integer i = 0; i < 60; i++) begin
      if (axis_bytes[0][i] !== golden_body[i]) begin
        $error("golden byte %0d mismatch", i); failures = failures + 1;
      end
    end
    check_integer("golden frontend accepted", fe_accepted_frames, 1);
    check_integer("golden store accepted", store_accepted_frames, 1);
    check_integer("golden store frames", store_rx_frames, 1);
    check_integer("golden monitor", monitor_failures, 0);
    $display("TEST1_04D2_GOLDEN_INTEGRATION_PASS");

    // Tests 2-9: body lengths 60..67 and all partial final keeps.
    for (integer length = 60; length <= 67; length++) begin
      reset_dut();
      send_pattern_frame(length, 8'h20 + length[7:0], -1);
      wait_for_frames(1);
      check_pattern_axis_frame(0, length, 8'h20 + length[7:0]);
      check_integer("length frontend accepted", fe_accepted_frames, 1);
      check_integer("length store accepted", store_accepted_frames, 1);
      check_integer("length axis frames", axis_frame_count, 1);
      check_integer("length monitor", monitor_failures, 0);
      $display("TEST_LENGTH_%0d_PASS KEEP=%b", length, expected_keep(length));
    end

    // Test 10: TX_ER rolls the store bank back; next frame recovers.
    reset_dut();
    send_pattern_frame(60, 8'h60, 10);
    check_no_axis_frame("TX_ER leaked frame");
    check_integer("TX_ER frontend accepted", fe_accepted_frames, 0);
    check_integer("TX_ER frontend counter", fe_tx_er_frames, 1);
    check_integer("TX_ER store bad", store_bad_frames, 1);
    check_integer("TX_ER store accepted", store_accepted_frames, 0);
    check_integer("TX_ER free banks", free_banks, 3);
    send_pattern_frame(60, 8'ha0, -1);
    wait_for_frames(1);
    check_pattern_axis_frame(0, 60, 8'ha0);
    check_integer("TX_ER recovery FE accepted", fe_accepted_frames, 1);
    check_integer("TX_ER recovery store accepted", store_accepted_frames, 1);
    $display("TEST_TX_ER_ROLLBACK_RECOVERY_PASS");

    // Test 11: truncated FCS creates a bad TLAST and store rollback.
    reset_dut();
    strict_header();
    for (integer i = 0; i < 60; i++) drive_byte(8'hc0 + i[7:0], 1'b0);
    drive_byte(8'h11, 1'b0); drive_byte(8'h22, 1'b0); drive_byte(8'h33, 1'b0);
    end_frame();
    check_no_axis_frame("runt leaked frame");
    check_integer("runt frontend count", fe_dropped_runt, 1);
    check_integer("runt store bad", store_bad_frames, 1);
    check_integer("runt store accepted", store_accepted_frames, 0);
    check_integer("runt free banks", free_banks, 3);
    send_pattern_frame(60, 8'h40, -1);
    wait_for_frames(1);
    check_pattern_axis_frame(0, 60, 8'h40);
    $display("TEST_RUNT_ROLLBACK_RECOVERY_PASS");

    // Test 12: bad preamble/SFD never reach the store, then recover.
    reset_dut();
    drive_byte(8'h55, 1'b0); drive_byte(8'h54, 1'b0);
    drive_byte(8'h55, 1'b0); end_frame();
    for (integer i = 0; i < 7; i++) drive_byte(8'h55, 1'b0);
    drive_byte(8'hd4, 1'b0); end_frame();
    check_no_axis_frame("bad header leaked frame");
    check_integer("bad header frontend count", fe_dropped_bad_preamble, 2);
    check_integer("bad header store frames", store_rx_frames, 0);
    check_integer("bad header store bytes", store_rx_bytes, 0);
    check_integer("bad header free banks", free_banks, 3);
    send_pattern_frame(60, 8'h50, -1);
    wait_for_frames(1);
    check_pattern_axis_frame(0, 60, 8'h50);
    $display("TEST_BAD_HEADER_RECOVERY_PASS");

    // Test 13: committed frame remains stable while downstream stalls.
    reset_dut();
    m_axis_tready = 1'b0;
    send_pattern_frame(67, 8'h70, -1);
    while (!m_axis_tvalid) @(posedge clk);
    stalled_data = m_axis_tdata;
    stalled_keep = m_axis_tkeep;
    stalled_last = m_axis_tlast;
    stalled_length = m_axis_packet_length;
    repeat (12) begin
      @(posedge clk);
      if (!m_axis_tvalid || m_axis_tdata !== stalled_data ||
          m_axis_tkeep !== stalled_keep || m_axis_tlast !== stalled_last ||
          m_axis_packet_length !== stalled_length) begin
        $error("AXIS changed while stalled"); failures = failures + 1;
      end
    end
    check_integer("stall no handshake frames", axis_frame_count, 0);
    check_integer("stall committed", committed_frames, 1);
    @(negedge clk);
    m_axis_tready = 1'b1;
    wait_for_frames(1);
    check_pattern_axis_frame(0, 67, 8'h70);
    check_integer("stall monitor", monitor_failures, 0);
    $display("TEST_DOWNSTREAM_STALL_RESUME_PASS");

    // Tests 14-15: bank0 drains, bank1/2 commit, fourth frame DROP_BUSY.
    reset_dut();
    m_axis_tready = 1'b0;
    send_pattern_frame(60, 8'h10, -1);
    send_pattern_frame(60, 8'h40, -1);
    send_pattern_frame(60, 8'h70, -1);
    repeat (6) @(posedge clk);
    check_integer("exhaust free banks", free_banks, 0);
    check_integer("exhaust committed frames", committed_frames, 3);
    check_integer("exhaust store accepted", store_accepted_frames, 3);
    if (bank_states !== 6'b101011) begin
      $error("bank states=%b expected bank2/1 committed, bank0 draining=101011",
             bank_states); failures = failures + 1;
    end
    send_pattern_frame(60, 8'ha0, -1);
    repeat (10) @(posedge clk);
    check_integer("busy drop count", store_busy_drop_frames, 1);
    check_integer("busy store accepted", store_accepted_frames, 3);
    check_integer("busy frontend accepted", fe_accepted_frames, 4);
    check_integer("busy committed frames", committed_frames, 3);
    @(negedge clk);
    m_axis_tready = 1'b1;
    wait_for_frames(3);
    check_pattern_axis_frame(0, 60, 8'h10);
    check_pattern_axis_frame(1, 60, 8'h40);
    check_pattern_axis_frame(2, 60, 8'h70);
    repeat (6) @(posedge clk);
    check_integer("busy recovery free banks", free_banks, 3);
    check_integer("busy recovery committed", committed_frames, 0);
    send_pattern_frame(60, 8'hd0, -1);
    wait_for_frames(4);
    check_pattern_axis_frame(3, 60, 8'hd0);
    check_integer("busy recovery store accepted", store_accepted_frames, 4);
    check_integer("busy drop retained", store_busy_drop_frames, 1);
    $display("TEST_BANK_EXHAUSTION_DROP_BUSY_RECOVERY_PASS");

    // Test 16: 81-byte body exceeds test MAX_FRAME_BYTES=80, then recovers.
    reset_dut();
    send_pattern_frame(81, 8'h20, -1);
    check_no_axis_frame("overflow leaked frame");
    check_integer("overflow frontend accepted", fe_accepted_frames, 1);
    check_integer("overflow store accepted", store_accepted_frames, 0);
    check_integer("overflow drop count", store_overflow_drop_frames, 1);
    check_integer("overflow free banks", free_banks, 3);
    send_pattern_frame(60, 8'h90, -1);
    wait_for_frames(1);
    check_pattern_axis_frame(0, 60, 8'h90);
    check_integer("overflow recovery accepted", store_accepted_frames, 1);
    $display("TEST_DROP_OVERFLOW_RECOVERY_PASS");

    // Test 17: simultaneous reset aborts partial capture and drain state.
    reset_dut();
    strict_header();
    for (integer i = 0; i < 20; i++) drive_byte(8'he0 + i[7:0], 1'b0);
    @(negedge clk);
    aresetn = 1'b0;
    gmii_tx_en = 1'b0;
    repeat (3) @(negedge clk);
    axis_frame_count = 0; axis_current_bytes = 0; axis_current_beats = 0;
    aresetn = 1'b1;
    repeat (3) @(negedge clk);
    check_integer("capture reset free banks", free_banks, 3);
    check_integer("capture reset committed", committed_frames, 0);
    send_pattern_frame(60, 8'h30, -1);
    wait_for_frames(1);
    check_pattern_axis_frame(0, 60, 8'h30);

    reset_dut();
    m_axis_tready = 1'b0;
    send_pattern_frame(64, 8'h50, -1);
    while (!m_axis_tvalid) @(posedge clk);
    @(negedge clk); aresetn = 1'b0;
    repeat (3) @(negedge clk);
    axis_frame_count = 0; axis_current_bytes = 0; axis_current_beats = 0;
    m_axis_tready = 1'b1; aresetn = 1'b1;
    repeat (5) @(posedge clk);
    check_integer("drain reset no old frame", axis_frame_count, 0);
    check_integer("drain reset free banks", free_banks, 3);
    send_pattern_frame(60, 8'hb0, -1);
    wait_for_frames(1);
    check_pattern_axis_frame(0, 60, 8'hb0);
    check_integer("reset monitor", monitor_failures, 0);
    $display("TEST_RESET_CAPTURE_DRAIN_RECOVERY_PASS");

    if (failures == 0 && monitor_failures == 0) begin
      $display("ALL_04D4_INTEGRATION_TESTS_PASS");
      $finish;
    end
    $fatal(1, "04d-4 failures=%0d monitor_failures=%0d",
           failures, monitor_failures);
  end
endmodule
