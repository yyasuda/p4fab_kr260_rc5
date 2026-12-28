module p4fab_gem1_rx_push_adapter #(
  parameter int COUNTER_WIDTH = 32,
  parameter logic [44:0] STATUS_ERROR_MASK =
      {5'b11111, 25'b0, 1'b1, 14'b0}
) (
  input  logic clk,
  input  logic aresetn,

  input  logic        rx_w_wr,
  input  logic [7:0]  rx_w_data,
  input  logic        rx_w_sop,
  input  logic        rx_w_eop,
  input  logic        rx_w_err,
  input  logic        rx_w_flush,
  input  logic [44:0] rx_w_status,
  output logic        rx_w_overflow,

  input  logic        store_full,
  input  logic [63:0] ingress_timestamp,
  output logic [7:0]  store_tdata,
  output logic        store_tvalid,
  output logic        store_tlast,
  output logic        store_tuser,
  output logic [63:0] store_ingress_timestamp,

  output logic [COUNTER_WIDTH-1:0] stat_flush_events,
  output logic [COUNTER_WIDTH-1:0] stat_error_frames,
  output logic [COUNTER_WIDTH-1:0] stat_protocol_errors,
  output logic [COUNTER_WIDTH-1:0] stat_overflow_events
);
  typedef enum logic [1:0] {WAIT_SOP, IN_FRAME, DISCARD} state_t;
  state_t state;
  logic frame_bad;
  logic status_error;

  assign status_error = |(rx_w_status & STATUS_ERROR_MASK);

  // Use an explicit combinational process rather than always_comb.  This also
  // avoids an Icarus 11 sensitivity-loop bug when this block is connected to
  // the canonical store's combinational free-bank scan.
  always @* begin
    store_tdata = rx_w_data;
    store_tvalid = 1'b0;
    store_tlast = 1'b0;
    store_tuser = 1'b0;
    store_ingress_timestamp = ingress_timestamp;
    rx_w_overflow = 1'b0;

    if (rx_w_flush) begin
      // Roll back an already-open store frame.  A synthetic bad final byte is
      // needed when GEM supplies FLUSH without WR; the canonical store has no
      // separate abort input.
      if (state == IN_FRAME) begin
        store_tvalid = 1'b1;
        store_tlast = 1'b1;
        store_tuser = 1'b1;
        if (!rx_w_wr)
          store_tdata = 8'h00;
      end
    end else begin
      case (state)
        WAIT_SOP, DISCARD: begin
          if (rx_w_wr && rx_w_sop) begin
            // Always present the SOP to the canonical store.  The store owns
            // bank allocation and performs its RX_DROP_BUSY transition.  The
            // adapter independently reports the same pre-edge no-free state
            // to GEM through RX_W_OVERFLOW.
            store_tvalid = 1'b1;
            store_tlast = rx_w_eop;
            store_tuser = rx_w_eop && (rx_w_err || status_error);
            if (store_full) begin
              rx_w_overflow = 1'b1;
            end
          end
        end
        IN_FRAME: begin
          if (rx_w_wr) begin
            store_tvalid = 1'b1;
            // A second SOP cannot be represented as both abort and new frame
            // on the store's single-byte input.  Consume it as a bad terminator
            // and discard through the following boundary.
            store_tlast = rx_w_eop || rx_w_sop;
            store_tuser = (rx_w_eop &&
                           (frame_bad || rx_w_err || status_error)) ||
                          rx_w_sop;
          end
        end
        default: begin end
      endcase
    end
  end

  always_ff @(posedge clk or negedge aresetn) begin
    if (!aresetn) begin
      state <= WAIT_SOP;
      frame_bad <= 1'b0;
      stat_flush_events <= '0;
      stat_error_frames <= '0;
      stat_protocol_errors <= '0;
      stat_overflow_events <= '0;
    end else begin
      if ((rx_w_sop || rx_w_eop) && !rx_w_wr)
        stat_protocol_errors <= stat_protocol_errors + 1'b1;

      if (rx_w_flush) begin
        stat_flush_events <= stat_flush_events + 1'b1;
        if (state == IN_FRAME)
          stat_error_frames <= stat_error_frames + 1'b1;
        frame_bad <= 1'b0;
        state <= (state == IN_FRAME && !(rx_w_wr && rx_w_eop)) ?
                 DISCARD : WAIT_SOP;
      end else begin
        case (state)
          WAIT_SOP, DISCARD: begin
            if (rx_w_wr && rx_w_sop) begin
              if (store_full) begin
                stat_overflow_events <= stat_overflow_events + 1'b1;
                state <= rx_w_eop ? WAIT_SOP : DISCARD;
                frame_bad <= 1'b0;
              end else if (rx_w_eop) begin
                if (rx_w_err || status_error)
                  stat_error_frames <= stat_error_frames + 1'b1;
                state <= WAIT_SOP;
                frame_bad <= 1'b0;
              end else begin
                state <= IN_FRAME;
                frame_bad <= rx_w_err || status_error;
              end
            end else if (rx_w_wr && rx_w_eop) begin
              if (state == WAIT_SOP)
                stat_protocol_errors <= stat_protocol_errors + 1'b1;
              state <= WAIT_SOP;
            end
          end
          IN_FRAME: if (rx_w_wr) begin
            if (rx_w_sop) begin
              stat_protocol_errors <= stat_protocol_errors + 1'b1;
              stat_error_frames <= stat_error_frames + 1'b1;
              state <= rx_w_eop ? WAIT_SOP : DISCARD;
              frame_bad <= 1'b0;
            end else if (rx_w_eop) begin
              if (frame_bad || rx_w_err || status_error)
                stat_error_frames <= stat_error_frames + 1'b1;
              state <= WAIT_SOP;
              frame_bad <= 1'b0;
            end else begin
              frame_bad <= frame_bad || rx_w_err || status_error;
            end
          end
          default: begin
            state <= WAIT_SOP;
            frame_bad <= 1'b0;
          end
        endcase
      end
    end
  end

`ifndef SYNTHESIS
  always_ff @(posedge clk) begin
    if (aresetn) begin
      assert (!(store_tlast && !store_tvalid))
        else $fatal(1, "store_tlast without store_tvalid");
      assert (!(rx_w_overflow &&
                !(rx_w_wr && rx_w_sop && store_full)))
        else $fatal(1, "rx_w_overflow outside rejected SOP");
    end
  end
`endif
endmodule
