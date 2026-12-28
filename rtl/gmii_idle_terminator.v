module gmii_idle_terminator (
    (* X_INTERFACE_INFO = "xilinx.com:signal:clock:1.0 stable_125m CLK",
       X_INTERFACE_PARAMETER = "FREQ_HZ 125000000" *)
    input  wire       stable_125m,
    input  wire       async_resetn,
    (* X_INTERFACE_INFO = "xilinx.com:signal:clock:1.0 gmii_rx_clk CLK",
       X_INTERFACE_PARAMETER = "FREQ_HZ 125000000" *)
    output wire       gmii_rx_clk,
    (* X_INTERFACE_INFO = "xilinx.com:signal:clock:1.0 gmii_tx_clk CLK",
       X_INTERFACE_PARAMETER = "FREQ_HZ 125000000" *)
    output wire       gmii_tx_clk,
    output wire [7:0] gmii_rxd,
    output wire       gmii_rx_dv,
    output wire       gmii_rx_er,
    output wire       gmii_crs,
    output wire       gmii_col,
    input  wire [7:0] gmii_txd,
    input  wire       gmii_tx_en,
    input  wire       gmii_tx_er
);
    // GEM2 requires both PHY-side GMII clocks as PL-to-PS inputs.  Keep the
    // two interface clocks as distinct nets even though 04d-1 intentionally
    // sources both from the same stable 125 MHz clock.
    assign gmii_rx_clk = stable_125m;
    assign gmii_tx_clk = stable_125m;

    // Separate reset synchronizers establish the reset contract for the
    // future RX and TX framing domains.  04d-1 contains no packet state; the
    // synchronized values are retained so synthesis cannot erase the reset
    // topology that later stages will extend.
    (* ASYNC_REG = "TRUE", DONT_TOUCH = "TRUE" *) reg [1:0] rx_reset_sync = 2'b00;
    (* ASYNC_REG = "TRUE", DONT_TOUCH = "TRUE" *) reg [1:0] tx_reset_sync = 2'b00;
    always @(posedge stable_125m or negedge async_resetn) begin
        if (!async_resetn) begin
            rx_reset_sync <= 2'b00;
            tx_reset_sync <= 2'b00;
        end else begin
            rx_reset_sync <= {rx_reset_sync[0], 1'b1};
            tx_reset_sync <= {tx_reset_sync[0], 1'b1};
        end
    end

    assign gmii_rxd   = 8'h00;
    assign gmii_rx_dv = 1'b0;
    assign gmii_rx_er = 1'b0;
    assign gmii_crs   = 1'b0;
    assign gmii_col   = 1'b0;

    (* keep = "true" *) wire rx_domain_resetn = rx_reset_sync[1];
    (* keep = "true" *) wire tx_domain_resetn = tx_reset_sync[1];
    wire unused_tx = ^{gmii_txd, gmii_tx_en, gmii_tx_er,
                       rx_domain_resetn, tx_domain_resetn};
endmodule
