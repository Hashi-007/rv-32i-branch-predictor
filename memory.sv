`timescale 1ns / 1ps

module memory(
input  logic clk, rst,
input  logic [31:0] OP2M,
input  logic [31:0] PCM_4,
input  logic [31:0] ALU_OpM,
input  logic w_enM, wd_enM, rd_enM,
input  logic [2:0] op_selM,      // funct3 for loads/stores
input  logic [1:0] WBSelM,
input  logic [4:0] RDM,
input  logic [31:0] Instruction_Mem,
`ifdef tracer
    input logic [31:0] Op1M,
    output logic [31:0] Op1W,
    output logic [31:0] Op2W,
    input logic [31:0] current_pc_e,
    output logic [31:0] current_pc_m,
    input logic PC_Muxe,
    output logic PC_Muxm,
    output logic [31:0] mem_w_data,
    output logic [31:0] mem_addr,
`endif

output logic w_enW,
output logic [1:0] WBSelW,
output logic [4:0] RDW,
output logic [31:0] ALU_OpW,
output logic [31:0] PCW_4,
output logic [31:0] memop,      
output logic [31:0] Instruction_WB,
 
output logic [31:0] mem_addr_o,
output logic [31:0] mem_dat_o,
input  logic [31:0] mem_dat_i,  
output logic mem_write_o,
output logic [3:0] mem_wstrb_o,
output logic mem_read_o,
input  logic mem_ack_i
);

logic [3:0] wstrb;
logic [31:0] load_extended;
logic [31:0] word_in;
assign word_in = mem_dat_i;

// -------------------------
// Memory bus connections
// -------------------------
assign mem_addr_o  = ALU_OpM;
assign mem_write_o = wd_enM;
assign mem_read_o  = rd_enM;

// -------------------------
// STORE BYTE-ENABLE LOGIC
// -------------------------
always_comb begin
    wstrb = 4'b0000;    // default
    case (op_selM)
        3'b000: begin // SB
            case(ALU_OpM[1:0])
                2'b00: wstrb = 4'b0001;
                2'b01: wstrb = 4'b0010;
                2'b10: wstrb = 4'b0100;
                2'b11: wstrb = 4'b1000;
            endcase
        end
        3'b001: begin // SH
            if (ALU_OpM[1] == 0) wstrb = 4'b0011;
            else                 wstrb = 4'b1100;
        end
        3'b010: wstrb = 4'b1111; // SW
    endcase
end

assign mem_wstrb_o = wstrb;

logic [31:0] mem_data_aligned;

always_comb begin
    mem_data_aligned = 32'h00000000; // default

    unique case (op_selM)
        3'b000: begin // SB
            case(ALU_OpM[1:0])
                2'b00: mem_data_aligned = {24'b0, OP2M[7:0]};
                2'b01: mem_data_aligned = {16'b0, OP2M[7:0], 8'b0};
                2'b10: mem_data_aligned = {8'b0, OP2M[7:0], 16'b0};
                2'b11: mem_data_aligned = {OP2M[7:0], 24'b0};
            endcase
        end
        3'b001: begin // SH
            if (ALU_OpM[1] == 1'b0)
                mem_data_aligned = {16'b0, OP2M[15:0]};
            else
                mem_data_aligned = {OP2M[15:0], 16'b0};
        end
        3'b010: begin // SW
            mem_data_aligned = OP2M;
        end
        default: mem_data_aligned = 32'h00000000;
    endcase
end

assign mem_dat_o   = mem_data_aligned;



// ===================================================================
// *******************  LOAD EXTENSION LOGIC  ************************
// ===================================================================
always_comb begin
    load_extended = word_in;  // default LW

    if (rd_enM) begin
        unique case (op_selM)

            // -------- LB --------
            3'b000: begin
                case(ALU_OpM[1:0])
                    2'b00: load_extended = {{24{word_in[7]}},  word_in[7:0]};
                    2'b01: load_extended = {{24{word_in[15]}}, word_in[15:8]};
                    2'b10: load_extended = {{24{word_in[23]}}, word_in[23:16]};
                    2'b11: load_extended = {{24{word_in[31]}}, word_in[31:24]};
                endcase
            end

            // -------- LH --------
            3'b001: begin
                if (ALU_OpM[1] == 1'b0)
                    load_extended = {{16{word_in[15]}}, word_in[15:0]};
                else
                    load_extended = {{16{word_in[31]}}, word_in[31:16]};
            end

            // -------- LW --------
            3'b010: load_extended = word_in;

            // -------- LBU --------
            3'b100: begin
                case(ALU_OpM[1:0])
                    2'b00: load_extended = {24'b0, word_in[7:0]};
                    2'b01: load_extended = {24'b0, word_in[15:8]};
                    2'b10: load_extended = {24'b0, word_in[23:16]};
                    2'b11: load_extended = {24'b0, word_in[31:24]};
                endcase
            end

            // -------- LHU --------
            3'b101: begin
                if (ALU_OpM[1] == 1'b0)
                    load_extended = {16'b0, word_in[15:0]};
                else
                    load_extended = {16'b0, word_in[31:16]};
            end

            default: load_extended = 32'h00000000;

        endcase
    end
end


always @(posedge clk or negedge rst) begin
    if (!rst) begin
        w_enW <= 1'b0;
        WBSelW <= 2'b11;
        RDW <= 5'h00;
        PCW_4 <= 32'h00000000;
        ALU_OpW <= 32'h00000000;
        memop <= 32'h00000000;
        Instruction_WB <= 32'h00000000;
        `ifdef tracer
            Op1W <= 32'h00000000;
            Op2W <= 32'h00000000;
            current_pc_m <= 32'h80000000;
            mem_w_data <= 32'h00000000;
            mem_addr <= 32'h00000000;
            PC_Muxm <= 1'b0;
        `endif
    end
    else begin
        w_enW <= w_enM;
        WBSelW <= WBSelM;
        RDW <= RDM;
        PCW_4 <= PCM_4;
        ALU_OpW <= ALU_OpM;
        memop <= load_extended;
        `ifdef tracer
                    Op1W <= Op1M;
                    Op2W <= OP2M;
                    current_pc_m <= current_pc_e;
                    mem_w_data <= OP2M;
                    mem_addr <= ALU_OpM;
                    PC_Muxm <= PC_Muxe;
        `endif
        Instruction_WB <= Instruction_Mem;
    end
end

endmodule
