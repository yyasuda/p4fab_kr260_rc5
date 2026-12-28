module p4fab_gray_time_cdc #(
  parameter int WIDTH = 64
) (
  input  logic             dst_clk,
  input  logic             dst_aresetn,
  input  logic [WIDTH-1:0] src_time_gray,
  output logic [WIDTH-1:0] dst_time_binary
);
  (* ASYNC_REG = "TRUE" *) logic [WIDTH-1:0] gray_sync_ff1;
  (* ASYNC_REG = "TRUE" *) logic [WIDTH-1:0] gray_sync_ff2;

  initial begin
    if (WIDTH < 2)
      $error("WIDTH must be at least 2");
  end

  always_ff @(posedge dst_clk or negedge dst_aresetn) begin
    if (!dst_aresetn) begin
      gray_sync_ff1 <= '0;
      gray_sync_ff2 <= '0;
    end else begin
      gray_sync_ff1 <= src_time_gray;
      gray_sync_ff2 <= gray_sync_ff1;
    end
  end

  always @* begin
    dst_time_binary[WIDTH-1] = gray_sync_ff2[WIDTH-1];
    for (int bit_index = WIDTH-2; bit_index >= 0; bit_index--)
      dst_time_binary[bit_index] =
        dst_time_binary[bit_index+1] ^ gray_sync_ff2[bit_index];
  end
endmodule
