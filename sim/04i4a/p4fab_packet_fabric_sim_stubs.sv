`timescale 1ns/1ps

module p4fab_axis_mux_3to1 (
  input logic aclk, input logic aresetn,
  input logic [2:0] s_axis_tvalid, output logic [2:0] s_axis_tready,
  input logic [95:0] s_axis_tdata, input logic [11:0] s_axis_tkeep,
  input logic [2:0] s_axis_tlast, input logic [248:0] s_axis_tuser,
  output logic m_axis_tvalid, input logic m_axis_tready,
  output logic [31:0] m_axis_tdata, output logic [3:0] m_axis_tkeep,
  output logic m_axis_tlast, output logic [82:0] m_axis_tuser,
  input logic [2:0] s_req_suppress, output logic s_decode_err
);
  logic locked;
  logic [1:0] selected;
  logic [1:0] choice;
  always_comb begin
    if (locked) choice = selected;
    else if (s_axis_tvalid[0] && !s_req_suppress[0]) choice = 0;
    else if (s_axis_tvalid[1] && !s_req_suppress[1]) choice = 1;
    else choice = 2;
    m_axis_tvalid = s_axis_tvalid[choice] && !s_req_suppress[choice];
    m_axis_tdata = s_axis_tdata[choice*32 +: 32];
    m_axis_tkeep = s_axis_tkeep[choice*4 +: 4];
    m_axis_tlast = s_axis_tlast[choice];
    m_axis_tuser = s_axis_tuser[choice*83 +: 83];
    s_axis_tready = '0;
    s_axis_tready[choice] = m_axis_tready && !s_req_suppress[choice];
    s_decode_err = 1'b0;
  end
  always_ff @(posedge aclk or negedge aresetn) begin
    if (!aresetn) begin locked <= 0; selected <= 0; end
    else if (m_axis_tvalid && m_axis_tready) begin
      if (!locked && !m_axis_tlast) begin locked <= 1; selected <= choice; end
      else if (m_axis_tlast) locked <= 0;
    end
  end
endmodule

module p4fab_axis_demux_1to3 (
  input logic aclk, input logic aresetn,
  input logic s_axis_tvalid, output logic s_axis_tready,
  input logic [31:0] s_axis_tdata, input logic [3:0] s_axis_tkeep,
  input logic s_axis_tlast, input logic [1:0] s_axis_tuser,
  input logic [2:0] s_axis_tdest,
  output logic [2:0] m_axis_tvalid, input logic [2:0] m_axis_tready,
  output logic [95:0] m_axis_tdata, output logic [11:0] m_axis_tkeep,
  output logic [2:0] m_axis_tlast, output logic [5:0] m_axis_tuser,
  output logic [8:0] m_axis_tdest, output logic s_decode_err
);
  logic [1:0] index;
  logic valid_dest;
  always_comb begin
    valid_dest = 1;
    case (s_axis_tdest)
      3'd0: index = 0;
      3'd1: index = 1;
      3'd7: index = 2;
      default: begin index = 0; valid_dest = 0; end
    endcase
    m_axis_tvalid = '0; m_axis_tdata = '0; m_axis_tkeep = '0;
    m_axis_tlast = '0; m_axis_tuser = '0; m_axis_tdest = '0;
    if (valid_dest) begin
      m_axis_tvalid[index] = s_axis_tvalid;
      m_axis_tdata[index*32 +: 32] = s_axis_tdata;
      m_axis_tkeep[index*4 +: 4] = s_axis_tkeep;
      m_axis_tlast[index] = s_axis_tlast;
      m_axis_tuser[index*2 +: 2] = s_axis_tuser;
      m_axis_tdest[index*3 +: 3] = s_axis_tdest;
      s_axis_tready = m_axis_tready[index];
    end else s_axis_tready = 1'b1;
    s_decode_err = s_axis_tvalid && s_axis_tready && !valid_dest;
  end
endmodule

module vnp4_04b_cross_ip (
  input logic s_axis_aclk, input logic s_axis_aresetn,
  input logic cam_mem_aclk, input logic cam_mem_aresetn,
  input logic s_axi_aclk, input logic s_axi_aresetn,
  input logic [12:0] s_axi_awaddr, input logic s_axi_awvalid,
  output logic s_axi_awready, input logic [31:0] s_axi_wdata,
  input logic [3:0] s_axi_wstrb, input logic s_axi_wvalid,
  output logic s_axi_wready, output logic [1:0] s_axi_bresp,
  output logic s_axi_bvalid, input logic s_axi_bready,
  input logic [12:0] s_axi_araddr, input logic s_axi_arvalid,
  output logic s_axi_arready, output logic [31:0] s_axi_rdata,
  output logic [1:0] s_axi_rresp, output logic s_axi_rvalid,
  input logic s_axi_rready,
  input logic [97:0] user_metadata_in, input logic user_metadata_in_valid,
  output logic [97:0] user_metadata_out, output logic user_metadata_out_valid,
  input logic [31:0] s_axis_tdata, input logic [3:0] s_axis_tkeep,
  input logic s_axis_tlast, input logic s_axis_tvalid, output logic s_axis_tready,
  output logic [31:0] m_axis_tdata, output logic [3:0] m_axis_tkeep,
  output logic m_axis_tlast, output logic m_axis_tvalid, input logic m_axis_tready
);
  always_comb begin
    s_axis_tready = m_axis_tready;
    m_axis_tdata = s_axis_tdata;
    m_axis_tkeep = s_axis_tkeep;
    m_axis_tlast = s_axis_tlast;
    m_axis_tvalid = s_axis_tvalid;
    user_metadata_out = user_metadata_in;
    user_metadata_out[33:25] = s_axis_tdata[8:0];
    user_metadata_out_valid = user_metadata_in_valid;
    s_axi_awready = 1; s_axi_wready = 1; s_axi_bresp = 0; s_axi_bvalid = 0;
    s_axi_arready = 1; s_axi_rdata = 0; s_axi_rresp = 0; s_axi_rvalid = 0;
  end
endmodule
