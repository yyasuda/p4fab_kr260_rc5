`timescale 1ns/1ps
module tb_p4fab_live_counters_production;
  logic clk=0, resetn=0, clear=0, restart=0, drop=0, rdrop=0;
  logic [2:0] iv,ir,il,ev,er,el; logic [47:0] length; logic [11:0] keep;
  logic [191:0] ip,ib,ep,eb; logic [63:0] dp, rp;
  integer pass_count=0;
  always #4 clk=~clk;
  task automatic check(input logic condition,input string name);
    if(!condition)$fatal(1,"FAIL: %s",name);
    else begin pass_count++; $display("PASS %0d: %s",pass_count,name); end
  endtask
  task automatic tick; begin @(posedge clk); #1; end endtask
  p4fab_live_counters #(.NUM_PORTS(3)) dut(
    .clk(clk),.aresetn(resetn),.clear(clear),.restart(restart),
    .ingress_tvalid(iv),.ingress_tready(ir),.ingress_tlast(il),
    .ingress_packet_length(length),.egress_tvalid(ev),.egress_tready(er),
    .egress_tlast(el),.egress_tkeep(keep),.p4_drop_pulse(drop),.recirc_drop_pulse(rdrop),
    .ingress_packets(ip),.ingress_bytes(ib),.egress_packets(ep),
    .egress_bytes(eb),.p4_drop_packets(dp),.recirc_drop_packets(rp));
  initial begin
    iv=0;ir='1;il=0;length=0;ev=0;er='1;el=0;keep=0;
    repeat(3) tick(); check({ip,ib,ep,eb,dp,rp}=='0,"reset all zero"); resetn=1;
    drop=1;tick();drop=0;tick();check(dp==1,"drop pulse increments once");
    repeat(3)tick();check(dp==1,"no pulse does not increment");
    drop=1;clear=1;tick();drop=0;clear=0;tick();check(dp==0,"CLEAR wins over drop pulse");
    iv=3'b111;il=3'b111;length={16'd1514,16'd67,16'd60};tick();iv=0;il=0;
    check(ip[63:0]==1&&ip[127:64]==1&&ip[191:128]==1&&
          ib[63:0]==60&&ib[127:64]==67&&ib[191:128]==1514,
          "three ingress TLAST handshakes preserve packet_length semantics");
    ev[1]=1; keep[7:4]=4'hf; tick();
    keep[7:4]=4'h7; el[1]=1; tick(); ev=0;el=0;keep=0;
    check(ep[127:64]==1&&eb[127:64]==7,"egress multi-beat TKEEP popcount includes TLAST once");
    er[2]=0;ev[2]=1;el[2]=1;keep[11:8]=4'hf;tick();ev=0;el=0;er='1;keep=0;
    check(ep[191:128]==0&&eb[191:128]==0,"egress backpressure prevents count");
    clear=1;tick();clear=0;tick();check({ip,ib,ep,eb,dp}=='0,"CLEAR resets live measurement state");
    rdrop=1;tick();rdrop=0;tick();check(rp==1&&dp==0,"Recirc drop pulse counts once and not as a P4 drop");
    drop=1;tick();drop=0;tick();check(rp==1&&dp==1,"P4 drop pulse does not change the Recirc drop counter");
    rdrop=1;drop=1;tick();rdrop=0;drop=0;check(rp==2&&dp==2,"both drops in one cycle count separately");
    rdrop=1;repeat(3)tick();rdrop=0;check(rp==5,"back-to-back Recirc drop pulses count each");
    dut.recirc_drop_packets=64'h0000_0000_ffff_ffff;rdrop=1;tick();rdrop=0;check(rp==64'h0000_0001_0000_0000,"carry from bit 31 to bit 32");
    dut.recirc_drop_packets='1;rdrop=1;tick();rdrop=0;check(rp==0,"64-bit wrap");
    rdrop=1;tick();clear=1;tick();rdrop=0;clear=0;tick();check({ip,ib,ep,eb,dp,rp}=='0,"CLEAR wins over a Recirc drop pulse");
    rdrop=1;tick();check(rp==1,"Recirc drop before a restart");
    restart=1;drop=1;iv=1;il=1;length=60;ev=1;el=1;keep=4'h7;tick();restart=0;rdrop=0;drop=0;iv=0;il=0;ev=0;el=0;
    check(rp==1&&dp==1&&ip[63:0]==1&&ib[63:0]==60&&ep[63:0]==1&&eb[63:0]==3,"restart begins with the events of its own edge");
    ev=1;keep=4'hf;tick();restart=1;tick();restart=0;keep=4'h1;el=1;tick();ev=0;el=0;keep=0;
    check(ep[63:0]==1&&eb[63:0]==9&&{rp,dp,ip}=='0,"frame across a restart counts all its bytes once; idle counters restart from zero");
    rdrop=1;tick();rdrop=0;resetn=0;#1;check(rp==0,"reset clears the Recirc drop counter");
    $display("ALL TESTS PASS: %0d/19",pass_count);$finish;
  end
endmodule
