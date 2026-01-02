`timescale 1ns / 1ps

module control_logic(
    input  logic [2:0] func3,
    input  logic [4:0] op_code,      // instruction[6:2]
    input  logic       func7_30,      // instruction[30]
    output logic       BSel, func7, w_en, wd_en, rd_en, Asel, BrUn, Branch, Jump, illegal_inst_o,
    output logic [2:0] ALUSel,
    output logic [2:0] op_sel,
    output logic [1:0] WBSel,
    output logic [2:0] IMMSel
);

    always_comb begin
        // -------------------------
        // SAFE DEFAULTS (NOP-like)
        // -------------------------
        BSel          = 1'b0;
        func7         = 1'b0;
        w_en          = 1'b0;
        wd_en         = 1'b0;
        rd_en         = 1'b0;
        Asel          = 1'b0;
        BrUn          = 1'b0;
        Branch        = 1'b0;
        Jump          = 1'b0;
        illegal_inst_o= 1'b0;

        ALUSel        = 3'b000;   // ADD
        op_sel        = 3'b000;   // default / don't-care safe
        WBSel         = 2'b00;    // default (doesn't matter if w_en=0)
        IMMSel        = 3'b001;   // default I-type

        // -------------------------
        // DECODE
        // -------------------------
        unique case (op_code)

            5'b01100: begin // R-type (0110011)
                BSel   = 1'b0;
                Asel   = 1'b0;
                ALUSel = func3;
                func7  = func7_30;
                w_en   = 1'b1;
                WBSel  = 2'b01;     // ALU result
                op_sel = func3;
                IMMSel = 3'b001;    // irrelevant
            end

            5'b00100: begin // I-type ALU (0010011)
                BSel   = 1'b1;
                Asel   = 1'b0;
                ALUSel = func3;
                func7  = (func3 == 3'b101) ? func7_30 : 1'b0; // shifts use bit30
                w_en   = 1'b1;
                WBSel  = 2'b01;     // ALU result
                op_sel = func3;
                IMMSel = 3'b001;    // I-type imm
            end

            5'b00000: begin // LOAD (0000011)
                BSel   = 1'b1;
                Asel   = 1'b0;
                ALUSel = 3'b000;    // base + offset
                rd_en  = 1'b1;
                w_en   = 1'b1;
                WBSel  = 2'b00;     // mem -> reg (per your design)
                op_sel = func3;     // load size/sign
                IMMSel = 3'b001;    // I-type imm
            end

            5'b01000: begin // STORE (0100011)
                BSel   = 1'b1;
                Asel   = 1'b0;
                ALUSel = 3'b000;    // base + offset
                wd_en  = 1'b1;
                w_en   = 1'b0;
                WBSel  = 2'b00;     // don't-care
                op_sel = func3;     // store size
                IMMSel = 3'b000;    // S-type imm
            end

            5'b11000: begin // BRANCH (1100011)
                // Need PC + B-imm for target calc in your execute (Asel=PC, BSel=imm)
                BSel   = 1'b1;
                Asel   = 1'b1;
                ALUSel = 3'b000;    // ADD => PC + imm
                Branch = 1'b1;
                w_en   = 1'b0;
                WBSel  = 2'b00;     // don't-care
                op_sel = 3'b000;    // IMPORTANT: don't propagate func3 garbage elsewhere
                IMMSel = 3'b011;    // B-type imm

                // unsigned branches: BLTU/BGEU
                BrUn = (func3 == 3'b110) || (func3 == 3'b111);
            end

            5'b11011: begin // JAL (1101111)
                // Target = PC + J-imm; also write rd = PC+4
                BSel   = 1'b1;
                Asel   = 1'b1;
                ALUSel = 3'b000;    // ADD => PC + imm
                Jump   = 1'b1;
                w_en   = 1'b1;
                WBSel  = 2'b10;     // PC+4 link (per your design)
                op_sel = 3'b000;    // IMPORTANT: func3 is don't-care for JAL
                IMMSel = 3'b010;    // J-type imm
            end

            5'b11001: begin // JALR (1100111)
                // Target = rs1 + I-imm; write rd = PC+4
                BSel   = 1'b1;
                Asel   = 1'b0;
                ALUSel = 3'b000;    // ADD => rs1 + imm
                Jump   = 1'b1;
                w_en   = 1'b1;
                WBSel  = 2'b10;     // PC+4 link
                op_sel = 3'b000;    // IMPORTANT: keep safe
                IMMSel = 3'b001;    // I-type imm
            end

            5'b01101: begin // LUI (0110111)
                // Keep your existing special handling (depends on your ALU implementation).
                BSel   = 1'b1;
                Asel   = 1'b0;
                ALUSel = 3'b001;
                func7  = 1'b1;
                w_en   = 1'b1;
                WBSel  = 2'b01;
                op_sel = 3'b000;
                IMMSel = 3'b100;    // U-type imm
            end

            5'b00101: begin // AUIPC (0010111)
                BSel   = 1'b1;
                Asel   = 1'b1;
                ALUSel = 3'b000;    // PC + U-imm
                w_en   = 1'b1;
                WBSel  = 2'b01;
                op_sel = 3'b000;
                IMMSel = 3'b100;
            end

            default: begin
                illegal_inst_o = 1'b1;
                // everything else stays at safe defaults
            end

        endcase
    end

endmodule