`timescale 1ns / 1ps

module imm_gen(
    input  logic [31:0] imm,
    input  logic [2:0]  IMMSel,
    output logic [31:0] immediate
);

    // Build each immediate exactly per RISC-V spec, then sign-extend via $signed.
    logic signed [31:0] imm_i, imm_s, imm_b, imm_u, imm_j;

    always_comb begin
        // I-type: imm[31:20]
        imm_i = $signed({{20{imm[31]}}, imm[31:20]});

        // S-type: imm[31:25|11:7]
        imm_s = $signed({{20{imm[31]}}, imm[31:25], imm[11:7]});

        // B-type: imm[31|7|30:25|11:8|0]
        // bits: [12|11|10:5|4:1|0]
        imm_b = $signed({{19{imm[31]}}, imm[31], imm[7], imm[30:25], imm[11:8], 1'b0});

        // U-type: imm[31:12] << 12 (no sign-extend needed; but keep as signed container ok)
        imm_u = {imm[31:12], 12'b0};

        // J-type (JAL): imm[31|19:12|20|30:21|0]
        // bits: [20|19:12|11|10:1|0]
        imm_j = $signed({{11{imm[31]}}, imm[31], imm[19:12], imm[20], imm[30:21], 1'b0});

        case (IMMSel)
            3'b001: immediate = imm_i; // I-type
            3'b000: immediate = imm_s; // S-type
            3'b011: immediate = imm_b; // B-type
            3'b100: immediate = imm_u; // U-type
            3'b010: immediate = imm_j; // J-type (JAL)
            default: immediate = imm_i;
        endcase
    end

endmodule