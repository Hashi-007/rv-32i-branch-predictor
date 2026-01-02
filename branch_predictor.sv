`timescale 1ns / 1ps
// Simple direct-mapped BTB + 2-bit BHT branch predictor.
//

module branch_predictor #(
    parameter int IDX_BITS     = 6,    // 64 entries default
    parameter bit PREDICT_JAL  = 1'b1  // keep JAL prediction on; set 0 for debug
) (
    input  logic        clk,
    input  logic        rst,      // active-low reset (reset when rst==0)

    // ---- Predict (Fetch) ----
    input  logic [31:0] pc_f,
    output logic        pred_taken_f,
    output logic [31:0] pred_target_f,

    // ---- Update (Execute) ----
    input  logic        upd_valid,
    input  logic [31:0] upd_pc,
    input  logic        upd_is_branch,
    input  logic        upd_is_jal,
    input  logic        upd_taken,
    input  logic [31:0] upd_target
);

    localparam int N       = (1 << IDX_BITS);
    localparam int TAG_LSB = 2 + IDX_BITS;

    // BTB
    logic              btb_valid [N];
    logic [31:TAG_LSB] btb_tag   [N];
    logic [31:0]       btb_tgt   [N];
    logic              btb_isjal [N];

    // BHT: 2-bit saturating counters (00 strong NT, 01 weak NT, 10 weak T, 11 strong T)
    logic [1:0] bht_ctr [N];

    // Index/tag for fetch and update
    logic [IDX_BITS-1:0] idx_f, idx_u;
    logic [31:TAG_LSB]   tag_f, tag_u;

    assign idx_f = pc_f[2 + IDX_BITS - 1 : 2];
    assign tag_f = pc_f[31 : TAG_LSB];

    assign idx_u = upd_pc[2 + IDX_BITS - 1 : 2];
    assign tag_u = upd_pc[31 : TAG_LSB];

    // Helpers (X-safe)
    function automatic logic known1(input logic b);
        known1 = (b === 1'b0) || (b === 1'b1);
    endfunction

    function automatic logic known32(input logic [31:0] v);
        known32 = (^v !== 1'bx);
    endfunction

    // Sat counters
    function automatic logic [1:0] sat_inc(input logic [1:0] x);
        if (x == 2'b11) sat_inc = x;
        else           sat_inc = x + 2'b01;
    endfunction

    function automatic logic [1:0] sat_dec(input logic [1:0] x);
        if (x == 2'b00) sat_dec = x;
        else           sat_dec = x - 2'b01;
    endfunction

    // -------------------------
    // Predict (combinational)
    // -------------------------
    always_comb begin
        // Default: predict not taken, fall-through.
        pred_taken_f  = 1'b0;
        pred_target_f = pc_f + 32'd4;

        // If PC is unknown, do nothing fancy.
        if (!known32(pc_f)) begin
            pred_taken_f  = 1'b0;
            pred_target_f = 32'h0000_0000;
        end
        else begin
            // BTB hit only if valid is known-1, tag compare is exact (===), and target is known.
            if ((btb_valid[idx_f] === 1'b1) &&
                (btb_tag[idx_f]   === tag_f) &&
                known32(btb_tgt[idx_f])) begin

                // We always *have* a target on a BTB hit
                pred_target_f = btb_tgt[idx_f];

                // JAL entries: predict taken only if enabled and type bit is known-1
                if (PREDICT_JAL && (btb_isjal[idx_f] === 1'b1)) begin
                    pred_taken_f = 1'b1;
                end
                // Branch entries: taken if MSB of counter is known-1
                else begin
                    // If counter is X for some reason, treat as NOT taken (safe default)
                    if (known1(bht_ctr[idx_f][1]))
                        pred_taken_f = (bht_ctr[idx_f][1] === 1'b1);
                    else
                        pred_taken_f = 1'b0;
                end
            end
        end
    end

    // -------------------------
    // Update (sequential)
    // -------------------------
    integer i;
    always_ff @(posedge clk or negedge rst) begin
        if (!rst) begin
            for (i = 0; i < N; i = i + 1) begin
                btb_valid[i] <= 1'b0;
                btb_tag[i]   <= '0;
                btb_tgt[i]   <= 32'h0000_0000;
                btb_isjal[i] <= 1'b0;
                bht_ctr[i]   <= 2'b01; // weakly not-taken
            end
        end else begin
            // Only train if all the update controls are sane.
            if ((upd_valid === 1'b1) &&
                known32(upd_pc) &&
                known32(upd_target) &&
                known1(upd_is_branch) &&
                known1(upd_is_jal)) begin

                // --- BHT update ---
                // For JAL: force strong taken.
                if (upd_is_jal === 1'b1) begin
                    bht_ctr[idx_u] <= 2'b11;
                end
                // For conditional branches: update only if upd_taken is known.
                else if (upd_is_branch === 1'b1) begin
                    if (known1(upd_taken)) begin
                        bht_ctr[idx_u] <= (upd_taken === 1'b1) ? sat_inc(bht_ctr[idx_u])
                                                              : sat_dec(bht_ctr[idx_u]);
                    end
                    // else: don't touch counter if upd_taken is X
                end

                // --- BTB allocate/update ---
                // Allocate only for branches or jal, with correct type bit.
                if ((upd_is_jal === 1'b1) || (upd_is_branch === 1'b1)) begin
                    btb_valid[idx_u] <= 1'b1;
                    btb_tag[idx_u]   <= tag_u;
                    btb_tgt[idx_u]   <= upd_target;
                    btb_isjal[idx_u] <= upd_is_jal; // 1 for JAL, 0 for branch
                end
            end
        end
    end

endmodule