// Single-entry 512-bit dirty L1D victim buffer retained until WACK.
// Key parameters: LINE_ADDR_W (26), LINE_W (512), BEAT_W (128).
// Invariants:
// - A queued dirty WriteBack victim (M or O) remains valid in this buffer until
//   the 1-cycle WACK pulse completes the transaction (INV21).
// - Parallel AC snoop tag lookup covers this buffer alongside active L1D SRAM
//   (RACE04): ReadShared downgrades M->O and forwards 4 CD beats (PD=0, DT=1);
//   ReadUnique/CleanInvalid transfers dirty ownership once (PD=1, DT=1) and
//   transitions local snoop visibility to I while retaining payload until WACK
//   so a Late WriteBack still drains its 4 W beats cleanly (RACE02, L1D27).
`timescale 1ns / 1ps
`include "ace_defines.vh"

module l1d_victim_buffer #(
    parameter integer LINE_ADDR_W = 26,
    parameter integer LINE_W = 512,
    parameter integer BEAT_W = `ACE_DATA_W
) (
    input clk,
    input rst_n,

    // Victim allocation from L1D replacement (dirty M or O lines only)
    input alloc_valid,
    output alloc_ready,
    input [LINE_ADDR_W-1:0] alloc_line_addr,
    input [2:0] alloc_moesi_state,
    input [LINE_W-1:0] alloc_line_data,

    // ACE WriteBack readout and WACK release
    output victim_valid,
    output [LINE_ADDR_W-1:0] victim_line_addr,
    output [2:0] victim_moesi_state,
    output [LINE_W-1:0] victim_line_data,
    input [1:0] w_beat_idx,
    output [BEAT_W-1:0] w_beat_data,
    output victim_invalidated_by_snoop,
    input wack_pulse,

    // Parallel AC snoop tag comparison and state update
    input [LINE_ADDR_W-1:0] snoop_line_addr,
    input [3:0] snoop_ac_op,
    input snoop_apply,
    output snoop_hit,
    output [4:0] snoop_crresp,
    output [LINE_W-1:0] snoop_line_data,
    input [1:0] cd_beat_idx,
    output [BEAT_W-1:0] cd_beat_data
);

    // -------------------------------------------------------------------------
    // Registered victim record (held until wack_pulse)
    // -------------------------------------------------------------------------
    reg buf_valid_q;
    reg [LINE_ADDR_W-1:0] buf_addr_q;
    reg [2:0] buf_moesi_q;
    reg [LINE_W-1:0] buf_data_q;
    reg buf_snoop_inv_q;

    assign alloc_ready = !buf_valid_q;
    assign victim_valid = buf_valid_q;
    assign victim_line_addr = buf_addr_q;
    assign victim_moesi_state = buf_moesi_q;
    assign victim_line_data = buf_data_q;
    assign victim_invalidated_by_snoop = buf_snoop_inv_q;

    assign w_beat_data = buf_data_q[w_beat_idx*BEAT_W+:BEAT_W];

    // -------------------------------------------------------------------------
    // Combinational snoop hit and CRRESP generation
    // -------------------------------------------------------------------------
    wire state_is_coherent = (buf_moesi_q == `ACE_MOESI_M) || (buf_moesi_q == `ACE_MOESI_O);
    assign snoop_hit = buf_valid_q && state_is_coherent && (buf_addr_q == snoop_line_addr);
    assign snoop_line_data = buf_data_q;
    assign cd_beat_data = buf_data_q[cd_beat_idx*BEAT_W+:BEAT_W];

    wire was_unique = (buf_moesi_q == `ACE_MOESI_M);
    reg [4:0] crresp_r;
    reg [2:0] next_snoop_moesi;
    reg snoop_causes_inv;

    always @(*) begin
        crresp_r = `ACE_CRRESP_INVALID;
        next_snoop_moesi = buf_moesi_q;
        snoop_causes_inv = 1'b0;

        if (snoop_hit) begin
            case (snoop_ac_op)
                `ACE_AC_READ_SHARED: begin
                    // Retain dirty ownership as O; forward 4 CD beats with PD=0, DT=1.
                    crresp_r = `ACE_CRRESP_CLEAN_SHARED_FORWARD;
                    next_snoop_moesi = `ACE_MOESI_O;
                    snoop_causes_inv = 1'b0;
                end
                `ACE_AC_READ_UNIQUE, `ACE_AC_CLEAN_INVALID: begin
                    // Transfer dirty responsibility (PD=1, DT=1) and mark snoop-invalidated.
                    crresp_r = (was_unique ? `ACE_CRRESP_WU_MASK : 5'b00000) |
                               `ACE_CRRESP_PD_MASK | `ACE_CRRESP_DT_MASK;
                    next_snoop_moesi = `ACE_MOESI_I;
                    snoop_causes_inv = 1'b1;
                end
                `ACE_AC_MAKE_INVALID: begin
                    crresp_r = was_unique ? `ACE_CRRESP_UNIQUE_INVALID : `ACE_CRRESP_INVALID;
                    next_snoop_moesi = `ACE_MOESI_I;
                    snoop_causes_inv = 1'b1;
                end
                default: begin
                    crresp_r = `ACE_CRRESP_INVALID;
                end
            endcase
        end
    end

    assign snoop_crresp = crresp_r;

    // -------------------------------------------------------------------------
    // Sequential lifecycle and intervening-snoop state transitions
    // -------------------------------------------------------------------------
    always @(posedge clk or negedge rst_n) begin
        if (!rst_n) begin
            buf_valid_q <= 1'b0;
            buf_addr_q <= {LINE_ADDR_W{1'b0}};
            buf_moesi_q <= `ACE_MOESI_I;
            buf_data_q <= {LINE_W{1'b0}};
            buf_snoop_inv_q <= 1'b0;
        end else begin
            if (wack_pulse && buf_valid_q) begin
                buf_valid_q <= 1'b0;
                buf_moesi_q <= `ACE_MOESI_I;
                buf_snoop_inv_q <= 1'b0;
            end else if (alloc_valid && alloc_ready) begin
                buf_valid_q <= 1'b1;
                buf_addr_q <= alloc_line_addr;
                buf_moesi_q <= alloc_moesi_state;
                buf_data_q <= alloc_line_data;
                buf_snoop_inv_q <= 1'b0;
            end else if (snoop_apply && snoop_hit) begin
                buf_moesi_q <= next_snoop_moesi;
                if (snoop_causes_inv) begin
                    buf_snoop_inv_q <= 1'b1;
                end
            end
        end
    end

endmodule
