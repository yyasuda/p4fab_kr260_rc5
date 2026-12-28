module p4fab_gem2_gmii_rx_frontend #(
  parameter int COUNTER_WIDTH  = 32,
  parameter int MIN_BODY_BYTES = 60
) (
  input  logic gmii_tx_clk,
  input  logic aresetn,

  input  logic [7:0] gmii_txd,
  input  logic       gmii_tx_en,
  input  logic       gmii_tx_er,

  output logic [7:0] rx_tdata,
  output logic       rx_tvalid,
  output logic       rx_tlast,
  output logic       rx_tuser,

  output logic [COUNTER_WIDTH-1:0] accepted_frames,
  output logic [COUNTER_WIDTH-1:0] dropped_bad_preamble,
  output logic [COUNTER_WIDTH-1:0] dropped_runt,
  output logic [COUNTER_WIDTH-1:0] tx_er_frames
);
  localparam int MIN_POST_SFD_BYTES = MIN_BODY_BYTES + 4;
  localparam int LENGTH_WIDTH = (MIN_POST_SFD_BYTES < 2) ? 1 :
                                $clog2(MIN_POST_SFD_BYTES + 1);

  typedef enum logic [1:0] {
    ST_IDLE,
    ST_PREAMBLE,
    ST_BODY,
    ST_DROP_HEADER
  } state_t;

  state_t state;
  logic [2:0] preamble_count;
  logic [7:0] tail [0:4];
  logic [2:0] tail_count;
  logic [LENGTH_WIDTH-1:0] post_sfd_count;
  logic tx_er_latched;

  initial begin
    if (COUNTER_WIDTH < 1)
      $error("COUNTER_WIDTH must be positive");
    if (MIN_BODY_BYTES < 1)
      $error("MIN_BODY_BYTES must be positive");
  end

  always_ff @(posedge gmii_tx_clk or negedge aresetn) begin
    if (!aresetn) begin
      state <= ST_IDLE;
      preamble_count <= '0;
      tail_count <= '0;
      post_sfd_count <= '0;
      tx_er_latched <= 1'b0;
      rx_tdata <= '0;
      rx_tvalid <= 1'b0;
      rx_tlast <= 1'b0;
      rx_tuser <= 1'b0;
      accepted_frames <= '0;
      dropped_bad_preamble <= '0;
      dropped_runt <= '0;
      tx_er_frames <= '0;
      for (int i = 0; i < 5; i++)
        tail[i] <= '0;
    end else begin
      rx_tvalid <= 1'b0;
      rx_tlast <= 1'b0;
      rx_tuser <= 1'b0;

      case (state)
        ST_IDLE: begin
          preamble_count <= '0;
          tail_count <= '0;
          post_sfd_count <= '0;
          tx_er_latched <= 1'b0;
          if (gmii_tx_en) begin
            tx_er_latched <= gmii_tx_er;
            if (gmii_txd == 8'h55) begin
              preamble_count <= 3'd1;
              state <= ST_PREAMBLE;
            end else begin
              state <= ST_DROP_HEADER;
            end
          end
        end

        ST_PREAMBLE: begin
          if (!gmii_tx_en) begin
            dropped_bad_preamble <= dropped_bad_preamble + 1'b1;
            if (tx_er_latched)
              tx_er_frames <= tx_er_frames + 1'b1;
            state <= ST_IDLE;
          end else begin
            tx_er_latched <= tx_er_latched | gmii_tx_er;
            if (preamble_count < 3'd7) begin
              if (gmii_txd == 8'h55)
                preamble_count <= preamble_count + 1'b1;
              else
                state <= ST_DROP_HEADER;
            end else if (gmii_txd == 8'hd5) begin
              tail_count <= '0;
              post_sfd_count <= '0;
              state <= ST_BODY;
            end else begin
              state <= ST_DROP_HEADER;
            end
          end
        end

        ST_BODY: begin
          if (gmii_tx_en) begin
            tx_er_latched <= tx_er_latched | gmii_tx_er;
            if (post_sfd_count < MIN_POST_SFD_BYTES)
              post_sfd_count <= post_sfd_count + 1'b1;

            if (tail_count < 3'd5) begin
              tail[tail_count] <= gmii_txd;
              tail_count <= tail_count + 1'b1;
            end else begin
              // Keep one uncommitted body byte ahead of the four-byte FCS.
              // It becomes the TLAST byte only after TX_EN deasserts.
              rx_tdata <= tail[0];
              rx_tvalid <= 1'b1;
              tail[0] <= tail[1];
              tail[1] <= tail[2];
              tail[2] <= tail[3];
              tail[3] <= tail[4];
              tail[4] <= gmii_txd;
            end
          end else begin
            if (tx_er_latched)
              tx_er_frames <= tx_er_frames + 1'b1;

            if (post_sfd_count >= MIN_POST_SFD_BYTES) begin
              // tail[0] is BODY[-1]; tail[1:4] are the four FCS bytes.
              rx_tdata <= tail[0];
              rx_tvalid <= 1'b1;
              rx_tlast <= 1'b1;
              rx_tuser <= tx_er_latched;
              if (!tx_er_latched)
                accepted_frames <= accepted_frames + 1'b1;
            end else begin
              dropped_runt <= dropped_runt + 1'b1;
              // If bytes were already emitted, terminate that partial stream
              // as bad so the downstream frame store rolls its bank back.
              if (post_sfd_count > 5) begin
                rx_tdata <= tail[0];
                rx_tvalid <= 1'b1;
                rx_tlast <= 1'b1;
                rx_tuser <= 1'b1;
              end
            end

            tail_count <= '0;
            post_sfd_count <= '0;
            tx_er_latched <= 1'b0;
            state <= ST_IDLE;
          end
        end

        default: begin // ST_DROP_HEADER
          if (gmii_tx_en) begin
            tx_er_latched <= tx_er_latched | gmii_tx_er;
          end else begin
            dropped_bad_preamble <= dropped_bad_preamble + 1'b1;
            if (tx_er_latched)
              tx_er_frames <= tx_er_frames + 1'b1;
            tx_er_latched <= 1'b0;
            state <= ST_IDLE;
          end
        end
      endcase
    end
  end
endmodule
