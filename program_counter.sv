`timescale 1ns/1ps

module program_counter #(
    parameter logic [31:0] PROG_VALUE = 32'hFFFF_FFFF  // keep for compatibility
)(
    input  logic        clk,
    input  logic        rst,      // active-low reset
    input  logic        Stall,
    input  logic [31:0] PC_in,
    output logic [31:0] PC_Value
);

    always @(posedge clk or negedge rst) begin
        if (!rst)
            PC_Value <= 32'h8000_0000;
        else if (!Stall)
            PC_Value <= PC_in;   // do NOT clamp to PROG_VALUE
    end

endmodule