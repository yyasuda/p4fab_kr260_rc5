`timescale 1ns/1ps

module tb_p4fab_timestamp_metadata_transport;
  logic clk = 0;
  logic resetn = 0;
  logic [31:0] s_data;
  logic [3:0] s_keep;
  logic s_valid, s_ready, s_last;
  logic [82:0] s_user;
  logic [31:0] p4_data;
  logic [3:0] p4_keep;
  logic p4_valid, p4_ready, p4_last;
  logic [97:0] p4_meta;
  logic p4_meta_valid;
  logic [97:0] routed_meta;
  logic [31:0] m_data;
  logic [3:0] m_keep;
  logic m_valid, m_ready, m_last;
  logic [2:0] m_dest;
  logic invalid_egress;
  int accepted = 0;

  always #4 clk = ~clk;
  assign routed_meta = {p4_meta[97:34], 9'd1, p4_meta[24:0]};

  p4fab_vnp4_input_adapter input_adapter (
    .aclk(clk), .aresetn(resetn),
    .s_axis_tdata(s_data), .s_axis_tkeep(s_keep), .s_axis_tvalid(s_valid),
    .s_axis_tready(s_ready), .s_axis_tlast(s_last), .s_axis_tuser(s_user),
    .m_axis_tdata(p4_data), .m_axis_tkeep(p4_keep), .m_axis_tvalid(p4_valid),
    .m_axis_tready(p4_ready), .m_axis_tlast(p4_last),
    .user_metadata_out(p4_meta), .user_metadata_out_valid(p4_meta_valid));

  p4fab_vnp4_output_adapter output_adapter (
    .aclk(clk), .aresetn(resetn),
    .s_axis_tdata(p4_data), .s_axis_tkeep(p4_keep), .s_axis_tvalid(p4_valid),
    .s_axis_tready(p4_ready), .s_axis_tlast(p4_last),
    .user_metadata_in(routed_meta), .user_metadata_in_valid(p4_meta_valid),
    .m_axis_tdata(m_data), .m_axis_tkeep(m_keep), .m_axis_tvalid(m_valid),
    .m_axis_tready(m_ready), .m_axis_tlast(m_last), .m_axis_tdest(m_dest),
    .invalid_egress_pulse(invalid_egress));

  function automatic [8:0] ingress(input [2:0] source);
    case (source)
      3'd0: ingress = 0;
      3'd1: ingress = 1;
      3'd7: ingress = 7;
      default: ingress = 9'h1ff;
    endcase
  endfunction

  task automatic send_frame(input [2:0] source, input [63:0] timestamp,
                            input [15:0] length, input integer beats);
    integer beat;
    begin
      for (beat = 0; beat < beats; beat = beat + 1) begin
        @(negedge clk);
        s_data <= {8'hd0 + beat[7:0], 8'hc0 + beat[7:0],
                   8'hb0 + beat[7:0], 8'ha0 + beat[7:0]};
        s_keep <= 4'hf;
        s_last <= (beat == beats-1);
        s_user <= {source, timestamp, length};
        s_valid <= 1;
        do @(posedge clk); while (!s_ready);
        if (beat == 0) begin
          if (!p4_meta_valid) $fatal(1, "missing first-beat metadata");
          if (p4_meta[97:34] !== timestamp || p4_meta[33:25] !== 0 ||
              p4_meta[24:16] !== ingress(source) || p4_meta[15:0] !== length)
            $fatal(1, "98-bit ABI mismatch source=%b meta=%h", source, p4_meta);
        end else if (p4_meta_valid) begin
          $fatal(1, "metadata valid repeated within frame");
        end
      end
      @(negedge clk); s_valid <= 0; s_last <= 0;
    end
  endtask

  always @(posedge clk) begin
    if (resetn && m_valid && m_ready) begin
      if (m_dest !== 3'd1) $fatal(1, "egress ABI changed");
      accepted <= accepted + 1;
    end
    if (invalid_egress) $fatal(1, "unexpected invalid egress");
  end

  initial begin
    s_data = 0; s_keep = 0; s_valid = 0; s_last = 0; s_user = 0; m_ready = 1;
    repeat (4) @(posedge clk);
    resetn = 1;
    send_frame(3'd0, 64'h0102_0304_0506_0708, 16'd60, 1);
    fork
      begin
        repeat (2) @(negedge clk); m_ready <= 0;
        repeat (4) @(negedge clk); m_ready <= 1;
      end
      send_frame(3'd1, 64'h1112_1314_1516_1718, 16'd1518, 4);
    join
    send_frame(3'd7, 64'hfedc_ba98_7654_3210, 16'd68, 2);
    repeat (8) @(posedge clk);
    if (accepted != 7) $fatal(1, "accepted beat count mismatch %0d", accepted);
    $display("04H3_TIMESTAMP_METADATA_TRANSPORT_PASS beats=%0d", accepted);
    $finish;
  end
endmodule
