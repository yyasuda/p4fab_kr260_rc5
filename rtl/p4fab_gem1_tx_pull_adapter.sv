module p4fab_gem1_tx_pull_adapter #(
  parameter int COUNTER_WIDTH = 32
) (
  input  logic tx_clk,
  input  logic tx_aresetn,
  input  logic source_frame_available,
  output logic source_pop,
  input  logic [7:0] source_data,
  input  logic source_sop,
  input  logic source_eop,
  input  logic source_valid,
  output logic tx_r_data_rdy,
  input  logic tx_r_rd,
  output logic [7:0] tx_r_data,
  output logic tx_r_valid,
  output logic tx_r_sop,
  output logic tx_r_eop,
  output logic tx_r_err,
  output logic tx_r_underflow,
  output logic tx_r_flushed,
  output logic tx_r_control,
  input  logic tx_r_fixed_lat,
  input  logic tx_r_dma_tx_end_tog,
  input  logic [3:0] tx_r_status,
  output logic tx_r_dma_tx_status_tog,
  input  logic flush_complete,
  output logic flush_needed,
  output logic init_done,
  output logic fault_underflow_sticky,
  output logic fault_status_sticky,
  output logic [7:0] diag_tx,
  output logic [COUNTER_WIDTH-1:0] stat_requests,
  output logic [COUNTER_WIDTH-1:0] stat_responses,
  output logic [COUNTER_WIDTH-1:0] stat_underflows,
  output logic [COUNTER_WIDTH-1:0] stat_end_events,
  output logic [COUNTER_WIDTH-1:0] stat_status_events,
  output logic [COUNTER_WIDTH-1:0] stat_fixed_lat_rises
);
  typedef enum logic [1:0] {
    ST_EMPTY,
    ST_IN_FRAME,
    ST_EOP_PENDING,
    ST_BETWEEN_FRAMES
  } tx_protocol_state_t;

  tx_protocol_state_t protocol_state;
  logic boundary_read_pending;
  logic request_d;
  logic end_seen, status_seen, fixed_lat_d;
  logic accept_request;
  logic underflow_event;
  logic init_pending;

  assign diag_tx = {init_pending, fault_status_sticky,
                    fault_underflow_sticky, flush_needed,
                    boundary_read_pending, protocol_state, request_d};

  // DATA_RDY admits a complete frame.  Once a frame has started it remains
  // asserted through the EOP response; it is not a per-byte ready signal.
  always_comb begin
    tx_r_data_rdy = 1'b0;
    if (!flush_needed && !init_pending) begin
      case (protocol_state)
        ST_IN_FRAME: tx_r_data_rdy = 1'b1;
        default:     tx_r_data_rdy = source_frame_available;
      endcase
    end
  end

  // A boundary read can be accepted without a new RD pulse once the next
  // complete frame appears.  At most one such request is retained.
  always_comb begin
    accept_request = 1'b0;
    if (!flush_needed && !init_pending && source_frame_available) begin
      case (protocol_state)
        ST_EMPTY, ST_IN_FRAME:
          accept_request = tx_r_rd;
        ST_EOP_PENDING, ST_BETWEEN_FRAMES:
          accept_request = boundary_read_pending || tx_r_rd;
        default: accept_request = 1'b0;
      endcase
    end
  end

  assign source_pop = accept_request;
  assign tx_r_data = source_data;
  assign tx_r_valid = source_valid;
  assign tx_r_sop = source_sop;
  assign tx_r_eop = source_eop;
  assign tx_r_err = 1'b0;
  assign tx_r_control = 1'b0;

  // Registered, native-clock fault event.  A read at a frame boundary is
  // pending work, not an underrun.  Only an impossible request before the
  // first admitted frame, a second outstanding boundary read, or starvation
  // after SOP is a fault.
  assign tx_r_underflow = underflow_event;

  always_ff @(posedge tx_clk or negedge tx_aresetn) begin
    if (!tx_aresetn) begin
      protocol_state <= ST_EMPTY;
      boundary_read_pending <= 1'b0;
      request_d <= 1'b0;
      underflow_event <= 1'b0;
      end_seen <= 1'b0;
      status_seen <= 1'b0;
      fixed_lat_d <= 1'b0;
      init_pending <= 1'b1;
      init_done <= 1'b0;
      fault_underflow_sticky <= 1'b0;
      fault_status_sticky <= 1'b0;
      tx_r_dma_tx_status_tog <= 1'b0;
      tx_r_flushed <= 1'b0;
      flush_needed <= 1'b0;
      stat_requests <= '0;
      stat_responses <= '0;
      stat_underflows <= '0;
      stat_end_events <= '0;
      stat_status_events <= '0;
      stat_fixed_lat_rises <= '0;
    end else if (init_pending) begin
      // Capture asynchronous GEM toggle/status baselines on the first active
      // native-clock edge.  No completion/status event is emitted here.
      request_d <= 1'b0;
      underflow_event <= 1'b0;
      end_seen <= tx_r_dma_tx_end_tog;
      status_seen <= (tx_r_status != 0);
      fixed_lat_d <= tx_r_fixed_lat;
      init_pending <= 1'b0;
      init_done <= 1'b1;
      tx_r_flushed <= 1'b0;
    end else begin
      request_d <= source_pop;
      underflow_event <= 1'b0;
      tx_r_flushed <= 1'b0;
      fixed_lat_d <= tx_r_fixed_lat;

      if (source_pop)
        stat_requests <= stat_requests + 1'b1;
      if (source_valid)
        stat_responses <= stat_responses + 1'b1;
      if (tx_r_fixed_lat && !fixed_lat_d)
        stat_fixed_lat_rises <= stat_fixed_lat_rises + 1'b1;

      if (!flush_needed) begin
        case (protocol_state)
          ST_EMPTY: begin
            if (source_pop)
              protocol_state <= ST_IN_FRAME;
            else if (tx_r_rd && !source_frame_available) begin
              underflow_event <= 1'b1;
              flush_needed <= 1'b1;
              fault_underflow_sticky <= 1'b1;
              stat_underflows <= stat_underflows + 1'b1;
            end
          end

          ST_IN_FRAME: begin
            // The EOP response completes current-frame ownership.  An RD on
            // this cycle is either already accepted from a queued successor,
            // or retained until that successor is committed.
            if (source_valid && source_eop) begin
              if (source_pop) begin
                protocol_state <= ST_IN_FRAME;
                boundary_read_pending <= 1'b0;
              end else begin
                protocol_state <= ST_EOP_PENDING;
                boundary_read_pending <= tx_r_rd;
              end
            end else if (tx_r_rd && !source_frame_available) begin
              // No EOP response qualifies this empty read: this is genuine
              // starvation after frame ownership was established.
              underflow_event <= 1'b1;
              flush_needed <= 1'b1;
              fault_underflow_sticky <= 1'b1;
              stat_underflows <= stat_underflows + 1'b1;
            end
          end

          ST_EOP_PENDING: begin
            if (source_pop) begin
              protocol_state <= ST_IN_FRAME;
              boundary_read_pending <= 1'b0;
            end else begin
              protocol_state <= ST_BETWEEN_FRAMES;
              if (tx_r_rd && !boundary_read_pending)
                boundary_read_pending <= 1'b1;
              // DATA_RDY is low while no successor frame is committed.  A
              // physically held-high RD is therefore the same unaccepted
              // boundary request, not a second request.  Collapse the level
              // into the existing one-bit pending state until one SOP pop.
            end
          end

          ST_BETWEEN_FRAMES: begin
            if (source_pop) begin
              protocol_state <= ST_IN_FRAME;
              boundary_read_pending <= 1'b0;
            end else if (tx_r_rd && !boundary_read_pending) begin
              boundary_read_pending <= 1'b1;
            end
            // Once pending is set, any RD level/pulses observed while
            // DATA_RDY remains low collapse into that single request.
          end

          default: begin
            protocol_state <= ST_EMPTY;
            boundary_read_pending <= 1'b0;
          end
        endcase
      end

      if (tx_r_dma_tx_end_tog != end_seen) begin
        end_seen <= tx_r_dma_tx_end_tog;
        tx_r_dma_tx_status_tog <= ~tx_r_dma_tx_status_tog;
        stat_end_events <= stat_end_events + 1'b1;
        status_seen <= (tx_r_status != 0);
        if (tx_r_status != 0) begin
          stat_status_events <= stat_status_events + 1'b1;
          flush_needed <= 1'b1;
          fault_status_sticky <= 1'b1;
        end
      end else if (tx_r_status != 0 && !status_seen) begin
        status_seen <= 1'b1;
        tx_r_dma_tx_status_tog <= ~tx_r_dma_tx_status_tog;
        stat_status_events <= stat_status_events + 1'b1;
        flush_needed <= 1'b1;
        fault_status_sticky <= 1'b1;
      end else if (tx_r_status == 0) begin
        status_seen <= 1'b0;
      end

      if (flush_complete) begin
        tx_r_flushed <= 1'b1;
        flush_needed <= 1'b0;
        protocol_state <= ST_EMPTY;
        boundary_read_pending <= 1'b0;
        request_d <= 1'b0;
        underflow_event <= 1'b0;
        fault_underflow_sticky <= 1'b0;
        fault_status_sticky <= 1'b0;
      end
    end
  end

`ifndef SYNTHESIS
  always_ff @(posedge tx_clk) begin
    if (tx_aresetn) begin
      assert (source_valid == request_d)
        else $fatal(1, "TX pull response is not exactly one cycle after accepted request");
      assert (!(source_pop && !source_frame_available))
        else $fatal(1, "source pop without committed frame");
      assert (!(boundary_read_pending && protocol_state == ST_IN_FRAME))
        else $fatal(1, "boundary pending leaked into active frame");
    end
  end
`endif
endmodule
