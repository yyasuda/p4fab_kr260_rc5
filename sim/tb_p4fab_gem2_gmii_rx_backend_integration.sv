`timescale 1ns/1ps
module tb_p4fab_gem2_gmii_rx_backend_integration;
  localparam int ST_IDLE     = 0;
  localparam int ST_PREAMBLE = 1;
  localparam int ST_SFD      = 2;
  localparam int ST_BODY     = 3;
  localparam int ST_PADDING  = 4;
  localparam int ST_FCS      = 5;
  localparam int ST_IFG      = 6;

  logic clk = 0;
  logic aresetn = 0;
  logic [31:0] s_axis_tdata = 0;
  logic [3:0] s_axis_tkeep = 0;
  logic s_axis_tvalid = 0;
  logic s_axis_tready;
  logic s_axis_tlast = 0;
  logic [7:0] tx_tdata;
  logic tx_tvalid, tx_tready, tx_tlast;
  logic [7:0] gmii_rxd;
  logic gmii_rx_dv, gmii_rx_er, gmii_crs, gmii_col;
  logic [31:0] tx_input_frames, tx_completed_frames;
  logic [31:0] tx_protocol_error_frames;
  logic [31:0] current_level_bytes, max_level_bytes;
  logic [1:0] committed_frames, free_banks;
  logic [5:0] bank_states;

  byte golden_body [0:41];
  byte expected_bytes[$];
  int expected_lengths[$];
  int errors = 0;
  int observed_frames = 0;
  int active_position = 0;
  int idle_between_frames = 0;
  bit seen_frame = 0;
  logic previous_dv = 0;

  p4fab_tx_frame_store_32to8 u_store (
    .clk, .aresetn,
    .s_axis_tdata, .s_axis_tkeep, .s_axis_tvalid, .s_axis_tready, .s_axis_tlast,
    .tx_tdata, .tx_tvalid, .tx_tready, .tx_tlast,
    .tx_input_frames, .tx_completed_frames, .tx_protocol_error_frames,
    .current_level_bytes, .max_level_bytes, .committed_frames, .free_banks,
    .bank_states
  );

  p4fab_gem2_gmii_rx_backend u_backend (
    .clk, .aresetn,
    .tx_tdata, .tx_tvalid, .tx_tready, .tx_tlast,
    .gmii_rxd, .gmii_rx_dv, .gmii_rx_er, .gmii_crs, .gmii_col
  );

  always #4 clk = ~clk;

  function automatic [7:0] generated_body_byte(input int tag, input int index);
    generated_body_byte = (tag * 8'h31 + index * 8'h0d + (index >> 1)) & 8'hff;
  endfunction

  function automatic [31:0] reference_crc_byte(
    input [31:0] crc, input [7:0] data
  );
    reg [31:0] value;
    begin
      value = crc ^ data;
      for (int bit_index = 0; bit_index < 8; bit_index++)
        value = value[0] ? ((value >> 1) ^ 32'hedb8_8320) : (value >> 1);
      reference_crc_byte = value;
    end
  endfunction

  function automatic [3:0] final_keep(input int length);
    case (length % 4)
      1: final_keep = 4'b0001;
      2: final_keep = 4'b0011;
      3: final_keep = 4'b0111;
      default: final_keep = 4'b1111;
    endcase
  endfunction

  function automatic [7:0] body_byte(input int length, input int tag,
                                      input int index, input bit golden);
    if (golden)
      body_byte = golden_body[index];
    else
      body_byte = generated_body_byte(tag, index);
  endfunction

  task automatic enqueue_expected(input int length, input int tag,
                                  input bit golden = 0);
    reg [31:0] crc;
    reg [31:0] fcs;
    byte value;
    int padding;
    begin
      for (int n = 0; n < 7; n++) expected_bytes.push_back(8'h55);
      expected_bytes.push_back(8'hd5);
      crc = 32'hffff_ffff;
      for (int n = 0; n < length; n++) begin
        value = body_byte(length, tag, n, golden);
        expected_bytes.push_back(value);
        crc = reference_crc_byte(crc, value);
      end
      padding = (length < 60) ? 60-length : 0;
      for (int n = 0; n < padding; n++) begin
        expected_bytes.push_back(8'h00);
        crc = reference_crc_byte(crc, 8'h00);
      end
      fcs = ~crc;
      if (golden && fcs != 32'h96c1_b4ba) begin
        $display("ERROR golden reference FCS got=%08x expected=96c1b4ba", fcs);
        errors++;
      end
      expected_bytes.push_back(fcs[7:0]);
      expected_bytes.push_back(fcs[15:8]);
      expected_bytes.push_back(fcs[23:16]);
      expected_bytes.push_back(fcs[31:24]);
      expected_lengths.push_back(8 + length + padding + 4);
    end
  endtask

  task automatic drive_axis_beat(input [31:0] data, input [3:0] keep,
                                 input bit last);
    begin
      @(negedge clk);
      s_axis_tdata = data;
      s_axis_tkeep = keep;
      s_axis_tvalid = 1;
      s_axis_tlast = last;
      do @(posedge clk); while (!s_axis_tready);
      @(negedge clk);
      s_axis_tvalid = 0;
      s_axis_tlast = 0;
      s_axis_tkeep = 0;
    end
  endtask

  task automatic send_frame(input int length, input int tag,
                            input bit golden = 0);
    reg [31:0] word;
    int words;
    begin
      words = (length + 3) / 4;
      for (int word_index = 0; word_index < words; word_index++) begin
        word = '0;
        for (int lane = 0; lane < 4; lane++)
          if (word_index*4 + lane < length)
            word[8*lane +: 8] = body_byte(length, tag,
                                          word_index*4 + lane, golden);
        drive_axis_beat(word,
          (word_index == words-1) ? final_keep(length) : 4'b1111,
          word_index == words-1);
      end
    end
  endtask

  task automatic wait_complete;
    int guard;
    begin
      guard = 0;
      while ((expected_lengths.size() != 0 || gmii_rx_dv || tx_tvalid ||
              committed_frames != 0 || current_level_bytes != 0 ||
              u_backend.state != ST_IDLE) && guard < 20000) begin
        @(posedge clk);
        guard++;
      end
      if (guard == 20000) begin
        $display("ERROR wait_complete timeout state=%0d expected=%0d committed=%0d level=%0d",
          u_backend.state, expected_lengths.size(), committed_frames,
          current_level_bytes);
        errors++;
      end
      repeat (2) @(posedge clk);
    end
  endtask

  task automatic apply_reset;
    begin
      @(negedge clk);
      aresetn = 0;
      s_axis_tvalid = 0;
      s_axis_tlast = 0;
      s_axis_tkeep = 0;
      expected_bytes.delete();
      expected_lengths.delete();
      repeat (3) @(negedge clk);
      aresetn = 1;
      repeat (2) @(posedge clk);
    end
  endtask

  always @(posedge clk) begin
    byte expected;
    if (!aresetn) begin
      previous_dv <= 0;
      active_position = 0;
      idle_between_frames = 0;
      seen_frame = 0;
      if (tx_tready || gmii_rx_dv || gmii_rx_er || gmii_rxd != 0 ||
          gmii_crs || gmii_col) begin
        $display("ERROR non-idle output during reset");
        errors++;
      end
    end else begin
      if (gmii_rx_er || gmii_crs || gmii_col) begin
        $display("ERROR RX_ER/CRS/COL asserted");
        errors++;
      end

      if (u_backend.state == ST_BODY) begin
        if (!tx_tready) begin
          $display("ERROR BODY ready low");
          errors++;
        end
        if (!tx_tvalid) begin
          $display("ERROR TX store valid gap during BODY");
          errors++;
        end
      end else if (tx_tready) begin
        $display("ERROR ready high outside BODY state=%0d", u_backend.state);
        errors++;
      end

      if ((u_backend.state == ST_PREAMBLE || u_backend.state == ST_SFD ||
           u_backend.state == ST_BODY || u_backend.state == ST_PADDING ||
           u_backend.state == ST_FCS) != gmii_rx_dv) begin
        $display("ERROR RX_DV/state mismatch state=%0d dv=%b", u_backend.state,
                 gmii_rx_dv);
        errors++;
      end

      if (gmii_rx_dv) begin
        if (!previous_dv) begin
          if (seen_frame && idle_between_frames < 12) begin
            $display("ERROR IFG short cycles=%0d", idle_between_frames);
            errors++;
          end
          if (expected_lengths.size() == 0) begin
            $display("ERROR unexpected GMII frame start");
            errors++;
          end
          active_position = 0;
          idle_between_frames = 0;
          seen_frame = 1;
        end
        if (expected_bytes.size() == 0) begin
          $display("ERROR unexpected GMII byte %02x", gmii_rxd);
          errors++;
        end else begin
          expected = expected_bytes.pop_front();
          if (gmii_rxd !== expected) begin
            $display("ERROR GMII byte mismatch pos=%0d got=%02x expected=%02x state=%0d",
              active_position, gmii_rxd, expected, u_backend.state);
            errors++;
          end
        end
        active_position++;
      end else begin
        if (previous_dv) begin
          if (expected_lengths.size() == 0 ||
              active_position != expected_lengths[0]) begin
            $display("ERROR active length got=%0d expected=%0d", active_position,
              expected_lengths.size() ? expected_lengths[0] : -1);
            errors++;
          end else begin
            void'(expected_lengths.pop_front());
            observed_frames++;
          end
          idle_between_frames = 1;
        end else if (seen_frame) begin
          idle_between_frames++;
        end
      end
      previous_dv <= gmii_rx_dv;
    end
  end

  initial begin
    int frames_before;
    #500000;
    $fatal(1, "TIMEOUT errors=%0d frames=%0d state=%0d", errors,
           observed_frames, u_backend.state);
  end

  initial begin
    static byte capture [0:41] = '{
      8'hff,8'hff,8'hff,8'hff,8'hff,8'hff,
      8'h00,8'h0a,8'h35,8'h29,8'h1e,8'h69,8'h88,8'hb5,
      8'h5f,8'h5f,8'h53,8'h45,8'h51,8'h3d,8'h30,8'h30,
      8'h34,8'h32,8'h20,8'h4c,8'h45,8'h4e,8'h3d,8'h30,
      8'h30,8'h34,8'h32,8'h20,
      8'h2a,8'h2a,8'h2a,8'h2a,8'h2a,8'h2a,8'h2a,8'h2a
    };
    int frames_before;
    for (int n = 0; n < 42; n++) golden_body[n] = capture[n];

    apply_reset();

    // Test 1: exact 04d-2 42-byte body, zero padding and known FCS.
    enqueue_expected(42, 0, 1);
    send_frame(42, 0, 1);
    wait_complete();

    // Test 2: exactly minimum-sized body, no padding.
    enqueue_expected(60, 2);
    send_frame(60, 2);
    wait_complete();

    // Test 3: partial final AXIS beat and RAM word boundaries.
    enqueue_expected(67, 3);
    send_frame(67, 3);
    wait_complete();

    // Test 4: second frame commits while the first frame is being emitted.
    frames_before = observed_frames;
    enqueue_expected(60, 4);
    enqueue_expected(67, 5);
    send_frame(60, 4);
    send_frame(67, 5);
    wait_complete();
    if (observed_frames != frames_before + 2) begin
      $display("ERROR back-to-back frame count delta=%0d",
               observed_frames-frames_before);
      errors++;
    end

    // Test 5: reset during BODY discards the partial frame in both blocks.
    enqueue_expected(80, 6);
    send_frame(80, 6);
    wait(u_backend.state == ST_BODY && u_backend.body_length == 10);
    apply_reset();
    if (tx_tvalid || committed_frames != 0 || current_level_bytes != 0 ||
        gmii_rx_dv) begin
      $display("ERROR reset did not clear partial frame");
      errors++;
    end
    enqueue_expected(60, 7);
    send_frame(60, 7);
    wait_complete();

    if (expected_bytes.size() != 0 || expected_lengths.size() != 0) begin
      $display("ERROR expected queues not empty bytes=%0d frames=%0d",
               expected_bytes.size(), expected_lengths.size());
      errors++;
    end
    if (tx_protocol_error_frames != 0) begin
      $display("ERROR unexpected store protocol errors=%0d",
               tx_protocol_error_frames);
      errors++;
    end

    if (errors != 0)
      $fatal(1, "04D8_GMII_RX_BACKEND_FAIL errors=%0d", errors);
    $display("04D8_GMII_RX_BACKEND_PASS frames=%0d golden=PASS len60=PASS len67=PASS back_to_back=PASS reset=PASS",
             observed_frames);
    $finish;
  end
endmodule
