`timescale 1ns/1ps
module tb_p4fab_ingress_timebase_cdc;
  logic gtx_clk = 0, rx0_clk = 0, rx1_clk = 0;
  logic aresetn = 0;
  always #4 gtx_clk = ~gtx_clk;
  always #5.5 rx0_clk = ~rx0_clk;
  always #6.5 rx1_clk = ~rx1_clk;

  logic [63:0] global_binary, global_gray;
  logic [63:0] rx0_time, rx1_time;
  p4fab_global_timebase u_timebase (
    .clk(gtx_clk), .aresetn(aresetn),
    .time_binary(global_binary), .time_gray(global_gray));
  p4fab_gray_time_cdc u_rx0_cdc (
    .dst_clk(rx0_clk), .dst_aresetn(aresetn),
    .src_time_gray(global_gray), .dst_time_binary(rx0_time));
  p4fab_gray_time_cdc u_rx1_cdc (
    .dst_clk(rx1_clk), .dst_aresetn(aresetn),
    .src_time_gray(global_gray), .dst_time_binary(rx1_time));

  logic wrap_resetn = 0;
  logic [3:0] wrap_binary, wrap_gray;
  p4fab_global_timebase #(.WIDTH(4)) u_wrap_timebase (
    .clk(gtx_clk), .aresetn(wrap_resetn),
    .time_binary(wrap_binary), .time_gray(wrap_gray));

  logic [7:0] rx0_data = 0, rx1_data = 0, cpu_data = 0;
  logic rx0_valid = 0, rx1_valid = 0, cpu_valid = 0;
  logic rx0_last = 0, rx1_last = 0, cpu_last = 0;
  logic rx0_user = 0, rx1_user = 0, cpu_user = 0;
  logic [31:0] rx0_out_data, rx1_out_data, cpu_out_data;
  logic [3:0] rx0_out_keep, rx1_out_keep, cpu_out_keep;
  logic rx0_out_valid, rx1_out_valid, cpu_out_valid;
  logic rx0_out_ready = 0, rx1_out_ready = 0, cpu_out_ready = 0;
  logic rx0_out_last, rx1_out_last, cpu_out_last;
  logic [15:0] rx0_out_length, rx1_out_length, cpu_out_length;
  logic [63:0] rx0_out_timestamp, rx1_out_timestamp, cpu_out_timestamp;

  logic [31:0] unused_count [0:20];
  logic [1:0] unused_small [0:8];
  logic [5:0] unused_states [0:2];

  p4fab_rx_frame_store_8to32 #(.MAX_FRAME_BYTES(32), .NUM_BANKS(3)) u_rx0_store (
    .clk(rx0_clk), .aresetn(aresetn),
    .rx_tdata(rx0_data), .rx_tvalid(rx0_valid), .rx_tlast(rx0_last),
    .rx_tuser(rx0_user), .rx_ingress_timestamp(rx0_time),
    .m_axis_tdata(rx0_out_data), .m_axis_tkeep(rx0_out_keep),
    .m_axis_tvalid(rx0_out_valid), .m_axis_tready(rx0_out_ready),
    .m_axis_tlast(rx0_out_last), .m_axis_packet_length(rx0_out_length),
    .m_axis_ingress_timestamp(rx0_out_timestamp),
    .rx_frames(unused_count[0]), .rx_bytes(unused_count[1]),
    .rx_accepted_frames(unused_count[2]), .rx_busy_drop_frames(unused_count[3]),
    .rx_overflow_drop_frames(unused_count[4]), .rx_bad_frames(unused_count[5]),
    .current_level_bytes(unused_count[6]), .max_level_bytes(unused_count[7]),
    .committed_frames(unused_small[0]), .free_banks(unused_small[1]),
    .bank_states(unused_states[0]));

  p4fab_rx_frame_store_8to32 #(.MAX_FRAME_BYTES(32), .NUM_BANKS(3)) u_rx1_store (
    .clk(rx1_clk), .aresetn(aresetn),
    .rx_tdata(rx1_data), .rx_tvalid(rx1_valid), .rx_tlast(rx1_last),
    .rx_tuser(rx1_user), .rx_ingress_timestamp(rx1_time),
    .m_axis_tdata(rx1_out_data), .m_axis_tkeep(rx1_out_keep),
    .m_axis_tvalid(rx1_out_valid), .m_axis_tready(rx1_out_ready),
    .m_axis_tlast(rx1_out_last), .m_axis_packet_length(rx1_out_length),
    .m_axis_ingress_timestamp(rx1_out_timestamp),
    .rx_frames(unused_count[8]), .rx_bytes(unused_count[9]),
    .rx_accepted_frames(unused_count[10]), .rx_busy_drop_frames(unused_count[11]),
    .rx_overflow_drop_frames(unused_count[12]), .rx_bad_frames(unused_count[13]),
    .current_level_bytes(unused_count[14]), .max_level_bytes(unused_count[15]),
    .committed_frames(unused_small[2]), .free_banks(unused_small[3]),
    .bank_states(unused_states[1]));

  p4fab_rx_frame_store_8to32 #(.MAX_FRAME_BYTES(32), .NUM_BANKS(3)) u_cpu_store (
    .clk(gtx_clk), .aresetn(aresetn),
    .rx_tdata(cpu_data), .rx_tvalid(cpu_valid), .rx_tlast(cpu_last),
    .rx_tuser(cpu_user), .rx_ingress_timestamp(global_binary),
    .m_axis_tdata(cpu_out_data), .m_axis_tkeep(cpu_out_keep),
    .m_axis_tvalid(cpu_out_valid), .m_axis_tready(cpu_out_ready),
    .m_axis_tlast(cpu_out_last), .m_axis_packet_length(cpu_out_length),
    .m_axis_ingress_timestamp(cpu_out_timestamp),
    .rx_frames(unused_count[16]), .rx_bytes(unused_count[17]),
    .rx_accepted_frames(unused_count[18]), .rx_busy_drop_frames(unused_count[19]),
    .rx_overflow_drop_frames(unused_count[20]), .rx_bad_frames(),
    .current_level_bytes(), .max_level_bytes(),
    .committed_frames(unused_small[4]), .free_banks(unused_small[5]),
    .bank_states(unused_states[2]));

  logic [63:0] expected_rx0[$], expected_rx1[$], expected_cpu[$];
  int expected_rx0_length[$], expected_rx1_length[$], expected_cpu_length[$];
  int errors = 0;
  int completed_frames = 0;
  logic [63:0] previous_rx0_time, previous_rx1_time;
  logic [63:0] discarded_timestamp;
  int discarded_length;

  task automatic send_rx0(input int length);
    logic [63:0] captured;
    for (int n = 0; n < length; n++) begin
      @(negedge rx0_clk);
      if (n == 0) begin captured = rx0_time; expected_rx0.push_back(captured);
        expected_rx0_length.push_back(length); end
      rx0_data = 8'h40 + n; rx0_valid = 1; rx0_last = (n == length-1);
    end
    @(negedge rx0_clk); rx0_valid = 0; rx0_last = 0;
  endtask

  task automatic send_rx1(input int length);
    logic [63:0] captured;
    for (int n = 0; n < length; n++) begin
      @(negedge rx1_clk);
      if (n == 0) begin captured = rx1_time; expected_rx1.push_back(captured);
        expected_rx1_length.push_back(length); end
      rx1_data = 8'h60 + n; rx1_valid = 1; rx1_last = (n == length-1);
    end
    @(negedge rx1_clk); rx1_valid = 0; rx1_last = 0;
  endtask

  task automatic send_cpu(input int length);
    logic [63:0] captured;
    for (int n = 0; n < length; n++) begin
      @(negedge gtx_clk);
      if (n == 0) begin captured = global_binary; expected_cpu.push_back(captured);
        expected_cpu_length.push_back(length); end
      cpu_data = 8'h80 + n; cpu_valid = 1; cpu_last = (n == length-1);
    end
    @(negedge gtx_clk); cpu_valid = 0; cpu_last = 0;
  endtask

  task automatic wait_all_empty;
    int guard;
    guard = 0;
    while ((expected_rx0.size() != 0 || expected_rx1.size() != 0 ||
            expected_cpu.size() != 0) && guard < 2000) begin
      @(posedge gtx_clk);
      guard++;
    end
    if (guard == 2000) begin
      $display("ERROR output drain timeout");
      errors++;
    end
  endtask

  always @(negedge gtx_clk) begin
    if (aresetn && global_gray !== (global_binary ^ (global_binary >> 1))) begin
      $display("ERROR Gray encoding"); errors++;
    end
  end

  always @(posedge rx0_clk) begin
    if (!aresetn)
      previous_rx0_time <= 0;
    else if (rx0_time < previous_rx0_time) begin
      $display("ERROR RX0 synchronized time decreased"); errors++;
    end else
      previous_rx0_time <= rx0_time;
  end
  always @(posedge rx1_clk) begin
    if (!aresetn)
      previous_rx1_time <= 0;
    else if (rx1_time < previous_rx1_time) begin
      $display("ERROR RX1 synchronized time decreased"); errors++;
    end else
      previous_rx1_time <= rx1_time;
  end

  always @(posedge rx0_clk) if (aresetn && rx0_out_valid) begin
    if (expected_rx0.size() == 0 || rx0_out_timestamp !== expected_rx0[0] ||
        rx0_out_length != expected_rx0_length[0]) begin
      $display("ERROR RX0 frame metadata ts=%h len=%0d", rx0_out_timestamp, rx0_out_length); errors++;
    end
    if (rx0_out_ready && rx0_out_last) begin
      discarded_timestamp = expected_rx0.pop_front();
      discarded_length = expected_rx0_length.pop_front();
      completed_frames++;
    end
  end
  always @(posedge rx1_clk) if (aresetn && rx1_out_valid) begin
    if (expected_rx1.size() == 0 || rx1_out_timestamp !== expected_rx1[0] ||
        rx1_out_length != expected_rx1_length[0]) begin
      $display("ERROR RX1 frame metadata ts=%h len=%0d", rx1_out_timestamp, rx1_out_length); errors++;
    end
    if (rx1_out_ready && rx1_out_last) begin
      discarded_timestamp = expected_rx1.pop_front();
      discarded_length = expected_rx1_length.pop_front();
      completed_frames++;
    end
  end
  always @(posedge gtx_clk) if (aresetn && cpu_out_valid) begin
    if (expected_cpu.size() == 0 || cpu_out_timestamp !== expected_cpu[0] ||
        cpu_out_length != expected_cpu_length[0]) begin
      $display("ERROR CPU frame metadata ts=%h len=%0d", cpu_out_timestamp, cpu_out_length); errors++;
    end
    if (cpu_out_ready && cpu_out_last) begin
      discarded_timestamp = expected_cpu.pop_front();
      discarded_length = expected_cpu_length.pop_front();
      completed_frames++;
    end
  end

  initial begin
    #1000000 $fatal(1, "TIMEOUT");
  end

  initial begin
    repeat (4) @(negedge gtx_clk);
    aresetn = 1;
    wrap_resetn = 1;
    repeat (20) @(negedge gtx_clk);
    if (global_binary == 0 || rx0_time == 0 || rx1_time == 0) begin
      $display("ERROR timebase did not start"); errors++;
    end
    if (wrap_binary != 4) begin
      $display("ERROR 4-bit natural wrap got=%0d expected=4", wrap_binary); errors++;
    end

    fork
      begin send_rx0(5); send_rx0(9); end
      begin send_rx1(7); send_rx1(4); end
      begin send_cpu(6); send_cpu(10); end
    join
    repeat (8) @(negedge gtx_clk);
    rx0_out_ready = 1; rx1_out_ready = 1; cpu_out_ready = 1;
    wait_all_empty();
    repeat (4) @(negedge gtx_clk);

    aresetn = 0; wrap_resetn = 0;
    repeat (3) @(negedge gtx_clk);
    if (global_binary != 0 || global_gray != 0 || rx0_time != 0 || rx1_time != 0 ||
        rx0_out_valid || rx1_out_valid || cpu_out_valid) begin
      $display("ERROR reset values"); errors++;
    end
    aresetn = 1; wrap_resetn = 1;
    repeat (8) @(negedge gtx_clk);
    fork
      send_rx0(3);
      send_rx1(3);
      send_cpu(3);
    join
    wait_all_empty();
    repeat (3) @(negedge gtx_clk);

    if (errors)
      $fatal(1, "04H2_INGRESS_TIMEBASE_CDC_FAIL errors=%0d", errors);
    $display("04H2_INGRESS_TIMEBASE_CDC_PASS frames=%0d", completed_frames);
    $finish;
  end
endmodule
