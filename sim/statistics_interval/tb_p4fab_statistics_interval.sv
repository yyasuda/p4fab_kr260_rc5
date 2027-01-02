`timescale 1ns/1ps
// CONTROL=3 (p4fab-stats -c show) must split the traffic into intervals without losing or repeating an event.
// Production RTL: AXI4-Lite slave + live counters + shadow.  Two independent checks for all 22 counters:
//   sum    values read over AXI for each CONTROL=3, plus the remainder of a last SNAPSHOT = all events driven
//   model  live and shadow after every clock, with the boundary at the SNAPSHOT edge (its events are in the new interval)
module tb_p4fab_statistics_interval;
  parameter bit COMMIT = 1'b1;
  localparam int N=5, C=22;
  logic clk=0, data_rstn=0, ctl_rstn=0;
  always #4 clk=~clk;

  // events, driven on the falling edge
  logic [N-1:0] iv=0, ir=0, il=0, ev=0, er=0, el=0, cv=0; logic [N*16-1:0] ilen=0; logic [N*4-1:0] ek=0; logic [15:0] cb=0;
  logic pd=0, rd=0;
  logic [11:0] awaddr=0, araddr=0; logic awvalid=0, awready, wvalid=0, wready, bvalid, bready=1, arvalid=0, arready, rvalid, rready=1;
  logic [31:0] wdata=0, rdata; logic [3:0] wstrb=0; logic [1:0] bresp, rresp; logic snap, clr;
  logic [N*64-1:0] lip, lib, lep, leb, sip, sib, sep, seb; logic [63:0] lpd, lrd, spd, srd;
`ifndef BEFORE_RC5_6
  logic rst;
`endif
  p4fab_live_counters #(.NUM_PORTS(N),.EGRESS_COMMIT_MODE(COMMIT)) live(.clk(clk),.aresetn(data_rstn),.clear(clr),
`ifndef BEFORE_RC5_6
    .restart(rst),
`endif
    .ingress_tvalid(iv),.ingress_tready(ir),.ingress_tlast(il),.ingress_packet_length(ilen),
    .egress_tvalid(ev),.egress_tready(er),.egress_tlast(el),.egress_tkeep(ek),.egress_commit_valid(cv),.egress_commit_bytes(cb),
    .p4_drop_pulse(pd),.recirc_drop_pulse(rd),
    .ingress_packets(lip),.ingress_bytes(lib),.egress_packets(lep),.egress_bytes(leb),.p4_drop_packets(lpd),.recirc_drop_packets(lrd));
  p4fab_counter_snapshot #(.NUM_PORTS(N)) shadow(.clk(clk),.aresetn(data_rstn),.snapshot(snap),
    .live_ingress_packets(lip),.live_ingress_bytes(lib),.live_egress_packets(lep),.live_egress_bytes(leb),
    .live_p4_drop_packets(lpd),.live_recirc_drop_packets(lrd),
    .shadow_ingress_packets(sip),.shadow_ingress_bytes(sib),.shadow_egress_packets(sep),.shadow_egress_bytes(seb),
    .shadow_p4_drop_packets(spd),.shadow_recirc_drop_packets(srd));
  p4fab_statistics_axil #(.NUM_PORTS(N)) axil(.clk(clk),.aresetn(ctl_rstn),
    .s_axi_awaddr(awaddr),.s_axi_awvalid(awvalid),.s_axi_awready(awready),.s_axi_wdata(wdata),.s_axi_wstrb(wstrb),
    .s_axi_wvalid(wvalid),.s_axi_wready(wready),.s_axi_bresp(bresp),.s_axi_bvalid(bvalid),.s_axi_bready(bready),
    .s_axi_araddr(araddr),.s_axi_arvalid(arvalid),.s_axi_arready(arready),.s_axi_rdata(rdata),.s_axi_rresp(rresp),
    .s_axi_rvalid(rvalid),.s_axi_rready(rready),
    .shadow_ingress_packets(sip),.shadow_ingress_bytes(sib),.shadow_egress_packets(sep),.shadow_egress_bytes(seb),
    .shadow_p4_drop_packets(spd),.shadow_recirc_drop_packets(srd),
`ifndef BEFORE_RC5_6
    .restart_pulse(rst),
`endif
    .snapshot_pulse(snap),.clear_pulse(clr));

  function automatic [63:0] live_of(input int i);
    if (i==20) live_of=lpd; else if (i==21) live_of=lrd;
    else case (i%4) 0: live_of=lip[(i/4)*64+:64]; 1: live_of=lib[(i/4)*64+:64]; 2: live_of=lep[(i/4)*64+:64]; default: live_of=leb[(i/4)*64+:64]; endcase
  endfunction
  function automatic [63:0] shadow_of(input int i);
    if (i==20) shadow_of=spd; else if (i==21) shadow_of=srd;
    else case (i%4) 0: shadow_of=sip[(i/4)*64+:64]; 1: shadow_of=sib[(i/4)*64+:64]; 2: shadow_of=sep[(i/4)*64+:64]; default: shadow_of=seb[(i/4)*64+:64]; endcase
  endfunction
  function automatic [11:0] address(input int i); address = i==20 ? 12'h010 : i==21 ? 12'h008 : 12'h020+(i/4)*32+(i%4)*8; endfunction

  // ---- model: counts from the driven signals only
  logic [63:0] total[C], m_live[C], m_shadow[C], frame[N], inc[C], got[C], taken[C];
  int op=0, commands=0, snaps=0, clears=0, same_edge[C], model_errors=0, errors=0, tests=0; bit tap=0, tap_q=0;
  function automatic [2:0] pop(input [3:0] k); pop=k[0]+k[1]+k[2]+k[3]; endfunction
  always @(posedge clk) begin
    for (int i=0;i<C;i++) inc[i]=0;
    for (int p=0;p<N;p++) begin
      if (iv[p]&&ir[p]&&il[p]) begin inc[p*4]=1; inc[p*4+1]=ilen[p*16+:16]; end
      if (COMMIT) begin if (cv[p]) begin inc[p*4+2]=1; inc[p*4+3]=cb; end end
      else if (ev[p]&&er[p]) begin
        frame[p]=frame[p]+pop(ek[p*4+:4]);
        if (el[p]) begin inc[p*4+2]=1; inc[p*4+3]=frame[p]; frame[p]=0; end
      end
    end
    inc[20]=pd; inc[21]=rd;
    if (!data_rstn) for (int i=0;i<C;i++) begin m_live[i]=0; m_shadow[i]=0; total[i]=0; if (i<N) frame[i]=0; end
    else begin
      if (snap===1) begin snaps++; for (int i=0;i<C;i++) m_shadow[i]=m_live[i]; end
      if (clr===1&&op==2) begin clears++; for (int i=0;i<C;i++) begin m_live[i]=0; total[i]=0; if (i<N) frame[i]=0; end end
      else for (int i=0;i<C;i++) begin
        if (snap===1&&op==3) begin m_live[i]=inc[i]; if (inc[i]!=0) same_edge[i]++; end else m_live[i]=m_live[i]+inc[i];
        total[i]=total[i]+inc[i];
      end
    end
    tap_q=tap&&snap===1;
    #1 for (int i=0;i<C;i++) begin
      if (live_of(i)!==m_live[i]||shadow_of(i)!==m_shadow[i]) model_errors++;
      if (tap_q) taken[i]=taken[i]+shadow_of(i);
    end
  end

  // ---- traffic: 0 none, 1 random, 2 every counter at every clock
  int traffic=0;
  always @(negedge clk) if (traffic!=0) begin
    iv=$urandom; ir=$urandom; il=$urandom; ev=$urandom; er=$urandom; el=$urandom; cv=$urandom; ek={$urandom}; cb=$urandom;
    ilen={$urandom,$urandom,$urandom}; pd=$urandom; rd=$urandom;
    if (traffic==2) begin iv='1; ir='1; il='1; ev='1; er='1; el='1; cv='1; pd=1; rd=1; ek='1; cb=cb|1; for (int p=0;p<N;p++) ilen[p*16]=1; end
  end
  task automatic quiet; begin @(negedge clk); traffic=0; #1 iv=0; ir=0; il=0; ev=0; er=0; el=0; cv=0; pd=0; rd=0; end endtask

  // ---- AXI4-Lite.  skew>0: W follows AW, skew<0: AW follows W
  task automatic write(input [11:0] a, input [31:0] d, input [3:0] strobe, input int skew, input int bstall);
    begin
      @(negedge clk); op = (a==0&&strobe[0]) ? d[1:0] : 0; if (op!=0) commands++;
      awaddr=a; wdata=d; wstrb=strobe; bready=(bstall==0);
      fork
        begin if (skew<0) repeat(-skew) @(negedge clk); awvalid=1; do @(posedge clk); while(!awready); @(negedge clk) awvalid=0; end
        begin if (skew>0) repeat(skew) @(negedge clk); wvalid=1; do @(posedge clk); while(!wready); @(negedge clk) wvalid=0; end
      join
      while (!bvalid) @(negedge clk);
      if (bstall!=0) begin repeat(bstall) @(negedge clk); bready=1; end
      @(negedge clk);
    end
  endtask
  task automatic read(input [11:0] a, output [31:0] d);
    begin @(negedge clk); araddr=a; arvalid=1; do @(posedge clk); while(!arready); @(negedge clk) arvalid=0; while(!rvalid) @(negedge clk); d=rdata; @(negedge clk); end
  endtask
  logic [63:0] value[C];
  task automatic read_all; logic [31:0] lo,hi; begin for (int i=0;i<C;i++) begin read(address(i),lo); read(address(i)+4,hi); value[i]={hi,lo}; end end endtask
  task automatic show_clear(input int skew,input int bstall); begin write(0,3,4'hf,skew,bstall); read_all(); for (int i=0;i<C;i++) got[i]=got[i]+value[i]; end endtask

  task automatic fresh;  // every test starts from a packet reset
    begin quiet(); tap=0; data_rstn=0; repeat(2) @(negedge clk); data_rstn=1;
      for (int i=0;i<C;i++) begin got[i]=0; taken[i]=0; same_edge[i]=0; end model_errors=0; commands=0; snaps=0; clears=0; end
  endtask
  task automatic show_wrong(input int i,input longint lost);
    begin
      if (i==20) $write("     p4_drop_packets"); else if (i==21) $write("     recirc_drop_packets");
      else case (i%4) 0: $write("     slot%0d.ingress_packets",i/4); 1: $write("     slot%0d.ingress_bytes",i/4); 2: $write("     slot%0d.egress_packets",i/4); default: $write("     slot%0d.egress_bytes",i/4); endcase
      $display(" driven=%0d intervals=%0d remainder=%0d lost=%0d",total[i],got[i],value[i],lost);
    end
  endtask
  int bad; longint lost;
  // last ordinary show, then intervals + remainder against everything that was driven
  task automatic sum_check(input string what);
    begin
      quiet(); write(0,1,4'hf,0,0); read_all(); bad=0;
      for (int i=0;i<C;i++) begin
        lost=total[i]-got[i]-value[i];
        if (lost!=0) begin bad++; if (bad<=3) show_wrong(i,lost); end
      end
      result(bad==0&&model_errors==0,$sformatf("%s [counters with a wrong sum: %0d/22, model mismatches: %0d]",what,bad,model_errors));
    end
  endtask
  task automatic result(input bit ok,input string what); begin tests++; if (!ok) errors++; $display("%s %0d: %s",ok?"PASS":"FAIL",tests,what); end endtask
  task automatic preset(input logic [63:0] v);  // start just below a carry; counted as driven before
    begin
      @(negedge clk); live.ingress_packets={N{v}}; live.ingress_bytes={N{v}}; live.egress_packets={N{v}}; live.egress_bytes={N{v}}; live.p4_drop_packets=v; live.recirc_drop_packets=v;
      for (int i=0;i<C;i++) begin m_live[i]=v; total[i]=v; end
    end
  endtask

  int wrong, seen, hit; logic [31:0] w; logic [63:0] kept[C];
  initial begin
    for (int i=0;i<C;i++) begin total[i]=0; m_live[i]=0; m_shadow[i]=0; got[i]=0; taken[i]=0; same_edge[i]=0; if (i<N) frame[i]=0; end
    repeat(3) @(negedge clk); ctl_rstn=1; data_rstn=1; repeat(2) @(negedge clk);

    // 1: one event of each source at every distance from the command, one source at a time
    wrong=0; seen=0; hit=0; fresh();
    for (int source=0;source<12;source++) for (int at=0;at<10;at++) begin
      fresh();
      fork
        write(0,3,4'hf,0,0);
        begin repeat(at) @(negedge clk); #1;
          if (source<5) begin iv[source]=1; ir[source]=1; il[source]=1; ilen[source*16+:16]=100+source; end
          else if (source<10) begin cv[source-5]=COMMIT; cb=200+source; ev[source-5]=!COMMIT; er[source-5]=1; el[source-5]=1; ek='1; end
          else if (source==10) pd=1; else rd=1;
          @(negedge clk); iv=0; cv=0; ev=0; el=0; il=0; pd=0; rd=0; end
      join
      read_all(); for (int i=0;i<C;i++) got[i]=value[i];
      write(0,1,4'hf,0,0); read_all();
      bad=0; for (int i=0;i<C;i++) begin if (total[i]!=got[i]+value[i]) bad++; if (same_edge[i]!=0) hit++; end
      seen++; if (bad!=0||model_errors!=0) begin wrong++; $display("     source %0d, event %0d clocks after the command: driven=1 interval+remainder=%0d",source,at,
        source<5 ? got[source*4]+value[source*4] : source<10 ? got[(source-5)*4+2]+value[(source-5)*4+2] : got[source+10]+value[source+10]); end
    end
    result(wrong==0&&hit==22,$sformatf("one event around the boundary: %0d cases, %0d wrong, %0d/22 counters hit on the boundary edge",seen,wrong,hit));

    // 2: one frame across the boundary, at every position (beat counting of the 3-port and DFX fabrics)
    wrong=0; seen=0;
    for (int at=0;at<10;at++) for (int beats=1;beats<=7;beats+=2) begin
      fresh();
      fork
        write(0,3,4'hf,0,0);
        begin repeat(at) @(negedge clk); #1; for (int b=0;b<beats;b++) begin ev[2]=1; er[2]=1; el[2]=(b==beats-1); ek[11:8]=el[2]?4'h7:4'hf; cv[2]=COMMIT&&el[2]; cb=beats*4-1; @(negedge clk); #1; end ev=0; el=0; cv=0; end
      join
      read_all(); got[10]=value[10]; got[11]=value[11]; write(0,1,4'hf,0,0); read_all();
      seen++; if (got[10]+value[10]!=1||got[11]+value[11]!=beats*4-1||model_errors!=0) begin wrong++; $display("     %0d-beat frame (%0d bytes) from clock %0d: packets=%0d bytes=%0d",beats,beats*4-1,at,got[10]+value[10],got[11]+value[11]); end
    end
    result(wrong==0,$sformatf("one frame across the boundary: %0d cases, %0d wrong",seen,wrong));

    // 3, 4: every counter at every clock
    fresh(); traffic=2; for (int n=0;n<100;n++) show_clear(0,0); sum_check("100 intervals, all counters count at every clock");
    fresh(); traffic=2; tap=1; op=3; @(negedge clk); awaddr=0; wdata=3; wstrb=4'hf; bready=1; awvalid=1; wvalid=1; repeat(2000) @(negedge clk); awvalid=0; wvalid=0; repeat(4) @(negedge clk);
    tap=0; for (int i=0;i<C;i++) got[i]=taken[i]; seen=snaps; sum_check($sformatf("back-to-back CONTROL=3, %0d intervals at the highest AXI rate",seen));
    // 5: random traffic; ordinary show in between must not disturb the sum
    fresh(); traffic=1;
    for (int n=0;n<300;n++) begin
      if ($urandom%3==0) begin write(0,1,4'hf,0,0); read_all(); end
      show_clear(int'($urandom%7)-3,$urandom%3); repeat($urandom%20) @(negedge clk);
    end
    sum_check("300 random intervals mixed with ordinary show, W/AW order and B stalls");
    // 6: carries
    fresh(); preset(64'h0000_0000_ffff_fff0); traffic=2; for (int n=0;n<3;n++) show_clear(0,0); sum_check("carry into bit 32 before the first boundary");
    fresh(); preset(64'hffff_0000_0000_0000); traffic=1; for (int n=0;n<3;n++) show_clear(0,0); sum_check("large 64-bit values");
    wrong=0; for (int at=0;at<16;at++) begin fresh(); preset(64'h0000_0001_0000_0000-at); traffic=2; write(0,3,4'hf,0,0); read_all(); for (int i=0;i<C;i++) got[i]=value[i]; quiet(); write(0,1,4'hf,0,0); read_all(); for (int i=0;i<C;i++) if (got[i]+value[i]!=total[i]) wrong++; if (model_errors!=0) wrong++; end
    result(wrong==0,"carry into bit 32 at every clock around the boundary");
    // 7: reset
    fresh(); traffic=1; repeat(3) show_clear(0,0); @(negedge clk) data_rstn=0; repeat(3) @(negedge clk); data_rstn=1; for (int i=0;i<C;i++) got[i]=0; repeat(20) show_clear(0,0); sum_check("intervals after a packet reset under traffic");
    wrong=0; for (int at=1;at<24;at++) begin  // an AXI reset around the command: the interval is taken completely or not at all
      fresh(); traffic=2; tap=1; repeat(5) @(negedge clk);
      op=3; awaddr=0; wdata=3; wstrb=4'hf; awvalid=1; wvalid=1; #(at*2); ctl_rstn=0; #1 awvalid=0; wvalid=0; @(negedge clk); @(negedge clk) ctl_rstn=1; repeat(3) @(negedge clk);
      tap=0; for (int i=0;i<C;i++) got[i]=taken[i]; quiet(); write(0,1,4'hf,0,0); read_all();
      for (int i=0;i<C;i++) if (got[i]+value[i]!=total[i]) wrong++; if (model_errors!=0) wrong++;
    end
    result(wrong==0,$sformatf("AXI reset around the command (23 positions): %0d wrong",wrong));
    // 8: unchanged operations
    fresh(); traffic=2; repeat(20) @(negedge clk); write(0,1,4'hf,0,0); for (int i=0;i<C;i++) kept[i]=m_shadow[i]; write(0,2,4'hf,0,0); read_all(); bad=0;
    for (int i=0;i<C;i++) if (value[i]!=kept[i]||value[i]==0) bad++;
    result(bad==0&&clears==1&&model_errors==0,"CLEAR alone: live to zero, its own clock is not counted, shadow kept");
    fresh(); traffic=1;
    for (int n=0;n<1500;n++) begin
      case ($urandom%8) 0,1: write(0,{$urandom}&~32'h3|3,4'hf,$urandom%3,$urandom%2); 2: write(0,1,4'h1,0,0); 3: write(0,2,4'hf,-int'($urandom%3),0);
        4: write(0,0,4'hf,0,0); 5: write(0,3,4'he,0,0); 6: write(12'h004+4*($urandom%64),3,4'hf,0,0); default: begin read(12'h020+4*($urandom%40),w); end endcase
    end
    quiet(); result(model_errors==0&&snaps+clears==commands,$sformatf("1500 random operations, no-op and reserved writes included: %0d commands, model mismatches %0d",commands,model_errors));
    fresh(); traffic=2; repeat(9) @(negedge clk); write(0,1,4'hf,0,0); bad=0;
    for (int a=0;a<1024;a++) if (a<2||(a>5&&a<8)||a>=48) begin read(a*4,w); if (w!==0) bad++; end result(bad==0,"CONTROL and reserved words read zero");

    $display("%s commit_mode=%0d tests=%0d failed=%0d",errors==0?"STATISTICS_INTERVAL_PASS":"STATISTICS_INTERVAL_FAIL",COMMIT,tests,errors); $finish;
  end
  initial begin #50ms $display("STATISTICS_INTERVAL_FAIL timeout"); $finish; end
endmodule
