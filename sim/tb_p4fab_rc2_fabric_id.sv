`timescale 1ns/1ps

module tb_p4fab_rc2_fabric_id;
  logic clk = 0;
  logic resetn = 0;

  logic [31:0] in_data;
  logic [3:0] in_keep;
  logic in_valid, in_ready, in_last;
  logic [82:0] in_user;
  logic [31:0] ia_data;
  logic [3:0] ia_keep;
  logic ia_valid, ia_ready, ia_last;
  logic [97:0] ia_metadata;
  logic ia_metadata_valid;

  logic [31:0] out_data;
  logic [3:0] out_keep;
  logic out_valid, out_ready, out_last;
  logic [97:0] out_metadata;
  logic out_metadata_valid;
  logic [31:0] routed_data;
  logic [3:0] routed_keep;
  logic routed_valid, routed_ready, routed_last;
  logic [2:0] routed_dest;
  logic invalid_pulse, p4_drop_pulse;

  integer pass_count = 0;
  integer routed_beats = 0;
  integer invalid_count = 0;
  integer p4_drop_count = 0;
  logic [2:0] last_dest;

  always #4 clk = ~clk;

  p4fab_vnp4_input_adapter input_adapter (
    .aclk(clk), .aresetn(resetn),
    .s_axis_tdata(in_data), .s_axis_tkeep(in_keep),
    .s_axis_tvalid(in_valid), .s_axis_tready(in_ready),
    .s_axis_tlast(in_last), .s_axis_tuser(in_user),
    .m_axis_tdata(ia_data), .m_axis_tkeep(ia_keep),
    .m_axis_tvalid(ia_valid), .m_axis_tready(ia_ready),
    .m_axis_tlast(ia_last), .user_metadata_out(ia_metadata),
    .user_metadata_out_valid(ia_metadata_valid));

  p4fab_vnp4_output_adapter output_adapter (
    .aclk(clk), .aresetn(resetn),
    .s_axis_tdata(out_data), .s_axis_tkeep(out_keep),
    .s_axis_tvalid(out_valid), .s_axis_tready(out_ready),
    .s_axis_tlast(out_last), .user_metadata_in(out_metadata),
    .user_metadata_in_valid(out_metadata_valid),
    .m_axis_tdata(routed_data), .m_axis_tkeep(routed_keep),
    .m_axis_tvalid(routed_valid), .m_axis_tready(routed_ready),
    .m_axis_tlast(routed_last), .m_axis_tdest(routed_dest),
    .invalid_egress_pulse(invalid_pulse),
    .p4_drop_pulse(p4_drop_pulse));

  always @(posedge clk) begin
    #1;
    if (routed_valid && routed_ready) begin
      routed_beats = routed_beats + 1;
      last_dest = routed_dest;
    end
    if (invalid_pulse)
      invalid_count = invalid_count + 1;
    if (p4_drop_pulse)
      p4_drop_count = p4_drop_count + 1;
  end

  task automatic check(input logic condition, input string name);
    if (!condition)
      $fatal(1, "FAIL: %s", name);
    pass_count = pass_count + 1;
    $display("PASS %0d: %s", pass_count, name);
  endtask

  task automatic check_ingress(input logic [2:0] fabric_id,
                               input logic [8:0] expected_port,
                               input logic [63:0] timestamp,
                               input logic [15:0] length);
    begin
      @(negedge clk);
      in_data = 32'h1234_5678;
      in_keep = 4'hf;
      in_last = 1'b1;
      in_user = {fabric_id, timestamp, length};
      in_valid = 1'b1;
      #1;
      check(ia_metadata_valid, "ingress metadata valid on first beat");
      check(ia_metadata[97:34] == timestamp, "ingress timestamp preserved");
      check(ia_metadata[33:25] == 9'd0, "ingress initializes egress_port");
      check(ia_metadata[24:16] == expected_port, "fabric ID maps to 9-bit ingress_port");
      check(ia_metadata[15:0] == length, "ingress packet_length preserved");
      do @(posedge clk); while (!in_ready);
      @(negedge clk);
      in_valid = 1'b0;
      in_last = 1'b0;
    end
  endtask

  task automatic check_route(input logic [8:0] egress_port,
                             input logic expect_route,
                             input logic [2:0] expected_dest,
                             input logic expect_explicit_drop);
    integer before_beats;
    integer before_invalid;
    integer before_drop;
    begin
      before_beats = routed_beats;
      before_invalid = invalid_count;
      before_drop = p4_drop_count;
      @(negedge clk);
      out_data = 32'hcafe_0000 | egress_port;
      out_keep = 4'hf;
      out_last = 1'b1;
      out_metadata = '0;
      out_metadata[33:25] = egress_port;
      out_metadata_valid = 1'b1;
      out_valid = 1'b1;
      do @(posedge clk); while (!out_ready);
      @(negedge clk);
      out_valid = 1'b0;
      out_last = 1'b0;
      out_metadata_valid = 1'b0;
      repeat (2) @(posedge clk);
      if (expect_route) begin
        check(routed_beats == before_beats + 1,
              "valid egress produces exactly one routed beat");
        check(last_dest == expected_dest, "valid egress selects exact fabric ID");
        check(invalid_count == before_invalid && p4_drop_count == before_drop,
              "valid egress produces no drop indication");
      end else begin
        check(routed_beats == before_beats,
              "invalid/unimplemented egress produces no routed beat");
        check(invalid_count == before_invalid + 1,
              "invalid/unimplemented egress uses existing invalid pulse");
        check(p4_drop_count == before_drop + (expect_explicit_drop ? 1 : 0),
              "only explicit 511 uses existing P4 drop pulse");
      end
    end
  endtask

  initial begin
    in_data = 0;
    in_keep = 0;
    in_valid = 0;
    in_last = 0;
    in_user = 0;
    ia_ready = 1;
    out_data = 0;
    out_keep = 0;
    out_valid = 0;
    out_last = 0;
    out_metadata = 0;
    out_metadata_valid = 0;
    routed_ready = 1;
    last_dest = 0;

    repeat (4) @(posedge clk);
    resetn = 1;

    check_ingress(3'd0, 9'd0, 64'h0011_2233_4455_6677, 16'd60);
    check_ingress(3'd1, 9'd1, 64'h1122_3344_5566_7788, 16'd67);
    check_ingress(3'd7, 9'd7, 64'hfedc_ba98_7654_3210, 16'd1514);

    check_route(9'd0, 1'b1, 3'd0, 1'b0);
    check_route(9'd1, 1'b1, 3'd1, 1'b0);
    check_route(9'd7, 1'b1, 3'd7, 1'b0);

    check_route(9'd2, 1'b0, 3'd0, 1'b0);
    check_route(9'd6, 1'b0, 3'd0, 1'b0);
    check_route(9'd8, 1'b0, 3'd0, 1'b0);
    check_route(9'd9, 1'b0, 3'd0, 1'b0);
    check_route(9'd15, 1'b0, 3'd0, 1'b0);
    check_route(9'd510, 1'b0, 3'd0, 1'b0);
    check_route(9'd511, 1'b0, 3'd0, 1'b1);

    $display("05A2_RC2_FABRIC_ID_PASS checks=%0d routed=%0d invalid=%0d explicit_drop=%0d",
             pass_count, routed_beats, invalid_count, p4_drop_count);
    $finish;
  end
endmodule
