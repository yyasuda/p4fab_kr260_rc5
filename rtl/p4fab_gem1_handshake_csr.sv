`timescale 1ns/1ps

module p4fab_gem1_handshake_csr (
    input  wire        s_axi_aclk,
    input  wire        s_axi_aresetn,
    input  wire [11:0] s_axi_awaddr,
    input  wire        s_axi_awvalid,
    output wire        s_axi_awready,
    input  wire [31:0] s_axi_wdata,
    input  wire [3:0]  s_axi_wstrb,
    input  wire        s_axi_wvalid,
    output wire        s_axi_wready,
    output reg  [1:0]  s_axi_bresp,
    output reg         s_axi_bvalid,
    input  wire        s_axi_bready,
    input  wire [11:0] s_axi_araddr,
    input  wire        s_axi_arvalid,
    output wire        s_axi_arready,
    output reg  [31:0] s_axi_rdata,
    output reg  [1:0]  s_axi_rresp,
    output reg         s_axi_rvalid,
    input  wire        s_axi_rready,

    input  wire        ctrl_idle_async,
    input  wire        ctrl_alive_async,
    output reg         linux_ready,
    output wire [6:0]  diag_idle
);

    localparam [1:0] AXI_OKAY   = 2'b00;
    localparam [1:0] AXI_SLVERR = 2'b10;

    (* ASYNC_REG = "TRUE" *) reg ctrl_idle_meta;
    (* ASYNC_REG = "TRUE" *) reg ctrl_idle_sync;
    (* ASYNC_REG = "TRUE" *) reg ctrl_alive_meta;
    (* ASYNC_REG = "TRUE" *) reg ctrl_alive_sync;

    reg [11:0] awaddr_hold;
    reg [31:0] wdata_hold;
    reg [3:0]  wstrb_hold;
    reg        aw_hold_valid;
    reg        w_hold_valid;
    reg        quiesce_wait;
    reg        quiesce_low_seen;
    wire       ctrl_idle_visible = ctrl_idle_sync && !quiesce_wait;

    // Diagnostic-only observation.  No term feeds functional logic.
    assign diag_idle = {ctrl_idle_async, ctrl_idle_meta, ctrl_idle_sync,
                        quiesce_wait, quiesce_low_seen,
                        ctrl_idle_visible, linux_ready};

    assign s_axi_awready = !aw_hold_valid && !s_axi_bvalid;
    assign s_axi_wready  = !w_hold_valid && !s_axi_bvalid;
    assign s_axi_arready = !s_axi_rvalid;

    always @(posedge s_axi_aclk) begin
        if (!s_axi_aresetn) begin
            ctrl_idle_meta  <= 1'b1;
            ctrl_idle_sync  <= 1'b1;
            ctrl_alive_meta <= 1'b0;
            ctrl_alive_sync <= 1'b0;
        end else begin
            ctrl_idle_meta  <= ctrl_idle_async;
            ctrl_idle_sync  <= ctrl_idle_meta;
            ctrl_alive_meta <= ctrl_alive_async;
            ctrl_alive_sync <= ctrl_alive_meta;
        end
    end

    always @(posedge s_axi_aclk) begin
        if (!s_axi_aresetn) begin
            linux_ready  <= 1'b0;
            awaddr_hold  <= 12'd0;
            wdata_hold   <= 32'd0;
            wstrb_hold   <= 4'd0;
            aw_hold_valid <= 1'b0;
            w_hold_valid  <= 1'b0;
            quiesce_wait  <= 1'b0;
            quiesce_low_seen <= 1'b0;
            s_axi_bresp  <= AXI_OKAY;
            s_axi_bvalid <= 1'b0;
            s_axi_rdata  <= 32'd0;
            s_axi_rresp  <= AXI_OKAY;
            s_axi_rvalid <= 1'b0;
        end else begin
            // A READY 1->0 write starts a fresh quiesce handshake.  Mask the
            // previously-high IDLE value until the datapath has explicitly
            // driven IDLE low and then high again.  This prevents Linux from
            // accepting a stale RUN-state IDLE before READY crosses the CDC.
            if (quiesce_wait) begin
                if (!ctrl_idle_sync)
                    quiesce_low_seen <= 1'b1;
                if (quiesce_low_seen && ctrl_idle_sync) begin
                    quiesce_wait <= 1'b0;
                    quiesce_low_seen <= 1'b0;
                end
            end
            if (s_axi_awready && s_axi_awvalid) begin
                awaddr_hold  <= s_axi_awaddr;
                aw_hold_valid <= 1'b1;
            end
            if (s_axi_wready && s_axi_wvalid) begin
                wdata_hold  <= s_axi_wdata;
                wstrb_hold  <= s_axi_wstrb;
                w_hold_valid <= 1'b1;
            end

            if (aw_hold_valid && w_hold_valid && !s_axi_bvalid) begin
                if (awaddr_hold[11:2] == 10'd0) begin
                    if (wstrb_hold[0]) begin
                        if (linux_ready && !wdata_hold[0]) begin
                            quiesce_wait <= 1'b1;
                            quiesce_low_seen <= 1'b0;
                        end
                        linux_ready <= wdata_hold[0];
                    end
                    s_axi_bresp <= AXI_OKAY;
                end else begin
                    s_axi_bresp <= AXI_SLVERR;
                end
                s_axi_bvalid  <= 1'b1;
                aw_hold_valid <= 1'b0;
                w_hold_valid  <= 1'b0;
            end
            if (s_axi_bvalid && s_axi_bready)
                s_axi_bvalid <= 1'b0;

            if (s_axi_arready && s_axi_arvalid) begin
                if (s_axi_araddr[11:2] == 10'd0) begin
                    s_axi_rdata <= {29'd0, ctrl_alive_sync,
                                    ctrl_idle_visible, linux_ready};
                    s_axi_rresp <= AXI_OKAY;
                end else begin
                    s_axi_rdata <= 32'd0;
                    s_axi_rresp <= AXI_SLVERR;
                end
                s_axi_rvalid <= 1'b1;
            end
            if (s_axi_rvalid && s_axi_rready)
                s_axi_rvalid <= 1'b0;
        end
    end

endmodule
