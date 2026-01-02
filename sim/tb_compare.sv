`timescale 1ns/1ps

module tb_compare;

  // ============================================================
  // Plusargs
  //   +tag=baseline|bpred
  //   +imem=instructions.mem
  //   +imem_words=256
  //   +expect=200
  //   +expect_addr=0
  //   +pre_expect=4096
  //   +pre_expect_addr=0
  //   +max_cycles=200000
  //   +verbose=40
  // ============================================================

  reg [1023:0] tag;
  reg [1023:0] imem_file;
  integer imem_words;
  integer expect_val;
  integer expect_addr;
  integer pre_expect_val;
  integer pre_expect_addr;
  integer max_cycles;
  integer verbose;

  initial begin
    tag            = "run";
    imem_file      = "instructions.mem";
    imem_words     = 256;
    expect_val     = 200;
    expect_addr    = 0;
    pre_expect_val = 4096;
    pre_expect_addr= 0;
    max_cycles     = 200000;
    verbose        = 40;

    $value$plusargs("tag=%s", tag);
    $value$plusargs("imem=%s", imem_file);
    $value$plusargs("imem_words=%d", imem_words);
    $value$plusargs("expect=%d", expect_val);
    $value$plusargs("expect_addr=%d", expect_addr);
    $value$plusargs("pre_expect=%d", pre_expect_val);
    $value$plusargs("pre_expect_addr=%d", pre_expect_addr);
    $value$plusargs("max_cycles=%d", max_cycles);
    $value$plusargs("verbose=%d", verbose);

    $display("");
    $display("==================================================");
    $display("TB_COMPARE START");
    $display("  tag        = %0s", tag);
    $display("  imem       = %0s", imem_file);
    $display("  imem_words = %0d", imem_words);
    $display("  pre_expect = %0d  pre_addr=0x%08x", pre_expect_val, pre_expect_addr);
    $display("  expect     = %0d  addr=0x%08x", expect_val, expect_addr);
    $display("  max_cycles = %0d  verbose=%0d", max_cycles, verbose);
    $display("==================================================");
    $display("");
  end

  // ============================================================
  // Clock / Reset
  // ============================================================
  logic clk_i;
  logic resetn_i;

  initial clk_i = 0;
  always #5 clk_i = ~clk_i;

  initial begin
    resetn_i = 0;
    repeat (5) @(posedge clk_i);
    resetn_i = 1;
  end

  // ============================================================
  // DUT wires
  // ============================================================
  logic [31:0] imem_addr_o;
  logic [31:0] imem_inst_i;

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

  // ============================================================
  // Instruction memory
  // ============================================================
  logic [31:0] imem [0:255];
  integer k;

  localparam logic [31:0] IMEM_BASE = 32'h8000_0000;

  initial begin
    for (k = 0; k < 256; k = k + 1)
      imem[k] = 32'h0000_0013; // NOP

    if (imem_words < 1) imem_words = 1;
    if (imem_words > 256) imem_words = 256;

    // Load only requested range, avoids "too many words" spam
    $readmemh(imem_file, imem, 0, imem_words-1);

    $display("IMEM loaded: %0d words from %0s (range [0:%0d])",
             imem_words, imem_file, imem_words-1);
  end

  wire [31:0] pc_norm  = (imem_addr_o[31] == 1'b1) ? (imem_addr_o - IMEM_BASE) : imem_addr_o;
  wire [31:0] imem_idx = pc_norm >> 2;

  always @(*) begin
    if (imem_idx > 32'd255) imem_inst_i = 32'h0000_0013;
    else                    imem_inst_i = imem[imem_idx];
  end

  // ============================================================
  // Data memory
  // ============================================================
  logic [7:0] dmem [0:1023];

  initial begin
    for (k = 0; k < 1024; k = k + 1)
      dmem[k] = 8'h00;
  end

  assign mem_ack_i = 1'b1;

  wire [31:0] daddr = mem_addr_o & 32'h000003FF;

  always @(*) begin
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

  // ============================================================
  // Counters / checks
  // ============================================================
  integer cycles   = 0;
  integer flushes  = 0;
  integer stalls   = 0;
  integer stores_full = 0;
  integer first_store_c = -1;
  integer last_store_c  = -1;

  integer cf_fetched = 0;

  logic saw_pre = 1'b0;   // must see pre_expect first

  function automatic bit is_control_flow(input logic [31:0] inst);
    logic [6:0] opc;
    begin
      opc = inst[6:0];
      is_control_flow = (opc == 7'b1100011) || (opc == 7'b1101111) || (opc == 7'b1100111);
    end
  endfunction

  always @(posedge clk_i) begin
    if (!resetn_i) begin
      cycles <= 0;
      flushes <= 0;
      stalls <= 0;
      stores_full <= 0;
      first_store_c <= -1;
      last_store_c <= -1;
      cf_fetched <= 0;
      saw_pre <= 1'b0;
    end else begin
      cycles <= cycles + 1;

      if (dut.Flush) flushes <= flushes + 1;
      if (dut.Stall) stalls  <= stalls  + 1;

      if (is_control_flow(imem_inst_i)) cf_fetched <= cf_fetched + 1;

      if (cycles < verbose) begin
        $display("C%0d PC=0x%08x idx=%0d inst=0x%08x Stall=%0b Flush=%0b illegal=%0b",
                 cycles, imem_addr_o, imem_idx, imem_inst_i,
                 dut.Stall, dut.Flush, illegal_inst_o);
      end

      if (mem_write_o && (mem_wstrb_o == 4'hF)) begin
        stores_full <= stores_full + 1;
        if (first_store_c < 0) first_store_c <= cycles;
        last_store_c <= cycles;

        $display("STORE C%0d addr=0x%08x data=%0d (0x%08x)",
                 cycles, mem_addr_o, mem_dat_o, mem_dat_o);

        // Stage 1: must see pre_expect first (e.g., 4096)
        if ((mem_addr_o == pre_expect_addr[31:0]) && (mem_dat_o == pre_expect_val[31:0]))
          saw_pre <= 1'b1;

        // Stage 2: only PASS after saw_pre
        if (saw_pre &&
            (mem_addr_o == expect_addr[31:0]) &&
            (mem_dat_o == expect_val[31:0])) begin

          $display("");
          $display("==================================================");
          $display("TB_COMPARE RESULT  (%0s)", tag);
          $display("--------------------------------------------------");
          $display("STATUS        : PASS");
          $display("pre_expect    : %0d  addr=0x%08x  (seen=%0b)",
                   pre_expect_val, pre_expect_addr, saw_pre);
          $display("expect        : %0d  addr=0x%08x",
                   expect_val, expect_addr);
          $display("--------------------------------------------------");
          $display("cycles        : %0d", cycles);
          $display("stalls        : %0d   (stall-rate: %0.2f%%)",
                   stalls, (100.0*stalls)/cycles);
          $display("flushes       : %0d   (flush-rate: %0.2f%%)",
                   flushes, (100.0*flushes)/cycles);
          $display("cf_fetched    : %0d   (cf/fetch: %0.2f%%)",
                   cf_fetched, (100.0*cf_fetched)/cycles);
          $display("stores_full   : %0d", stores_full);
          $display("first_store_c : %0d", first_store_c);
          $display("last_store_c  : %0d", last_store_c);
          $display("illegal_inst  : %0b", illegal_inst_o);
          $display("==================================================");
          $display("");

          $display("RESULT_LINE tag=%0s cycles=%0d stalls=%0d flushes=%0d cf=%0d stores=%0d illegal=%0b",
                   tag, cycles, stalls, flushes, cf_fetched, stores_full, illegal_inst_o);

          $finish;
        end
      end

      if (cycles > max_cycles) begin
        $display("");
        $display("==================================================");
        $display("TB_COMPARE RESULT  (%0s)", tag);
        $display("--------------------------------------------------");
        $display("STATUS        : TIMEOUT / FAIL");
        $display("pre_expect    : %0d (seen=%0b)", pre_expect_val, saw_pre);
        $display("expect        : %0d", expect_val);
        $display("--------------------------------------------------");
        $display("cycles        : %0d", cycles);
        $display("stalls        : %0d", stalls);
        $display("flushes       : %0d", flushes);
        $display("cf_fetched    : %0d", cf_fetched);
        $display("stores_full   : %0d", stores_full);
        $display("illegal_inst  : %0b", illegal_inst_o);
        $display("==================================================");
        $display("");

        $display("RESULT_LINE tag=%0s cycles=%0d stalls=%0d flushes=%0d cf=%0d stores=%0d illegal=%0b",
                 tag, cycles, stalls, flushes, cf_fetched, stores_full, illegal_inst_o);

        $finish;
      end
    end
  end

endmodule