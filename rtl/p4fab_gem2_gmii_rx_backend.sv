module p4fab_gem2_gmii_rx_backend (
  input  logic       clk,
  input  logic       aresetn,

  input  logic [7:0] tx_tdata,
  input  logic       tx_tvalid,
  output logic       tx_tready,
  input  logic       tx_tlast,

  output logic [7:0] gmii_rxd,
  output logic       gmii_rx_dv,
  output logic       gmii_rx_er,
  output logic       gmii_crs,
  output logic       gmii_col
);
  localparam logic [31:0] CRC_INITIAL = 32'hffff_ffff;
  localparam logic [31:0] CRC_POLY    = 32'hedb8_8320;
  localparam int MIN_BODY_BYTES = 60;
  localparam int IFG_CYCLES = 12;

  typedef enum logic [2:0] {
    ST_IDLE,
    ST_PREAMBLE,
    ST_SFD,
    ST_BODY,
    ST_PADDING,
    ST_FCS,
    ST_IFG
  } state_t;

  state_t state;
  logic [2:0] preamble_index;
  logic [15:0] body_length;
  logic [5:0] padding_remaining;
  logic [31:0] crc_state;
  logic [31:0] fcs_latched;
  logic [1:0] fcs_index;
  logic [3:0] ifg_index;
  logic [31:0] body_crc_next;
  logic [31:0] padding_crc_next;

  function automatic logic [31:0] crc32_byte(
    input logic [31:0] crc,
    input logic [7:0] data
  );
    logic [31:0] value;
    begin
      value = crc ^ {24'h0, data};
      for (int bit_index = 0; bit_index < 8; bit_index++) begin
        if (value[0])
          value = (value >> 1) ^ CRC_POLY;
        else
          value = value >> 1;
      end
      crc32_byte = value;
    end
  endfunction

  always_comb begin
    body_crc_next = crc32_byte(crc_state, tx_tdata);
    padding_crc_next = crc32_byte(crc_state, 8'h00);

    tx_tready = 1'b0;
    gmii_rxd = 8'h00;
    gmii_rx_dv = 1'b0;
    gmii_rx_er = 1'b0;
    gmii_crs = 1'b0;
    gmii_col = 1'b0;

    case (state)
      ST_PREAMBLE: begin
        gmii_rxd = 8'h55;
        gmii_rx_dv = 1'b1;
      end
      ST_SFD: begin
        gmii_rxd = 8'hd5;
        gmii_rx_dv = 1'b1;
      end
      ST_BODY: begin
        tx_tready = 1'b1;
        gmii_rxd = tx_tdata;
        gmii_rx_dv = 1'b1;
      end
      ST_PADDING: begin
        gmii_rxd = 8'h00;
        gmii_rx_dv = 1'b1;
      end
      ST_FCS: begin
        gmii_rx_dv = 1'b1;
        case (fcs_index)
          2'd0: gmii_rxd = fcs_latched[7:0];
          2'd1: gmii_rxd = fcs_latched[15:8];
          2'd2: gmii_rxd = fcs_latched[23:16];
          default: gmii_rxd = fcs_latched[31:24];
        endcase
      end
      default: begin
        // IDLE, IFG and reset-visible outputs remain idle.
      end
    endcase
  end

  always_ff @(posedge clk or negedge aresetn) begin
    if (!aresetn) begin
      state <= ST_IDLE;
      preamble_index <= '0;
      body_length <= '0;
      padding_remaining <= '0;
      crc_state <= CRC_INITIAL;
      fcs_latched <= '0;
      fcs_index <= '0;
      ifg_index <= '0;
    end else begin
      case (state)
        ST_IDLE: begin
          preamble_index <= '0;
          body_length <= '0;
          padding_remaining <= '0;
          crc_state <= CRC_INITIAL;
          fcs_latched <= '0;
          fcs_index <= '0;
          ifg_index <= '0;
          if (tx_tvalid)
            state <= ST_PREAMBLE;
        end

        ST_PREAMBLE: begin
          if (preamble_index == 3'd6) begin
            preamble_index <= '0;
            state <= ST_SFD;
          end else begin
            preamble_index <= preamble_index + 1'b1;
          end
        end

        ST_SFD: begin
          state <= ST_BODY;
        end

        ST_BODY: begin
          if (tx_tvalid && tx_tready) begin
            body_length <= body_length + 1'b1;
            crc_state <= body_crc_next;
            if (tx_tlast) begin
              if (body_length + 1'b1 < MIN_BODY_BYTES) begin
                padding_remaining <= MIN_BODY_BYTES - (body_length + 1'b1);
                state <= ST_PADDING;
              end else begin
                fcs_latched <= ~body_crc_next;
                fcs_index <= '0;
                state <= ST_FCS;
              end
            end
          end
        end

        ST_PADDING: begin
          crc_state <= padding_crc_next;
          if (padding_remaining == 1) begin
            padding_remaining <= '0;
            fcs_latched <= ~padding_crc_next;
            fcs_index <= '0;
            state <= ST_FCS;
          end else begin
            padding_remaining <= padding_remaining - 1'b1;
          end
        end

        ST_FCS: begin
          if (fcs_index == 2'd3) begin
            fcs_index <= '0;
            ifg_index <= '0;
            state <= ST_IFG;
          end else begin
            fcs_index <= fcs_index + 1'b1;
          end
        end

        ST_IFG: begin
          if (ifg_index == IFG_CYCLES-1) begin
            ifg_index <= '0;
            body_length <= '0;
            crc_state <= CRC_INITIAL;
            if (tx_tvalid) begin
              preamble_index <= '0;
              state <= ST_PREAMBLE;
            end else begin
              state <= ST_IDLE;
            end
          end else begin
            ifg_index <= ifg_index + 1'b1;
          end
        end

        default: state <= ST_IDLE;
      endcase
    end
  end
endmodule
