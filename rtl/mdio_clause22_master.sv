`timescale 1ns/1ps

module mdio_clause22_master #(
  // MDC toggles once every CLK_DIV system-clock cycles.
  // f_mdc = f_clk / (2 * CLK_DIV)
  parameter integer CLK_DIV = 32
) (
  input  wire        clk,
  input  wire        reset,

  input  wire        start,
  input  wire        read_not_write,
  input  wire [4:0]  phy_addr,
  input  wire [4:0]  reg_addr,
  input  wire [15:0] write_data,

  output reg  [15:0] read_data,
  output reg         busy,
  output reg         done,
  output reg         error,

  output reg         mdc,
  input  wire        mdio_i,
  output reg         mdio_o,
  output reg         mdio_oe
);

  localparam integer DIV_W = (CLK_DIV <= 1) ? 1 : $clog2(CLK_DIV);

  reg [DIV_W-1:0] div_count;
  reg [6:0]       bit_index;
  reg [63:0]      tx_frame;
  reg [15:0]      read_shift;
  reg             transaction_is_read;
  reg             read_ta_error;

  initial begin
    if (CLK_DIV < 1)
      $error("CLK_DIV must be at least 1");
  end

  function automatic tx_oe_for_bit;
    input is_read;
    input [6:0] index;
    begin
      // A Clause-22 read releases MDIO for TA[1:0] and DATA[15:0].
      tx_oe_for_bit = !(is_read && (index <= 7'd17));
    end
  endfunction

  always @(posedge clk) begin
    if (reset) begin
      read_data           <= 16'h0000;
      busy                <= 1'b0;
      done                <= 1'b0;
      error               <= 1'b0;
      mdc                 <= 1'b0;
      mdio_o              <= 1'b1;
      mdio_oe             <= 1'b0;
      div_count           <= {DIV_W{1'b0}};
      bit_index           <= 7'd0;
      tx_frame            <= 64'h0;
      read_shift          <= 16'h0000;
      transaction_is_read <= 1'b0;
      read_ta_error       <= 1'b0;
    end else begin
      done  <= 1'b0;
      error <= 1'b0;

      if (!busy) begin
        mdc       <= 1'b0;
        mdio_o    <= 1'b1;
        mdio_oe   <= 1'b0;
        div_count <= {DIV_W{1'b0}};

        if (start) begin
          // PRE[31:0], ST=01, OP=(read=10/write=01), PHYAD, REGAD,
          // TA placeholder, DATA. Read TA/DATA are released, so their
          // placeholder values never reach the pin.
          tx_frame <= {
            32'hffff_ffff,
            2'b01,
            read_not_write ? 2'b10 : 2'b01,
            phy_addr,
            reg_addr,
            2'b10,
            write_data
          };
          transaction_is_read <= read_not_write;
          read_shift          <= 16'h0000;
          read_ta_error       <= 1'b0;
          bit_index           <= 7'd63;
          mdio_o              <= 1'b1; // first preamble bit
          mdio_oe             <= 1'b1;
          busy                <= 1'b1;
        end
      end else if (div_count == CLK_DIV - 1) begin
        div_count <= {DIV_W{1'b0}};

        if (!mdc) begin
          // Rising MDC: PHY samples writes; master samples read TA/data.
          mdc <= 1'b1;
          if (transaction_is_read && bit_index == 7'd16) begin
            if (mdio_i !== 1'b0)
              read_ta_error <= 1'b1;
          end else if (transaction_is_read && bit_index <= 7'd15) begin
            read_shift[bit_index] <= mdio_i;
          end
        end else begin
          // Falling MDC: advance and prepare the next bit.
          mdc <= 1'b0;
          if (bit_index == 0) begin
            busy    <= 1'b0;
            done    <= 1'b1;
            mdio_oe <= 1'b0;
            mdio_o  <= 1'b1;
            if (transaction_is_read) begin
              error <= read_ta_error;
              if (!read_ta_error)
                read_data <= read_shift;
            end
          end else begin
            bit_index <= bit_index - 1'b1;
            mdio_o    <= tx_frame[bit_index - 1'b1];
            mdio_oe   <= tx_oe_for_bit(transaction_is_read,
                                         bit_index - 1'b1);
          end
        end
      end else begin
        div_count <= div_count + 1'b1;
      end
    end
  end

endmodule
