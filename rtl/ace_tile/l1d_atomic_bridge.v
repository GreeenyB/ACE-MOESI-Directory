// Per-core RV32A LR.W/SC.W reservation tracker and AMO* snoop holdoff bridge.
// Key parameters: ADDR_W (32), LINE_ADDR_W (26).
// Invariants:
// - LR.W sets a per-core reservation on a word-aligned coherent load (L1D29).
// - Reservation clears ONLY on SC.W completion, invalidating snoops (ReadUnique,
//   CleanInvalid, MakeInvalid) to the reserved 64B line, local Evict/WriteBack
//   of the reserved 64B line, or explicit cpu_flush (INV24).
// - ReadShared downgrades (E->S, M->O, O->O) and other-line snoops NEVER clear
//   the reservation (INV25, RACE05).
// - SC.W with an invalid/lost reservation (including post-Late-CleanUnique)
//   fails locally (sc_fail_local=1, sc_result_word=32'd1) without issuing
//   ReadUnique or mutating memory (L1D32).
// - An AMO* that has acquired M holds off newly arriving same-line CR/CD snoop
//   responses until amo_rmw_commit (INV26, RACE06).
`timescale 1ns / 1ps
`include "ace_defines.vh"

module l1d_atomic_bridge #(
    parameter integer ADDR_W = `ACE_ADDR_W,
    parameter integer LINE_ADDR_W = 26
) (
    input clk,
    input rst_n,

    // Reservation set and SC.W evaluation
    input cpu_flush,
    input lr_commit,
    input [ADDR_W-1:0] lr_addr,
    input sc_req,
    input [ADDR_W-1:0] sc_addr,
    input [2:0] sc_line_moesi,
    input sc_commit,

    // Coherence snoop and local replacement notifications
    input snoop_valid,
    input [3:0] snoop_ac_op,
    input [LINE_ADDR_W-1:0] snoop_line_addr,
    input local_evict_valid,
    input [LINE_ADDR_W-1:0] local_evict_line_addr,

    // Reservation status, SC.W control, and checker telemetry
    output reservation_valid,
    output [ADDR_W-3:0] reservation_word_addr,
    output sc_hit,
    output sc_need_upgrade,
    output sc_can_write_now,
    output sc_fail_local,
    output [31:0] sc_result_word,
    output reg mon_clear_valid,
    output reg [1:0] mon_clear_cause,

    // AMO* local read-modify-write snoop holdoff
    input amo_acquire_m,
    input [LINE_ADDR_W-1:0] amo_line_addr,
    input amo_rmw_commit,
    input incoming_ac_valid,
    input [LINE_ADDR_W-1:0] incoming_ac_line_addr,
    output amo_lock_active,
    output block_snoop_resp
);

    // -------------------------------------------------------------------------
    // LR.W / SC.W reservation state and combinational SC classification
    // -------------------------------------------------------------------------
    reg res_valid_q;
    reg [ADDR_W-3:0] res_word_addr_q;

    wire [LINE_ADDR_W-1:0] res_line_addr = res_word_addr_q[ADDR_W-3:4];
    wire lr_word_aligned = (lr_addr[1:0] == 2'b00);
    wire sc_word_aligned = (sc_addr[1:0] == 2'b00);

    assign reservation_valid = res_valid_q;
    assign reservation_word_addr = res_word_addr_q;

    assign sc_hit = res_valid_q && sc_word_aligned && (res_word_addr_q == sc_addr[ADDR_W-1:2]) &&
                    (sc_line_moesi != `ACE_MOESI_I);

    assign sc_need_upgrade = sc_req && sc_hit &&
                             ((sc_line_moesi == `ACE_MOESI_S) || (sc_line_moesi == `ACE_MOESI_O));

    assign sc_can_write_now = sc_req && sc_hit &&
                              ((sc_line_moesi == `ACE_MOESI_E) || (sc_line_moesi == `ACE_MOESI_M));

    assign sc_fail_local = sc_req && !sc_hit;
    assign sc_result_word = sc_hit ? 32'd0 : 32'd1;

    // Invalidating snoops clear same-line reservations; ReadShared never does.
    wire snoop_is_invalidating = (snoop_ac_op == `ACE_AC_READ_UNIQUE) ||
                                 (snoop_ac_op == `ACE_AC_CLEAN_INVALID) ||
                                 (snoop_ac_op == `ACE_AC_MAKE_INVALID);

    wire clear_by_snoop = res_valid_q && snoop_valid && snoop_is_invalidating &&
                          (snoop_line_addr == res_line_addr);
    wire clear_by_evict = res_valid_q && local_evict_valid &&
                          (local_evict_line_addr == res_line_addr);
    wire clear_by_sc = res_valid_q && sc_commit;
    wire clear_by_flush = res_valid_q && cpu_flush;

    always @(posedge clk or negedge rst_n) begin
        if (!rst_n) begin
            res_valid_q <= 1'b0;
            res_word_addr_q <= {(ADDR_W - 2) {1'b0}};
            mon_clear_valid <= 1'b0;
            mon_clear_cause <= `ACE_RSV_CLEAR_INV_SNOOP;
        end else begin
            mon_clear_valid <= 1'b0;

            if (clear_by_snoop) begin
                res_valid_q <= 1'b0;
                mon_clear_valid <= 1'b1;
                mon_clear_cause <= `ACE_RSV_CLEAR_INV_SNOOP;
            end else if (clear_by_evict || clear_by_flush) begin
                res_valid_q <= 1'b0;
                mon_clear_valid <= 1'b1;
                mon_clear_cause <= `ACE_RSV_CLEAR_LOCAL_EVICT;
            end else if (clear_by_sc) begin
                res_valid_q <= 1'b0;
                mon_clear_valid <= 1'b1;
                mon_clear_cause <= `ACE_RSV_CLEAR_SC_COMPLETE;
            end else if (lr_commit && lr_word_aligned) begin
                res_valid_q <= 1'b1;
                res_word_addr_q <= lr_addr[ADDR_W-1:2];
            end
        end
    end

    // -------------------------------------------------------------------------
    // AMO* M-state RMW snoop holdoff (blocks CR/CD only on same 64-byte line)
    // -------------------------------------------------------------------------
    reg amo_lock_q;
    reg [LINE_ADDR_W-1:0] amo_line_q;

    always @(posedge clk or negedge rst_n) begin
        if (!rst_n) begin
            amo_lock_q <= 1'b0;
            amo_line_q <= {LINE_ADDR_W{1'b0}};
        end else begin
            if (amo_rmw_commit) begin
                amo_lock_q <= 1'b0;
            end else if (amo_acquire_m) begin
                amo_lock_q <= 1'b1;
                amo_line_q <= amo_line_addr;
            end
        end
    end

    wire [LINE_ADDR_W-1:0] effective_amo_line = amo_lock_q ? amo_line_q : amo_line_addr;
    assign amo_lock_active = (amo_lock_q || amo_acquire_m) && !amo_rmw_commit;
    assign block_snoop_resp = amo_lock_active && incoming_ac_valid &&
                              (incoming_ac_line_addr == effective_amo_line);

endmodule
