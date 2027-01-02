`timescale 1ns/1ps
module tb_p4fab_packet_fabric_statistics;
  logic clk=0,resetn=0;
  logic [2:0] sv,sr,sl,mv,mr,ml; logic [95:0] sd,md; logic [11:0] sk,mk;
  logic [248:0] su; logic [5:0] mu; logic [8:0] mt; logic reserved_error;
  logic [11:0] awaddr,araddr; logic awvalid,awready,wvalid,wready,bvalid,bready;
  logic [31:0] wdata,rdata; logic [3:0] wstrb; logic [1:0] bresp,rresp;
  logic arvalid,arready,rvalid,rready;
  integer pass_count=0;
  always #4 clk=~clk;
  task automatic check(input logic condition,input string name);
    if(!condition)$fatal(1,"FAIL: %s",name);
    else begin pass_count++; $display("PASS %0d: %s",pass_count,name); end
  endtask
  task automatic send_frame(input integer port,input [8:0] route,input [15:0] plen,
                             input integer beats,input [3:0] final_keep);
    integer i;
    begin
      for(i=0;i<beats;i=i+1) begin
        @(negedge clk);
        sd[port*32 +:32]=(i==0)?{23'd0,route}:32'h1234_0000+i;
        sk[port*4 +:4]=(i==beats-1)?final_keep:4'hf;
        su[port*83 +:83]={port==2?3'd7:port[2:0],64'h1000+port,plen};
        sv[port]=1;sl[port]=(i==beats-1);
        do @(posedge clk); while(!sr[port]);
      end
      @(negedge clk);sv[port]=0;sl[port]=0;sd[port*32 +:32]=0;
      sk[port*4 +:4]=0;su[port*83 +:83]=0;
    end
  endtask
  task automatic axil_write(input [11:0] addr,input [31:0] data);
    begin
      @(negedge clk);awaddr=addr;wdata=data;wstrb=4'hf;awvalid=1;wvalid=1;
      do @(posedge clk); while(!(awready&&wready));
      @(negedge clk);awvalid=0;wvalid=0;
      do @(posedge clk); while(!bvalid);
      @(negedge clk);
    end
  endtask
  task automatic axil_read(input [11:0] addr,output [31:0] data);
    begin
      @(negedge clk);araddr=addr;arvalid=1;
      do @(posedge clk); while(!arready);
      @(negedge clk);arvalid=0;
      do @(posedge clk); while(!rvalid);
      data=rdata; @(negedge clk);
    end
  endtask
  task automatic read64(input [11:0] addr,output [63:0] data);
    reg [31:0] lo,hi;
    begin axil_read(addr,lo);axil_read(addr+4,hi);data={hi,lo};end
  endtask
  reg [63:0] value;
  p4fab_packet_fabric_3port dut(
    .aclk(clk),.aresetn(resetn),.s_axi_aclk(clk),.s_axi_aresetn(resetn),
    .s_axi_awaddr(13'd0),.s_axi_awvalid(1'b0),.s_axi_wdata(32'd0),.s_axi_wstrb(4'd0),
    .s_axi_wvalid(1'b0),.s_axi_bready(1'b1),.s_axi_araddr(13'd0),.s_axi_arvalid(1'b0),
    .s_axi_rready(1'b1),.s_axis_tvalid(sv),.s_axis_tready(sr),.s_axis_tdata(sd),
    .s_axis_tkeep(sk),.s_axis_tlast(sl),.s_axis_tuser(su),
    .m_axis_tvalid(mv),.m_axis_tready(mr),.m_axis_tdata(md),.m_axis_tkeep(mk),
    .m_axis_tlast(ml),.m_axis_tuser_ingress_port(mu),
    .m_axis_tdest_egress_port(mt),.reserved_destination_error(reserved_error),
    .stats_axi_aresetn(resetn),
    .stats_axi_awaddr(awaddr),.stats_axi_awvalid(awvalid),.stats_axi_awready(awready),
    .stats_axi_wdata(wdata),.stats_axi_wstrb(wstrb),.stats_axi_wvalid(wvalid),
    .stats_axi_wready(wready),.stats_axi_bresp(bresp),.stats_axi_bvalid(bvalid),
    .stats_axi_bready(bready),.stats_axi_araddr(araddr),.stats_axi_arvalid(arvalid),
    .stats_axi_arready(arready),.stats_axi_rdata(rdata),.stats_axi_rresp(rresp),
    .stats_axi_rvalid(rvalid),.stats_axi_rready(rready));
  initial begin
    sv=0;sl=0;sd=0;sk=0;su=0;mr=3'b111;
    awaddr=0;awvalid=0;wdata=0;wstrb=0;wvalid=0;bready=1;
    araddr=0;arvalid=0;rready=1;
    repeat(4)@(posedge clk);resetn=1;repeat(2)@(posedge clk);
    read64(12'h020,value);check(value==0,"reset shadow reads zero");

    send_frame(0,1,60,1,4'hf);
    send_frame(1,0,67,2,4'h7);
    send_frame(2,7,1514,1,4'h7);
    send_frame(0,511,8,2,4'hf);
    repeat(4)@(posedge clk);
    check(dut.live_p4_drop_packets==1,"511 frame produces one integrated drop count");

    mr[0]=0;
    fork
      begin send_frame(1,0,4,1,4'hf); end
      begin
        repeat(3)@(posedge clk);#1;
        check(dut.live_ingress_packets[127:64]==1,"DEMUX backpressure reaches MUX SI without false ingress count");
        mr[0]=1;
      end
    join
    repeat(3)@(posedge clk);
    check(dut.live_ingress_packets[63:0]==2 &&
          dut.live_ingress_packets[127:64]==2 &&
          dut.live_ingress_packets[191:128]==1,"three ingress ports counted independently");
    check(dut.live_egress_packets[63:0]==2 &&
          dut.live_egress_packets[127:64]==1 &&
          dut.live_egress_packets[191:128]==1,"three DEMUX MI ports counted independently");

    axil_write(0,1);repeat(3)@(posedge clk);
    read64(12'h020,value);check(value==2,"snapshot port0 ingress packets");
    read64(12'h028,value);check(value==68,"MUX TUSER port0 packet_length slice");
    read64(12'h040,value);check(value==2,"snapshot port1 ingress packets");
    read64(12'h048,value);check(value==71,"MUX TUSER port1 packet_length slice");
    read64(12'h060,value);check(value==1,"snapshot port2 ingress packets");
    read64(12'h068,value);check(value==1514,"MUX TUSER port2 packet_length slice");
    read64(12'h030,value);check(value==2,"egress port0 packet count");
    read64(12'h038,value);check(value==11,"egress port0 TKEEP byte count");
    read64(12'h050,value);check(value==1,"egress port1 packet count");
    read64(12'h058,value);check(value==4,"egress port1 TKEEP byte count");
    read64(12'h070,value);check(value==1,"egress port2 packet count");
    read64(12'h078,value);check(value==3,"egress port2 TKEEP byte count");
    read64(12'h010,value);check(value==1,"snapshot P4 drop count");

    send_frame(2,7,4,1,4'hf);repeat(2)@(posedge clk);
    read64(12'h060,value);check(value==1,"shadow remains stable while live changes");
    axil_write(0,1);repeat(3)@(posedge clk);
    read64(12'h060,value);check(value==2,"resnapshot updates shadow");

    axil_write(0,2);repeat(3)@(posedge clk);
    check(dut.live_ingress_packets=='0 && dut.live_egress_packets=='0 &&
          dut.live_p4_drop_packets==0,"CLEAR clears live counters only");
    read64(12'h060,value);check(value==2,"CLEAR preserves last shadow");

    send_frame(0,1,4,1,4'hf);repeat(2)@(posedge clk);
    axil_write(0,3);repeat(5)@(posedge clk);
    check(dut.live_ingress_packets=='0 && dut.live_egress_packets=='0,
          "SNAPSHOT+CLEAR restarts live from zero when nothing counts on that edge");
    read64(12'h020,value);check(value==1,"SNAPSHOT+CLEAR preserves pre-clear ingress shadow");
    read64(12'h030,value);check(value==0,"unrelated shadow banks reflect current interval");
    read64(12'h050,value);check(value==1,"SNAPSHOT+CLEAR preserves pre-clear egress shadow");
    check(!reserved_error,"valid routes and 511 drop do not alter forwarding error contract unexpectedly");
    $display("ALL TESTS PASS: %0d/27",pass_count);$finish;
  end
endmodule
