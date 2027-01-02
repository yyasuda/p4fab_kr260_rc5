`timescale 1ns/1ps

module tb_p4fab_gem2_cpu_ingress_metadata;
  localparam int MAX_FRAME_BYTES = 80;
  localparam logic [2:0] CPU_PORT_ID = 3'd7;

  logic clk = 1'b0;
  logic aresetn = 1'b0;
  logic [7:0] gmii_txd = '0;
  logic gmii_tx_en = 1'b0;
  logic gmii_tx_er = 1'b0;

  logic [7:0] fe_tdata;
  logic fe_tvalid, fe_tlast, fe_tuser;
  logic [31:0] fe_accepted_frames;
  logic [31:0] fe_dropped_bad_preamble;
  logic [31:0] fe_dropped_runt;
  logic [31:0] fe_tx_er_frames;

  logic [31:0] store_tdata;
  logic [3:0] store_tkeep;
  logic store_tvalid, store_tready, store_tlast;
  logic [15:0] store_packet_length;
  logic [63:0] ingress_timestamp = 64'h0123_4567_89ab_cdef;
  logic [63:0] store_ingress_timestamp;
  logic [31:0] store_rx_frames, store_rx_bytes, store_accepted_frames;
  logic [31:0] store_busy_drop_frames, store_overflow_drop_frames;
  logic [31:0] store_bad_frames, current_level_bytes, max_level_bytes;
  logic [1:0] committed_frames, free_banks;
  logic [5:0] bank_states;

  // CPU ingress metadata boundary: deliberately only direct wiring and
  // combinational metadata concatenation.  There is no CDC, FIFO, or
  // register slice in this test path.
  wire [31:0] cpu_tdata = store_tdata;
  wire [3:0] cpu_tkeep = store_tkeep;
  wire cpu_tvalid = store_tvalid;
  logic cpu_tready = 1'b1;
  wire cpu_tlast = store_tlast;
  wire [82:0] cpu_tuser = {CPU_PORT_ID, store_ingress_timestamp,
                           store_packet_length};
  assign store_tready = cpu_tready;

  logic [7:0] axis_bytes [0:31][0:255];
  integer axis_lengths [0:31];
  integer axis_beats [0:31];
  logic [3:0] axis_final_keep [0:31];
  logic [82:0] axis_first_tuser [0:31];
  integer axis_frame_count = 0;
  integer axis_current_bytes = 0;
  integer axis_current_beats = 0;
  logic [82:0] axis_current_tuser = '0;
  integer failures = 0;
  integer monitor_failures = 0;

  logic prev_stalled = 1'b0;
  logic [31:0] prev_tdata;
  logic [3:0] prev_tkeep;
  logic prev_tlast;
  logic [82:0] prev_tuser;
  logic [191:0] stats_ingress_packets, stats_ingress_bytes;
  logic [191:0] stats_egress_packets, stats_egress_bytes;
  logic [63:0] stats_drop_packets;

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
    .m_axis_tdata(store_tdata), .m_axis_tkeep(store_tkeep),
    .m_axis_tvalid(store_tvalid), .m_axis_tready(store_tready),
    .m_axis_tlast(store_tlast), .m_axis_packet_length(store_packet_length),
    .m_axis_ingress_timestamp(store_ingress_timestamp),
    .rx_frames(store_rx_frames), .rx_bytes(store_rx_bytes),
    .rx_accepted_frames(store_accepted_frames),
    .rx_busy_drop_frames(store_busy_drop_frames),
    .rx_overflow_drop_frames(store_overflow_drop_frames),
    .rx_bad_frames(store_bad_frames),
    .current_level_bytes, .max_level_bytes,
    .committed_frames, .free_banks, .bank_states
  );

  // Preserve the production statistics distinction: endpoint slot 2 is CPU,
  // The CPU remains statistics endpoint slot 2 while its RC2 fabric ID is 7.
  p4fab_live_counters #(.NUM_PORTS(3)) u_live_counters (
    .clk, .aresetn, .clear(1'b0), .restart(1'b0),
    .ingress_tvalid({cpu_tvalid, 2'b00}),
    .ingress_tready({cpu_tready, 2'b00}),
    .ingress_tlast({cpu_tlast, 2'b00}),
    .ingress_packet_length({store_packet_length, 32'b0}),
    .egress_tvalid('0), .egress_tready('0), .egress_tlast('0),
    .egress_tkeep('0), .p4_drop_pulse(1'b0), .recirc_drop_pulse(1'b0),
    .ingress_packets(stats_ingress_packets),
    .ingress_bytes(stats_ingress_bytes),
    .egress_packets(stats_egress_packets),
    .egress_bytes(stats_egress_bytes),
    .p4_drop_packets(stats_drop_packets), .recirc_drop_packets());

  // P4Fab SI2-equivalent self-checking sink and cycle-by-cycle AXIS stall
  // assertion.  All checks observe the direct CPU metadata boundary.
  always @(posedge clk) begin
    if (!aresetn) begin
      if (cpu_tvalid !== 1'b0) begin
        $error("TVALID asserted during reset");
        monitor_failures = monitor_failures + 1;
      end
      axis_current_bytes = 0;
      axis_current_beats = 0;
      axis_current_tuser = '0;
      prev_stalled = 1'b0;
    end else begin
      if (prev_stalled) begin
        if (!cpu_tvalid || cpu_tdata !== prev_tdata ||
            cpu_tkeep !== prev_tkeep || cpu_tlast !== prev_tlast ||
            cpu_tuser !== prev_tuser) begin
          $error("AXIS payload or TUSER changed while stalled");
          monitor_failures = monitor_failures + 1;
        end
      end

      if (cpu_tvalid && cpu_tready) begin
        if (cpu_tuser[82:80] !== CPU_PORT_ID) begin
          $error("CPU port ID mismatch: %b", cpu_tuser[82:80]);
          monitor_failures = monitor_failures + 1;
        end
        if (cpu_tuser[79:16] !== ingress_timestamp) begin
          $error("CPU ingress timestamp mismatch: %h", cpu_tuser[79:16]);
          monitor_failures = monitor_failures + 1;
        end
        if (axis_current_beats == 0) begin
          axis_current_tuser = cpu_tuser;
          axis_first_tuser[axis_frame_count] = cpu_tuser;
        end else if (cpu_tuser !== axis_current_tuser) begin
          $error("TUSER changed within frame: %h -> %h",
                 axis_current_tuser, cpu_tuser);
          monitor_failures = monitor_failures + 1;
        end
        if (!cpu_tlast && cpu_tkeep !== 4'b1111) begin
          $error("non-final TKEEP=%b", cpu_tkeep);
          monitor_failures = monitor_failures + 1;
        end

        for (integer lane = 0; lane < 4; lane++) begin
          if (cpu_tkeep[lane]) begin
            axis_bytes[axis_frame_count][axis_current_bytes] =
              cpu_tdata[8*lane +: 8];
            axis_current_bytes = axis_current_bytes + 1;
          end
        end
        axis_current_beats = axis_current_beats + 1;

        if (cpu_tlast) begin
          axis_lengths[axis_frame_count] = axis_current_bytes;
          axis_beats[axis_frame_count] = axis_current_beats;
          axis_final_keep[axis_frame_count] = cpu_tkeep;
          axis_frame_count = axis_frame_count + 1;
          axis_current_bytes = 0;
          axis_current_beats = 0;
          axis_current_tuser = '0;
        end
      end

      prev_stalled = cpu_tvalid && !cpu_tready;
      if (cpu_tvalid && !cpu_tready) begin
        prev_tdata = cpu_tdata;
        prev_tkeep = cpu_tkeep;
        prev_tlast = cpu_tlast;
        prev_tuser = cpu_tuser;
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

  task automatic reset_dut(input logic ready_after_reset);
    @(negedge clk);
    aresetn = 1'b0;
    gmii_txd = '0;
    gmii_tx_en = 1'b0;
    gmii_tx_er = 1'b0;
    cpu_tready = ready_after_reset;
    repeat (4) @(negedge clk);
    axis_frame_count = 0;
    axis_current_bytes = 0;
    axis_current_beats = 0;
    axis_current_tuser = '0;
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
    integer timeout = 0;
    while (axis_frame_count < expected && timeout < 4000) begin
      @(posedge clk);
      timeout = timeout + 1;
    end
    if (axis_frame_count != expected) begin
      $error("frame wait timeout: got=%0d expected=%0d",
             axis_frame_count, expected);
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

  task automatic check_pattern_frame(
    input integer frame_index,
    input integer body_length,
    input logic [7:0] base
  );
    check_integer("axis byte length", axis_lengths[frame_index], body_length);
    check_integer("axis beat count", axis_beats[frame_index],
                  (body_length + 3) / 4);
    if (axis_final_keep[frame_index] !== expected_keep(body_length)) begin
      $error("frame %0d final keep=%b expected=%b", frame_index,
             axis_final_keep[frame_index], expected_keep(body_length));
      failures = failures + 1;
    end
    if (axis_first_tuser[frame_index] !==
        {CPU_PORT_ID, ingress_timestamp, body_length[15:0]}) begin
      $error("frame %0d TUSER=%h expected=%h", frame_index,
             axis_first_tuser[frame_index],
             {CPU_PORT_ID, ingress_timestamp, body_length[15:0]});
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

  initial begin
    logic [7:0] golden_body [0:59];
    integer length_set [0:5];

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

    length_set[0] = 60; length_set[1] = 61; length_set[2] = 62;
    length_set[3] = 63; length_set[4] = 64; length_set[5] = 67;

    // Test 1: exact 04d-2 capture and TUSER on every one of 15 beats.
    reset_dut(1'b1);
    strict_header();
    for (integer i = 0; i < 60; i++) drive_byte(golden_body[i], 1'b0);
    drive_byte(8'hba, 1'b0); drive_byte(8'hb4, 1'b0);
    drive_byte(8'hc1, 1'b0); drive_byte(8'h96, 1'b0);
    end_frame();
    wait_for_frames(1);
    check_integer("golden length", axis_lengths[0], 60);
    check_integer("golden beats", axis_beats[0], 15);
    if (axis_first_tuser[0] !==
        {CPU_PORT_ID, ingress_timestamp, 16'd60}) begin
      $error("golden TUSER=%h", axis_first_tuser[0]); failures = failures + 1;
    end
    for (integer i = 0; i < 60; i++) begin
      if (axis_bytes[0][i] !== golden_body[i]) begin
        $error("golden byte %0d mismatch", i); failures = failures + 1;
      end
    end
    check_integer("golden monitor", monitor_failures, 0);
    $display("TEST_04D2_GOLDEN_CPU_METADATA_PASS");

    // Test 2: selected length/TKEEP matrix with matching CPU metadata.
    for (integer n = 0; n < 6; n++) begin
      reset_dut(1'b1);
      send_pattern_frame(length_set[n], 8'h20 + n[7:0] * 8'h10, -1);
      wait_for_frames(1);
      check_pattern_frame(0, length_set[n], 8'h20 + n[7:0] * 8'h10);
      check_integer("length monitor", monitor_failures, 0);
      $display("TEST_LENGTH_%0d_METADATA_PASS", length_set[n]);
    end

    // Test 3: stall the first beat and assert all AXIS fields, including
    // TUSER, remain cycle-by-cycle stable before normal drain.
    reset_dut(1'b0);
    send_pattern_frame(67, 8'h70, -1);
    while (!cpu_tvalid) @(posedge clk);
    repeat (12) @(posedge clk);
    check_integer("stall frames before resume", axis_frame_count, 0);
    @(negedge clk); cpu_tready = 1'b1;
    wait_for_frames(1);
    check_pattern_frame(0, 67, 8'h70);
    check_integer("stall monitor", monitor_failures, 0);
    $display("TEST_STALL_TUSER_AXIS_STABILITY_PASS");

    // Test 4: fill all three banks while stalled, then verify FIFO order and
    // per-frame metadata lengths do not mix across 60/63/67-byte frames.
    reset_dut(1'b0);
    send_pattern_frame(60, 8'h10, -1);
    send_pattern_frame(63, 8'h50, -1);
    send_pattern_frame(67, 8'h90, -1);
    repeat (10) @(posedge clk);
    check_integer("multi committed count", committed_frames, 3);
    check_integer("multi output before resume", axis_frame_count, 0);
    @(negedge clk); cpu_tready = 1'b1;
    wait_for_frames(3);
    check_pattern_frame(0, 60, 8'h10);
    check_pattern_frame(1, 63, 8'h50);
    check_pattern_frame(2, 67, 8'h90);
    check_integer("multi monitor", monitor_failures, 0);
    $display("TEST_MULTIPLE_COMMITTED_METADATA_ORDER_PASS");

    // Test 5: TX_ER rollback must not create any SI2 TVALID/TUSER transfer.
    reset_dut(1'b1);
    send_pattern_frame(60, 8'ha0, 12);
    repeat (30) @(posedge clk);
    check_integer("drop visible frame", axis_frame_count, 0);
    check_integer("drop FE accepted", fe_accepted_frames, 0);
    check_integer("drop FE TX_ER", fe_tx_er_frames, 1);
    check_integer("drop store bad", store_bad_frames, 1);
    send_pattern_frame(63, 8'h30, -1);
    wait_for_frames(1);
    check_pattern_frame(0, 63, 8'h30);
    check_integer("drop monitor", monitor_failures, 0);
    $display("TEST_DROP_NOT_VISIBLE_AT_CPU_SI2_PASS");

    // Test 6: reset a stalled committed frame, ensure old valid/metadata are
    // cleared, then accept a new frame with fresh CPU ID and length.
    reset_dut(1'b0);
    send_pattern_frame(63, 8'h40, -1);
    while (!cpu_tvalid) @(posedge clk);
    repeat (4) @(posedge clk);
    @(negedge clk); aresetn = 1'b0;
    repeat (4) @(posedge clk);
    check_integer("reset old frame visible", axis_frame_count, 0);
    @(negedge clk); cpu_tready = 1'b1; aresetn = 1'b1;
    repeat (4) @(negedge clk);
    send_pattern_frame(67, 8'hc0, -1);
    wait_for_frames(1);
    check_pattern_frame(0, 67, 8'hc0);
    check_integer("CPU statistics packet slot", stats_ingress_packets[2*64 +: 64], 1);
    check_integer("CPU statistics byte slot", stats_ingress_bytes[2*64 +: 64], 67);
    check_integer("reset monitor", monitor_failures, 0);
    $display("TEST_COMMON_RESET_METADATA_STATISTICS_RECOVERY_PASS");

    if (failures == 0 && monitor_failures == 0)
      $display("ALL_04D5A_CPU_INGRESS_METADATA_TESTS_PASS");
    else
      $fatal(1, "04d-5a failures=%0d monitor_failures=%0d",
             failures, monitor_failures);
    $finish;
  end
endmodule
