`timescale 1ns/1ps

// Frame-aware lifecycle eligibility gate.
//
// enabled=1 preserves the existing AXI4-Stream path and backpressure.
// enabled=0 consumes the selected frame through TLAST without presenting it
// downstream.  If enabled falls during FORWARD, the downstream endpoint is
// simultaneously held in its lifecycle reset; the accepted prefix is flushed
// there and this block drains the remaining beats.  Once DROP is entered,
// enabled is not sampled again until the next frame.
module p4fab_axis_frame_drop_on_disable (
  input  logic        aclk,
  input  logic        aresetn,
  input  logic        enabled,
  input  logic [31:0] s_axis_tdata,
  input  logic [3:0]  s_axis_tkeep,
  input  logic        s_axis_tvalid,
  output logic        s_axis_tready,
  input  logic        s_axis_tlast,
  input  logic [1:0]  s_axis_tuser,
  input  logic [2:0]  s_axis_tdest,
  output logic [31:0] m_axis_tdata,
  output logic [3:0]  m_axis_tkeep,
  output logic        m_axis_tvalid,
  input  logic        m_axis_tready,
  output logic        m_axis_tlast,
  output logic [1:0]  m_axis_tuser,
  output logic [2:0]  m_axis_tdest,
  output logic        drop_frame_pulse
);
  typedef enum logic [1:0] {IDLE, FORWARD, DROP} state_t;
  state_t state;

  logic forwarding;
  logic input_fire;

  always_comb begin
    forwarding = (state != DROP) && enabled;

    m_axis_tdata  = s_axis_tdata;
    m_axis_tkeep  = s_axis_tkeep;
    m_axis_tlast  = s_axis_tlast;
    m_axis_tuser  = s_axis_tuser;
    m_axis_tdest  = s_axis_tdest;
    m_axis_tvalid = s_axis_tvalid && forwarding;
    s_axis_tready = forwarding ? m_axis_tready : 1'b1;
    input_fire = s_axis_tvalid && s_axis_tready;
  end

  always_ff @(posedge aclk) begin
    if (!aresetn) begin
      state <= IDLE;
      drop_frame_pulse <= 1'b0;
    end else begin
      drop_frame_pulse <= 1'b0;
      case (state)
        IDLE: begin
          if (input_fire) begin
            if (!enabled) begin
              if (s_axis_tlast)
                drop_frame_pulse <= 1'b1;
              else
                state <= DROP;
            end else if (!s_axis_tlast) begin
              state <= FORWARD;
            end
          end
        end

        FORWARD: begin
          // Latch lifecycle loss even if no source beat is currently valid.
          // This prevents a suffix from being forwarded after RUN recovers.
          if (!enabled) begin
            if (input_fire && s_axis_tlast) begin
              state <= IDLE;
              drop_frame_pulse <= 1'b1;
            end else begin
              state <= DROP;
            end
          end else if (input_fire && s_axis_tlast) begin
            state <= IDLE;
          end
        end

        DROP: begin
          if (input_fire && s_axis_tlast) begin
            state <= IDLE;
            drop_frame_pulse <= 1'b1;
          end
        end

        default: state <= IDLE;
      endcase
    end
  end
endmodule
