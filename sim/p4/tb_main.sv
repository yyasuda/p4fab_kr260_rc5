`timescale 1ns/1ps

module tb_vnp4_04d11_three_way;
  localparam int NUM_PACKETS = 4;

  logic clk = 1'b0;
  logic resetn = 1'b0;

  logic [31:0] s_axis_tdata = '0;
  logic [3:0]  s_axis_tkeep = '0;
  logic        s_axis_tvalid = 1'b0;
  logic        s_axis_tready;
  logic        s_axis_tlast = 1'b0;
  logic [33:0] user_metadata_in = '0;
  logic        user_metadata_in_valid = 1'b0;

  logic [31:0] m_axis_tdata;
  logic [3:0]  m_axis_tkeep;
  logic        m_axis_tvalid;
  logic        m_axis_tready = 1'b1;
  logic        m_axis_tlast;
  logic [33:0] user_metadata_out;
  logic        user_metadata_out_valid;

  int packet_length [0:NUM_PACKETS-1];
  int packet_ingress[0:NUM_PACKETS-1];
  int metadata_length[0:NUM_PACKETS-1];

  int out_packet = 0;
  int out_byte = 0;
  int out_beat = 0;
  int metadata_valid_count = 0;
  int input_stall_cycles = 0;
  int output_stall_cycles = 0;
  bit first_beat_stall_seen = 0;
  bit mid_packet_stall_seen = 0;
  bit first_stall_done = 0;
  bit mid_stall_done = 0;
  int ready_low_count = 0;

  logic stalled_last_cycle = 1'b0;
  logic [31:0] stalled_data;
  logic [3:0] stalled_keep;
  logic stalled_last;
  logic [33:0] stalled_metadata;
  logic stalled_metadata_valid;

  always #4 clk = ~clk;

  vnp4_04b_cross_ip dut (
    .s_axis_aclk(clk),
    .s_axis_aresetn(resetn),
    .user_metadata_in(user_metadata_in),
    .user_metadata_in_valid(user_metadata_in_valid),
    .user_metadata_out(user_metadata_out),
    .user_metadata_out_valid(user_metadata_out_valid),
    .s_axis_tdata(s_axis_tdata),
    .s_axis_tkeep(s_axis_tkeep),
    .s_axis_tlast(s_axis_tlast),
    .s_axis_tvalid(s_axis_tvalid),
    .s_axis_tready(s_axis_tready),
    .m_axis_tdata(m_axis_tdata),
    .m_axis_tkeep(m_axis_tkeep),
    .m_axis_tlast(m_axis_tlast),
    .m_axis_tvalid(m_axis_tvalid),
    .m_axis_tready(m_axis_tready)
  );

  function automatic logic [7:0] source_byte(input int packet, input int index);
    source_byte = 8'h31 + packet * 8'h25 + index * 8'h0d;
  endfunction

  function automatic logic [7:0] expected_byte(input int packet, input int index);
    if (index == 14)
      expected_byte = metadata_length[packet][15:8];
    else if (index == 15)
      expected_byte = metadata_length[packet][7:0];
    else
      expected_byte = source_byte(packet, index);
  endfunction

  function automatic logic [8:0] expected_egress(input int length);
    case (length & 3)
      0: expected_egress = 9'd0;
      1: expected_egress = 9'd1;
      default: expected_egress = 9'd2;
    endcase
  endfunction

  task automatic send_packet(input int packet);
    int offset;
    int lane;
    int remaining;
    logic [31:0] data;
    logic [3:0] keep;
    begin
      offset = 0;
      while (offset < packet_length[packet]) begin
        remaining = packet_length[packet] - offset;
        data = '0;
        keep = '0;
        for (lane = 0; lane < 4; lane = lane + 1) begin
          if (lane < remaining) begin
            data[lane*8 +: 8] = source_byte(packet, offset + lane);
            keep[lane] = 1'b1;
          end
        end

        @(negedge clk);
        s_axis_tdata <= data;
        s_axis_tkeep <= keep;
        s_axis_tlast <= (remaining <= 4);
        s_axis_tvalid <= 1'b1;
        user_metadata_in <= {9'h1aa, packet_ingress[packet][8:0],
                             metadata_length[packet][15:0]};
        user_metadata_in_valid <= (offset == 0);

        do begin
          @(posedge clk);
          if (s_axis_tvalid && !s_axis_tready)
            input_stall_cycles = input_stall_cycles + 1;
        end while (!s_axis_tready);
        offset = offset + ((remaining >= 4) ? 4 : remaining);
      end
    end
  endtask

  // Insert one stall on the first output beat and another in the middle of the
  // same packet.  The negative-edge control changes TREADY before the next
  // active sampling edge.
  always @(negedge clk) begin
    if (!resetn) begin
      m_axis_tready <= 1'b1;
      ready_low_count = 0;
      first_stall_done = 0;
      mid_stall_done = 0;
    end else if (ready_low_count > 0) begin
      m_axis_tready <= 1'b0;
      ready_low_count = ready_low_count - 1;
      if (ready_low_count == 0)
        m_axis_tready <= 1'b1;
    end else if ((out_packet == 3) && (out_beat == 0) && m_axis_tvalid &&
                 !first_stall_done) begin
      m_axis_tready <= 1'b0;
      ready_low_count = 3;
      first_stall_done = 1;
    end else if ((out_packet == 3) && (out_beat == 2) && m_axis_tvalid &&
                 !mid_stall_done) begin
      m_axis_tready <= 1'b0;
      ready_low_count = 4;
      mid_stall_done = 1;
    end else begin
      m_axis_tready <= 1'b1;
    end
  end

  always @(posedge clk) begin : output_scoreboard
    int lane;
    int expected_valid_bytes;
    logic [3:0] expected_keep;
    logic [8:0] got_egress;
    logic [8:0] got_ingress;
    logic [15:0] got_length;

    if (!resetn) begin
      out_packet = 0;
      out_byte = 0;
      out_beat = 0;
      metadata_valid_count = 0;
      stalled_last_cycle = 1'b0;
    end else begin
      if (stalled_last_cycle) begin
        if (!m_axis_tvalid || m_axis_tdata !== stalled_data ||
            m_axis_tkeep !== stalled_keep || m_axis_tlast !== stalled_last)
          $fatal(1, "AXIS output changed during backpressure");
        if (out_beat == 0 &&
            (!user_metadata_out_valid ||
             user_metadata_out !== stalled_metadata))
          $fatal(1, "First-beat metadata changed during backpressure");
      end

      if (m_axis_tvalid && !m_axis_tready) begin
        output_stall_cycles = output_stall_cycles + 1;
        stalled_data = m_axis_tdata;
        stalled_keep = m_axis_tkeep;
        stalled_last = m_axis_tlast;
        stalled_metadata = user_metadata_out;
        stalled_metadata_valid = user_metadata_out_valid;
        stalled_last_cycle = 1'b1;
        if (out_packet == 3 && out_beat == 0)
          first_beat_stall_seen = 1;
        if (out_packet == 3 && out_beat == 2)
          mid_packet_stall_seen = 1;
      end else begin
        stalled_last_cycle = 1'b0;
      end

      if (user_metadata_out_valid) begin
        if (!m_axis_tvalid || out_beat != 0)
          $fatal(1, "Metadata valid is not aligned with output first beat");
      end

      if (m_axis_tvalid && m_axis_tready) begin
        if (out_packet >= NUM_PACKETS)
          $fatal(1, "Unexpected extra output packet");

        if (out_beat == 0) begin
          if (!user_metadata_out_valid)
            $fatal(1, "Missing metadata valid on output first beat");
          metadata_valid_count = metadata_valid_count + 1;
          got_egress = user_metadata_out[33:25];
          got_ingress = user_metadata_out[24:16];
          got_length = user_metadata_out[15:0];
          if (got_egress !== expected_egress(metadata_length[out_packet]))
            $fatal(1, "Packet %0d egress mismatch got=%0d", out_packet, got_egress);
          if (got_ingress !== packet_ingress[out_packet][8:0])
            $fatal(1, "Packet %0d ingress mismatch got=%0d", out_packet, got_ingress);
          if (got_length !== metadata_length[out_packet][15:0])
            $fatal(1, "Packet %0d length metadata mismatch got=%0d expected=%0d",
                   out_packet, got_length, metadata_length[out_packet]);
        end else if (user_metadata_out_valid) begin
          $fatal(1, "Metadata valid repeated after first beat");
        end

        expected_valid_bytes = packet_length[out_packet] - out_byte;
        if (expected_valid_bytes > 4)
          expected_valid_bytes = 4;
        expected_keep = (4'b0001 << expected_valid_bytes) - 1'b1;
        if (m_axis_tkeep !== expected_keep)
          $fatal(1, "Packet %0d beat %0d TKEEP mismatch got=%b expected=%b",
                 out_packet, out_beat, m_axis_tkeep, expected_keep);

        for (lane = 0; lane < expected_valid_bytes; lane = lane + 1) begin
          if (m_axis_tdata[lane*8 +: 8] !== expected_byte(out_packet, out_byte + lane))
            $fatal(1, "Packet %0d byte %0d payload mismatch got=%02x expected=%02x",
                   out_packet, out_byte + lane, m_axis_tdata[lane*8 +: 8],
                   expected_byte(out_packet, out_byte + lane));
        end

        if (m_axis_tlast !== ((out_byte + expected_valid_bytes) ==
                              packet_length[out_packet]))
          $fatal(1, "Packet %0d TLAST mismatch at byte %0d", out_packet, out_byte);

        out_byte = out_byte + expected_valid_bytes;
        out_beat = out_beat + 1;
        if (m_axis_tlast) begin
          if (out_byte != packet_length[out_packet])
            $fatal(1, "Packet %0d output length mismatch", out_packet);
          $display("PACKET_PASS index=%0d ingress=%0d egress=%0d bytes=%0d metadata_length=%0d",
                   out_packet, packet_ingress[out_packet],
                   expected_egress(metadata_length[out_packet]),
                   packet_length[out_packet], metadata_length[out_packet]);
          out_packet = out_packet + 1;
          out_byte = 0;
          out_beat = 0;
        end
      end
    end
  end

  initial begin : stimulus
    int timeout;

    packet_length[0] = 64; packet_ingress[0] = 0; metadata_length[0] = 64;
    packet_length[1] = 65; packet_ingress[1] = 1; metadata_length[1] = 65;
    packet_length[2] = 66; packet_ingress[2] = 0; metadata_length[2] = 66;
    packet_length[3] = 67; packet_ingress[3] = 1; metadata_length[3] = 67;

    repeat (20) @(posedge clk);
    resetn <= 1'b1;
    repeat (10) @(posedge clk);

    // Minimal 04d-11 routing guard: 64->0, 65->1, 66/67->2.
    send_packet(0);
    send_packet(1);
    send_packet(2);
    send_packet(3);
    @(negedge clk);
    s_axis_tvalid <= 1'b0;
    s_axis_tlast <= 1'b0;
    s_axis_tkeep <= '0;
    user_metadata_in_valid <= 1'b0;

    timeout = 0;
    while ((out_packet < NUM_PACKETS) && (timeout < 20000)) begin
      @(posedge clk);
      timeout = timeout + 1;
    end
    if (out_packet != NUM_PACKETS)
      $fatal(1, "Timeout: received %0d/%0d packets", out_packet, NUM_PACKETS);
    if (metadata_valid_count != NUM_PACKETS)
      $fatal(1, "Metadata valid count mismatch got=%0d expected=%0d",
             metadata_valid_count, NUM_PACKETS);
    if (!first_beat_stall_seen || !mid_packet_stall_seen)
      $fatal(1, "Backpressure coverage missing first=%0d mid=%0d",
             first_beat_stall_seen, mid_packet_stall_seen);

    $display("VNP4_04D11_THREE_WAY_SIM_PASS packets=%0d metadata_valid=%0d input_stall=%0d output_stall=%0d first_stall=%0d mid_stall=%0d",
             out_packet, metadata_valid_count, input_stall_cycles,
             output_stall_cycles, first_beat_stall_seen, mid_packet_stall_seen);
    repeat (10) @(posedge clk);
    $finish;
  end
endmodule
