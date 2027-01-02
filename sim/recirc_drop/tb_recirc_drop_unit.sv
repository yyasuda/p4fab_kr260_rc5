`timescale 1ns/1ps
// B1..B13 and T1..T12: controller + Recirc store + live counters + snapshot (all production RTL).  The five physical/CPU lanes are simple models
// whose readiness the test controls.  +SEED=n selects the random part.
module tb_recirc_drop_unit;
  logic clk=0, resetn=0; always #4 clk=~clk;
  logic [31:0] sd=0; logic [3:0] sk=0; logic sv=0, sr, sl=0; logic [8:0] mask=0; logic [7:0] cnt=0;
  logic g1_en=1, g0_en=1, g1_ok=1, g0_ok=1, clear=0;
  logic [5:0] mv,mr,ml,rsv,com,abt,rrdy,rsvd,cc,ce,cv; logic [191:0] md; logic [23:0] mk; logic [15:0] cb; logic pulse, ab, ed;
  logic [63:0] rdrop, p4drop; logic [4:0] lane_en='1; logic drain=0;
  logic [31:0] od; logic [3:0] ok; logic ov, ol; logic [16:0] om; logic [15:0] olen;
  p4fab_axis_atomic_multicast_1to6_recirc dut(.aclk(clk),.aresetn(resetn),.s_axis_tdata(sd),.s_axis_tkeep(sk),.s_axis_tvalid(sv),.s_axis_tready(sr),.s_axis_tlast(sl),
    .s_axis_egress_mask(mask),.recirc_count_in(cnt),.gem1_traffic_enable(g1_en),.gem0_traffic_enable(g0_en),.gem1_commit_eligible(g1_ok),.gem0_commit_eligible(g0_ok),
    .m_axis_tvalid(mv),.m_axis_tready(mr),.m_axis_tdata(md),.m_axis_tkeep(mk),.m_axis_tlast(ml),.mc_reserve(rsv),.mc_commit(com),.mc_abort(abt),.mc_reserve_ready(rrdy),
    .mc_reserved(rsvd),.mc_capture_complete(cc),.mc_capture_error(ce),.commit_vector(cv),.commit_frame_bytes(cb),.recirc_count_next(),.atomic_abort_pulse(ab),.effective_drop_pulse(ed),.recirc_drop_pulse(pulse));
  p4fab_recirc_frame_store_32 store(.clk(clk),.aresetn(resetn),.s_tdata(md[191:160]),.s_tkeep(mk[23:20]),.s_tvalid(mv[5]),.s_tready(mr[5]),.s_tlast(ml[5]),.s_meta({9'd1,cnt}),.s_timestamp(64'd0),
    .m_meta(om),.m_timestamp(),.m_packet_length(olen),.mc_reserve(rsv[5]),.mc_reserve_ready(rrdy[5]),.mc_reserved(rsvd[5]),.mc_commit(com[5]),.mc_abort(abt[5]),.mc_capture_complete(cc[5]),.mc_capture_error(ce[5]),
    .m_tdata(od),.m_tkeep(ok),.m_tvalid(ov),.m_tready(drain),.m_tlast(ol));
  p4fab_live_counters #(.NUM_PORTS(5),.EGRESS_COMMIT_MODE(1'b1)) live(.clk(clk),.aresetn(resetn),.clear(clear),.restart(1'b0),.ingress_tvalid('0),.ingress_tready('0),.ingress_tlast('0),.ingress_packet_length('0),
    .egress_tvalid('0),.egress_tready('0),.egress_tlast('0),.egress_tkeep('0),.egress_commit_valid(cv[4:0]),.egress_commit_bytes(cb),.p4_drop_pulse(1'b0),.recirc_drop_pulse(pulse),
    .ingress_packets(),.ingress_bytes(),.egress_packets(),.egress_bytes(),.p4_drop_packets(p4drop),.recirc_drop_packets(rdrop));
  logic snap=0; logic [63:0] srdrop, sp4drop;
  p4fab_counter_snapshot #(.NUM_PORTS(5)) shadow(.clk(clk),.aresetn(resetn),.snapshot(snap),.live_ingress_packets('0),.live_ingress_bytes('0),.live_egress_packets('0),.live_egress_bytes('0),
    .live_p4_drop_packets(p4drop),.live_recirc_drop_packets(rdrop),.shadow_ingress_packets(),.shadow_ingress_bytes(),.shadow_egress_packets(),.shadow_egress_bytes(),.shadow_p4_drop_packets(sp4drop),.shadow_recirc_drop_packets(srdrop));
  // a frame is id, then id*64+word; lane g keeps the id of each committed frame, or -1 when it was damaged
  int got[6][$]; int aborted[6];
  function automatic logic [31:0] word(input int id,w); return w==0?id:id*4096+w; endfunction
  for (genvar g=0;g<5;g++) begin: lane
    logic r=0,c=0; int w=0,id=0; bit good=1;
    assign rrdy[g]=lane_en[g]&&!r; assign rsvd[g]=r; assign cc[g]=c; assign ce[g]=0; assign mr[g]=r&&!c;
    always @(posedge clk or negedge resetn) if(!resetn) begin r<=0; c<=0; end else begin
      if(rsv[g]&&rrdy[g]) begin r<=1; c<=0; w=0; good=1; end
      if(mv[g]&&mr[g]) begin if(w==0) id=md[g*32+:32]; else if(md[g*32+:32]!==word(id,w)) good=0; w++; if(ml[g]) c<=1; end
      if(com[g]&&r) begin got[g].push_back(good&&c?id:-1); r<=0; c<=0; end
      if(abt[g]&&r) begin aborted[g]++; r<=0; c<=0; end end
  end
  int rc_commit=0, out_id[$], ow=0, oid=0; bit ogood=1;
  always @(posedge clk) if(resetn) begin
    if(com[5]) rc_commit++;
    if(ov&&drain) begin if(ow==0) begin oid=od; ogood=1; end else if(od!==word(oid,ow)) ogood=0; ow++; if(ol) begin out_id.push_back(ogood&&olen==(ow*4-4+$countones(ok))?oid:-1); ow=0; end end end
  int passed=0, failed=0, nid=0; bit kill=0, sending=0;
  task automatic check(input bit c, input string name); if(c) passed++; else begin failed++; $display("FAIL %s (t=%0t)",name,$time); end endtask
  task automatic clks(input int n); repeat(n) @(posedge clk); @(negedge clk); endtask
  task automatic send(input int len, input logic [8:0] m, input logic [7:0] c); int id; sending=1; id=++nid;
    for(int o=0;o<len&&!kill;o+=4) begin @(negedge clk); if(kill) break; sd=word(id,o/4); sk=(len-o>=4)?4'hf:4'((1<<(len-o))-1); sl=(o+4>=len); mask=m; cnt=c; sv=1;
      do @(posedge clk); while(!sr&&!kill); end
    @(negedge clk); sv=0; sl=0; sending=0; endtask
  task automatic settle; do clks(1); while(sending||dut.state!=0||sv); clks(3); endtask
  task automatic one(input int len, input logic [8:0] m, input logic [7:0] c); send(len,m,c); settle(); endtask
  task automatic fresh; kill=1; clks(3); kill=0; lane_en='1; drain=0; g1_en=1; g0_en=1; g1_ok=1; g0_ok=1; resetn=0; clks(3); resetn=1; clks(2);
    for(int g=0;g<6;g++) begin got[g]={}; aborted[g]=0; end rc_commit=0; out_id={}; ow=0; endtask
  task automatic fill; repeat(3) one(64,9'h080,0); check(!rrdy[5]&&rc_commit==3&&rdrop==0,"fill: three banks used, no drop"); endtask
  function automatic int copies; copies=0; for(int g=0;g<5;g++) copies+=got[g].size(); endfunction
  function automatic bit last(input int g); return got[g].size()>0 && got[g][$]==nid; endfunction
  function automatic logic [5:0] lanes_of(input logic [8:0] m); return {m[7],m[3],m[2],m[8],m[0],m[1]}; endfunction
  int seed, rr, n0, c0, d0, nlim, viol, big; logic [5:0] want; logic refused_at; logic [63:0] prev_drop; int s0[6];
  always @(posedge clk) if(dut.state==0&&sv) refused_at<=mask[7]&&(cnt==8'hfe||!rrdy[5]);
  initial begin
    if(!$value$plusargs("SEED=%d",seed)) seed=1; rr=$urandom(seed);
    fresh();
    // B1
    one(64,9'h080,0); one(65,9'h082,5); check(rdrop==0&&rc_commit==2&&last(0),"B1 free bank: no drop"); drain=1; clks(200); check(out_id.size()==2&&out_id[0]==nid-1&&out_id[1]==nid,"B1 recirculated frames intact");
    // B2
    fresh(); fill(); one(1514,9'h080,3); check(rdrop==1&&rc_commit==3&&copies()==0&&dut.state==0,"B2 full, Recirc only: consumed, counted once"); one(60,9'h002,0); check(last(0)&&rdrop==1,"B2 next frame passes");
    // B3, B4, B5
    fresh(); fill(); one(1513,9'h082,3); check(rdrop==1&&rc_commit==3&&last(0)&&copies()==1,"B3 full, J10B copy kept");
    one(65,9'h180,0); check(rdrop==2&&rc_commit==3&&last(2)&&copies()==2,"B4 full, CPU copy kept");
    one(777,9'h18f,0); check(rdrop==3&&rc_commit==3&&last(0)&&last(1)&&last(2)&&last(3)&&last(4)&&copies()==7,"B5 full, all five copies kept");
    check(live.egress_packets[63:0]==2&&live.egress_packets[2*64+:64]==2&&p4drop==0,"B5 egress counters count only physical copies, p4_drop unchanged");
    drain=1; clks(300); check(out_id.size()==3&&out_id[0]==nid-5&&out_id[2]==nid-3,"B2-B5 stored frames undamaged by the drops");
    // B6: a bank becomes free while the remaining lane waits
    fresh(); fill(); lane_en[0]=0; fork send(128,9'h082,0); join_none clks(20); check(dut.state==1&&rdrop==1,"B6 waiting for J10B, drop already counted");
    drain=1; clks(300); check(rrdy[5]&&dut.state==1&&rdrop==1,"B6 banks free again, decision unchanged"); lane_en[0]=1; settle(); check(rc_commit==3&&last(0)&&rdrop==1,"B6 not recirculated");
    // B7: a free bank stays free during a long wait
    fresh(); repeat(2) one(64,9'h080,0); lane_en[0]=0; fork send(128,9'h082,0); join_none clks(3000); check(dut.state==1&&rrdy[5]&&rdrop==0,"B7 bank still free after 3000 cycles"); lane_en[0]=1; settle(); check(rc_commit==3&&last(0)&&rdrop==0,"B7 recirculated");
    // B8
    fresh(); fill(); lane_en[0]=0; fork send(128,9'h082,0); join_none clks(3000); check(rdrop==1,"B8 counted once during a long wait"); lane_en[0]=1; settle(); check(rdrop==1&&last(0),"B8 still once");
    // B9
    fresh(); fill(); one(64,9'h080,8'hfc); check(rdrop==1,"B9 count 252 dropped"); one(64,9'h080,8'hfd); check(rdrop==2,"B9 count 253 dropped"); one(64,9'h080,8'hff); check(rdrop==3,"B9 count 255 dropped");
    one(64,9'h080,8'hfe); check(rdrop==4&&dut.state==0,"B9 count 254 counted"); one(64,9'h082,8'hfe); check(rdrop==5&&last(0)&&rc_commit==3,"B9 count 254 with J10B, counted, J10B copy kept");
    // B10
    one(64,9'h000,0); one(64,9'h040,0); one(64,9'h070,0); check(rdrop==5&&rc_commit==3,"B10 mask 0 and reserved bits not counted");
    // B11
    fresh(); g1_en=0; one(64,9'h004,0); one(64,9'h084,0); check(rdrop==0&&rc_commit==1&&copies()==0,"B11 bank free: a disabled GEM1 is no Recirc drop"); repeat(2) one(64,9'h080,0);
    one(64,9'h084,0); check(rdrop==1&&copies()==0&&dut.state==0,"B11 full and GEM1 disabled: whole frame consumed, counted"); g1_en=1; one(64,9'h004,0); check(last(3),"B11 next frame passes");
    // B12
    fresh(); fill(); fork send(1514,9'h086,0); join_none clks(60); check(dut.state==2&&rdrop==1,"B12 capturing"); g1_ok=0; settle(); g1_ok=1; check(rdrop==1&&copies()==0&&aborted[0]==1&&aborted[3]==1&&rc_commit==3,"B12 abort discards every copy, drop stays counted");
    lane_en[3]=0; fork send(64,9'h084,0); join_none clks(10); g1_ok=0; settle(); g1_ok=1; lane_en='1; check(rdrop==2&&copies()==0,"B12 eligibility lost in RESERVE"); one(64,9'h006,0); check(last(0)&&last(3),"B12 next frame passes");
    // B13
    fresh(); fill(); fork send(64,9'h080,0); join_none @(negedge clk); wait(sv); #3 resetn=0; #10 check(rdrop==0&&!pulse&&dut.state==0,"B13 reset before the decision edge"); fresh(); one(64,9'h082,0); check(rdrop==0&&rc_commit==1&&last(0),"B13 restart a");
    fresh(); fill(); fork send(64,9'h080,0); join_none wait(sv); @(posedge clk); #1 check(pulse,"B13 pulse"); resetn=0; #1 check(!pulse&&rdrop==0&&dut.state==0,"B13 reset on the drop pulse"); fresh(); one(64,9'h082,0); check(rdrop==0&&rc_commit==1&&last(0),"B13 restart b");
    fresh(); fill(); fork send(1514,9'h082,0); join_none clks(50); check(dut.state==2,"B13 in CAPTURE"); resetn=0; clks(1); check(rdrop==0&&rrdy=='1,"B13 reset in CAPTURE frees all"); fresh(); one(64,9'h082,0); check(rc_commit==1&&last(0),"B13 restart c");
    fresh(); fill(); fork send(1514,9'h080,0); join_none clks(50); check(dut.state==6,"B13 in DROP"); resetn=0; clks(1); fresh(); one(64,9'h082,0); check(rc_commit==1&&last(0)&&rdrop==0,"B13 restart d");
    fresh(); fill(); one(64,9'h080,0); clear=1; clks(1); clear=0; check(rdrop==0,"clear"); one(64,9'h080,0); check(rdrop==1,"counts again after clear");
    // T1..T12: what recirc_drop_packets counts
    fresh(); one(64,9'h002,0); one(64,9'h10f,8'hff); check(rdrop==0&&copies()==6,"T1 no Recirc request: 0");
    fresh(); one(64,9'h080,8'hfd); check(rdrop==0&&rc_commit==1,"T2 count 253, bank free: 0, recirculated");
    fresh(); fill(); one(64,9'h080,8'hfd); check(rdrop==1&&rc_commit==3,"T3 count 253, no bank: 1");
    fresh(); one(64,9'h080,8'hfe); check(rdrop==1&&rc_commit==0&&rrdy=='1,"T4 count 254, bank free: 1, not recirculated");
    fresh(); fill(); one(64,9'h080,8'hfe); check(rdrop==1&&rc_commit==3,"T5 count 254, no bank: 1, not 2");
    fresh(); one(64,9'h080,8'hff); check(rdrop==0&&rc_commit==1,"T6 count 255, bank free: 0, recirculated");
    fresh(); fill(); one(64,9'h080,8'hff); check(rdrop==1&&rc_commit==3,"T7 count 255, no bank: 1");
    fresh(); one(64,9'h002,8'hfe); check(rdrop==0&&last(0),"T8 count 254, no Recirc request, bank free: 0"); fill(); one(64,9'h10e,8'hfe); check(rdrop==0&&last(0)&&last(2)&&last(3)&&last(4),"T8 count 254, no Recirc request, no bank: 0");
    fresh(); one(777,9'h18f,8'hfe); check(rdrop==1&&rc_commit==0&&copies()==5&&last(0)&&last(1)&&last(2)&&last(3)&&last(4)&&live.egress_packets[2*64+:64]==1,"T9 count 254 with all five ports: 1, every copy kept");
    fresh(); fill(); one(65,9'h180,8'hfe); check(rdrop==1&&copies()==1&&last(2),"T9 count 254 with the CPU port, no bank: 1");
    for(int k=0;k<4;k++) begin fresh(); if(k[0]) fill(); lane_en[0]=0; fork send(128,9'h082,k[1]?8'hfe:8'h10); join_none clks(3000); check(dut.state==1&&rdrop==(k!=0),"T10 counted once while J10B waits 3000 cycles"); lane_en[0]=1; settle(); check(rdrop==(k!=0)&&last(0)&&rc_commit==(k[0]?3:(k==0)),"T10 still once after the wait"); end
    fresh(); one(64,9'h000,8'hfe); one(64,9'h000,0); check(rdrop==0&&copies()==0&&dut.state==0,"T11 egress mask 0: 0, also at count 254"); fill(); one(64,9'h000,8'hfe); check(rdrop==0,"T11 egress mask 0, no bank: 0");
    fresh(); one(64,9'h080,8'hfe); one(64,9'h082,8'hfe); snap=1; clks(1); snap=0; one(64,9'h080,8'hfe); check(rdrop==3&&srdrop==2&&sp4drop==0,"T12 snapshot holds"); clear=1; clks(1); clear=0; check(rdrop==0&&srdrop==2,"T12 clear leaves the snapshot");
    @(negedge clk) live.recirc_drop_packets=64'h00000000_ffffffff; one(64,9'h080,8'hfe); check(rdrop==64'h1_00000000,"T12 carry into bit 32"); snap=1; clks(1); snap=0; check(srdrop==64'h1_00000000,"T12 64-bit snapshot");
    @(negedge clk) live.recirc_drop_packets=64'h7fffffff_ffffffff; one(64,9'h080,8'hfe); check(rdrop==64'h80000000_00000000,"T12 carry into bit 63");
    $display("DIRECTED done passed=%0d failed=%0d",passed,failed);
    // random: independent expectation per frame; then the same with GEM eligibility changes (all copies or none)
    for(int part=0;part<2;part++) begin fresh(); d0=0; nlim=0; fork: rnd
      forever begin clks($urandom_range(1,400)); lane_en=$urandom; if($urandom_range(0,3)==0) lane_en='1; end
      forever begin clks($urandom_range(1,600)); drain=$urandom_range(0,2)!=0; end
      forever begin clks($urandom_range(20,900)); if(part==1) begin g1_ok=0; g0_ok=$urandom; clks($urandom_range(1,40)); g1_ok=1; g0_ok=1; end end
      forever begin clks(700); lane_en='1; clks(50); end
      begin for(int i=0;i<1500;i++) begin logic [8:0] m; logic [7:0] c; int len; m=$urandom; if($urandom_range(0,2)==0) m=9'h080; c=($urandom_range(0,3)==0)?8'hfd+$urandom_range(0,2):$urandom; len=($urandom_range(0,7)==0)?$urandom_range(1,1514):$urandom_range(1,128);
          for(int g=0;g<5;g++) s0[g]=got[g].size(); c0=rc_commit; prev_drop=rdrop; send(len,m,c); while(dut.state!=0) clks(1); clks(2);
          want=lanes_of(m&9'h18f); if(c==8'hfe) want[5]=0; if(refused_at) begin want[5]=0; d0++; if(c==8'hfe) nlim++; end
          if(rdrop!=prev_drop+refused_at) begin failed++; if(failed<20) $display("FAIL random counter i=%0d",i); end
          big=0; for(int g=0;g<5;g++) if(got[g].size()!=s0[g]) begin big++; if(got[g].size()!=s0[g]+1||got[g][$]!=nid||!want[g]) begin failed++; if(failed<20) $display("FAIL random lane%0d i=%0d",g,i); end end
          if(rc_commit!=c0) big++; if(!(big==$countones(want)||(part==1&&big==0&&(want[3]||want[4])))) begin failed++; if(failed<20) $display("FAIL random copies i=%0d mask=%h want=%b copies=%0d",i,m,want,big); end
          else passed++; end disable rnd; end
      join
      lane_en='1; drain=1; g1_ok=1; g0_ok=1; clks(3000); rr=0; foreach(out_id[i]) if(out_id[i]<0) rr++; check(out_id.size()==rc_commit&&rr==0,"random: every stored frame comes out intact"); check(rdrop==d0&&nlim>50&&d0>nlim+50,"random: counter equals the refused requests");
      $display("RANDOM part=%0d recirc=%0d refused=%0d (count limit %0d) aborts=%0d",part,rc_commit,d0,nlim,aborted[3]+aborted[4]); end
    viol=dut.checker_i.violations; check(viol==0,"assertions"); $display("ASSERTIONS violations=%0d decisions=%0d refused=%0d (count limit %0d) full_while_other_lane_waits=%0d",viol,dut.checker_i.decisions,dut.checker_i.drops,dut.checker_i.at_limit,dut.checker_i.full_while_waiting);
    if(failed==0) $display("RECIRC_DROP_UNIT_PASS seed=%0d checks=%0d",seed,passed); else $display("RECIRC_DROP_UNIT_FAIL seed=%0d failed=%0d",seed,failed); $finish; end
  initial begin #60ms; $display("RECIRC_DROP_UNIT_FAIL timeout state=%0d",dut.state); $finish; end
endmodule
