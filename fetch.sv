`timescale 1ns / 1ps

module fetch(
  input  logic        clk, rst, Flush,
  input  logic        PC_Mux, Stall,
  input  logic [31:0] PC_Target,
  input  logic [31:0] Instruction,
  input  logic        pred_taken_f,
  input  logic [31:0] pred_target_f,
  output logic [31:0] Instruction_Fetch,
  output logic [31:0] PCD,
  output logic [31:0] PC_4,
  output logic [31:0] PC_Value,
  output logic        pred_taken_d,
  output logic [31:0] pred_target_d
`ifdef tracer
  ,output logic [31:0] current_pc
`endif
);

  logic [31:0] PC_In;
  logic [31:0] PC_next;

`ifdef tracer
  assign current_pc = PC_Value;
`endif

  assign PC_In   = PC_Value + 32'd4;
  assign PC_next = (PC_Mux) ? PC_Target : PC_In;

  program_counter #(.PROG_VALUE(32'hFFFFFFFF)) PC (
    .clk(clk),
    .rst(rst),
    .PC_in(PC_next),
    .PC_Value(PC_Value),
    .Stall(Stall)
  );

  // IF/ID regs
  always @(posedge clk or negedge rst) begin
    if (!rst) begin
      Instruction_Fetch <= 32'h00000000;
      PCD               <= 32'h00000000;
      PC_4              <= 32'h00000000;
      pred_taken_d      <= 1'b0;
      pred_target_d     <= 32'h00000000;
    end
    else if (Flush) begin
      // Inject NOP on flush
      Instruction_Fetch <= 32'h00000013;
      PCD               <= 32'h00000000;
      PC_4              <= 32'h00000000;
      pred_taken_d      <= 1'b0;
      pred_target_d     <= 32'h00000000;
    end
    else if (Stall) begin
      // Hold on stall (no change)
      Instruction_Fetch <= Instruction_Fetch;
      PCD               <= PCD;
      PC_4              <= PC_4;
      pred_taken_d      <= pred_taken_d;
      pred_target_d     <= pred_target_d;
    end
    else begin
      Instruction_Fetch <= Instruction;
      PCD               <= PC_Value;
      PC_4              <= PC_In;
      pred_taken_d      <= pred_taken_f;
      pred_target_d     <= pred_target_f;
    end
  end

endmodule