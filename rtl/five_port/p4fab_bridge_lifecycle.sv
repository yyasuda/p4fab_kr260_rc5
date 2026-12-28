module p4fab_bridge_lifecycle #(
  parameter integer CLEAR_CYCLES=8,
  parameter integer RELEASE_CYCLES=8
) (
  input  wire clk,
  input  wire global_aresetn,
  input  wire ready,
  input  wire tx_init_done,
  input  wire flush_ack,
  input  wire fault_underflow,
  input  wire fault_status,
  input  wire recover_request,
  output reg  datapath_aresetn,
  output reg  traffic_enable,
  output reg  flush_request,
  output reg  fatal_latched,
  output reg  fatal_underflow_latched,
  output reg  fatal_status_latched,
  output reg  [2:0] state,
  output reg  quiesce_idle
);
  localparam WAIT_READY=0, CLEAR=1, RELEASE=2, FLUSH=3, RUN=4, FATAL=5,
             QUIESCE=6, WAIT_INIT=7;
  integer count;
  reg flush_issued;
  reg flush_ack_seen;

  always @(posedge clk or negedge global_aresetn) begin
    if (!global_aresetn) begin
      state<=WAIT_READY; count<=0; datapath_aresetn<=0; traffic_enable<=0;
      flush_request<=0; flush_issued<=0; flush_ack_seen<=0;
      fatal_latched<=0; fatal_underflow_latched<=0; fatal_status_latched<=0;
      // Preserve the former combinational reset contract: WAIT_READY is
      // quiescent.  Register this level in the 125 MHz source domain so no
      // lifecycle state decode logic sits in front of the 100 MHz 2FF CDC.
      quiesce_idle<=1'b1;
    end else begin
      // Deliberately reflects the pre-edge state.  Entry to and exit from
      // QUIESCE therefore become visible one source cycle later; the state
      // machine itself and all other outputs are unchanged.
      quiesce_idle <= state != QUIESCE;
      flush_request <= 0;
      case (state)
        WAIT_READY: begin
          datapath_aresetn<=0; traffic_enable<=0; count<=0;
          flush_issued<=0; flush_ack_seen<=0;
          if (ready) state<=CLEAR;
        end
        CLEAR: begin
          datapath_aresetn<=0; traffic_enable<=0;
          if (!ready) state<=WAIT_READY;
          else if (count==CLEAR_CYCLES-1) begin count<=0; state<=RELEASE; end
          else count<=count+1;
        end
        RELEASE: begin
          datapath_aresetn<=1; traffic_enable<=0;
          if (!ready) state<=QUIESCE;
          else if (count==RELEASE_CYCLES-1) begin count<=0; state<=WAIT_INIT; end
          else count<=count+1;
        end
        WAIT_INIT: begin
          datapath_aresetn<=1; traffic_enable<=0;
          if (!ready) state<=QUIESCE;
          else if (tx_init_done) begin
            flush_issued<=0; flush_ack_seen<=0; state<=FLUSH;
          end
        end
        FLUSH: begin
          datapath_aresetn<=1; traffic_enable<=0;
          if (!ready) state<=QUIESCE;
          else begin
            if (!flush_issued) begin
              flush_request<=1; flush_issued<=1;
            end
            if (flush_ack)
              flush_ack_seen<=1;
            // RUN is reached only after TX-domain acknowledgement has crossed
            // back and both startup fault causes have visibly cleared.
            if ((flush_ack_seen || flush_ack) &&
                !fault_underflow && !fault_status) begin
              flush_issued<=0; flush_ack_seen<=0; state<=RUN;
            end
          end
        end
        RUN: begin
          datapath_aresetn<=1; traffic_enable<=1;
          if (!ready) begin
            traffic_enable<=0; datapath_aresetn<=0; count<=0; state<=QUIESCE;
          end else if (fault_underflow || fault_status) begin
            fatal_latched<=1;
            fatal_underflow_latched<=fault_underflow;
            fatal_status_latched<=fault_status;
            traffic_enable<=0; datapath_aresetn<=0; state<=FATAL;
          end
        end
        FATAL: begin
          datapath_aresetn<=0; traffic_enable<=0; count<=0;
          if (!ready) state<=QUIESCE;
          else if (recover_request) begin
            fatal_latched<=0; fatal_underflow_latched<=0;
            fatal_status_latched<=0; state<=CLEAR;
          end
        end
        QUIESCE: begin
          datapath_aresetn<=0; traffic_enable<=0;
          flush_issued<=0; flush_ack_seen<=0;
          if (count==CLEAR_CYCLES-1) begin count<=0; state<=WAIT_READY; end
          else count<=count+1;
        end
        default: state<=WAIT_READY;
      endcase
    end
  end
endmodule
