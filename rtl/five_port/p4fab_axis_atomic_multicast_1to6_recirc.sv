`timescale 1ns/1ps
module p4fab_axis_atomic_multicast_1to6_recirc (
 input logic aclk, input logic aresetn,
 input logic [31:0] s_axis_tdata, input logic [3:0] s_axis_tkeep,
 input logic s_axis_tvalid, output logic s_axis_tready, input logic s_axis_tlast,
 input logic [8:0] s_axis_egress_mask, input logic [7:0] recirc_count_in,
 input logic gem1_traffic_enable, input logic gem0_traffic_enable,
 input logic gem1_commit_eligible, input logic gem0_commit_eligible,
 output logic [5:0] m_axis_tvalid, input logic [5:0] m_axis_tready,
 output logic [191:0] m_axis_tdata, output logic [23:0] m_axis_tkeep,
 output logic [5:0] m_axis_tlast, output logic [5:0] mc_reserve,
 output logic [5:0] mc_commit, output logic [5:0] mc_abort,
 input logic [5:0] mc_reserve_ready, input logic [5:0] mc_reserved,
 input logic [5:0] mc_capture_complete, input logic [5:0] mc_capture_error,
 output logic [5:0] commit_vector, output logic [15:0] commit_frame_bytes,
 output logic [7:0] recirc_count_next,
 output logic atomic_abort_pulse, output logic effective_drop_pulse,
 output logic recirc_drop_pulse
);
 typedef enum logic [2:0] {IDLE,RESERVE,CAPTURE,PENDING,COMMIT,ABORT,DROP} st_t;
 st_t state; logic [5:0] selected; logic [8:0] admitted, effective; logic recirc_full, recirc_refused; logic [15:0] bytes; logic [7:0] recirc_count_reg, frame_count; logic abort_needs_drain;
 assign recirc_count_next=recirc_count_reg;
 logic all_ready, all_reserved, all_complete, any_error, lifecycle_ok, input_fire;
 function automatic [8:0] admit(input [8:0] req, input logic g1,g0,input logic [7:0] rc);
   begin admit=req & 9'h18f; if(!g1) admit[2]=0; if(!g0) admit[3]=0; if(rc==8'hfe) admit[7]=0; end
 endfunction
 function automatic [5:0] lanes(input [8:0] m); lanes={m[7],m[3],m[2],m[8],m[0],m[1]}; endfunction
 always_comb begin
   admitted=admit(s_axis_egress_mask,gem1_traffic_enable,gem0_traffic_enable,recirc_count_in);
   // A full Recirc store never holds the VNP4 output: the store drains only through the VNP4 input, so waiting
   // here could block both for ever.  The Recirc copy is dropped instead.  Used in IDLE only, once per frame;
   // a bank that is free there stays free until RESERVE takes it, because only this controller reserves banks.
   recirc_full=admitted[7]&&!mc_reserve_ready[5]; effective=admitted; if(recirc_full) effective[7]=0;
   // Statistics only: P4 asked for Recirc and does not get it, because the store is full or the count has reached its limit (254).
   recirc_refused=s_axis_egress_mask[7]&&!effective[7];
   all_ready= &(~selected | mc_reserve_ready); all_reserved= &(~selected | mc_reserved);
   all_complete= &(~selected | mc_capture_complete); any_error=|(selected & mc_capture_error);
   lifecycle_ok=(!selected[3]||gem1_commit_eligible)&&(!selected[4]||gem0_commit_eligible);
   s_axis_tready=0; m_axis_tvalid=0; m_axis_tdata={6{s_axis_tdata}}; m_axis_tkeep={6{s_axis_tkeep}}; m_axis_tlast=0;
   mc_reserve=0; mc_commit=0; mc_abort=0; commit_vector=0; commit_frame_bytes=bytes;
   atomic_abort_pulse=0; effective_drop_pulse=0; input_fire=0;
   case(state)
    RESERVE: if(lifecycle_ok&&all_ready) mc_reserve=selected;
    CAPTURE: if(lifecycle_ok&&all_reserved&&!any_error) begin m_axis_tvalid=selected & {6{s_axis_tvalid && (&(~selected|m_axis_tready))}}; m_axis_tlast=selected & {6{s_axis_tlast && (&(~selected|m_axis_tready))}}; s_axis_tready=&(~selected|m_axis_tready); end
    COMMIT: if(lifecycle_ok&&all_reserved&&all_complete&&!any_error) begin mc_commit=selected; commit_vector=selected; end
    ABORT: begin mc_abort=selected&mc_reserved; atomic_abort_pulse=1; end
    DROP: begin s_axis_tready=1; if(s_axis_tvalid&&s_axis_tlast) effective_drop_pulse=1; end
   endcase
   input_fire=s_axis_tvalid&&s_axis_tready;
 end
 always_ff @(posedge aclk or negedge aresetn) begin
  if(!aresetn) begin state<=IDLE; selected<=0; bytes<=0; recirc_count_reg<=0; frame_count<=0; abort_needs_drain<=0; recirc_drop_pulse<=0; end else begin recirc_drop_pulse<=0; case(state)
   IDLE: if(s_axis_tvalid) begin selected<=lanes(effective); bytes<=0; frame_count<=recirc_count_in; abort_needs_drain<=0; recirc_drop_pulse<=recirc_refused; state<= (effective==0)?DROP:RESERVE; end
   RESERVE: if(!lifecycle_ok) state<=DROP; else if(all_ready) state<=CAPTURE;
   CAPTURE: if(!lifecycle_ok||!all_reserved||any_error) begin abort_needs_drain<=1; state<=ABORT; end else if(input_fire) begin bytes<=bytes+((s_axis_tkeep[0])+(s_axis_tkeep[1])+(s_axis_tkeep[2])+(s_axis_tkeep[3])); if(s_axis_tlast) state<=PENDING; end
   PENDING: if(!lifecycle_ok||!all_reserved||any_error) begin abort_needs_drain<=0; state<=ABORT; end else if(all_complete) state<=COMMIT;
   COMMIT: if(!lifecycle_ok||!all_reserved||!all_complete||any_error) begin abort_needs_drain<=0; state<=ABORT; end else begin if(selected[5]) recirc_count_reg<= (frame_count==8'hff) ? 8'hff : frame_count+1'b1; state<=IDLE; end
   ABORT: state<=abort_needs_drain?DROP:IDLE;
   DROP: if(input_fire&&s_axis_tlast) state<=IDLE;
   default: state<=IDLE;
  endcase end
 end
endmodule
