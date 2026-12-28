`timescale 1ns/1ps
module p4fab_pause_config_csr #(
  parameter [31:0] GENERATION_ID = 32'h06c4_b201,
  parameter integer APPLY_TIMEOUT = 1024
) (
  input wire s_axi_aclk, input wire s_axi_aresetn,
  input wire linux_ready, input wire total_idle, input wire pause_fault,
  output wire config_idle,
  output wire [5:0] active_xoff, output wire [5:0] active_xon,
  output reg [31:0] active_refresh,
  input wire rx_clk, input wire rx_resetn,
  output wire [5:0] rx_active_xoff, output wire [5:0] rx_active_xon,
  input wire [11:0] s_axi_awaddr, input wire s_axi_awvalid, output reg s_axi_awready,
  input wire [31:0] s_axi_wdata, input wire [3:0] s_axi_wstrb, input wire s_axi_wvalid, output reg s_axi_wready,
  output reg [1:0] s_axi_bresp, output reg s_axi_bvalid, input wire s_axi_bready,
  input wire [11:0] s_axi_araddr, input wire s_axi_arvalid, output reg s_axi_arready,
  output reg [31:0] s_axi_rdata, output reg [1:0] s_axi_rresp, output reg s_axi_rvalid, input wire s_axi_rready
);
  localparam [1:0] OKAY=2'b00, SLVERR=2'b10;
  localparam [7:0] E_READY=1,E_IDLE=2,E_THRESH=3,E_REFRESH=4,E_BUSY=5,E_FORMAT=6,E_CDC=7,E_FAULT=8;
  reg [5:0] shadow_xoff,shadow_xon,committed_xoff,committed_xon;
  reg [31:0] shadow_refresh;
  reg active_valid,error_latched,apply_busy,dirty,rx_ack_seen;
  reg [7:0] last_error;
  reg [31:0] apply_count;
  reg [31:0] apply_timer;
  reg aw_hold,w_hold;
  reg [11:0] awaddr_hold;
  reg [31:0] wdata_hold;
  reg [3:0] wstrb_hold;
  reg cdc_send;
  wire cdc_busy,cdc_done;
  wire [11:0] rx_bundle;
  wire rx_update;
  wire shadow_valid = shadow_xon < shadow_xoff && shadow_xoff < 32 && shadow_refresh != 0;
  assign config_idle = !apply_busy;
  assign active_xoff=committed_xoff;
  assign active_xon=committed_xon;
  assign rx_active_xoff=rx_bundle[11:6];
  assign rx_active_xon=rx_bundle[5:0];

  p4fab_pause_config_cdc #(.WIDTH(12),.RESET_VALUE({6'd8,6'd4})) cdc (
    .src_clk(s_axi_aclk),.src_resetn(s_axi_aresetn),.src_bundle({shadow_xoff,shadow_xon}),
    .src_send(cdc_send),.src_busy(cdc_busy),.src_done(cdc_done),
    .dst_clk(rx_clk),.dst_resetn(rx_resetn),.dst_bundle(rx_bundle),.dst_update(rx_update));

  task set_error(input [7:0] code); begin error_latched<=1'b1;last_error<=code; end endtask
  task finish_write(input [1:0] resp); begin s_axi_bresp<=resp;s_axi_bvalid<=1'b1;aw_hold<=0;w_hold<=0; end endtask

  always @(posedge s_axi_aclk) begin
    if (!s_axi_aresetn) begin
      shadow_xoff<=8;shadow_xon<=4;shadow_refresh<=1638;
      committed_xoff<=8;committed_xon<=4;active_refresh<=1638;
      active_valid<=1;error_latched<=0;apply_busy<=0;dirty<=0;rx_ack_seen<=0;last_error<=0;apply_count<=0;apply_timer<=0;
      aw_hold<=0;w_hold<=0;s_axi_awready<=0;s_axi_wready<=0;s_axi_bvalid<=0;s_axi_bresp<=OKAY;
      s_axi_arready<=0;s_axi_rvalid<=0;s_axi_rdata<=0;s_axi_rresp<=OKAY;cdc_send<=0;
    end else begin
      s_axi_awready<=0;s_axi_wready<=0;s_axi_arready<=0;cdc_send<=0;
      if (s_axi_bvalid && s_axi_bready) s_axi_bvalid<=0;
      if (s_axi_rvalid && s_axi_rready) s_axi_rvalid<=0;
      if (!aw_hold && !s_axi_bvalid && s_axi_awvalid) begin aw_hold<=1;s_axi_awready<=1;awaddr_hold<=s_axi_awaddr; end
      if (!w_hold && !s_axi_bvalid && s_axi_wvalid) begin w_hold<=1;s_axi_wready<=1;wdata_hold<=s_axi_wdata;wstrb_hold<=s_axi_wstrb; end

      if (aw_hold && w_hold && !s_axi_bvalid) begin
        if (linux_ready) begin set_error(E_READY);finish_write(SLVERR); end
        else if (!total_idle || apply_busy) begin set_error(apply_busy?E_BUSY:E_IDLE);finish_write(SLVERR); end
        else if (wstrb_hold != 4'hf) begin set_error(E_FORMAT);finish_write(SLVERR); end
        else case (awaddr_hold[7:0])
          8'h00: if (wdata_hold[31:6]!=0 || wdata_hold[5:0]>=32) begin set_error(E_THRESH);finish_write(SLVERR); end
                   else begin shadow_xoff<=wdata_hold[5:0];dirty<=1;finish_write(OKAY);end
          8'h04: if (wdata_hold[31:6]!=0 || wdata_hold[5:0]>=32) begin set_error(E_THRESH);finish_write(SLVERR); end
                   else begin shadow_xon<=wdata_hold[5:0];dirty<=1;finish_write(OKAY);end
          8'h08: begin shadow_refresh<=wdata_hold;dirty<=1;finish_write(OKAY);end
          8'h10: if (wdata_hold == 2) begin error_latched<=0;last_error<=0;finish_write(OKAY);end
                   else if (wdata_hold != 1) begin set_error(E_FORMAT);finish_write(SLVERR);end
                   else if (pause_fault) begin set_error(E_FAULT);finish_write(SLVERR);end
                   else if (!shadow_valid) begin set_error(shadow_refresh==0?E_REFRESH:E_THRESH);finish_write(SLVERR);end
                   else if (error_latched || cdc_busy) begin set_error(E_BUSY);finish_write(SLVERR);end
                   else begin apply_busy<=1;apply_timer<=0;rx_ack_seen<=0;cdc_send<=1;finish_write(OKAY);end
          default: begin set_error(E_FORMAT);finish_write(SLVERR);end
        endcase
      end

      if (apply_busy) begin
        if (cdc_done) begin
          committed_xoff<=shadow_xoff;committed_xon<=shadow_xon;active_refresh<=shadow_refresh;
          active_valid<=1;apply_busy<=0;dirty<=0;rx_ack_seen<=1;apply_count<=apply_count+1;apply_timer<=0;
        end else if (apply_timer == APPLY_TIMEOUT-1) begin apply_busy<=0;set_error(E_CDC);apply_timer<=0; end
        else apply_timer<=apply_timer+1;
      end

      if (!s_axi_rvalid && s_axi_arvalid) begin
        s_axi_arready<=1;s_axi_rvalid<=1;s_axi_rresp<=OKAY;
        case (s_axi_araddr[7:0])
          8'h00:s_axi_rdata<={26'd0,shadow_xoff}; 8'h04:s_axi_rdata<={26'd0,shadow_xon};
          8'h08:s_axi_rdata<=shadow_refresh;
          8'h0c:s_axi_rdata<={16'h0001,last_error,rx_ack_seen,total_idle,!linux_ready,dirty,apply_busy,error_latched,active_valid,shadow_valid};
          8'h14:s_axi_rdata<={26'd0,committed_xoff}; 8'h18:s_axi_rdata<={26'd0,committed_xon};
          8'h1c:s_axi_rdata<=active_refresh; 8'h20:s_axi_rdata<=GENERATION_ID; 8'h24:s_axi_rdata<=apply_count;
          default:begin s_axi_rdata<=0;s_axi_rresp<=SLVERR;end
        endcase
      end
    end
  end
endmodule
