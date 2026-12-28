`timescale 1ns/1ps
module p4fab_axis_atomic_multicast_1to5 (
  input  logic         aclk,
  input  logic         aresetn,
  input  logic [31:0]  s_axis_tdata,
  input  logic [3:0]   s_axis_tkeep,
  input  logic         s_axis_tvalid,
  output logic         s_axis_tready,
  input  logic         s_axis_tlast,
  input  logic [8:0]   s_axis_egress_mask,
  input  logic         gem1_traffic_enable,
  input  logic         gem0_traffic_enable,
  input  logic         gem1_commit_eligible,
  input  logic         gem0_commit_eligible,
  output logic [4:0]   m_axis_tvalid,
  input  logic [4:0]   m_axis_tready,
  output logic [159:0] m_axis_tdata,
  output logic [19:0]  m_axis_tkeep,
  output logic [4:0]   m_axis_tlast,
  output logic [4:0]   mc_reserve,
  output logic [4:0]   mc_commit,
  output logic [4:0]   mc_abort,
  input  logic [4:0]   mc_reserve_ready,
  input  logic [4:0]   mc_reserved,
  input  logic [4:0]   mc_capture_complete,
  input  logic [4:0]   mc_capture_error,
  output logic [4:0]   commit_vector,
  output logic [15:0]  commit_frame_bytes,
  output logic         atomic_abort_pulse,
  output logic         effective_drop_pulse
);
  typedef enum logic [2:0] {
    ST_IDLE, ST_RESERVE, ST_CAPTURE, ST_COMMIT_PENDING,
    ST_COMMIT, ST_ABORT, ST_DROP
  } state_t;
  state_t state;
  logic [4:0] selected_lanes;
  logic [8:0] effective_mask;
  logic [15:0] captured_bytes;
  logic abort_needs_drain;
  logic all_reserve_ready, all_reserved, all_capture_ready, all_complete;
  logic any_capture_error, lifecycle_ok, input_fire;

  function automatic [2:0] keep_byte_count(input logic [3:0] keep);
    keep_byte_count = keep[0] + keep[1] + keep[2] + keep[3];
  endfunction

  function automatic [8:0] admitted_mask(
    input logic [8:0] requested,
    input logic gem1_run,
    input logic gem0_run
  );
    logic [8:0] value;
    begin
      value = requested & 9'h10f;
      if (!gem1_run) value[2] = 1'b0;
      if (!gem0_run) value[3] = 1'b0;
      admitted_mask = value;
    end
  endfunction

  function automatic [4:0] mask_to_lanes(input logic [8:0] mask);
    mask_to_lanes = {mask[3],mask[2],mask[8],mask[0],mask[1]};
  endfunction

  always @* begin
    all_reserve_ready = &(~selected_lanes | mc_reserve_ready);
    all_reserved = &(~selected_lanes | mc_reserved);
    all_capture_ready = &(~selected_lanes | m_axis_tready);
    all_complete = &(~selected_lanes | mc_capture_complete);
    any_capture_error = |(selected_lanes & mc_capture_error);
    lifecycle_ok = (!selected_lanes[3] || gem1_commit_eligible) &&
                   (!selected_lanes[4] || gem0_commit_eligible);

    s_axis_tready = 1'b0;
    m_axis_tvalid = 5'b0;
    m_axis_tdata = {5{s_axis_tdata}};
    m_axis_tkeep = {5{s_axis_tkeep}};
    m_axis_tlast = 5'b0;
    mc_reserve = 5'b0;
    mc_commit = 5'b0;
    mc_abort = 5'b0;
    commit_vector = 5'b0;
    commit_frame_bytes = captured_bytes;
    atomic_abort_pulse = 1'b0;
    effective_drop_pulse = 1'b0;

    case (state)
      ST_RESERVE: begin
        if (lifecycle_ok && all_reserve_ready)
          mc_reserve = selected_lanes;
      end
      ST_CAPTURE: begin
        if (lifecycle_ok && all_reserved && !any_capture_error) begin
          // VALID is also gated by the aggregate READY.  No selected store may
          // consume a beat while another selected store is stalled.
          m_axis_tvalid = selected_lanes & {5{s_axis_tvalid && all_capture_ready}};
          m_axis_tlast = selected_lanes & {5{s_axis_tlast && all_capture_ready}};
          s_axis_tready = all_capture_ready;
        end
      end
      ST_COMMIT: begin
        if (lifecycle_ok && all_reserved && all_complete && !any_capture_error) begin
          mc_commit = selected_lanes;
          commit_vector = selected_lanes;
        end
      end
      ST_ABORT: begin
        mc_abort = selected_lanes & mc_reserved;
        atomic_abort_pulse = 1'b1;
      end
      ST_DROP: begin
        s_axis_tready = 1'b1;
        if (s_axis_tvalid && s_axis_tlast)
          effective_drop_pulse = 1'b1;
      end
      default: begin end
    endcase
    input_fire = s_axis_tvalid && s_axis_tready;
  end

  always_ff @(posedge aclk or negedge aresetn) begin
    if (!aresetn) begin
      state <= ST_IDLE;
      selected_lanes <= 5'b0;
      effective_mask <= 9'b0;
      captured_bytes <= 16'b0;
      abort_needs_drain <= 1'b0;
    end else begin
      case (state)
        ST_IDLE: begin
          captured_bytes <= 16'b0;
          abort_needs_drain <= 1'b0;
          if (s_axis_tvalid) begin
            effective_mask <= admitted_mask(s_axis_egress_mask,
                                              gem1_traffic_enable,
                                              gem0_traffic_enable);
            selected_lanes <= mask_to_lanes(admitted_mask(s_axis_egress_mask,
                                                           gem1_traffic_enable,
                                                           gem0_traffic_enable));
            if (admitted_mask(s_axis_egress_mask,
                              gem1_traffic_enable,
                              gem0_traffic_enable) == 0)
              state <= ST_DROP;
            else
              state <= ST_RESERVE;
          end
        end
        ST_RESERVE: begin
          if (!lifecycle_ok) begin
            state <= ST_DROP;
          end else if (all_reserve_ready) begin
            state <= ST_CAPTURE;
          end
        end
        ST_CAPTURE: begin
          if (!lifecycle_ok || !all_reserved || any_capture_error) begin
            abort_needs_drain <= 1'b1;
            state <= ST_ABORT;
          end else if (input_fire) begin
            captured_bytes <= captured_bytes + keep_byte_count(s_axis_tkeep);
            if (s_axis_tlast)
              state <= ST_COMMIT_PENDING;
          end
        end
        ST_COMMIT_PENDING: begin
          if (!lifecycle_ok || !all_reserved || any_capture_error) begin
            abort_needs_drain <= 1'b0;
            state <= ST_ABORT;
          end else if (all_complete) begin
            state <= ST_COMMIT;
          end
        end
        ST_COMMIT: begin
          // Recheck in the COMMIT cycle so loss always wins over publication.
          if (!lifecycle_ok || !all_reserved || !all_complete || any_capture_error) begin
            abort_needs_drain <= 1'b0;
            state <= ST_ABORT;
          end else begin
            state <= ST_IDLE;
          end
        end
        ST_ABORT: begin
          if (abort_needs_drain)
            state <= ST_DROP;
          else
            state <= ST_IDLE;
        end
        ST_DROP: begin
          if (input_fire && s_axis_tlast)
            state <= ST_IDLE;
        end
        default: state <= ST_IDLE;
      endcase
    end
  end
endmodule
