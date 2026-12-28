module p4fab_level_sync(input wire clk,input wire aresetn,input wire async_in,output wire sync_out,output wire diag_meta);
 (* ASYNC_REG="TRUE" *) reg m,s;
 always @(posedge clk or negedge aresetn) if(!aresetn) begin m<=0;s<=0;end else begin m<=async_in;s<=m;end
 assign sync_out=s;
 assign diag_meta=m;
endmodule
