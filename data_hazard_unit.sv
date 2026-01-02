`timescale 1ns / 1ps

module data_hazard_unit(
    input  logic [4:0] RS1E,
    input  logic [4:0] RS2E,
    input  logic [4:0] RDM,
    input  logic [4:0] RDW,
    input  logic [4:0] RDE,
    input  logic [4:0] RS1D,
    input  logic [4:0] RS2D,
    input  logic       redirect,
    input  logic       w_enW, w_enM, rd_en,
    output logic [1:0] Forward_A,
    output logic [1:0] Forward_B,
    output logic       Stall,
    output logic       Flush
);

    always_comb begin
        // defaults
        Forward_A = 2'b00;
        Forward_B = 2'b00;
        Stall     = 1'b0;
        Flush     = 1'b0;

        // -------------------------
        // X-safe redirect -> flush
        // -------------------------
        Flush = (redirect === 1'b1);

        // -------------------------
        // Forwarding to EX stage
        // Priority: MEM over WB
        // Guard: destination reg must not be x0
        // Use === to avoid Xs enabling forwarding
        // -------------------------
        if ((w_enM === 1'b1) && (RDM != 5'd0) && (RDM == RS1E))
            Forward_A = 2'b10;
        else if ((w_enW === 1'b1) && (RDW != 5'd0) && (RDW == RS1E))
            Forward_A = 2'b01;

        if ((w_enM === 1'b1) && (RDM != 5'd0) && (RDM == RS2E))
            Forward_B = 2'b10;
        else if ((w_enW === 1'b1) && (RDW != 5'd0) && (RDW == RS2E))
            Forward_B = 2'b01;

        // -------------------------
        // Load-use stall (ID depends on load in EX)
        // rd_en should mean "this EX instruction is a LOAD"
        // Stall IF/ID, bubble ID/EX (your decode does that)
        // -------------------------
        if ((rd_en === 1'b1) && (RDE != 5'd0)) begin
            if (((RS1D != 5'd0) && (RS1D == RDE)) ||
                ((RS2D != 5'd0) && (RS2D == RDE))) begin
                Stall = 1'b1;
            end
        end
    end

endmodule