module p4fab_axis_mux_6to1_recirc (
  input logic clk, input logic rstn,
  input logic [191:0] s_tdata, input logic [23:0] s_tkeep,
  input logic [599:0] s_tuser,
  input logic [5:0] s_tvalid, output logic [5:0] s_tready,
  input logic [5:0] s_tlast,
  output logic [31:0] m_tdata, output logic [3:0] m_tkeep,
  output logic [99:0] m_tuser,
  output logic m_tvalid, input logic m_tready, output logic m_tlast, output logic locked
);
  logic held; logic [2:0] sel, choice; logic [2:0] rr; integer i; logic found;
  always_comb begin
    s_tready='0; m_tdata='0; m_tkeep='0; m_tuser='0; m_tvalid=0; m_tlast=0; found=0; choice=sel;
    if (held) begin
      s_tready[sel]=m_tready; m_tdata=s_tdata[sel*32 +: 32];
      m_tkeep=s_tkeep[sel*4 +: 4]; m_tvalid=s_tvalid[sel]; m_tlast=s_tlast[sel];
      m_tuser=s_tuser[sel*100 +: 100];
    end else begin
      for (i=0;i<6;i=i+1) if (!found && s_tvalid[(rr+i)%6]) begin
        choice=(rr+i)%6; found=1; s_tready[(rr+i)%6]=m_tready;
        m_tdata=s_tdata[((rr+i)%6)*32 +: 32]; m_tkeep=s_tkeep[((rr+i)%6)*4 +: 4];
        m_tuser=s_tuser[((rr+i)%6)*100 +: 100];
        m_tvalid=1; m_tlast=s_tlast[(rr+i)%6];
      end
    end
  end
  always_ff @(posedge clk or negedge rstn) begin
    if (!rstn) begin held<=0; rr<=0; sel<=0; end
    else if (m_tvalid && m_tready) begin
      if (m_tlast) begin held<=0; rr<=(choice==3'd5)?3'd0:choice+1'b1; end else begin held<=1; sel<=choice; end
    end else if (!held && m_tvalid) begin held<=1; sel<=choice; end
  end
  assign locked = held;
endmodule
