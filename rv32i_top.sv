`timescale 1ns / 1ps

module rv32i_top(
    input logic clk_i, 
    input logic resetn_i,
    
    //Illegal Instruction Out
    output logic illegal_inst_o,
    
    //IMEM Signals
    output logic [31:0] imem_addr_o, //current_pc
    input logic [31:0] imem_inst_i, //inst
    
    //DMEM Signals
    output logic [31:0] mem_addr_o,
    output logic [31:0] mem_dat_o,
    input logic [31:0] mem_dat_i,
    output logic mem_write_o,
    output logic [3:0] mem_wstrb_o,
    output logic mem_read_o,
    input logic mem_ack_i
    
    //Tracer Signals
    `ifdef tracer
        ,output logic [31:0] rvfi_insn,
        output logic [4:0]  rvfi_rs1_addr,
        output logic [4:0]  rvfi_rs2_addr,
        output logic [31:0] rvfi_rs1_rdata,
        output logic [31:0] rvfi_rs2_rdata,
        output logic [4:0]  rvfi_rd_addr,
        output logic [31:0] rvfi_rd_wdata,
        output logic [31:0] rvfi_pc_rdata,
        output logic [31:0] rvfi_pc_wdata,
        output logic [31:0] rvfi_mem_addr,
        output logic [31:0] rvfi_mem_wdata,
        output logic [31:0] rvfi_mem_rdata,
        output logic rvfi_valid
    `endif
       
    );
    
    
    logic [31:0] Instruction_Fetch;
        logic [31:0]PCD;
        logic [31:0] PC4;
        logic PC_Mux;
        logic [31:0] Instruction_Decode;
        logic signed [31:0] Op1E;
        logic signed [31:0] Op2E;
        logic signed [31:0] Immediate_E;
        logic [31:0] PCE;
        logic [31:0] PCE_4;
        logic BSelE, func7E, w_enE, wd_enE, rd_enE, AselE, BrUnE, BranchE, JumpE;
        logic [2:0] ALUSelE;
        logic [2:0] op_selE;
        logic [1:0] WBSelE;
        logic [4:0] RDE;
        logic [31:0] OP2M;
        logic [31:0] PCM_4;
        logic signed [31:0] ALU_OpM;
        logic w_enM, wd_enM, rd_enM;
        logic [2:0] op_selM;
        logic [1:0] WBSelM;
        logic [4:0] RDM;
        logic [31:0] Instruction_Mem;
        logic w_enW, Stall;
        logic [1:0] WBSelW;
        logic [4:0] RDW;
        logic [31:0] ALU_OpW, PCW_4, memop;
        logic [31:0] Instruction_WB;
        logic signed [31:0] result;
        logic [4:0] RD;
        logic [31:0] Instruction_W;
        logic [31:0] PC_Target;
        logic        redirect;
        logic [31:0] redirect_pc;
        logic        pred_taken_f;
        logic [31:0] pred_target_f;
        logic        pred_taken_d;
        logic [31:0] pred_target_d;
        logic        pred_taken_e;
        logic [31:0] pred_target_e;
        logic        PC_Mux_fetch;
        logic [31:0] PC_Target_fetch;
        logic w_en;
        logic [1:0] Forward_A;
        logic [1:0] Forward_B;
        logic Flush;
        logic rst, clk;
        
        `ifdef tracer
            logic [31:0] Op1M;
            logic [31:0] Op1W;
            logic [31:0] Op2W;
            logic [31:0] current_pc;
            logic [31:0] current_pc_d;
            logic [31:0] current_pc_e;
            logic [31:0] current_pc_m;
            logic [31:0] mem_addr;
            logic [31:0] mem_w_data;
            logic pc_sel;
        `endif
        
    
    
    
    always_comb begin 
        clk = clk_i;
        rst = resetn_i;
     end
        
        // BRANCH PREDICTOR (BTB + 2-bit BHT)
        // Uses the current fetch PC (imem_addr_o) to predict next PC.
        branch_predictor #(.IDX_BITS(6)) BPRED (
            .clk(clk),
            .rst(rst),
            .pc_f(imem_addr_o),
            .pred_taken_f(pred_taken_f),
            .pred_target_f(pred_target_f),
            // Update from EX stage (branches + JAL)
            .upd_valid( (BranchE) || (JumpE && (Instruction_Decode[6:0] == 7'b1101111)) ),
            .upd_pc(PCE),
            .upd_is_branch(BranchE),
            .upd_is_jal(JumpE && (Instruction_Decode[6:0] == 7'b1101111)),
            .upd_taken(PC_Mux),
            .upd_target(PC_Target)
        );

        // PC selection priority (X-safe):
        // 1) redirect on mispredict (redirect/redirect_pc)
        // 2) predicted taken target (pred_taken_f/pred_target_f)
        // If either control signal goes X, a normal "?:" or "|" can corrupt the PC.
        // So we only take a redirect/prediction when the signal is *known* 1 and the target is known.
        wire redirect_ok     = (redirect === 1'b1)     && (^redirect_pc   !== 1'bx);
        // Only allow prediction on actual control-flow opcodes in the fetched instruction
        wire [6:0] opc_f = imem_inst_i[6:0];
        wire is_cf_f = (opc_f == 7'b1100011) ||  // BRANCH
                    (opc_f == 7'b1101111) ||  // JAL
                    (opc_f == 7'b1100111);    // JALR

        wire pred_taken_ok = is_cf_f &&
                            (pred_taken_f === 1'b1) &&
                            (^pred_target_f !== 1'bx);
        

        assign PC_Mux_fetch    = redirect_ok || pred_taken_ok;
        assign PC_Target_fetch = redirect_ok ? redirect_pc : pred_target_f;

// FETCH STAGE
        fetch Fetch (
            .clk(clk), .rst(rst), .Stall(Stall), .Flush(Flush),
            .PC_Mux(PC_Mux_fetch),
            .PC_Target(PC_Target_fetch),
            .pred_taken_f(pred_taken_f),
            .pred_target_f(pred_target_f),
            .Instruction(imem_inst_i),
            .Instruction_Fetch(Instruction_Fetch),
            .PCD(PCD),
            .PC_4(PC4),
            .pred_taken_d(pred_taken_d),
            .pred_target_d(pred_target_d),
            .PC_Value(imem_addr_o)
        `ifdef tracer
            , .current_pc(current_pc)
        `endif
        );
       
        // DECODE STAGE
        decode Decode (
            .clk(clk), 
            .rst(rst), 
            .Stall(Stall), .Flush(Flush), .illegal_inst_o(illegal_inst_o),
            .Instruction_Decode(Instruction_Fetch),
            .PCD(PCD),
            .PC_4(PC4),
            .pred_taken_d(pred_taken_d),
            .pred_target_d(pred_target_d),
            .w_enW(w_en),
            .RDW(RD),
            .result(result),
            .Instruction_Execute(Instruction_Decode),
            .Op1E(Op1E),
            .Op2E(Op2E),
            .Immediate_E(Immediate_E),
            .PCE(PCE),
            .PCE_4(PCE_4),
            .pred_taken_e(pred_taken_e),
            .pred_target_e(pred_target_e),
            .BSelE(BSelE),
            .func7E(func7E),
            .w_enE(w_enE),
            .wd_enE(wd_enE),
            .rd_enE(rd_enE),
            .AselE(AselE),
            .BrUnE(BrUnE),
            .BranchE(BranchE),
            .JumpE(JumpE),
            .ALUSelE(ALUSelE), 
            .op_selE(op_selE), 
            .WBSelE(WBSelE),
            .RDE(RDE)
            `ifdef tracer
                ,.current_pc(current_pc)
                ,.current_pc_d(current_pc_d)
            `endif
        );
    
        // EXECUTE STAGE
        execute Execute (
            .clk(clk), 
            .rst(rst),
            .Instruction_Execute(Instruction_Decode),
            .Op1E(Op1E),
            .Op2E(Op2E),
            .Immediate_E(Immediate_E),
            .PCE(PCE),
            .PCE_4(PCE_4),
            .pred_taken_e(pred_taken_e),
            .pred_target_e(pred_target_e),
            .BSelE(BSelE),
            .func7E(func7E),
            .w_enE(w_enE),
            .wd_enE(wd_enE),
            .rd_enE(rd_enE),
            .AselE(AselE),
            .BrUnE(BrUnE),
            .BranchE(BranchE),
            .JumpE(JumpE),
            .ALUSelE(ALUSelE), 
            .op_selE(op_selE), 
            .WBSelE(WBSelE),
            .RDE(RDE),
            `ifdef tracer
                 .OP1M(Op1M),
                 .current_pc_d(current_pc_d),
                 .current_pc_e(current_pc_e),
            `endif
            .OP2M(OP2M),
            .PCM_4(PCM_4),
            .ALU_OpM(ALU_OpM),
            .PC_Target(PC_Target),
            .PC_Mux(PC_Mux),
            .redirect(redirect),
            .redirect_pc(redirect_pc),
            .w_enM(w_enM),
            .wd_enM(wd_enM),
            .rd_enM(rd_enM),
            .op_selM(op_selM), 
            .WBSelM(WBSelM),
            .RDM(RDM),
            .Instruction_Mem(Instruction_Mem),
            .Forward_A(Forward_A),
            .Forward_B(Forward_B),
            .OpM(ALU_OpM),
            .OpW(result)
        );
    
        // MEMORY STAGE
        memory Memory (
            .clk(clk), 
            .rst(rst),
            .OP2M(OP2M),
            .PCM_4(PCM_4),
            .ALU_OpM(ALU_OpM),
            .w_enM(w_enM),
            .wd_enM(wd_enM),
            .rd_enM(rd_enM),
            .op_selM(op_selM), 
            .WBSelM(WBSelM),
            .RDM(RDM),
            .Instruction_Mem(Instruction_Mem),
            `ifdef tracer
                .Op1M(Op1M),
                .Op1W(Op1W),
                .Op2W(Op2W),
                .current_pc_e(current_pc_e),
                .current_pc_m(current_pc_m),
                .PC_Muxe(PC_Mux),
                .PC_Muxm(pc_sel),
                .mem_w_data(mem_w_data),
                .mem_addr(mem_addr),
            `endif
            .w_enW(w_enW), 
            .WBSelW(WBSelW),
            .RDW(RDW),
            .ALU_OpW(ALU_OpW),
            .PCW_4(PCW_4),
            .memop(memop),
            .Instruction_WB(Instruction_WB),
            .mem_addr_o(mem_addr_o),
            .mem_dat_o(mem_dat_o),
            .mem_dat_i(mem_dat_i),  
            .mem_write_o(mem_write_o),
            .mem_wstrb_o(mem_wstrb_o),
            .mem_read_o(mem_read_o),
            .mem_ack_i(mem_ack_i)
        );
    
        // WRITEBACK STAGE
        writeback WriteBack (
            .clk(clk), 
            .rst(rst),
            .w_enW(w_enW), 
            .WBSelW(WBSelW),
            .RDW(RDW),
            .ALU_OpW(ALU_OpW),
            .PCW_4(PCW_4),
            .memop(memop),
            .Instruction_WB(Instruction_WB),
            .result(result),
            .RD(RD),
            .Instruction_W(Instruction_W),
            .w_en(w_en)
        );
    
    
        //DATA HAZARDS UNIT
        data_hazard_unit hazard_unit(
        .RS1E(Instruction_Decode[19:15]),
        .RS2E(Instruction_Decode[24:20]),
        .redirect(redirect),
        .RDM(RDM),
        .RDW(RDW),
        .RDE(RDE),
        .RS1D(Instruction_Fetch[19:15]),
        .RS2D(Instruction_Fetch[24:20]),
        .w_enW(w_enW), .w_enM(w_enM),
        .rd_en(rd_enE),
        .Forward_A(Forward_A),
        .Forward_B(Forward_B),
        .Stall(Stall),
        .Flush(Flush)
        );
        
        //Tracer 
        `ifdef tracer
                assign rvfi_insn      = Instruction_W;
                assign rvfi_rs1_addr  = Instruction_W[19:15];
                assign rvfi_rs2_addr  = Instruction_W[24:20];
                assign rvfi_rd_addr   = w_en ? RDW : 5'b00000;
                assign rvfi_rs1_rdata = Op1W;
                assign rvfi_rs2_rdata = Op2W;
                assign rvfi_rd_wdata  = (RDW == 5'b00000) ? 32'h00000000 : result;
                assign rvfi_pc_rdata  = current_pc_m;
                assign rvfi_pc_wdata  = pc_sel ? current_pc_d : PCW_4;
                assign rvfi_mem_addr  = mem_addr;
                assign rvfi_mem_rdata = memop;
                assign rvfi_mem_wdata = mem_w_data;
                assign rvfi_valid = (Instruction_W != 32'h00000000);
         `endif
 
    
endmodule
