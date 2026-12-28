`timescale 1ns/1ps

// GEM1 PAUSE policy, NCR command engine, and pause_frames_txed observer.
// Linux owns TX pause quantum and all persistent GEM configuration while
// READY=0.  This block owns only NCR.TPF/TZQ while armed.
module p4fab_gem1_pause_sequencer #(
    parameter integer ADDR_WIDTH = 40,
    parameter integer AXI_TIMEOUT_CYCLES = 256,
    parameter integer COMPLETION_TIMEOUT_CYCLES = 2048,
    parameter integer POLL_INTERVAL_CYCLES = 4,
    parameter [ADDR_WIDTH-1:0] GEM1_NCR_ADDR = 40'h00_ff0c_0000,
    parameter [ADDR_WIDTH-1:0] GEM1_PAUSE_TX_COUNT_ADDR = 40'h00_ff0c_0114
) (
    input  wire                  clk,
    input  wire                  resetn,
    input  wire                  linux_ready_async,
    input  wire                  desired_congested_async,
    input  wire                  datapath_quiescent_async,
    input  wire [31:0]           refresh_cycles_active,

    output wire                  ctrl_idle,
    output wire                  ctrl_alive,
    output wire                  desired_congested_sync,
    output wire                  datapath_quiescent_sync,
    output wire                  policy_armed,
    output reg                   fault_latched,
    output reg                   confirmed_valid,
    output reg                   confirmed_congested,
    output reg  [4:0]            state_debug,
    output reg  [31:0]           xoff_issue_count,
    output reg  [31:0]           xon_issue_count,
    output reg  [31:0]           refresh_issue_count,
    output reg  [31:0]           tx_confirm_count,
    output reg  [31:0]           desired_overwrite_count,
    output reg  [31:0]           baseline_nonzero_count,
    output reg  [31:0]           axi_error_count,
    output reg  [31:0]           axi_timeout_count,
    output reg  [31:0]           completion_timeout_count,
    output reg  [31:0]           unexpected_count_value_count,

    output wire [ADDR_WIDTH-1:0] m_axi_araddr,
    output wire                  m_axi_arvalid,
    input  wire                  m_axi_arready,
    input  wire [31:0]           m_axi_rdata,
    input  wire [1:0]            m_axi_rresp,
    input  wire                  m_axi_rvalid,
    output wire                  m_axi_rready,
    output wire [ADDR_WIDTH-1:0] m_axi_awaddr,
    output wire                  m_axi_awvalid,
    input  wire                  m_axi_awready,
    output wire [31:0]           m_axi_wdata,
    output wire [3:0]            m_axi_wstrb,
    output wire                  m_axi_wvalid,
    input  wire                  m_axi_wready,
    input  wire [1:0]            m_axi_bresp,
    input  wire                  m_axi_bvalid,
    output wire                  m_axi_bready
);
    localparam [4:0] ST_WAIT_ARM = 5'd0;
    localparam [4:0] ST_IDLE = 5'd1;
    localparam [4:0] ST_BASE_AR = 5'd2;
    localparam [4:0] ST_BASE_R = 5'd3;
    localparam [4:0] ST_NCR_AR = 5'd4;
    localparam [4:0] ST_NCR_R = 5'd5;
    localparam [4:0] ST_AW_W = 5'd6;
    localparam [4:0] ST_B = 5'd7;
    localparam [4:0] ST_COUNT_AR = 5'd8;
    localparam [4:0] ST_COUNT_R = 5'd9;
    localparam [4:0] ST_POLL_WAIT = 5'd10;
    localparam [4:0] ST_DRAIN_R = 5'd11;
    localparam [4:0] ST_DRAIN_AW_W = 5'd12;
    localparam [4:0] ST_DRAIN_B = 5'd13;
    localparam [4:0] ST_FAULT = 5'd14;

    localparam [1:0] AXI_OKAY = 2'b00;
    localparam [31:0] NCR_TPF = 32'h0000_0800;
    localparam [31:0] NCR_TZQ = 32'h0000_1000;
    localparam [31:0] NCR_COMMAND_MASK = 32'h0000_9f60;

    (* ASYNC_REG = "TRUE" *) reg ready_meta, ready_sync;
    (* ASYNC_REG = "TRUE" *) reg desired_meta, desired_sync;
    (* ASYNC_REG = "TRUE" *) reg datapath_meta, datapath_sync;
    reg ready_sync_d;
    reg desired_sync_d;
    reg low_seen_after_reset;
    reg armed;
    reg [4:0] state;
    reg active_xon;
    reg active_refresh;
    reg [31:0] write_data;
    reg aw_done, w_done;
    integer axi_timer;
    integer completion_timer;
    integer poll_timer;
    reg [31:0] refresh_timer;

    wire engine_quiet = (state == ST_WAIT_ARM) || (state == ST_IDLE) ||
                        (state == ST_FAULT);
    assign ctrl_alive = resetn;
    assign desired_congested_sync = desired_sync;
    assign datapath_quiescent_sync = datapath_sync;
    assign policy_armed = armed && ready_sync && !fault_latched;
    assign ctrl_idle = (!resetn) || (engine_quiet && datapath_sync);

    wire read_ncr = (state == ST_NCR_AR) || (state == ST_NCR_R);
    assign m_axi_araddr = read_ncr ? GEM1_NCR_ADDR : GEM1_PAUSE_TX_COUNT_ADDR;
    assign m_axi_arvalid = resetn && ((state == ST_BASE_AR) ||
                           (state == ST_NCR_AR) || (state == ST_COUNT_AR));
    assign m_axi_rready = resetn && ((state == ST_BASE_R) ||
                          (state == ST_NCR_R) || (state == ST_COUNT_R) ||
                          (state == ST_DRAIN_R));
    assign m_axi_awaddr = GEM1_NCR_ADDR;
    assign m_axi_awvalid = resetn && ((state == ST_AW_W) ||
                           (state == ST_DRAIN_AW_W)) && !aw_done;
    assign m_axi_wdata = write_data;
    assign m_axi_wstrb = 4'hf;
    assign m_axi_wvalid = resetn && ((state == ST_AW_W) ||
                          (state == ST_DRAIN_AW_W)) && !w_done;
    assign m_axi_bready = resetn && ((state == ST_B) || (state == ST_DRAIN_B));

    always @(posedge clk) begin
        if (!resetn) begin
            ready_meta <= 1'b0;
            ready_sync <= 1'b0;
            desired_meta <= 1'b0;
            desired_sync <= 1'b0;
            datapath_meta <= 1'b0;
            datapath_sync <= 1'b0;
        end else begin
            ready_meta <= linux_ready_async;
            ready_sync <= ready_meta;
            desired_meta <= desired_congested_async;
            desired_sync <= desired_meta;
            datapath_meta <= datapath_quiescent_async;
            datapath_sync <= datapath_meta;
        end
    end

    task automatic enter_fault;
        begin
            fault_latched <= 1'b1;
            confirmed_valid <= 1'b0;
            state <= ST_FAULT;
        end
    endtask

    always @(posedge clk) begin
        if (!resetn) begin
            ready_sync_d <= 1'b0;
            desired_sync_d <= 1'b0;
            low_seen_after_reset <= 1'b0;
            armed <= 1'b0;
            state <= ST_WAIT_ARM;
            active_xon <= 1'b0;
            active_refresh <= 1'b0;
            write_data <= 32'd0;
            aw_done <= 1'b0;
            w_done <= 1'b0;
            axi_timer <= 0;
            completion_timer <= 0;
            poll_timer <= 0;
            refresh_timer <= 0;
            fault_latched <= 1'b0;
            confirmed_valid <= 1'b0;
            confirmed_congested <= 1'b0;
            state_debug <= ST_WAIT_ARM;
            xoff_issue_count <= 0;
            xon_issue_count <= 0;
            refresh_issue_count <= 0;
            tx_confirm_count <= 0;
            desired_overwrite_count <= 0;
            baseline_nonzero_count <= 0;
            axi_error_count <= 0;
            axi_timeout_count <= 0;
            completion_timeout_count <= 0;
            unexpected_count_value_count <= 0;
        end else begin
            ready_sync_d <= ready_sync;
            desired_sync_d <= desired_sync;
            state_debug <= state;

            if (desired_sync != desired_sync_d && !engine_quiet)
                desired_overwrite_count <= desired_overwrite_count + 1'b1;

            if (!ready_sync) begin
                low_seen_after_reset <= 1'b1;
                armed <= 1'b0;
                confirmed_valid <= 1'b0;
                refresh_timer <= 0;
            end else if (!ready_sync_d && low_seen_after_reset &&
                         (state == ST_WAIT_ARM || state == ST_IDLE)) begin
                armed <= 1'b1;
                confirmed_valid <= 1'b0;
                state <= ST_IDLE;
            end

            // A READY drop cannot cancel an accepted AXI transfer.  States with
            // no accepted channel may stop immediately; response states drain.
            if (!ready_sync && (state == ST_IDLE || state == ST_POLL_WAIT ||
                                state == ST_BASE_AR || state == ST_NCR_AR ||
                                state == ST_COUNT_AR)) begin
                state <= ST_WAIT_ARM;
                axi_timer <= 0;
                completion_timer <= 0;
            end else begin
                case (state)
                    ST_WAIT_ARM: begin
                        axi_timer <= 0;
                        completion_timer <= 0;
                        poll_timer <= 0;
                        aw_done <= 1'b0;
                        w_done <= 1'b0;
                    end
                    ST_IDLE: begin
                        axi_timer <= 0;
                        completion_timer <= 0;
                        poll_timer <= 0;
                        aw_done <= 1'b0;
                        w_done <= 1'b0;
                        if (policy_armed) begin
                            if (!confirmed_valid ||
                                (confirmed_congested != desired_sync)) begin
                                active_xon <= !desired_sync;
                                active_refresh <= 1'b0;
                                state <= ST_BASE_AR;
                                refresh_timer <= 0;
                            end else if (confirmed_congested && desired_sync &&
                                         refresh_cycles_active != 0 &&
                                         refresh_timer >= refresh_cycles_active-1) begin
                                active_xon <= 1'b0;
                                active_refresh <= 1'b1;
                                state <= ST_BASE_AR;
                                refresh_timer <= 0;
                            end else if (confirmed_congested && desired_sync) begin
                                if (refresh_timer != 32'hffff_ffff)
                                    refresh_timer <= refresh_timer + 1'b1;
                            end else begin
                                refresh_timer <= 0;
                            end
                        end
                    end
                    ST_BASE_AR, ST_NCR_AR, ST_COUNT_AR: begin
                        if (m_axi_arvalid && m_axi_arready) begin
                            axi_timer <= 0;
                            if (state == ST_BASE_AR) state <= ST_BASE_R;
                            else if (state == ST_NCR_AR) state <= ST_NCR_R;
                            else state <= ST_COUNT_R;
                        end else if (axi_timer == AXI_TIMEOUT_CYCLES-1) begin
                            axi_timeout_count <= axi_timeout_count + 1'b1;
                            enter_fault();
                        end else begin
                            axi_timer <= axi_timer + 1;
                        end
                    end
                    ST_BASE_R, ST_NCR_R, ST_COUNT_R: begin
                        if (m_axi_rvalid && m_axi_rready) begin
                            axi_timer <= 0;
                            if (m_axi_rresp != AXI_OKAY) begin
                                axi_error_count <= axi_error_count + 1'b1;
                                enter_fault();
                            end else if (!ready_sync) begin
                                confirmed_valid <= 1'b0;
                                state <= ST_WAIT_ARM;
                            end else if (state == ST_BASE_R) begin
                                if (m_axi_rdata != 0)
                                    baseline_nonzero_count <= baseline_nonzero_count + 1'b1;
                                // A refresh has not reached NCR yet.  If the
                                // current level cleared while its baseline was
                                // being read, converge with XON instead.
                                if (active_refresh && !desired_sync) begin
                                    active_refresh <= 1'b0;
                                    active_xon <= 1'b1;
                                end
                                state <= ST_NCR_AR;
                            end else if (state == ST_NCR_R) begin
                                write_data <= (m_axi_rdata & ~NCR_COMMAND_MASK) |
                                              ((active_xon ||
                                                (active_refresh && !desired_sync)) ?
                                               NCR_TZQ : NCR_TPF);
                                if (active_refresh && !desired_sync) begin
                                    active_refresh <= 1'b0;
                                    active_xon <= 1'b1;
                                end
                                aw_done <= 1'b0;
                                w_done <= 1'b0;
                                state <= ST_AW_W;
                            end else if (m_axi_rdata == 32'd1) begin
                                tx_confirm_count <= tx_confirm_count + 1'b1;
                                confirmed_valid <= 1'b1;
                                confirmed_congested <= !active_xon;
                                completion_timer <= 0;
                                refresh_timer <= 0;
                                state <= ST_IDLE;
                            end else if (m_axi_rdata != 0) begin
                                unexpected_count_value_count <=
                                    unexpected_count_value_count + 1'b1;
                                enter_fault();
                            end else if (completion_timer >=
                                         COMPLETION_TIMEOUT_CYCLES-1) begin
                                completion_timeout_count <=
                                    completion_timeout_count + 1'b1;
                                enter_fault();
                            end else begin
                                poll_timer <= 0;
                                state <= ST_POLL_WAIT;
                            end
                        end else if (axi_timer == AXI_TIMEOUT_CYCLES-1) begin
                            axi_timeout_count <= axi_timeout_count + 1'b1;
                            fault_latched <= 1'b1;
                            confirmed_valid <= 1'b0;
                            state <= ST_DRAIN_R;
                            axi_timer <= 0;
                        end else begin
                            axi_timer <= axi_timer + 1;
                        end
                    end
                    ST_AW_W: begin
                        if (!ready_sync && !aw_done && !w_done &&
                            !(m_axi_awvalid && m_axi_awready) &&
                            !(m_axi_wvalid && m_axi_wready)) begin
                            // Neither write channel was accepted: cancellation
                            // is still protocol-safe and no command was issued.
                            confirmed_valid <= 1'b0;
                            state <= ST_WAIT_ARM;
                            axi_timer <= 0;
                        end else begin
                        if (m_axi_awvalid && m_axi_awready) aw_done <= 1'b1;
                        if (m_axi_wvalid && m_axi_wready) w_done <= 1'b1;
                        if ((aw_done || (m_axi_awvalid && m_axi_awready)) &&
                            (w_done || (m_axi_wvalid && m_axi_wready))) begin
                            state <= ST_B;
                            axi_timer <= 0;
                        end else if (axi_timer == AXI_TIMEOUT_CYCLES-1) begin
                            axi_timeout_count <= axi_timeout_count + 1'b1;
                            fault_latched <= 1'b1;
                            confirmed_valid <= 1'b0;
                            if (!(aw_done || (m_axi_awvalid && m_axi_awready)) &&
                                !(w_done || (m_axi_wvalid && m_axi_wready)))
                                state <= ST_FAULT;
                            else
                                state <= ST_DRAIN_AW_W;
                            axi_timer <= 0;
                        end else begin
                            axi_timer <= axi_timer + 1;
                        end
                        end
                    end
                    ST_B: begin
                        if (m_axi_bvalid && m_axi_bready) begin
                            axi_timer <= 0;
                            if (m_axi_bresp != AXI_OKAY) begin
                                axi_error_count <= axi_error_count + 1'b1;
                                enter_fault();
                            end else if (!ready_sync) begin
                                confirmed_valid <= 1'b0;
                                state <= ST_WAIT_ARM;
                            end else begin
                                if (active_xon)
                                    xon_issue_count <= xon_issue_count + 1'b1;
                                else if (active_refresh)
                                    refresh_issue_count <= refresh_issue_count + 1'b1;
                                else
                                    xoff_issue_count <= xoff_issue_count + 1'b1;
                                completion_timer <= 0;
                                state <= ST_COUNT_AR;
                            end
                        end else if (axi_timer == AXI_TIMEOUT_CYCLES-1) begin
                            axi_timeout_count <= axi_timeout_count + 1'b1;
                            fault_latched <= 1'b1;
                            confirmed_valid <= 1'b0;
                            state <= ST_DRAIN_B;
                            axi_timer <= 0;
                        end else begin
                            axi_timer <= axi_timer + 1;
                        end
                    end
                    ST_POLL_WAIT: begin
                        completion_timer <= completion_timer + 1;
                        if (completion_timer >= COMPLETION_TIMEOUT_CYCLES-1) begin
                            completion_timeout_count <=
                                completion_timeout_count + 1'b1;
                            enter_fault();
                        end else if (poll_timer >= POLL_INTERVAL_CYCLES-1) begin
                            poll_timer <= 0;
                            state <= ST_COUNT_AR;
                        end else begin
                            poll_timer <= poll_timer + 1;
                        end
                    end
                    ST_DRAIN_R: begin
                        if (m_axi_rvalid && m_axi_rready)
                            state <= ST_FAULT;
                    end
                    ST_DRAIN_AW_W: begin
                        if (m_axi_awvalid && m_axi_awready) aw_done <= 1'b1;
                        if (m_axi_wvalid && m_axi_wready) w_done <= 1'b1;
                        if ((aw_done || (m_axi_awvalid && m_axi_awready)) &&
                            (w_done || (m_axi_wvalid && m_axi_wready)))
                            state <= ST_DRAIN_B;
                    end
                    ST_DRAIN_B: begin
                        if (m_axi_bvalid && m_axi_bready)
                            state <= ST_FAULT;
                    end
                    ST_FAULT: begin
                        // A PL reset is required to clear a protocol fault.
                        confirmed_valid <= 1'b0;
                    end
                    default: begin
                        fault_latched <= 1'b1;
                        confirmed_valid <= 1'b0;
                        state <= ST_FAULT;
                    end
                endcase
            end
        end
    end
endmodule
