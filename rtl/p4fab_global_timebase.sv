module p4fab_global_timebase #(
  parameter int WIDTH = 64
) (
  input  logic             clk,
  input  logic             aresetn,
  output logic [WIDTH-1:0] time_binary,
  output logic [WIDTH-1:0] time_gray
);
  initial begin
    if (WIDTH < 2)
      $error("WIDTH must be at least 2");
  end

  always_ff @(posedge clk or negedge aresetn) begin
    if (!aresetn)
      time_binary <= '0;
    else
      time_binary <= time_binary + 1'b1;
  end

  assign time_gray = time_binary ^ (time_binary >> 1);
endmodule
