`timescale 1ns/1ps
// Assertions on the Recirc drop rule and on what recirc_drop_packets counts.  Bound to every p4fab_axis_atomic_multicast_1to6_recirc; never synthesized.
module recirc_drop_checker (
  input logic aclk, aresetn, input logic [2:0] state, input logic [5:0] selected,
  input logic s_axis_tvalid, s_axis_tready, s_axis_tlast, input logic [8:0] s_axis_egress_mask, input logic [7:0] recirc_count_in,
  input logic [5:0] mc_reserve_ready, mc_reserve, m_axis_tvalid, input logic recirc_drop_pulse
);
  localparam IDLE=0, RESERVE=1, DROP=6;
  int violations=0, decisions=0, drops=0, at_limit=0, full_while_waiting=0;
  logic expected=0, was_idle=1, open=0, dropped=0; logic [5:0] selected_q=0;
  wire decide = state==IDLE && s_axis_tvalid;
  wire limit  = s_axis_egress_mask[7] && recirc_count_in==8'hfe;
  wire refused = limit || (s_axis_egress_mask[7] && !mc_reserve_ready[5]);
  task automatic bad(input string what); violations++; if (violations<10) $display("ASSERTION FAILED %0t %m: %s",$time,what); endtask
  always @(posedge aclk or negedge aresetn) if (!aresetn) begin expected<=0; was_idle<=1; open<=0; dropped<=0; selected_q<=0; end
  else begin
    if (recirc_drop_pulse!==expected) bad("drop pulse is not exactly one cycle after a refused Recirc request");
    if (state==RESERVE && selected[5] && !mc_reserve_ready[5]) bad("RESERVE waits for a Recirc bank");
    if (!was_idle && state!=IDLE && selected!==selected_q) bad("selected changed within a frame");
    if (state==DROP && !s_axis_tready) bad("DROP does not accept");
    if (dropped && (mc_reserve[5] || m_axis_tvalid[5])) bad("a refused Recirc copy reaches the store");
    if (decide && open) bad("second decision in one frame");
    if (state==RESERVE && !selected[5] && !mc_reserve_ready[5]) full_while_waiting++;
    if (decide) begin decisions++; if (refused) drops++; if (limit) at_limit++; open<=1; dropped<=refused; end
    if (s_axis_tvalid && s_axis_tready && s_axis_tlast) open<=0;
    expected<=decide && refused; was_idle<=state==IDLE; selected_q<=selected;
  end
endmodule
bind p4fab_axis_atomic_multicast_1to6_recirc recirc_drop_checker checker_i (.*);
