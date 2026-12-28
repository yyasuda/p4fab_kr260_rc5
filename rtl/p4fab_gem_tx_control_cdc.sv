module p4fab_gem_tx_control_cdc (
  input  logic bridge_clk,
  input  logic bridge_aresetn,
  input  logic flush_request_bridge,
  output logic flush_ack_bridge,
  output logic tx_init_done_bridge,
  output logic fault_underflow_bridge,
  output logic fault_status_bridge,

  input  logic tx_clk,
  input  logic tx_aresetn,
  output logic flush_request_tx,
  input  logic flush_ack_tx,
  input  logic tx_init_done,
  input  logic fault_underflow_tx,
  input  logic fault_status_tx
);
  logic request_toggle_bridge;
  (* ASYNC_REG = "TRUE" *) logic request_meta_tx, request_sync_tx;
  logic request_seen_tx;
  logic ack_toggle_tx;
  (* ASYNC_REG = "TRUE" *) logic ack_meta_bridge, ack_sync_bridge;
  logic ack_seen_bridge;
  (* ASYNC_REG = "TRUE" *) logic init_meta_bridge, init_sync_bridge;
  (* ASYNC_REG = "TRUE" *) logic underflow_meta_bridge, underflow_sync_bridge;
  (* ASYNC_REG = "TRUE" *) logic status_meta_bridge, status_sync_bridge;

  assign tx_init_done_bridge = init_sync_bridge;
  assign fault_underflow_bridge = underflow_sync_bridge;
  assign fault_status_bridge = status_sync_bridge;

  // A request toggle is retained until the TX domain observes it.  The
  // lifecycle emits at most one request while waiting for its acknowledgement.
  always_ff @(posedge bridge_clk or negedge bridge_aresetn) begin
    if (!bridge_aresetn)
      request_toggle_bridge <= 1'b0;
    else if (flush_request_bridge)
      request_toggle_bridge <= ~request_toggle_bridge;
  end

  always_ff @(posedge tx_clk or negedge tx_aresetn) begin
    if (!tx_aresetn) begin
      request_meta_tx <= 1'b0;
      request_sync_tx <= 1'b0;
      request_seen_tx <= 1'b0;
      flush_request_tx <= 1'b0;
      ack_toggle_tx <= 1'b0;
    end else begin
      request_meta_tx <= request_toggle_bridge;
      request_sync_tx <= request_meta_tx;
      flush_request_tx <= request_sync_tx ^ request_seen_tx;
      if (request_sync_tx != request_seen_tx)
        request_seen_tx <= request_sync_tx;
      if (flush_ack_tx)
        ack_toggle_tx <= ~ack_toggle_tx;
    end
  end

  // Sticky fault causes and init_done are levels in the TX domain.  They are
  // therefore safe for 2FF level synchronization; adapter flush clears the
  // causes only after the request has arrived in that same domain.
  always_ff @(posedge bridge_clk or negedge bridge_aresetn) begin
    if (!bridge_aresetn) begin
      ack_meta_bridge <= 1'b0;
      ack_sync_bridge <= 1'b0;
      ack_seen_bridge <= 1'b0;
      flush_ack_bridge <= 1'b0;
      init_meta_bridge <= 1'b0;
      init_sync_bridge <= 1'b0;
      underflow_meta_bridge <= 1'b0;
      underflow_sync_bridge <= 1'b0;
      status_meta_bridge <= 1'b0;
      status_sync_bridge <= 1'b0;
    end else begin
      ack_meta_bridge <= ack_toggle_tx;
      ack_sync_bridge <= ack_meta_bridge;
      flush_ack_bridge <= ack_sync_bridge ^ ack_seen_bridge;
      if (ack_sync_bridge != ack_seen_bridge)
        ack_seen_bridge <= ack_sync_bridge;
      init_meta_bridge <= tx_init_done;
      init_sync_bridge <= init_meta_bridge;
      underflow_meta_bridge <= fault_underflow_tx;
      underflow_sync_bridge <= underflow_meta_bridge;
      status_meta_bridge <= fault_status_tx;
      status_sync_bridge <= status_meta_bridge;
    end
  end
endmodule
