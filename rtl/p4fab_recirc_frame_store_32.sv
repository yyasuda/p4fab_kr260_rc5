module p4fab_recirc_frame_store_32 #(
  parameter int MAX_FRAME_BYTES = 2048,
  parameter int NUM_BANKS = 3
) (
  input logic clk, input logic aresetn,
  input logic [31:0] s_tdata, input logic [3:0] s_tkeep,
  input logic s_tvalid, output logic s_tready, input logic s_tlast,
  input logic [16:0] s_meta, input logic [63:0] s_timestamp,
  output logic [16:0] m_meta, output logic [63:0] m_timestamp,
  output logic [15:0] m_packet_length,
  input logic mc_reserve, output logic mc_reserve_ready,
  output logic mc_reserved, input logic mc_commit, input logic mc_abort,
  output logic mc_capture_complete, output logic mc_capture_error,
  output logic [31:0] m_tdata, output logic [3:0] m_tkeep,
  output logic m_tvalid, input logic m_tready, output logic m_tlast
);
  localparam int WORDS = MAX_FRAME_BYTES/4;
  typedef enum logic [1:0] {FREE,CAPTURE,COMMITTED,DRAIN} st_t;
  st_t state[NUM_BANKS];
  (* ram_style = "block" *) logic [31:0] mem[0:NUM_BANKS*WORDS-1];
  logic [3:0] last_keep[NUM_BANKS];
  logic [16:0] bank_meta[NUM_BANKS];
  integer wr_bank, wr_word, rd_bank, rd_word;
  logic [1:0] reserved_bank;
  logic [10:0] frame_words;
  logic [10:0] frame_words_bank[NUM_BANKS];
  logic [15:0] frame_bytes;
  logic [15:0] frame_bytes_bank[NUM_BANKS];
  logic [63:0] bank_timestamp[NUM_BANKS];
  logic capture_done;
  logic [31:0] rd_data_reg;
  logic [3:0] rd_keep_reg;
  logic rd_valid_reg, rd_last_reg;
  assign mc_reserve_ready = (state[0]==FREE)||(state[1]==FREE)||(state[2]==FREE);
  assign s_tready = (mc_reserved && state[reserved_bank]==CAPTURE && !capture_done && !mc_capture_error && wr_word<WORDS);
  assign m_tvalid = rd_valid_reg;
  assign m_tdata = rd_data_reg;
  assign m_tkeep = rd_keep_reg;
  assign m_tlast = rd_last_reg;
  assign m_meta = bank_meta[rd_bank < 0 ? 0 : rd_bank];
  assign m_packet_length = (rd_bank >= 0 && state[rd_bank] == DRAIN) ?
                           frame_bytes_bank[rd_bank] : 16'd0;
  assign m_timestamp = (rd_bank >= 0 && state[rd_bank] == DRAIN) ?
                       bank_timestamp[rd_bank] : 64'd0;
  // Keep frame RAM out of the asynchronous-reset process.  This is the
  // Vivado block-RAM inference template: synchronous write, no RAM reset.
  always_ff @(posedge clk) begin
    if (s_tvalid && s_tready) begin
      mem[reserved_bank*WORDS + wr_word] <= s_tdata;
      last_keep[reserved_bank] <= s_tkeep;
      if (wr_word == 0) bank_meta[reserved_bank] <= s_meta;
    end
  end
  // Synchronous read port.  Keeping the array read inside a clocked process
  // is required for BRAM inference; output registers also model the BRAM
  // read latency explicitly for the drain controller.
  always_ff @(posedge clk or negedge aresetn) begin
    if (!aresetn) begin
      rd_data_reg <= '0;
      rd_keep_reg <= '0;
      rd_valid_reg <= 1'b0;
      rd_last_reg <= 1'b0;
    end else begin
      if (rd_valid_reg && m_tready) begin
        rd_valid_reg <= 1'b0;
        rd_last_reg <= 1'b0;
      end else if (!rd_valid_reg && rd_bank >= 0 && state[rd_bank] == DRAIN) begin
        rd_data_reg <= mem[rd_bank*WORDS + rd_word];
        rd_keep_reg <= (rd_word == frame_words_bank[rd_bank]-1) ? last_keep[rd_bank] : 4'hf;
        rd_last_reg <= (rd_word == frame_words_bank[rd_bank]-1);
        rd_valid_reg <= 1'b1;
      end
    end
  end
  always_ff @(posedge clk or negedge aresetn) begin : seq
    integer i;
    if (!aresetn) begin
      for (i=0;i<NUM_BANKS;i=i+1) state[i] <= FREE;
      mc_reserved<=0; mc_capture_complete<=0; mc_capture_error<=0;
      capture_done<=0;
      wr_bank<=0; wr_word<=0; rd_bank<=-1; rd_word<=0; frame_words<=0;
      frame_bytes<=0;
      for (i=0;i<NUM_BANKS;i=i+1) begin
        frame_words_bank[i] <= '0;
        frame_bytes_bank[i] <= '0;
        bank_timestamp[i] <= '0;
      end
    end else begin
      if (mc_reserve && !mc_reserved && mc_reserve_ready) begin
        if (state[0]==FREE) reserved_bank<=0;
        else if (state[1]==FREE) reserved_bank<=1;
        else reserved_bank<=2;
        state[(state[0]==FREE)?0:((state[1]==FREE)?1:2)]<=CAPTURE;
        mc_reserved<=1; wr_word<=0; frame_bytes<=0; mc_capture_complete<=0;
        capture_done<=0; mc_capture_error<=0;
      end
      if (mc_abort && mc_reserved) begin
        state[reserved_bank]<=FREE; mc_reserved<=0; capture_done<=0;
        mc_capture_complete<=0; wr_word<=0; frame_bytes<=0;
        frame_bytes_bank[reserved_bank]<=0;
        bank_timestamp[reserved_bank]<=0; mc_capture_error<=0;
      end
      if (s_tvalid && s_tready) begin
        if (wr_word == 0) bank_timestamp[reserved_bank] <= s_timestamp;
        wr_word <= wr_word + 1;
        frame_bytes <= frame_bytes + ((s_tkeep[0]) + (s_tkeep[1]) + (s_tkeep[2]) + (s_tkeep[3]));
        if (!s_tlast && wr_word == WORDS-1) mc_capture_error<=1;
        if (s_tlast) begin
          frame_words<=wr_word+1; frame_words_bank[reserved_bank]<=wr_word+1;
          frame_bytes_bank[reserved_bank] <= frame_bytes + ((s_tkeep[0]) + (s_tkeep[1]) + (s_tkeep[2]) + (s_tkeep[3]));
          capture_done<=1; mc_capture_complete<=1;
        end
      end
      if (mc_commit && mc_reserved && capture_done) begin
        state[reserved_bank]<=COMMITTED; mc_reserved<=0; capture_done<=0; frame_bytes<=0;
        // Completion is a transaction-scoped level.  Clear it when the
        // commit is accepted so a later transaction cannot observe stale
        // completion, while the controller still samples the old level on
        // this clock edge.
        mc_capture_complete<=0;
      end
      if (rd_bank < 0 && state[0]==COMMITTED) begin rd_bank<=0; rd_word<=0; state[0]<=DRAIN; end
      else if (rd_bank < 0 && state[1]==COMMITTED) begin rd_bank<=1; rd_word<=0; state[1]<=DRAIN; end
      else if (rd_bank < 0 && state[2]==COMMITTED) begin rd_bank<=2; rd_word<=0; state[2]<=DRAIN; end
      if (m_tvalid && m_tready) begin
        if (m_tlast) begin state[rd_bank]<=FREE; rd_bank<=-1; rd_word<=0; end
        else rd_word<=rd_word+1;
      end
    end
  end
endmodule
