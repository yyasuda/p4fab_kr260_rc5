`timescale 1ns/1ps

module tb_04h3_timestamp;

  localparam int HIT_PACKETS = 3;
  logic clk = 0;
  logic resetn = 0;
  logic [31:0] s_axis_tdata = 0;
  logic [3:0] s_axis_tkeep = 0;
  logic s_axis_tvalid = 0, s_axis_tready, s_axis_tlast = 0;
  logic [97:0] metadata_in = 0;
  logic metadata_in_valid = 0;
  logic [31:0] m_axis_tdata;
  logic [3:0] m_axis_tkeep;
  logic m_axis_tvalid, m_axis_tready = 1, m_axis_tlast;
  logic [97:0] metadata_out;
  logic metadata_out_valid;
  logic [12:0] axi_addr = 0;
  logic [31:0] axi_wdata = 0;
  logic [3:0] axi_wstrb = 0;
  logic [1:0] axi_resp;
  logic [31:0] axi_rdata;
  logic axi_arready, axi_awready, axi_bvalid, axi_rvalid, axi_wready;
  logic axi_arvalid = 0, axi_awvalid = 0, axi_wvalid = 0;
  int out_packet = 0;
  int out_byte = 0;
  int output_stalls = 0;
  logic [63:0] timestamps [0:HIT_PACKETS-1];
  logic [8:0] ingress_ports [0:HIT_PACKETS-1];
  logic [15:0] packet_lengths [0:HIT_PACKETS-1];
  vitis_net_p4_dpi_pkg::XilVitisNetP4DPIHandle dpi;
  logic [1023:0] table_key, table_mask, table_response;
  string instHierPath = $sformatf("%m");

  export "DPI-C" task axi_lite_wr;
  export "DPI-C" task axi_lite_rd;

  always #4 clk = ~clk;

  vnp4_04b_cross_ip dut (
    .s_axis_aclk(clk), .s_axis_aresetn(resetn),
    .s_axi_aclk(clk), .s_axi_aresetn(resetn),
    .cam_mem_aclk(clk), .cam_mem_aresetn(resetn),
    .user_metadata_in(metadata_in), .user_metadata_in_valid(metadata_in_valid),
    .user_metadata_out(metadata_out), .user_metadata_out_valid(metadata_out_valid),
    .s_axis_tdata(s_axis_tdata), .s_axis_tkeep(s_axis_tkeep),
    .s_axis_tlast(s_axis_tlast), .s_axis_tvalid(s_axis_tvalid),
    .s_axis_tready(s_axis_tready),
    .m_axis_tdata(m_axis_tdata), .m_axis_tkeep(m_axis_tkeep),
    .m_axis_tlast(m_axis_tlast), .m_axis_tvalid(m_axis_tvalid),
    .m_axis_tready(m_axis_tready),
    .s_axi_araddr(axi_addr), .s_axi_arready(axi_arready), .s_axi_arvalid(axi_arvalid),
    .s_axi_awaddr(axi_addr), .s_axi_awready(axi_awready), .s_axi_awvalid(axi_awvalid),
    .s_axi_bready(1'b1), .s_axi_bresp(axi_resp), .s_axi_bvalid(axi_bvalid),
    .s_axi_rdata(axi_rdata), .s_axi_rready(1'b1), .s_axi_rresp(),
    .s_axi_rvalid(axi_rvalid), .s_axi_wdata(axi_wdata),
    .s_axi_wready(axi_wready), .s_axi_wstrb(axi_wstrb), .s_axi_wvalid(axi_wvalid));

  function automatic [7:0] packet_byte(input bit hit, input int index);
    if (index < 6)
      packet_byte = hit ? (8'h10 + index[7:0]) : (8'he0 + index[7:0]);
    else
      packet_byte = 8'h40 + index[7:0];
  endfunction

  function automatic [7:0] expected_byte(input int packet, input int index);
    logic [63:0] ts;
    begin
      ts = timestamps[packet];
      if (index == 14) expected_byte = 8'h00;
      else if (index == 15) expected_byte = ingress_ports[packet][7:0];
      else if (index == 16) expected_byte = packet_lengths[packet][15:8];
      else if (index == 17) expected_byte = packet_lengths[packet][7:0];
      else if (index >= 18 && index <= 25)
        expected_byte = ts[63 - (index-18)*8 -: 8];
      else expected_byte = packet_byte(1'b1, index);
    end
  endfunction

  task axi_lite_wr(input int address, input int data);
    bit aw_done, w_done;
    begin
      @(negedge clk);
      axi_addr <= address[12:0]; axi_wdata <= data; axi_wstrb <= 4'hf;
      axi_awvalid <= 1; axi_wvalid <= 1; aw_done = 0; w_done = 0;
      while (!(aw_done && w_done)) begin
        @(posedge clk);
        if (axi_awvalid && axi_awready) aw_done = 1;
        if (axi_wvalid && axi_wready) w_done = 1;
        @(negedge clk);
        if (aw_done) axi_awvalid <= 0;
        if (w_done) axi_wvalid <= 0;
      end
      while (!axi_bvalid) @(posedge clk);
      @(negedge clk);
    end
  endtask

  task axi_lite_rd(input int address, inout int data);
    begin
      @(negedge clk); axi_addr <= address[12:0]; axi_arvalid <= 1;
      do @(posedge clk); while (!axi_arready);
      @(negedge clk); axi_arvalid <= 0;
      while (!axi_rvalid) @(posedge clk);
      data = axi_rdata;
      @(negedge clk);
    end
  endtask

  task automatic send_packet(input bit hit, input [8:0] ingress_port,
                             input [15:0] packet_length,
                             input [63:0] timestamp);
    int offset, lane, count;
    logic [31:0] data;
    logic [3:0] keep;
    begin
      offset = 0;
      while (offset < packet_length) begin
        count = packet_length - offset;
        if (count > 4) count = 4;
        data = 0; keep = 0;
        for (lane = 0; lane < count; lane++) begin
          data[lane*8 +: 8] = packet_byte(hit, offset + lane);
          keep[lane] = 1;
        end
        @(negedge clk);
        s_axis_tdata <= data;
        s_axis_tkeep <= keep;
        s_axis_tlast <= (offset + count == packet_length);
        s_axis_tvalid <= 1;
        metadata_in <= {timestamp, 9'd0, ingress_port, packet_length};
        metadata_in_valid <= (offset == 0);
        do @(posedge clk); while (!s_axis_tready);
        offset += count;
      end
      @(negedge clk);
      s_axis_tvalid <= 0; s_axis_tlast <= 0; metadata_in_valid <= 0;
    end
  endtask

  always @(posedge clk) begin : scoreboard
    int lane, valid_bytes;
    if (resetn && m_axis_tvalid && !m_axis_tready)
      output_stalls <= output_stalls + 1;
    if (resetn && m_axis_tvalid && m_axis_tready) begin
      if (out_packet >= HIT_PACKETS) $fatal(1, "unexpected output packet");
      valid_bytes = packet_lengths[out_packet] - out_byte;
      if (valid_bytes > 4) valid_bytes = 4;
      for (lane = 0; lane < valid_bytes; lane++)
        if (m_axis_tdata[lane*8 +: 8] !== expected_byte(out_packet, out_byte+lane))
          $fatal(1, "packet %0d byte %0d got=%02x exp=%02x", out_packet,
                 out_byte+lane, m_axis_tdata[lane*8 +: 8],
                 expected_byte(out_packet, out_byte+lane));
      if (out_byte == 0) begin
        if (!metadata_out_valid) $fatal(1, "missing output metadata");
        if (metadata_out[97:34] !== timestamps[out_packet] ||
            metadata_out[33:25] !== 9'd1 ||
            metadata_out[24:16] !== ingress_ports[out_packet] ||
            metadata_out[15:0] !== packet_lengths[out_packet])
          $fatal(1, "output metadata ABI mismatch packet=%0d meta=%h", out_packet,
                 metadata_out);
      end
      out_byte += valid_bytes;
      if (m_axis_tlast) begin
        if (out_byte != packet_lengths[out_packet]) $fatal(1, "length mismatch");
        out_packet += 1;
        out_byte = 0;
      end
    end
  end

  initial begin
    timestamps[0] = 64'h0102_0304_0506_0708;
    timestamps[1] = 64'h1112_1314_1516_1718;
    timestamps[2] = 64'hfedc_ba98_7654_3210;
    ingress_ports[0] = 0; ingress_ports[1] = 1; ingress_ports[2] = 2;
    packet_lengths[0] = 30; packet_lengths[1] = 31; packet_lengths[2] = 64;
    repeat (8) @(posedge clk);
    resetn = 1;
    repeat (8) @(posedge clk);

    dpi.cfg = vnp4_04b_cross_ip_pkg::XilVitisNetP4Config;
    dpi.meta = vnp4_04b_cross_ip_pkg::XilVitisNetP4UserMetadataFields;
    dpi.plugin = vnp4_04b_cross_ip_pkg::PLUGIN_MODE;
    dpi.pluginJson = vnp4_04b_cross_ip_pkg::PLUGIN_JSON;
    $display("04H3_DPI_SCOPE=%s", instHierPath);
    vitis_net_p4_dpi_pkg::XilVitisNetP4DPIinit(dpi, instHierPath);
    table_key = 48'h1011_1213_1415;
    table_mask = 0;
    table_response = (9'd1 << 1); // action 0 followed by 9-bit port
    vitis_net_p4_dpi_pkg::XilVitisNetP4DPItableAdd(
      dpi, "l2_fwd", table_key, table_mask, table_response, 0);

    send_packet(0, 9'd0, 16'd30, 64'hdead_beef_dead_beef);
    repeat (80) @(posedge clk);
    if (out_packet != 0) $fatal(1, "default-drop packet reached output");

    send_packet(1, ingress_ports[0], packet_lengths[0], timestamps[0]);
    fork
      begin repeat (20) @(posedge clk); m_axis_tready <= 0;
            repeat (7) @(posedge clk); m_axis_tready <= 1; end
      begin
        send_packet(1, ingress_ports[1], packet_lengths[1], timestamps[1]);
        send_packet(1, ingress_ports[2], packet_lengths[2], timestamps[2]);
      end
    join
    repeat (300) @(posedge clk);
    if (out_packet != HIT_PACKETS) $fatal(1, "only %0d hit packets observed", out_packet);
    if (output_stalls == 0) $fatal(1, "backpressure not exercised");
    vitis_net_p4_dpi_pkg::XilVitisNetP4DPIexit(dpi);
    $display("04H3_VNP4_TIMESTAMP_P4_PASS hit=%0d drop=1 stalls=%0d", out_packet,
             output_stalls);
    $finish;
  end
endmodule
