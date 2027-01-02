`timescale 1ns/1ps
module tb_p4fab_statistics_reset_boundary;
  logic clk=0, data_aresetn=0, control_async_aresetn=0, stats_axi_aresetn;
  logic clear_pulse,snapshot_pulse,restart_pulse;
  logic [2:0] iv,ir,il,ev,er,el; logic [47:0] length; logic [11:0] keep;
  logic [191:0] lip,lib,lep,leb,sip,sib,sep,seb; logic [63:0] ldrop,sdrop;
  logic [11:0] awaddr,araddr; logic awvalid,awready,wvalid,wready,bvalid,bready;
  logic [31:0] wdata,rdata; logic [3:0] wstrb; logic [1:0] bresp,rresp;
  logic arvalid,arready,rvalid,rready;
  integer pass_count=0;
  logic rdrop=0; logic [63:0] lrdrop,srdrop; reg [31:0] hi;
  always #4 clk=~clk;
  task automatic check(input logic condition,input string name);
    if(!condition)$fatal(1,"FAIL: %s",name);
    else begin pass_count++;$display("PASS %0d: %s",pass_count,name);end
  endtask
  task automatic axil_write(input [31:0] data);
    begin
      @(negedge clk);awaddr=0;wdata=data;wstrb=4'hf;awvalid=1;wvalid=1;
      do @(posedge clk);while(!(awready&&wready));
      @(negedge clk);awvalid=0;wvalid=0;
      do @(posedge clk);while(!bvalid);
      @(negedge clk);
    end
  endtask
  task automatic axil_read(input [11:0] addr,output [31:0] data);
    begin
      @(negedge clk);araddr=addr;arvalid=1;
      do @(posedge clk);while(!arready);
      @(negedge clk);arvalid=0;
      do @(posedge clk);while(!rvalid);
      data=rdata;@(negedge clk);
    end
  endtask
  task automatic ingress_event(input [15:0] bytes);
    begin
      @(negedge clk);iv[0]=1;il[0]=1;length[15:0]=bytes;
      @(posedge clk);#1;@(negedge clk);iv[0]=0;il[0]=0;
    end
  endtask
  reg [31:0] rd,held_rdata;
  p4fab_reset_sync reset_sync(.clk(clk),.async_aresetn(control_async_aresetn),
                               .sync_aresetn(stats_axi_aresetn));
  p4fab_live_counters #(.NUM_PORTS(3)) live(
    .clk(clk),.aresetn(data_aresetn),.clear(clear_pulse),.restart(restart_pulse),
    .ingress_tvalid(iv),.ingress_tready(ir),.ingress_tlast(il),
    .ingress_packet_length(length),.egress_tvalid(ev),.egress_tready(er),
    .egress_tlast(el),.egress_tkeep(keep),.p4_drop_pulse(1'b0),.recirc_drop_pulse(rdrop),
    .ingress_packets(lip),.ingress_bytes(lib),.egress_packets(lep),
    .egress_bytes(leb),.p4_drop_packets(ldrop),.recirc_drop_packets(lrdrop));
  p4fab_counter_snapshot #(.NUM_PORTS(3)) snapshot(
    .clk(clk),.aresetn(data_aresetn),.snapshot(snapshot_pulse),
    .live_ingress_packets(lip),.live_ingress_bytes(lib),
    .live_egress_packets(lep),.live_egress_bytes(leb),
    .live_p4_drop_packets(ldrop),.live_recirc_drop_packets(lrdrop),.shadow_ingress_packets(sip),
    .shadow_ingress_bytes(sib),.shadow_egress_packets(sep),
    .shadow_egress_bytes(seb),.shadow_p4_drop_packets(sdrop),.shadow_recirc_drop_packets(srdrop));
  p4fab_statistics_axil #(.NUM_PORTS(3),.ADDR_WIDTH(12)) axil(
    .clk(clk),.aresetn(stats_axi_aresetn),.s_axi_awaddr(awaddr),
    .s_axi_awvalid(awvalid),.s_axi_awready(awready),.s_axi_wdata(wdata),
    .s_axi_wstrb(wstrb),.s_axi_wvalid(wvalid),.s_axi_wready(wready),
    .s_axi_bresp(bresp),.s_axi_bvalid(bvalid),.s_axi_bready(bready),
    .s_axi_araddr(araddr),.s_axi_arvalid(arvalid),.s_axi_arready(arready),
    .s_axi_rdata(rdata),.s_axi_rresp(rresp),.s_axi_rvalid(rvalid),
    .s_axi_rready(rready),.shadow_ingress_packets(sip),
    .shadow_ingress_bytes(sib),.shadow_egress_packets(sep),
    .shadow_egress_bytes(seb),.shadow_p4_drop_packets(sdrop),.shadow_recirc_drop_packets(srdrop),
    .snapshot_pulse(snapshot_pulse),.clear_pulse(clear_pulse),.restart_pulse(restart_pulse));
  initial begin
    iv=0;ir='1;il=0;length=0;ev=0;er='1;el=0;keep=0;
    awaddr=0;awvalid=0;wdata=0;wstrb=0;wvalid=0;bready=1;
    araddr=0;arvalid=0;rready=1;
    repeat(3)@(posedge clk);
    data_aresetn=1;control_async_aresetn=1;
    repeat(4)@(posedge clk);#1;
    check(stats_axi_aresetn&&lip=='0&&sip=='0,"normal reset release initializes both domains");

    ingress_event(60);axil_write(1);repeat(2)@(posedge clk);
    axil_read(12'h020,rd);check(rd==1,"AXI SNAPSHOT write and shadow read operate normally");
    axil_write(2);repeat(2)@(posedge clk);
    axil_read(12'h020,rd);check(lip=='0&&rd==1,"software CLEAR clears live and preserves shadow");

    data_aresetn=0;#1;
    check(lip=='0&&sip=='0,"packet/data reset clears live and shadow");
    data_aresetn=1;repeat(2)@(posedge clk);

    ingress_event(64);axil_write(1);repeat(2)@(posedge clk);
    rready=0;@(negedge clk);araddr=12'h020;arvalid=1;
    do @(posedge clk);while(!arready);@(negedge clk);arvalid=0;
    do @(posedge clk);while(!rvalid);held_rdata=rdata;
    data_aresetn=0;#1;
    check(rvalid&&rdata==held_rdata,"packet reset does not destroy outstanding AXI read state");
    data_aresetn=1;rready=1;repeat(2)@(posedge clk);

    bready=0;@(negedge clk);awaddr=0;wdata=0;wstrb=4'hf;awvalid=1;wvalid=1;
    do @(posedge clk);while(!(awready&&wready));@(negedge clk);awvalid=0;wvalid=0;
    do @(posedge clk);while(!bvalid);
    data_aresetn=0;#1;
    check(bvalid,"packet reset does not destroy outstanding AXI write response");
    data_aresetn=1;bready=1;repeat(2)@(posedge clk);

    rready=0;@(negedge clk);araddr=12'h020;arvalid=1;
    do @(posedge clk);while(!arready);@(negedge clk);arvalid=0;
    do @(posedge clk);while(!rvalid);
    control_async_aresetn=0;#1;
    check(!stats_axi_aresetn&&!rvalid&&!bvalid,"AXI protocol reset initializes RVALID/BVALID immediately");
    control_async_aresetn=1;repeat(4)@(posedge clk);rready=1;
    axil_read(12'h020,rd);check(rd==0,"AXI access recovers after synchronized protocol reset release");

    ingress_event(67);axil_write(3);repeat(4)@(posedge clk);
    axil_read(12'h020,rd);
    check(rd==1&&lip=='0,"CONTROL 11 snapshots and restarts live from zero when nothing counts on that edge");

    ingress_event(4);
    fork
      begin axil_write(1);end
      begin repeat(1)@(posedge clk);control_async_aresetn=0;end
    join_any
    disable fork;
    awvalid=0;wvalid=0;control_async_aresetn=0;#1;
    $display("near-reset state snapshot=%b clear=%b bvalid=%b rvalid=%b",
             snapshot_pulse,clear_pulse,bvalid,rvalid);
    check(snapshot_pulse===1'b0&&clear_pulse===1'b0&&restart_pulse===1'b0&&
          bvalid===1'b0&&rvalid===1'b0,
          "protocol reset near command leaves defined state");
    control_async_aresetn=1;repeat(4)@(posedge clk);
    axil_write(1);repeat(2)@(posedge clk);axil_read(12'h020,rd);
    check(rd==1,"AXI commands work after near-command reset recovery");
    // recirc_drop_packets at 0x008/0x00c
    axil_write(2);repeat(2)@(posedge clk);@(negedge clk);live.recirc_drop_packets=64'h1234_5678_ffff_fffe;
    rdrop=1;repeat(3)@(posedge clk);@(negedge clk);rdrop=0;
    axil_read(12'h008,rd);axil_read(12'h00c,hi);check({hi,rd}==0&&lrdrop==64'h1234_5679_0000_0001,"Recirc drop shadow keeps its value until SNAPSHOT");
    axil_write(1);repeat(2)@(posedge clk);axil_read(12'h008,rd);axil_read(12'h00c,hi);
    check({hi,rd}==64'h1234_5679_0000_0001,"Recirc drop LOW/HIGH at 0x008/0x00c");
    axil_read(12'h010,rd);axil_read(12'h014,hi);check({hi,rd}==0,"P4 drop at 0x010/0x014 is separate");
    axil_read(12'h004,rd);axil_read(12'h018,hi);check(rd==0&&hi==0,"remaining reserved words read zero");
    axil_write(3);repeat(4)@(posedge clk);axil_read(12'h008,rd);
    check(rd==1&&lrdrop==0,"CONTROL 11 snapshots and restarts the Recirc drop counter");
    axil_write(1);repeat(2)@(posedge clk);axil_read(12'h008,rd);axil_read(12'h00c,hi);check({hi,rd}==0,"SNAPSHOT after CLEAR reads zero");
    live.recirc_drop_packets=5;axil_write(1);repeat(2)@(posedge clk);data_aresetn=0;#1;
    check(lrdrop==0&&srdrop==0,"packet reset clears the live and shadow Recirc drop counter");
    $display("ALL TESTS PASS: %0d/18",pass_count);$finish;
  end
endmodule
