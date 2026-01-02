`timescale 1ns/1ps

module tb;

  logic clk_i;
  logic resetn_i;

  // DUT <-> IMEM
  logic [31:0] imem_addr_o;
  logic [31:0] imem_inst_i;

  // DUT <-> DMEM
  logic [31:0] mem_addr_o;
  logic [31:0] mem_dat_o;
  logic [31:0] mem_dat_i;
  logic        mem_write_o;
  logic [3:0]  mem_wstrb_o;
  logic        mem_read_o;
  logic        mem_ack_i;

  logic illegal_inst_o;

  rv32i_top dut (
    .clk_i(clk_i),
    .resetn_i(resetn_i),
    .illegal_inst_o(illegal_inst_o),

    .imem_addr_o(imem_addr_o),
    .imem_inst_i(imem_inst_i),

    .mem_addr_o(mem_addr_o),
    .mem_dat_o(mem_dat_o),
    .mem_dat_i(mem_dat_i),
    .mem_write_o(mem_write_o),
    .mem_wstrb_o(mem_wstrb_o),
    .mem_read_o(mem_read_o),
    .mem_ack_i(mem_ack_i)
  );

  // -------------------------
  // Clock / Reset
  // -------------------------
  initial clk_i = 0;
  always #5 clk_i = ~clk_i;

  initial begin
    resetn_i = 0;
    repeat (5) @(posedge clk_i);
    resetn_i = 1;
  end

  // -------------------------
  // Instruction memory
  // -------------------------
  logic [31:0] imem [0:255];
  integer k;

  localparam logic [31:0] IMEM_BASE = 32'h8000_0000;

  // Fill with NOPs, then load your 6 words at [0..5]
  initial begin
    for (k = 0; k < 256; k = k + 1) imem[k] = 32'h0000_0013; // addi x0,x0,0 (NOP)
    $readmemh("instructions.mem", imem, 0, 5);
  end

  // Works for PC starting at 0x0 OR 0x8000_0000
  wire [31:0] pc_norm  = (imem_addr_o[31] == 1'b1) ? (imem_addr_o - IMEM_BASE) : imem_addr_o;
  wire [31:0] imem_idx = pc_norm >> 2;

  always @* begin
    if (imem_idx > 32'd255) imem_inst_i = 32'h0000_0013; // NOP
    else                    imem_inst_i = imem[imem_idx];
  end

  // -------------------------
  // Data memory (byte-addressed)
  // -------------------------
  logic [7:0] dmem [0:1023];

  initial begin
    for (k = 0; k < 1024; k = k + 1) dmem[k] = 8'h00;
  end

  assign mem_ack_i = 1'b1;

  wire [31:0] daddr = mem_addr_o & 32'h000003FF;

  always @* begin
    mem_dat_i = { dmem[daddr + 32'd3],
                  dmem[daddr + 32'd2],
                  dmem[daddr + 32'd1],
                  dmem[daddr + 32'd0] };
  end

  always @(posedge clk_i) begin
    if (resetn_i && mem_write_o) begin
      if (mem_wstrb_o[0]) dmem[daddr + 32'd0] <= mem_dat_o[7:0];
      if (mem_wstrb_o[1]) dmem[daddr + 32'd1] <= mem_dat_o[15:8];
      if (mem_wstrb_o[2]) dmem[daddr + 32'd2] <= mem_dat_o[23:16];
      if (mem_wstrb_o[3]) dmem[daddr + 32'd3] <= mem_dat_o[31:24];
    end
  end

  // -------------------------
  // Scoreboard / counters
  // -------------------------
  integer cycles   = 0;
  integer mispreds = 0;
  integer flushes  = 0;

  always @(posedge clk_i) begin
    if (!resetn_i) begin
      cycles   <= 0;
      mispreds <= 0;
      flushes  <= 0;
    end else begin
      cycles <= cycles + 1;

      if (dut.redirect) mispreds <= mispreds + 1;
      if (dut.Flush)    flushes  <= flushes + 1;

      // quick fetch sanity for first few cycles
      if (cycles < 40) begin
        $display("C%0d PC=0x%08x idx=%0d inst=0x%08x Stall=%0b Flush=%0b illegal=%0b",
                 cycles, imem_addr_o, imem_idx, imem_inst_i,
                 dut.Stall, dut.Flush, illegal_inst_o);
      end

      // Print ANY full-word store and PASS when the data is 200
      if (mem_write_o && (mem_wstrb_o == 4'hF)) begin
        $display("STORE C%0d addr=0x%08x data=0x%08x (%0d)",
                 cycles, mem_addr_o, mem_dat_o, mem_dat_o);

        if (mem_dat_o == 32'd200) begin
          $display("PASS: saw store of 200.");
          $display("  cycles=%0d mispreds=%0d flushes=%0d illegal=%0d",
                   cycles, mispreds, flushes, illegal_inst_o);
          $finish;
        end
      end

      if (cycles > 5000) begin
        $display("TIMEOUT: no store-of-200 observed.");
        $finish;
      end
    end
  end

endmodule