`timescale 1ns/1ps
module tb_p4fab_vnp4_output_adapter_drop;
  logic clk=0, resetn=0;
  logic [31:0] s_data; logic [3:0] s_keep;
  logic s_valid, s_ready, s_last, meta_valid;
  logic [97:0] meta;
  logic [31:0] m_data; logic [3:0] m_keep;
  logic m_valid, m_ready, m_last; logic [2:0] m_dest;
  logic invalid_pulse, drop_pulse;
  integer invalid_count=0, drop_count=0, pass_count=0;
  always #4 clk=~clk;
  always @(posedge clk) begin
    #1;
    if (invalid_pulse) invalid_count=invalid_count+1;
    if (drop_pulse) drop_count=drop_count+1;
  end
  task automatic check(input logic condition, input string name);
    if (!condition) $fatal(1,"FAIL: %s",name);
    else begin pass_count=pass_count+1; $display("PASS %0d: %s",pass_count,name); end
  endtask
  task automatic send_frame(input [8:0] port, input integer beats);
    integer i;
    begin
      for (i=0;i<beats;i=i+1) begin
        @(negedge clk); meta[33:25]=port; meta_valid=(i==0);
        s_valid=1; s_last=(i==beats-1); s_data=i; s_keep=4'hf;
        do @(posedge clk); while (!s_ready);
      end
      @(negedge clk); s_valid=0; s_last=0; meta_valid=0;
      repeat(2) @(posedge clk);
    end
  endtask
  p4fab_vnp4_output_adapter dut(
    .aclk(clk),.aresetn(resetn),.s_axis_tdata(s_data),.s_axis_tkeep(s_keep),
    .s_axis_tvalid(s_valid),.s_axis_tready(s_ready),.s_axis_tlast(s_last),
    .user_metadata_in(meta),.user_metadata_in_valid(meta_valid),
    .m_axis_tdata(m_data),.m_axis_tkeep(m_keep),.m_axis_tvalid(m_valid),
    .m_axis_tready(m_ready),.m_axis_tlast(m_last),.m_axis_tdest(m_dest),
    .invalid_egress_pulse(invalid_pulse),.p4_drop_pulse(drop_pulse));
  initial begin
    s_data=0;s_keep=4'hf;s_valid=0;s_last=0;meta=0;meta_valid=0;m_ready=1;
    repeat(3) @(posedge clk);
    check(drop_count==0 && invalid_count==0,"reset clears pulses");
    resetn=1;
    send_frame(511,1); check(drop_count==1 && invalid_count==1,"511 single beat pulses once");
    send_frame(511,4); check(drop_count==2 && invalid_count==2,"511 multi beat pulses once");
    send_frame(0,1); send_frame(1,1); send_frame(7,1);
    check(drop_count==2 && invalid_count==2,"valid egress 0/1/7 no pulses");
    send_frame(9,2); check(drop_count==2 && invalid_count==3,"reserved invalid only generic pulse");
    m_ready=0; @(negedge clk); meta[33:25]=1; meta_valid=1; s_valid=1; s_last=1;
    repeat(3) @(posedge clk);
    check(!s_ready && drop_count==2 && invalid_count==3,"valid route waits for accepted beat");
    @(negedge clk); m_ready=1; do @(posedge clk); while(!s_ready);
    @(negedge clk); s_valid=0;meta_valid=0;s_last=0; repeat(2) @(posedge clk);
    check(drop_count==2 && invalid_count==3,"accepted valid beat has no drop pulse");
    @(negedge clk); meta[33:25]=511; meta_valid=0; s_valid=1; s_last=1;
    repeat(2) @(posedge clk);
    check(!s_ready && drop_count==2,"metadata unavailable is not accepted");
    @(negedge clk); meta_valid=1; do @(posedge clk); while(!s_ready);
    @(negedge clk); s_valid=0;meta_valid=0;s_last=0; repeat(2) @(posedge clk);
    check(drop_count==3,"pulse occurs on first accepted beat");
    @(negedge clk); meta[33:25]=511; meta_valid=1; s_valid=1; s_last=1;
    do @(posedge clk); while(!s_ready);
    @(negedge clk); meta[33:25]=511; meta_valid=1; s_valid=1; s_last=1;
    do @(posedge clk); while(!s_ready);
    @(negedge clk); s_valid=0; meta_valid=0; s_last=0;
    repeat(2) @(posedge clk);
    check(drop_count==5 && invalid_count==6,"back-to-back drop frames count independently");
    $display("ALL TESTS PASS: %0d/10",pass_count); $finish;
  end
endmodule
