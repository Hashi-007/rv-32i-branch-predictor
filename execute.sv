`timescale 1ns / 1ps

module execute(
    input  logic        clk, rst,
    input  logic [31:0] Instruction_Execute,
    input  logic signed [31:0] Op1E,
    input  logic signed [31:0] Op2E,
    input  logic signed [31:0] OpM,
    input  logic signed [31:0] OpW,
    input  logic signed [31:0] Immediate_E,
    input  logic [31:0] PCE,
    input  logic [31:0] PCE_4,

    input  logic        pred_taken_e,
    input  logic [31:0] pred_target_e,

    input  logic        BSelE, func7E, w_enE, wd_enE, rd_enE, AselE, BrUnE, BranchE, JumpE,
    input  logic [2:0]  ALUSelE,
    input  logic [2:0]  op_selE,
    input  logic [1:0]  WBSelE,
    input  logic [4:0]  RDE,
    input  logic [1:0]  Forward_A,
    input  logic [1:0]  Forward_B,

`ifdef tracer
    output logic [31:0] OP1M,
    input  logic [31:0] current_pc_d,
    output logic [31:0] current_pc_e,
`endif

    output logic [31:0] OP2M,
    output logic [31:0] PCM_4,
    output logic [31:0] ALU_OpM,
    output logic [31:0] PC_Target,
    output logic        w_enM, wd_enM, rd_enM, PC_Mux,
    output logic        redirect,
    output logic [31:0] redirect_pc,
    output logic [2:0]  op_selM,
    output logic [1:0]  WBSelM,
    output logic [4:0]  RDM,
    output logic [31:0] Instruction_Mem
);

    // -------------------------
    // Helpers
    // -------------------------
    function automatic logic known1(input logic b);
        known1 = (b === 1'b0) || (b === 1'b1);
    endfunction

    function automatic logic known32(input logic [31:0] v);
        known32 = (^v !== 1'bx);
    endfunction

    // -------------------------
    // Internal signals
    // -------------------------
    logic [31:0] result_data;
    logic [31:0] Op1;
    logic [31:0] Op2;
    logic        Lt, Eq;
    logic signed [31:0] In1;
    logic signed [31:0] In2;

    // -------------------------
    // Forwarding muxes
    // -------------------------
    always_comb begin
        case (Forward_A)
            2'b00: Op1 = Op1E;
            2'b01: Op1 = OpW;
            2'b10: Op1 = OpM;
            default: Op1 = Op1E;
        endcase

        case (Forward_B)
            2'b00: Op2 = Op2E;
            2'b01: Op2 = OpW;
            2'b10: Op2 = OpM;
            default: Op2 = Op2E;
        endcase
    end

    always_comb begin
        In2 = (BSelE) ? Immediate_E : Op2;
        In1 = (AselE) ? PCE        : Op1;
    end

    // -------------------------
    // ALU func7 handling
    // -------------------------
    // This project uses func7 as a "mode" bit in a few places (not just SUB/SRA):
    //   * LUI drives ALU with ALUSel=3'b001 and func7=1 to passthrough the immediate.
    // So we must NOT blanket-force func7 to 0 for non R/I types.
    //
    // Fix: default to the decoded func7E, and only override it for the specific
    // R-type/I-type ops where inst[30] is meaningful (SUB, SRA/SRLI vs SRAI).
    logic func7_eff;
    always_comb begin
        func7_eff = func7E;
        unique case (Instruction_Execute[6:0])
            7'b0110011: begin // R-type
                // SUB when funct3=000 and inst[30]=1
                // SRA when funct3=101 and inst[30]=1
                if ((Instruction_Execute[14:12] == 3'b000) || (Instruction_Execute[14:12] == 3'b101))
                    func7_eff = Instruction_Execute[30];
                else
                    func7_eff = 1'b0;
            end
            7'b0010011: begin // I-type
                // SRAI vs SRLI selected by inst[30] when funct3=101
                if (Instruction_Execute[14:12] == 3'b101)
                    func7_eff = Instruction_Execute[30];
                else
                    func7_eff = 1'b0;
            end
            default: begin
                // Keep func7E for special encodings (eg LUI passthrough)
                func7_eff = func7E;
            end
        endcase
    end

    alu #(.ALU_WIDTH(32)) ALU (
        .Op1    (In1),
        .Op2    (In2),
        .ALUSel (ALUSelE),
        .func7  (func7_eff),
        .Result (result_data)
    );

    branch_comp COMP(
        .Op1 (Op1),
        .Op2 (Op2),
        .BrUn(BrUnE),
        .Eq  (Eq),
        .Lt  (Lt)
    );

    // -------------------------
    // Actual control decision (Jump always taken)
    // -------------------------
    always_comb begin
        if (JumpE) begin
            PC_Mux = 1'b1;
        end else if (BranchE) begin
            case (Instruction_Execute[14:12])
                3'b000: PC_Mux =  Eq;   // BEQ
                3'b001: PC_Mux = ~Eq;   // BNE
                3'b100: PC_Mux =  Lt;   // BLT
                3'b101: PC_Mux = ~Lt;   // BGE
                3'b110: PC_Mux =  Lt;   // BLTU
                3'b111: PC_Mux = ~Lt;   // BGEU
                default: PC_Mux = 1'b0;
            endcase
        end else begin
            PC_Mux = 1'b0;
        end
    end

    // -------------------------
    // Actual target PC
    // -------------------------
    always_comb begin
        if (JumpE)
            PC_Target = result_data & ~32'd1;  // JALR clears bit0
        else
            PC_Target = result_data;
    end

    // =========================================================
    // Redirect (X-safe) — this is the real fix.
    //
    // Rule:
    //   If predictor direction/target is unknown OR wrong => redirect.
    //
    // Use ===/!== so X never “turns off” the redirect.
    // =========================================================
    always_comb begin
        logic        is_cf;
        logic [31:0] actual_next_pc;
        logic        pred_taken_known;
        logic        pred_target_known;
        logic        actual_target_known;

        is_cf = (JumpE || BranchE);

        // actual next PC (architecturally correct)
        actual_next_pc = (PC_Mux === 1'b1) ? PC_Target : PCE_4;

        pred_taken_known   = known1(pred_taken_e);
        pred_target_known  = known32(pred_target_e);
        actual_target_known= known32(PC_Target);

        redirect    = 1'b0;
        redirect_pc = 32'h0000_0000;

        if (is_cf) begin
            redirect_pc = actual_next_pc;

            // If pred_taken is X/Z => force redirect
            if (!pred_taken_known) begin
                redirect = 1'b1;
            end
            // Direction mismatch (case-inequality is X-safe)
            else if (pred_taken_e !== PC_Mux) begin
                redirect = 1'b1;
            end
            // Taken target mismatch (or unknown target)
            else if ((PC_Mux === 1'b1) && (pred_taken_e === 1'b1)) begin
                if (!pred_target_known || !actual_target_known) begin
                    redirect = 1'b1;
                end else if (pred_target_e !== PC_Target) begin
                    redirect = 1'b1;
                end
            end
        end
    end

    // -------------------------
    // Pipeline regs to MEM stage
    // -------------------------
    always @(posedge clk or negedge rst) begin
        if (!rst) begin
            w_enM           <= 1'b0;
            wd_enM          <= 1'b0;
            rd_enM          <= 1'b0;
            WBSelM          <= 2'b00;
            RDM             <= 5'h00;
            PCM_4           <= 32'h0000_0000;
            ALU_OpM         <= 32'h0000_0000;
            OP2M            <= 32'h0000_0000;
            Instruction_Mem <= 32'h0000_0000;
            op_selM         <= 3'b000;
`ifdef tracer
            OP1M            <= 32'h0000_0000;
            current_pc_e    <= 32'h8000_0000;
`endif
        end else begin
            w_enM           <= w_enE;
            wd_enM          <= wd_enE;
            rd_enM          <= rd_enE;
            WBSelM          <= WBSelE;
            RDM             <= RDE;
            PCM_4           <= PCE_4;
            ALU_OpM         <= result_data;
            OP2M            <= Op2;
            Instruction_Mem <= Instruction_Execute;
            op_selM         <= op_selE;
`ifdef tracer
            OP1M            <= Op1;
            current_pc_e    <= current_pc_d;
`endif
        end
    end

endmodule