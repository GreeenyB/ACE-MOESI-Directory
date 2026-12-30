// Per-core ACE snoop responder (AC, CR, CD) covering active L1D SRAM and victim buffer.
// Key parameters: ADDR_W (32), LINE_ADDR_W (26), INDEX_W (4), TAG_W (22), NUM_WAYS (4).
// Invariants:
// - ACREADY, CRVALID, and CDVALID are pure registered FSM decodes with zero
//   combinational or sequential dependency on ARREADY or AWREADY (INV10, INV11).
// - Performs a 1-cycle synchronous SRAM tag/data lookup before asserting ACREADY
//   so mon_local_moesi_state is exact at the ACVALID && ACREADY handshake.
// - CDVALID asserts strictly after CRVALID && CRREADY completes, streaming 4
//   128-bit beats with CDLAST on beat 4 whenever DataTransfer=1 (INV06, INV08).
// - ReadShared hits on E, M, or O uniformly assert DataTransfer=1 (INV15).
// - Holds in SNP_IDLE when block_snoop_resp=1 during same-line AMO RMW (INV26).
`timescale 1ns / 1ps
`include "ace_defines.vh"

module l1d_snoop #(
    parameter integer ADDR_W = `ACE_ADDR_W,
    parameter integer LINE_ADDR_W = 26,
    parameter integer INDEX_W = 4,
    parameter integer TAG_W = 22,
    parameter integer NUM_WAYS = 4,
    parameter integer LINE_W = 512,
    parameter integer BEAT_W = `ACE_DATA_W
) (
    input clk,
    input rst_n,

    // ACE snoop channels (AC, CR, CD)
    input [ADDR_W-1:0] s_ace_acaddr,
    input [3:0] s_ace_acsnoop,
    input [2:0] s_ace_acprot,
    input s_ace_acvalid,
    output s_ace_acready,
    output [4:0] s_ace_crresp,
    output s_ace_crvalid,
    input s_ace_crready,
    output [BEAT_W-1:0] s_ace_cddata,
    output s_ace_cdlast,
    output s_ace_cdvalid,
    input s_ace_cdready,

    // SRAM borrow arbitration and AMO same-line holdoff
    input m_sram_write_active,
    input block_snoop_resp,
    output snoop_sram_read_en,
    output [INDEX_W-1:0] snoop_sram_read_idx,
    output [INDEX_W-1:0] snoop_lookup_idx,
    output snoop_busy,

    // Active L1D SRAM tag/data/MOESI lookup and state update
    input [NUM_WAYS*TAG_W-1:0] sram_tags_flat,
    input [NUM_WAYS*3-1:0] sram_moesi_flat,
    input [NUM_WAYS*LINE_W-1:0] sram_lines_flat,
    output sram_snoop_we,
    output [INDEX_W-1:0] sram_snoop_idx,
    output [NUM_WAYS-1:0] sram_snoop_way_onehot,
    output [2:0] sram_snoop_next_moesi,

    // Parallel dirty victim-buffer lookup and state update
    output [LINE_ADDR_W-1:0] vb_snoop_line_addr,
    output [3:0] vb_snoop_ac_op,
    output vb_snoop_apply,
    input vb_snoop_hit,
    input [2:0] vb_victim_moesi_state,
    input [4:0] vb_snoop_crresp,
    input [LINE_W-1:0] vb_snoop_line_data,

    // Notifications to atomic bridge, Late-CU tracker, fault latch, and checker
    output snoop_event_valid,
    output snoop_inv_valid,
    output [3:0] snoop_event_ac_op,
    output [LINE_ADDR_W-1:0] snoop_event_line_addr,
    output [LINE_ADDR_W-1:0] snoop_active_line_addr,
    output [2:0] mon_local_moesi_state,
    output snoop_fault_valid,
    output [4:0] snoop_fault_code
);

    localparam [1:0] SNP_IDLE = 2'd0;
    localparam [1:0] SNP_LOOKUP = 2'd1;
    localparam [1:0] SNP_CR = 2'd2;
    localparam [1:0] SNP_CD = 2'd3;

    reg [1:0] snp_state_q;
    reg [ADDR_W-1:0] snp_addr_q;
    reg [3:0] snp_op_q;
    reg [4:0] snp_crresp_q;
    reg snp_need_cd_q;
    reg [LINE_W-1:0] snp_cd_buf_q;
    reg [1:0] cd_beat_idx_q;
    reg fault_q;
    reg [4:0] fault_code_q;

    wire _unused_ok = &{1'b0, s_ace_acprot, snp_addr_q[5:0]};

    // -------------------------------------------------------------------------
    // Incoming AC request validation and 1-cycle SRAM read borrow
    // -------------------------------------------------------------------------
    wire ac_op_supported = (s_ace_acsnoop == `ACE_AC_READ_SHARED) ||
                           (s_ace_acsnoop == `ACE_AC_READ_UNIQUE) ||
                           (s_ace_acsnoop == `ACE_AC_CLEAN_INVALID) ||
                           (s_ace_acsnoop == `ACE_AC_MAKE_INVALID);
    wire ac_addr_aligned = (s_ace_acaddr[5:0] == 6'b000000);
    wire ac_malformed = s_ace_acvalid && (!ac_op_supported || !ac_addr_aligned);

    assign snoop_sram_read_en = (snp_state_q == SNP_IDLE) && !fault_q && s_ace_acvalid &&
                                !ac_malformed && !block_snoop_resp && !m_sram_write_active;
    assign snoop_sram_read_idx = s_ace_acaddr[6+:INDEX_W];
    assign snoop_busy = (snp_state_q != SNP_IDLE);

    wire [TAG_W-1:0] lookup_tag = snp_addr_q[ADDR_W-1:6+INDEX_W];
    wire [INDEX_W-1:0] lookup_idx = snp_addr_q[6+:INDEX_W];
    wire [LINE_ADDR_W-1:0] lookup_line_addr = snp_addr_q[ADDR_W-1:6];

    assign snoop_lookup_idx = lookup_idx;
    assign snoop_active_line_addr = (snp_state_q == SNP_IDLE) ? s_ace_acaddr[ADDR_W-1:6]
                                                              : lookup_line_addr;

    // -------------------------------------------------------------------------
    // Active SRAM and parallel victim-buffer snoop tag comparison (SNP_LOOKUP)
    // -------------------------------------------------------------------------
    reg [NUM_WAYS-1:0] sram_way_hit;
    reg [2:0] sram_hit_moesi;
    reg [LINE_W-1:0] sram_hit_line;
    integer w;

    always @(*) begin
        sram_way_hit   = {NUM_WAYS{1'b0}};
        sram_hit_moesi = `ACE_MOESI_I;
        sram_hit_line  = {LINE_W{1'b0}};

        for (w = 0; w < NUM_WAYS; w = w + 1) begin
            if ((sram_moesi_flat[w*3+:3] != `ACE_MOESI_I) &&
                (sram_tags_flat[w*TAG_W+:TAG_W] == lookup_tag)) begin
                sram_way_hit[w] = 1'b1;
                sram_hit_moesi  = sram_moesi_flat[w*3+:3];
                sram_hit_line   = sram_lines_flat[w*LINE_W+:LINE_W];
            end
        end
    end

    wire sram_any_hit = |sram_way_hit;

    assign vb_snoop_line_addr = lookup_line_addr;
    assign vb_snoop_ac_op = snp_op_q;

    // Decode active SRAM CRRESP and next MOESI state across L1D07-L1D22.
    reg [4:0] sram_crresp_r;
    reg [2:0] sram_next_moesi_r;

    always @(*) begin
        sram_crresp_r = `ACE_CRRESP_INVALID;
        sram_next_moesi_r = sram_hit_moesi;

        if (sram_any_hit) begin
            case (snp_op_q)
                `ACE_AC_READ_SHARED: begin
                    case (sram_hit_moesi)
                        `ACE_MOESI_S: begin
                            sram_crresp_r = `ACE_CRRESP_CLEAN_SHARED;
                            sram_next_moesi_r = `ACE_MOESI_S;
                        end
                        `ACE_MOESI_E: begin
                            sram_crresp_r = `ACE_CRRESP_CLEAN_SHARED_FORWARD;
                            sram_next_moesi_r = `ACE_MOESI_S;
                        end
                        `ACE_MOESI_M, `ACE_MOESI_O: begin
                            sram_crresp_r = `ACE_CRRESP_CLEAN_SHARED_FORWARD;
                            sram_next_moesi_r = `ACE_MOESI_O;
                        end
                        default: begin
                            sram_crresp_r = `ACE_CRRESP_INVALID;
                            sram_next_moesi_r = `ACE_MOESI_I;
                        end
                    endcase
                end
                `ACE_AC_READ_UNIQUE, `ACE_AC_CLEAN_INVALID: begin
                    sram_next_moesi_r = `ACE_MOESI_I;
                    case (sram_hit_moesi)
                        `ACE_MOESI_S: begin
                            sram_crresp_r = `ACE_CRRESP_INVALID;
                        end
                        `ACE_MOESI_E: begin
                            sram_crresp_r = `ACE_CRRESP_CLEAN_FORWARD;
                        end
                        `ACE_MOESI_M: begin
                            sram_crresp_r = `ACE_CRRESP_DIRTY_FORWARD;
                        end
                        `ACE_MOESI_O: begin
                            sram_crresp_r = `ACE_CRRESP_PD_MASK | `ACE_CRRESP_DT_MASK;
                        end
                        default: begin
                            sram_crresp_r = `ACE_CRRESP_INVALID;
                        end
                    endcase
                end
                `ACE_AC_MAKE_INVALID: begin
                    sram_next_moesi_r = `ACE_MOESI_I;
                    if ((sram_hit_moesi == `ACE_MOESI_E) || (sram_hit_moesi == `ACE_MOESI_M)) begin
                        sram_crresp_r = `ACE_CRRESP_UNIQUE_INVALID;
                    end else begin
                        sram_crresp_r = `ACE_CRRESP_INVALID;
                    end
                end
                default: begin
                    sram_crresp_r = `ACE_CRRESP_INVALID;
                end
            endcase
        end
    end

    wire [4:0] lookup_crresp = sram_any_hit ? sram_crresp_r :
                               (vb_snoop_hit ? vb_snoop_crresp : `ACE_CRRESP_INVALID);
    wire [LINE_W-1:0] lookup_line_data = sram_any_hit ? sram_hit_line : vb_snoop_line_data;

    assign mon_local_moesi_state = (snp_state_q == SNP_LOOKUP) ?
                                   (sram_any_hit ? sram_hit_moesi :
                                    (vb_snoop_hit ? vb_victim_moesi_state : `ACE_MOESI_I)) :
                                   `ACE_MOESI_I;

    wire ac_lookup_fire = (snp_state_q == SNP_LOOKUP) && s_ace_acvalid;
    wire op_is_invalidating = (snp_op_q == `ACE_AC_READ_UNIQUE) ||
                              (snp_op_q == `ACE_AC_CLEAN_INVALID) ||
                              (snp_op_q == `ACE_AC_MAKE_INVALID);

    assign sram_snoop_we = ac_lookup_fire && sram_any_hit;
    assign sram_snoop_idx = lookup_idx;
    assign sram_snoop_way_onehot = sram_way_hit;
    assign sram_snoop_next_moesi = sram_next_moesi_r;

    assign vb_snoop_apply = ac_lookup_fire && !sram_any_hit && vb_snoop_hit;

    assign snoop_event_valid = ac_lookup_fire;
    assign snoop_inv_valid = ac_lookup_fire && op_is_invalidating;
    assign snoop_event_ac_op = snp_op_q;
    assign snoop_event_line_addr = lookup_line_addr;

    // -------------------------------------------------------------------------
    // ACE Snoop Channel Outputs (pure registered state decodes)
    // -------------------------------------------------------------------------
    assign s_ace_acready = (snp_state_q == SNP_LOOKUP);
    assign s_ace_crvalid = (snp_state_q == SNP_CR);
    assign s_ace_crresp = snp_crresp_q;
    assign s_ace_cdvalid = (snp_state_q == SNP_CD);
    assign s_ace_cddata = snp_cd_buf_q[cd_beat_idx_q*BEAT_W+:BEAT_W];
    assign s_ace_cdlast = (cd_beat_idx_q == 2'd3);

    assign snoop_fault_valid = fault_q;
    assign snoop_fault_code = fault_code_q;

`ifdef SIMULATION
    always @(posedge clk) begin
        if (rst_n && (snp_state_q == SNP_LOOKUP) && sram_any_hit && vb_snoop_hit) begin
            $fatal(1, "l1d_snoop: line active simultaneously in SRAM and victim buffer");
        end
    end
`endif

    // -------------------------------------------------------------------------
    // Sequential Snoop FSM
    // -------------------------------------------------------------------------
    always @(posedge clk or negedge rst_n) begin
        if (!rst_n) begin
            snp_state_q <= SNP_IDLE;
            snp_addr_q <= {ADDR_W{1'b0}};
            snp_op_q <= `ACE_AC_READ_SHARED;
            snp_crresp_q <= `ACE_CRRESP_INVALID;
            snp_need_cd_q <= 1'b0;
            snp_cd_buf_q <= {LINE_W{1'b0}};
            cd_beat_idx_q <= 2'd0;
            fault_q <= 1'b0;
            fault_code_q <= `ACE_FAULT_NONE;
        end else begin
            case (snp_state_q)
                SNP_IDLE: begin
                    if (!fault_q && ac_malformed) begin
                        fault_q <= 1'b1;
                        fault_code_q <= !ac_op_supported ?
                        `ACE_FAULT_UNSUPPORTED_ACE
                        : `ACE_FAULT_PROTOCOL;
                    end else if (snoop_sram_read_en) begin
                        snp_addr_q <= s_ace_acaddr;
                        snp_op_q <= s_ace_acsnoop;
                        snp_state_q <= SNP_LOOKUP;
                    end
                end
                SNP_LOOKUP: begin
                    if (s_ace_acvalid) begin
                        snp_crresp_q  <= lookup_crresp;
                        snp_need_cd_q <= ((lookup_crresp & `ACE_CRRESP_DT_MASK) != 5'b00000);
                        snp_cd_buf_q  <= lookup_line_data;
                        cd_beat_idx_q <= 2'd0;
                        snp_state_q   <= SNP_CR;
                    end
                end
                SNP_CR: begin
                    if (s_ace_crready) begin
                        if (snp_need_cd_q) begin
                            snp_state_q <= SNP_CD;
                        end else begin
                            snp_state_q <= SNP_IDLE;
                        end
                    end
                end
                SNP_CD: begin
                    if (s_ace_cdready) begin
                        if (cd_beat_idx_q == 2'd3) begin
                            cd_beat_idx_q <= 2'd0;
                            snp_state_q   <= SNP_IDLE;
                        end else begin
                            cd_beat_idx_q <= cd_beat_idx_q + 2'd1;
                        end
                    end
                end
                default: begin
                    snp_state_q <= SNP_IDLE;
                end
            endcase
        end
    end

endmodule
