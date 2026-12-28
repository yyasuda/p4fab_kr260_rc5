`timescale 1ns/1ps

module tb_p4fab_gem2_gmii_rx_frontend;
  logic clk = 1'b0;
  logic aresetn = 1'b0;
  logic [7:0] gmii_txd = '0;
  logic gmii_tx_en = 1'b0;
  logic gmii_tx_er = 1'b0;

  logic [7:0] rx_tdata;
  logic rx_tvalid;
  logic rx_tlast;
  logic rx_tuser;
  logic [31:0] accepted_frames;
  logic [31:0] dropped_bad_preamble;
  logic [31:0] dropped_runt;
  logic [31:0] tx_er_frames;

  logic [7:0] got_data [0:4095];
  logic got_last [0:4095];
  logic got_user [0:4095];
  integer got_count = 0;
  integer failures = 0;

  always #4 clk = ~clk;

  p4fab_gem2_gmii_rx_frontend dut (
    .gmii_tx_clk(clk), .aresetn,
    .gmii_txd, .gmii_tx_en, .gmii_tx_er,
    .rx_tdata, .rx_tvalid, .rx_tlast, .rx_tuser,
    .accepted_frames, .dropped_bad_preamble, .dropped_runt,
    .tx_er_frames
  );

  always @(posedge clk) begin
    if (aresetn && rx_tvalid) begin
      got_data[got_count] = rx_tdata;
      got_last[got_count] = rx_tlast;
      got_user[got_count] = rx_tuser;
      got_count = got_count + 1;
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

  task automatic idle_cycles(input integer count);
    gmii_txd = 8'h00;
    gmii_tx_en = 1'b0;
    gmii_tx_er = 1'b0;
    repeat (count) @(negedge clk);
  endtask

  task automatic strict_header;
    for (integer i = 0; i < 7; i++)
      drive_byte(8'h55, 1'b0);
    drive_byte(8'hd5, 1'b0);
  endtask

  task automatic clear_capture;
    @(negedge clk);
    got_count = 0;
  endtask

  task automatic reset_dut;
    @(negedge clk);
    aresetn = 1'b0;
    gmii_txd = '0;
    gmii_tx_en = 1'b0;
    gmii_tx_er = 1'b0;
    repeat (3) @(negedge clk);
    aresetn = 1'b1;
    repeat (2) @(negedge clk);
    got_count = 0;
  endtask

  task automatic check_integer(
    input string label, input integer actual, input integer expected
  );
    if (actual != expected) begin
      $error("%s: actual=%0d expected=%0d", label, actual, expected);
      failures = failures + 1;
    end
  endtask

  task automatic check_beat(
    input integer index,
    input logic [7:0] expected_data,
    input logic expected_last,
    input logic expected_user
  );
    if (got_data[index] !== expected_data ||
        got_last[index] !== expected_last ||
        got_user[index] !== expected_user) begin
      $error("beat %0d: got data=%02x last=%0b user=%0b expected=%02x/%0b/%0b",
             index, got_data[index], got_last[index], got_user[index],
             expected_data, expected_last, expected_user);
      failures = failures + 1;
    end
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

  task automatic check_pattern_frame(
    input integer offset,
    input integer body_length,
    input logic [7:0] base,
    input logic expected_user
  );
    for (integer i = 0; i < body_length; i++)
      check_beat(offset + i, base + i[7:0], i == body_length-1,
                 (i == body_length-1) && expected_user);
  endtask

  initial begin
    logic [7:0] golden_body [0:59];
    logic [7:0] golden_input [0:41];

    golden_input[0]  = 8'hff; golden_input[1]  = 8'hff;
    golden_input[2]  = 8'hff; golden_input[3]  = 8'hff;
    golden_input[4]  = 8'hff; golden_input[5]  = 8'hff;
    golden_input[6]  = 8'h00; golden_input[7]  = 8'h0a;
    golden_input[8]  = 8'h35; golden_input[9]  = 8'h29;
    golden_input[10] = 8'h1e; golden_input[11] = 8'h69;
    golden_input[12] = 8'h88; golden_input[13] = 8'hb5;
    golden_input[14] = 8'h5f; golden_input[15] = 8'h5f;
    golden_input[16] = 8'h53; golden_input[17] = 8'h45;
    golden_input[18] = 8'h51; golden_input[19] = 8'h3d;
    golden_input[20] = 8'h30; golden_input[21] = 8'h30;
    golden_input[22] = 8'h34; golden_input[23] = 8'h32;
    golden_input[24] = 8'h20; golden_input[25] = 8'h4c;
    golden_input[26] = 8'h45; golden_input[27] = 8'h4e;
    golden_input[28] = 8'h3d; golden_input[29] = 8'h30;
    golden_input[30] = 8'h30; golden_input[31] = 8'h34;
    golden_input[32] = 8'h32; golden_input[33] = 8'h20;
    for (integer i = 34; i < 42; i++)
      golden_input[i] = 8'h2a;
    for (integer i = 0; i < 60; i++)
      golden_body[i] = (i < 42) ? golden_input[i] : 8'h00;

    // Test 1: exact 04d-2 capture.
    reset_dut();
    strict_header();
    for (integer i = 0; i < 60; i++)
      drive_byte(golden_body[i], 1'b0);
    drive_byte(8'hba, 1'b0);
    drive_byte(8'hb4, 1'b0);
    drive_byte(8'hc1, 1'b0);
    drive_byte(8'h96, 1'b0);
    end_frame();
    check_integer("golden byte count", got_count, 60);
    for (integer i = 0; i < 60; i++)
      check_beat(i, golden_body[i], i == 59, 1'b0);
    check_integer("golden accepted", accepted_frames, 1);
    check_integer("golden bad header", dropped_bad_preamble, 0);
    check_integer("golden runt", dropped_runt, 0);
    check_integer("golden tx_er", tx_er_frames, 0);
    $display("TEST1_04D2_GOLDEN_PASS");

    // Test 2: longer frame without padding.
    reset_dut();
    send_pattern_frame(100, 8'h20, -1);
    check_integer("long byte count", got_count, 100);
    check_pattern_frame(0, 100, 8'h20, 1'b0);
    check_integer("long accepted", accepted_frames, 1);
    $display("TEST2_LONG_FRAME_PASS");

    // Test 3: two frames separated by idle.
    reset_dut();
    send_pattern_frame(64, 8'h40, -1);
    idle_cycles(8);
    send_pattern_frame(65, 8'h80, -1);
    check_integer("two-frame byte count", got_count, 129);
    check_pattern_frame(0, 64, 8'h40, 1'b0);
    check_pattern_frame(64, 65, 8'h80, 1'b0);
    check_integer("two-frame accepted", accepted_frames, 2);
    $display("TEST3_TWO_FRAMES_PASS");

    // Test 4: TX_ER marks the final body beat and recovery is clean.
    reset_dut();
    send_pattern_frame(60, 8'h60, 10);
    check_integer("tx_er byte count", got_count, 60);
    check_pattern_frame(0, 60, 8'h60, 1'b1);
    check_integer("tx_er accepted", accepted_frames, 0);
    check_integer("tx_er frames", tx_er_frames, 1);
    clear_capture();
    send_pattern_frame(60, 8'ha0, -1);
    check_integer("tx_er recovery count", got_count, 60);
    check_pattern_frame(0, 60, 8'ha0, 1'b0);
    check_integer("tx_er recovery accepted", accepted_frames, 1);
    $display("TEST4_TX_ER_PASS");

    // Test 5: bad preamble emits no data, then recovers.
    reset_dut();
    drive_byte(8'h55, 1'b0);
    drive_byte(8'h55, 1'b0);
    drive_byte(8'h54, 1'b0);
    drive_byte(8'h55, 1'b0);
    end_frame();
    check_integer("bad preamble output", got_count, 0);
    check_integer("bad preamble count", dropped_bad_preamble, 1);
    send_pattern_frame(60, 8'h10, -1);
    check_integer("bad preamble recovery output", got_count, 60);
    check_pattern_frame(0, 60, 8'h10, 1'b0);
    $display("TEST5_BAD_PREAMBLE_PASS");

    // Test 6: bad SFD and SFD-before-end truncation both emit no data.
    reset_dut();
    for (integer i = 0; i < 7; i++)
      drive_byte(8'h55, 1'b0);
    drive_byte(8'hd4, 1'b0);
    end_frame();
    check_integer("bad SFD output", got_count, 0);
    check_integer("bad SFD count", dropped_bad_preamble, 1);
    for (integer i = 0; i < 4; i++)
      drive_byte(8'h55, 1'b0);
    end_frame();
    check_integer("short preamble output", got_count, 0);
    check_integer("short preamble count", dropped_bad_preamble, 2);
    send_pattern_frame(60, 8'h30, -1);
    check_integer("bad SFD recovery output", got_count, 60);
    check_pattern_frame(0, 60, 8'h30, 1'b0);
    $display("TEST6_BAD_SFD_PASS");

    // Test 7: truncated FCS rolls back partial output; body-zero emits none.
    reset_dut();
    strict_header();
    for (integer i = 0; i < 60; i++)
      drive_byte(8'hc0 + i[7:0], 1'b0);
    drive_byte(8'h11, 1'b0);
    drive_byte(8'h22, 1'b0);
    drive_byte(8'h33, 1'b0);
    end_frame();
    check_integer("truncated output count", got_count, 59);
    for (integer i = 0; i < 59; i++)
      check_beat(i, 8'hc0 + i[7:0], i == 58, i == 58);
    check_integer("truncated accepted", accepted_frames, 0);
    check_integer("truncated runt", dropped_runt, 1);
    clear_capture();
    strict_header();
    drive_byte(8'h11, 1'b0);
    drive_byte(8'h22, 1'b0);
    drive_byte(8'h33, 1'b0);
    drive_byte(8'h44, 1'b0);
    end_frame();
    check_integer("zero-body output", got_count, 0);
    check_integer("zero-body runt", dropped_runt, 2);
    send_pattern_frame(60, 8'h50, -1);
    check_integer("runt recovery output", got_count, 60);
    check_pattern_frame(0, 60, 8'h50, 1'b0);
    $display("TEST7_RUNT_TRUNCATED_PASS");

    // Test 8: reset aborts an in-progress frame; next frame is clean.
    reset_dut();
    strict_header();
    for (integer i = 0; i < 20; i++)
      drive_byte(8'he0 + i[7:0], 1'b0);
    @(negedge clk);
    aresetn = 1'b0;
    gmii_tx_en = 1'b0;
    gmii_tx_er = 1'b0;
    repeat (3) @(negedge clk);
    aresetn = 1'b1;
    repeat (2) @(negedge clk);
    got_count = 0;
    send_pattern_frame(60, 8'h70, -1);
    check_integer("reset recovery output", got_count, 60);
    check_pattern_frame(0, 60, 8'h70, 1'b0);
    check_integer("reset recovery accepted", accepted_frames, 1);
    check_integer("reset bad header", dropped_bad_preamble, 0);
    check_integer("reset runt", dropped_runt, 0);
    check_integer("reset tx_er", tx_er_frames, 0);
    $display("TEST8_MID_FRAME_RESET_PASS");

    if (failures == 0) begin
      $display("ALL_04D3_TESTS_PASS");
      $finish;
    end
    $fatal(1, "04d-3 failures=%0d", failures);
  end
endmodule
