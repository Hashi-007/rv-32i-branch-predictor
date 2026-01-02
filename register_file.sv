`timescale 1ns/1ps

module register_file #(
    parameter int REGF_WIDTH = 32
)(
    input  logic                  clk,
    input  logic                  w_en,
    input  logic [4:0]            rs1,
    input  logic [4:0]            rs2,
    input  logic [4:0]            rd,
    input  logic [REGF_WIDTH-1:0] data_w,
    output logic [REGF_WIDTH-1:0] Op1,
    output logic [REGF_WIDTH-1:0] Op2
);

    logic [REGF_WIDTH-1:0] regs [0:31];

    // init to 0 for sim (prevents Xs)
    integer i;
    initial begin
        for (i = 0; i < 32; i++) regs[i] = '0;
    end

    // Write on posedge
    always_ff @(posedge clk) begin
        if (w_en && (rd != 5'd0))
            regs[rd] <= data_w;
        regs[5'd0] <= '0;  // x0 hard-wired to 0
    end

    // Read with write-first bypass (combinational)
    always_comb begin
        // default reads
        Op1 = (rs1 == 5'd0) ? '0 : regs[rs1];
        Op2 = (rs2 == 5'd0) ? '0 : regs[rs2];

        // bypass if reading what we are writing this cycle
        if (w_en && (rd != 5'd0) && (rd == rs1)) Op1 = data_w;
        if (w_en && (rd != 5'd0) && (rd == rs2)) Op2 = data_w;
    end

endmodule