// Four-way 16-set 64-byte MOESI L1D cache controller and 128-bit 8-channel ACE master.
// Key parameters: NUM_CORES (2..8), CORE_ID, ADDR_W (32), DATA_W (32), NUM_WAYS (4), NUM_SETS (16).
// Invariants:
// - Reuses single-port tag_mem (with moesi_we=0), data_mem, cache_replacement (PLRU),
//   and amo_alu while holding local MOESI state in dedicated flip-flops resetting
//   to ACE_MOESI_I (3'd0).
// - Dirty eviction retains payload in l1d_victim_buffer until WACK (INV21); clean
//   eviction retains SRAM snoop visibility until WACK (L1D23-L1D24, RACE01).
// - Late CleanUnique latches invalidation and reissues ReadUnique for stores/AMOs
//   (L1D28, RACE03), while SC.W with lost/invalid reservation fails locally without
//   ReadUnique and clears any active reservation on another address (L1D32).
// - AMO* locks out newly arriving same-line AC snoops from ownership acquisition
//   until M_AMO_WRITE commits to data_mem (INV26, RACE06).
// - All ACE VALID/READY/RACK/WACK outputs derive purely from registered state (INV09-INV11).
`timescale 1ns / 1ps
`include "ace_defines.vh"

module l1d_ace_master #(
    parameter integer NUM_CORES = `ACE_DEFAULT_NUM_CORES,
    parameter integer CORE_ID = 0,
    parameter integer ADDR_W = `ACE_ADDR_W,
    parameter integer DATA_W = 32,
    parameter integer NUM_WAYS = 4,
    parameter integer NUM_SETS = 16
) (
    input clk,
    input rst_n,

    // CPU Stage 1 (EX) SRAM pre-read index and Stage 2 (MEM) coherent request
    input [3:0] s1_index,
    input cpu_flush,
    input s2_req,
    input s2_we,
    input [1:0] s2_size,
    input [ADDR_W-1:0] s2_addr,
    input [DATA_W-1:0] s2_wdata,
    input s2_lr,
    input s2_sc,
    input s2_amo,
    input [3:0] s2_amo_op,
    output reg [DATA_W-1:0] l1d_rdata,
    output l1d_stall,

    // ACE Write Address (AW)
    output [`ACE_AXI_ID_W-1:0] m_ace_awid,
    output [ADDR_W-1:0] m_ace_awaddr,
    output [7:0] m_ace_awlen,
    output [2:0] m_ace_awsize,
    output [1:0] m_ace_awburst,
    output [2:0] m_ace_awsnoop,
    output [1:0] m_ace_awdomain,
    output m_ace_awvalid,
    input m_ace_awready,

    // ACE Write Data (W)
    output [`ACE_DATA_W-1:0] m_ace_wdata,
    output [`ACE_STRB_W-1:0] m_ace_wstrb,
    output m_ace_wlast,
    output m_ace_wvalid,
    input m_ace_wready,

    // ACE Write Response (B)
    input [`ACE_AXI_ID_W-1:0] m_ace_bid,
    input [1:0] m_ace_bresp,
    input m_ace_bvalid,
    output m_ace_bready,

    // ACE Read Address (AR)
    output [`ACE_AXI_ID_W-1:0] m_ace_arid,
    output [ADDR_W-1:0] m_ace_araddr,
    output [7:0] m_ace_arlen,
    output [2:0] m_ace_arsize,
    output [1:0] m_ace_arburst,
    output [3:0] m_ace_arsnoop,
    output [1:0] m_ace_ardomain,
    output m_ace_arvalid,
    input m_ace_arready,

    // ACE Read Data (R)
    input [`ACE_AXI_ID_W-1:0] m_ace_rid,
    input [`ACE_DATA_W-1:0] m_ace_rdata,
    input [3:0] m_ace_rresp,
    input m_ace_rlast,
    input m_ace_rvalid,
    output m_ace_rready,

    // ACE Snoop Address (AC), Snoop Response (CR), Snoop Data (CD)
    input [ADDR_W-1:0] s_ace_acaddr,
    input [3:0] s_ace_acsnoop,
    input [2:0] s_ace_acprot,
    input s_ace_acvalid,
    output s_ace_acready,
    output [4:0] s_ace_crresp,
    output s_ace_crvalid,
    input s_ace_crready,
    output [`ACE_DATA_W-1:0] s_ace_cddata,
    output s_ace_cdlast,
    output s_ace_cdvalid,
    input s_ace_cdready,

    // ACE Read / Write Acknowledges
    output m_ace_rack,
    output m_ace_wack,

    // Deterministic fault & checker / ILA telemetry
    output l1d_fault_valid,
    output [4:0] l1d_fault_code,
    output [2:0] mon_local_moesi_state,
    output mon_reservation_valid,
    output mon_reservation_clear_valid,
    output [1:0] mon_reservation_clear_cause,
    output mon_amo_active,
    output mon_amo_commit,
    output mon_same_line_snoop_valid
);

    localparam integer INDEX_W = $clog2(NUM_SETS);
    localparam integer WORD_OFF_W = 4;
    localparam integer BYTE_OFF_W = 2;
    localparam integer LINE_ADDR_W = ADDR_W - WORD_OFF_W - BYTE_OFF_W;
    localparam integer TAG_W = LINE_ADDR_W - INDEX_W;
    localparam integer LINE_W = 512;
    localparam integer BEAT_W = `ACE_DATA_W;
    localparam [31:0] CORE_ID_U32 = CORE_ID;
    localparam [31:0] NUM_CORES_U32 = NUM_CORES;

    localparam [3:0] M_CHECK = 4'd0;
    localparam [3:0] M_AW_REQ = 4'd1;
    localparam [3:0] M_W_DATA = 4'd2;
    localparam [3:0] M_B_WAIT = 4'd3;
    localparam [3:0] M_WACK = 4'd4;
    localparam [3:0] M_AR_REQ = 4'd5;
    localparam [3:0] M_R_WAIT = 4'd6;
    localparam [3:0] M_RACK_INSTALL = 4'd7;
    localparam [3:0] M_AMO_CALC = 4'd8;
    localparam [3:0] M_AMO_WRITE = 4'd9;
    localparam [3:0] M_FINISH_READ = 4'd10;
    localparam [3:0] M_FINISH_WRITE = 4'd11;
    localparam [3:0] M_FAULT = 4'd12;

    wire [`ACE_AXI_ID_W-1:0] core_axi_id = CORE_ID_U32[`ACE_AXI_ID_W-1:0];

    // -------------------------------------------------------------------------
    // Dedicated flip-flop MOESI state array (resets to ACE_MOESI_I = 3'd0)
    // Indexed as (way * NUM_SETS + set_idx) for strict Verilog-2001 compliance.
    // -------------------------------------------------------------------------
    reg [2:0] moesi_state_q[0:(NUM_WAYS*NUM_SETS)-1];

    reg [3:0] m_state_q;
    reg sram_clobbered_q;
    reg [NUM_WAYS-1:0] req_way_q;
    reg [LINE_ADDR_W-1:0] evict_line_addr_q;
    reg [2:0] awsnoop_q;
    reg [3:0] arsnoop_q;
    reg is_upgrade_q;
    reg cu_snoop_inv_q;
    reg [1:0] w_beat_idx_q;
    reg [1:0] r_beat_idx_q;
    reg rresp_is_shared_q;
    reg [LINE_W-1:0] refill_buf_q;
    reg [DATA_W-1:0] fill_rdata_q;
    reg [DATA_W-1:0] amo_old_word_q;
    reg [DATA_W-1:0] amo_new_word_q;
    reg master_fault_q;
    reg [4:0] master_fault_code_q;

    // -------------------------------------------------------------------------
    // Stage 2 address decode and store lane alignment
    // -------------------------------------------------------------------------
    wire [TAG_W-1:0] s2_tag = s2_addr[ADDR_W-1:6+INDEX_W];
    wire [INDEX_W-1:0] s2_index = s2_addr[6+:INDEX_W];
    wire [WORD_OFF_W-1:0] s2_word_off = s2_addr[2+:WORD_OFF_W];
    wire [BYTE_OFF_W-1:0] s2_byte_off = s2_addr[0+:BYTE_OFF_W];
    wire [LINE_ADDR_W-1:0] s2_line_addr = s2_addr[ADDR_W-1:6];

    wire is_write_op = s2_we || s2_sc || s2_amo;

    wire [3:0] store_wstrb = (s2_sc || s2_amo || (s2_size == 2'b00)) ? 4'b1111 :
                             (s2_size == 2'b01) ? (4'b0001 << s2_byte_off) :
                                                  (4'b0011 << {s2_byte_off[1], 1'b0});

    wire [DATA_W-1:0] aligned_store_data = (s2_size == 2'b01) ? {4{s2_wdata[7:0]}} :
                                           (s2_size == 2'b10) ? {2{s2_wdata[15:0]}} :
                                                                s2_wdata;

    // -------------------------------------------------------------------------
    // Snoop / Victim Buffer / Atomic Bridge interconnect wires
    // -------------------------------------------------------------------------
    wire snoop_sram_read_en;
    wire [INDEX_W-1:0] snoop_sram_read_idx;
    wire [INDEX_W-1:0] snoop_lookup_idx;
    wire snoop_busy;
    wire sram_snoop_we;
    wire [INDEX_W-1:0] sram_snoop_idx;
    wire [NUM_WAYS-1:0] sram_snoop_way_onehot;
    wire [2:0] sram_snoop_next_moesi;
    wire snoop_event_valid;
    wire snoop_inv_valid;
    wire [3:0] snoop_event_ac_op;
    wire [LINE_ADDR_W-1:0] snoop_event_line_addr;
    wire [LINE_ADDR_W-1:0] snoop_active_line_addr;
    wire snoop_fault_valid;
    wire [4:0] snoop_fault_code;

    wire vb_alloc_ready;
    wire vb_victim_valid;
    wire [LINE_ADDR_W-1:0] vb_victim_line_addr;
    wire [2:0] vb_victim_moesi_state;
    wire [LINE_W-1:0] vb_victim_line_data;
    wire [BEAT_W-1:0] vb_w_beat_data;
    wire vb_invalidated_by_snoop;
    wire [LINE_ADDR_W-1:0] vb_snoop_line_addr;
    wire [3:0] vb_snoop_ac_op;
    wire vb_snoop_apply;
    wire vb_snoop_hit;
    wire [4:0] vb_snoop_crresp;
    wire [LINE_W-1:0] vb_snoop_line_data;
    wire [BEAT_W-1:0] vb_cd_beat_data;

    wire [ADDR_W-3:0] ab_res_word_addr;
    wire sc_hit;
    wire sc_need_upgrade;
    wire sc_can_write_now;
    wire sc_fail_local;
    wire [DATA_W-1:0] sc_result_word;
    wire ab_amo_lock_active;
    wire block_snoop_resp;

    // -------------------------------------------------------------------------
    // SRAM Arrays (4-way tag_mem + data_mem) & PLRU Replacement
    // -------------------------------------------------------------------------
    wire [INDEX_W-1:0] sram_read_index;
    wire [TAG_W-1:0] tag_read[0:NUM_WAYS-1];
    wire [LINE_W-1:0] data_read[0:NUM_WAYS-1];
    wire [NUM_WAYS-1:0] unused_tag_valid;
    wire [2:0] unused_tag_moesi[0:NUM_WAYS-1];

    wire [NUM_WAYS*TAG_W-1:0] sram_tags_flat;
    wire [NUM_WAYS*3-1:0] sram_moesi_snoop_flat;
    wire [NUM_WAYS*3-1:0] sram_moesi_s2_flat;
    wire [NUM_WAYS*LINE_W-1:0] sram_lines_flat;

    reg master_tag_we;
    reg master_refill_we;
    reg master_cpu_we;
    reg [NUM_WAYS-1:0] master_write_way;
    wire [DATA_W-1:0] sram_cpu_din = (m_state_q == M_AMO_WRITE) ? amo_new_word_q
                                                                : aligned_store_data;
    wire [3:0] sram_cpu_wstrb = (m_state_q == M_AMO_WRITE) ? 4'b1111 : store_wstrb;

    genvar g;
    generate
        for (g = 0; g < NUM_WAYS; g = g + 1) begin : ways
            assign sram_tags_flat[g*TAG_W+:TAG_W] = tag_read[g];
            assign sram_moesi_snoop_flat[g*3+:3] =
                moesi_state_q[g*NUM_SETS+{{(32-INDEX_W){1'b0}}, snoop_lookup_idx}];
            assign sram_moesi_s2_flat[g*3+:3] =
                moesi_state_q[g*NUM_SETS+{{(32-INDEX_W){1'b0}}, s2_index}];
            assign sram_lines_flat[g*LINE_W+:LINE_W] = data_read[g];

            tag_mem #(
                .NUM_SETS(NUM_SETS),
                .TAG_W(TAG_W)
            ) u_tag_mem (
                .clk(clk),
                .rst_n(rst_n),
                .tag_we(master_tag_we && master_write_way[g]),
                .moesi_we(1'b0),
                .valid_we(1'b0),
                .read_index(sram_read_index),
                .write_index(s2_index),
                .din_tag(s2_tag),
                .moesi_next_state(3'd0),
                .dout_tag(tag_read[g]),
                .valid(unused_tag_valid[g]),
                .moesi_current_state(unused_tag_moesi[g])
            );

            data_mem #(
                .DATA_W  (DATA_W),
                .NUM_SETS(NUM_SETS)
            ) u_data_mem (
                .clk(clk),
                .read_index(sram_read_index),
                .write_index(s2_index),
                .refill_we(master_refill_we && master_write_way[g]),
                .refill_din(refill_buf_q),
                .cpu_we(master_cpu_we && master_write_way[g]),
                .cpu_din(sram_cpu_din),
                .cpu_wstrb(sram_cpu_wstrb),
                .cpu_offset(s2_word_off),
                .dout(data_read[g])
            );
        end
    endgenerate

    // -------------------------------------------------------------------------
    // CPU Hit / Victim Way Decode & PLRU Replacement
    // -------------------------------------------------------------------------
    reg [NUM_WAYS-1:0] cpu_way_hit;
    reg [2:0] hit_moesi;
    reg [LINE_W-1:0] hit_line;
    reg [2:0] req_way_moesi;
    reg [LINE_W-1:0] req_way_line;
    reg has_invalid_way;
    reg [NUM_WAYS-1:0] first_invalid_way_onehot;
    wire [NUM_WAYS-1:0] plru_way;
    integer k;

    always @(*) begin
        cpu_way_hit = {NUM_WAYS{1'b0}};
        hit_moesi = `ACE_MOESI_I;
        hit_line = {LINE_W{1'b0}};
        req_way_moesi = `ACE_MOESI_I;
        req_way_line = {LINE_W{1'b0}};
        has_invalid_way = 1'b0;
        first_invalid_way_onehot = {NUM_WAYS{1'b0}};

        for (k = 0; k < NUM_WAYS; k = k + 1) begin
            if ((sram_moesi_s2_flat[k*3+:3] != `ACE_MOESI_I) &&
                (sram_tags_flat[k*TAG_W+:TAG_W] == s2_tag)) begin
                cpu_way_hit[k] = 1'b1;
                hit_moesi = sram_moesi_s2_flat[k*3+:3];
                hit_line = sram_lines_flat[k*LINE_W+:LINE_W];
            end
            if (req_way_q[k]) begin
                req_way_moesi = sram_moesi_s2_flat[k*3+:3];
                req_way_line  = sram_lines_flat[k*LINE_W+:LINE_W];
            end
        end

        for (k = NUM_WAYS - 1; k >= 0; k = k - 1) begin
            if (sram_moesi_s2_flat[k*3+:3] == `ACE_MOESI_I) begin
                has_invalid_way = 1'b1;
                first_invalid_way_onehot = (4'b0001 << k);
            end
        end
    end

    wire cpu_any_hit = |cpu_way_hit;
    wire [DATA_W-1:0] hit_word = hit_line[s2_word_off*DATA_W+:DATA_W];
    wire [DATA_W-1:0] req_way_word = req_way_line[s2_word_off*DATA_W+:DATA_W];
    wire [DATA_W-1:0] refill_word = refill_buf_q[s2_word_off*DATA_W+:DATA_W];

    wire [NUM_WAYS-1:0] victim_way_onehot = has_invalid_way ? first_invalid_way_onehot : plru_way;

    reg [2:0] victim_moesi;
    reg [TAG_W-1:0] victim_tag;
    reg [LINE_W-1:0] victim_line;

    always @(*) begin
        victim_moesi = `ACE_MOESI_I;
        victim_tag   = {TAG_W{1'b0}};
        victim_line  = {LINE_W{1'b0}};
        for (k = 0; k < NUM_WAYS; k = k + 1) begin
            if (victim_way_onehot[k]) begin
                victim_moesi = sram_moesi_s2_flat[k*3+:3];
                victim_tag   = sram_tags_flat[k*TAG_W+:TAG_W];
                victim_line  = sram_lines_flat[k*LINE_W+:LINE_W];
            end
        end
    end

    wire victim_is_valid = (victim_moesi != `ACE_MOESI_I);
    wire victim_is_dirty = (victim_moesi == `ACE_MOESI_M) || (victim_moesi == `ACE_MOESI_O);
    wire [LINE_ADDR_W-1:0] victim_line_addr = {victim_tag, s2_index};

    reg plru_we;
    wire [NUM_WAYS-1:0] plru_way_hit = (m_state_q == M_CHECK) ? cpu_way_hit : req_way_q;

    cache_replacement #(
        .N_WAYS (NUM_WAYS),
        .N_LINES(NUM_SETS)
    ) u_replacement (
        .clk(clk),
        .rst_n(rst_n),
        .we(plru_we),
        .way_hit(plru_way_hit),
        .read_addr(s2_index),
        .write_addr(s2_index),
        .way_select(plru_way)
    );

    // -------------------------------------------------------------------------
    // AMO ALU (32-bit combinational compute feeding registered old/new latches)
    // -------------------------------------------------------------------------
    wire [DATA_W-1:0] amo_src_mem = (m_state_q == M_RACK_INSTALL) ? refill_word :
                                    (m_state_q == M_AMO_CALC)     ? req_way_word :
                                                                    hit_word;
    wire [DATA_W-1:0] amo_alu_out;

    amo_alu #(
        .DATA_WIDTH(DATA_W)
    ) u_amo_alu (
        .i_data_from_mem(amo_src_mem),
        .i_data_from_core(s2_wdata),
        .i_amo_op(s2_amo_op),
        .o_amo_alu_result(amo_alu_out)
    );

    // -------------------------------------------------------------------------
    // Read-response error classifier and Late-CleanUnique snoop tracker
    // -------------------------------------------------------------------------
    wire expected_rlast = (arsnoop_q == `ACE_AR_CLEAN_UNIQUE) ? 1'b1 : (r_beat_idx_q == 2'd3);
    wire r_status_err = (m_ace_rresp[1:0] != `ACE_RRESP_OKAY);
    wire r_proto_err = (m_ace_rid != core_axi_id) ||
                       (m_ace_rresp[2] != 1'b0) ||
                       ((arsnoop_q != `ACE_AR_READ_SHARED) && (m_ace_rresp[3] != 1'b0)) ||
                       ((r_beat_idx_q != 2'd0) && (m_ace_rresp[3] != rresp_is_shared_q)) ||
                       (m_ace_rlast != expected_rlast);
    wire r_any_err = r_status_err || r_proto_err;

    wire b_status_err = (m_ace_bresp != `ACE_RRESP_OKAY);
    wire b_proto_err = (m_ace_bid != core_axi_id);

    wire same_line_inv_snoop_now = snoop_inv_valid && (snoop_event_line_addr == s2_line_addr);
    wire cu_snoop_inv_now = cu_snoop_inv_q || (is_upgrade_q && same_line_inv_snoop_now);

    // -------------------------------------------------------------------------
    // Master Datapath Control, Stall, and Atomic/Victim Pulses
    // -------------------------------------------------------------------------
    wire m_check_sram_blocked = snoop_sram_read_en || sram_clobbered_q;
    wire hit_is_writable = cpu_any_hit &&
                           ((hit_moesi == `ACE_MOESI_E) || (hit_moesi == `ACE_MOESI_M));

    reg lr_commit;
    reg sc_commit;
    reg local_evict_valid;
    reg vb_alloc_valid;
    reg vb_wack_pulse;
    reg amo_acquire_m;
    reg amo_rmw_commit;
    reg master_moesi_we;
    reg [NUM_WAYS-1:0] master_moesi_way_onehot;
    reg [2:0] master_moesi_next;
    reg stall_r;

    wire r_final_handshake = (m_state_q == M_R_WAIT) && m_ace_rvalid && m_ace_rready &&
                             m_ace_rlast && !r_any_err;

    always @(*) begin
        l1d_rdata = hit_word;
        stall_r = 1'b1;
        plru_we = 1'b0;
        lr_commit = 1'b0;
        sc_commit = 1'b0;
        local_evict_valid = 1'b0;
        vb_alloc_valid = 1'b0;
        vb_wack_pulse = 1'b0;
        amo_acquire_m = 1'b0;
        amo_rmw_commit = 1'b0;
        master_tag_we = 1'b0;
        master_refill_we = 1'b0;
        master_cpu_we = 1'b0;
        master_write_way = req_way_q;
        master_moesi_we = 1'b0;
        master_moesi_way_onehot = req_way_q;
        master_moesi_next = `ACE_MOESI_I;

        case (m_state_q)
            M_CHECK: begin
                master_write_way = cpu_way_hit;
                master_moesi_way_onehot = cpu_way_hit;

                if (!sram_clobbered_q && !snoop_busy && s2_req && s2_amo && hit_is_writable) begin
                    amo_acquire_m = 1'b1;
                end

                if (snoop_sram_read_en) begin
                    stall_r = 1'b1;
                end else if (!s2_req) begin
                    stall_r = 1'b0;
                end else if (m_check_sram_blocked) begin
                    stall_r = 1'b1;
                end else if (s2_sc && sc_fail_local) begin
                    // L1D32: Local SC.W fail; zero memory/ACE side effects, clear any active reservation.
                    l1d_rdata = 32'd1;
                    sc_commit = mon_reservation_valid;
                    stall_r   = 1'b0;
                end else if (cpu_any_hit) begin
                    if (!is_write_op) begin
                        l1d_rdata = hit_word;
                        plru_we   = 1'b1;
                        lr_commit = s2_lr;
                        stall_r   = 1'b0;
                    end else if (s2_amo) begin
                        stall_r = 1'b1;
                    end else if (s2_sc) begin
                        if (sc_can_write_now) begin
                            master_cpu_we = 1'b1;
                            master_moesi_we = 1'b1;
                            master_moesi_next = `ACE_MOESI_M;
                            plru_we = 1'b1;
                            sc_commit = 1'b1;
                            l1d_rdata = 32'd0;
                            stall_r = 1'b0;
                        end else begin
                            stall_r = 1'b1;
                        end
                    end else begin
                        if (hit_is_writable) begin
                            master_cpu_we = 1'b1;
                            master_moesi_we = 1'b1;
                            master_moesi_next = `ACE_MOESI_M;
                            plru_we = 1'b1;
                            stall_r = 1'b0;
                        end else begin
                            stall_r = 1'b1;
                        end
                    end
                end else begin
                    // Miss: initiate local eviction if chosen victim way is valid.
                    stall_r = 1'b1;
                    if (victim_is_valid) begin
                        local_evict_valid = 1'b1;
                        if (victim_is_dirty && vb_alloc_ready) begin
                            vb_alloc_valid = 1'b1;
                            master_moesi_we = 1'b1;
                            master_moesi_way_onehot = victim_way_onehot;
                            master_moesi_next = `ACE_MOESI_I;
                        end
                    end
                end
            end

            M_WACK: begin
                stall_r = 1'b1;
                if (awsnoop_q == `ACE_AW_WRITE_BACK) begin
                    vb_wack_pulse = 1'b1;
                end else begin
                    master_moesi_we = 1'b1;
                    master_moesi_way_onehot = req_way_q;
                    master_moesi_next = `ACE_MOESI_I;
                end
            end

            M_R_WAIT: begin
                stall_r = 1'b1;
                if (r_final_handshake && s2_amo && !(is_upgrade_q && cu_snoop_inv_now)) begin
                    amo_acquire_m = 1'b1;
                end
            end

            M_RACK_INSTALL: begin
                stall_r = 1'b1;
                if (is_upgrade_q) begin
                    if (!cu_snoop_inv_now) begin
                        master_moesi_we = 1'b1;
                        master_moesi_way_onehot = req_way_q;
                        master_moesi_next = `ACE_MOESI_M;
                    end
                end else begin
                    master_tag_we = 1'b1;
                    master_refill_we = 1'b1;
                    master_write_way = req_way_q;
                    master_moesi_we = 1'b1;
                    master_moesi_way_onehot = req_way_q;
                    master_moesi_next = (arsnoop_q == `ACE_AR_READ_UNIQUE) ? `ACE_MOESI_M :
                                        (rresp_is_shared_q ? `ACE_MOESI_S : `ACE_MOESI_E);
                end
            end

            M_AMO_WRITE: begin
                master_cpu_we = 1'b1;
                master_write_way = req_way_q;
                master_moesi_we = 1'b1;
                master_moesi_way_onehot = req_way_q;
                master_moesi_next = `ACE_MOESI_M;
                plru_we = 1'b1;
                amo_rmw_commit = 1'b1;
                l1d_rdata = amo_old_word_q;
                stall_r = 1'b0;
            end

            M_FINISH_READ: begin
                l1d_rdata = fill_rdata_q;
                plru_we   = 1'b1;
                lr_commit = s2_lr;
                stall_r   = 1'b0;
            end

            M_FINISH_WRITE: begin
                master_write_way = req_way_q;
                if (s2_sc) begin
                    l1d_rdata = sc_result_word;
                    sc_commit = sc_hit ? 1'b1 : mon_reservation_valid;
                    if (sc_hit) begin
                        master_cpu_we = 1'b1;
                        plru_we = 1'b1;
                    end
                end else begin
                    master_cpu_we = 1'b1;
                    plru_we = 1'b1;
                end
                stall_r = 1'b0;
            end

            default: begin
                stall_r = 1'b1;
            end
        endcase
    end

    assign l1d_stall = stall_r;
    assign sram_read_index = snoop_sram_read_en ? snoop_sram_read_idx :
                             (l1d_stall ? s2_index : s1_index);

    wire m_sram_write_active = (m_state_q == M_RACK_INSTALL) ||
                               (m_state_q == M_AMO_WRITE) ||
                               (m_state_q == M_FINISH_READ) ||
                               (m_state_q == M_FINISH_WRITE);

    // -------------------------------------------------------------------------
    // Slice 1 Dirty Victim Buffer, Atomic Bridge, and Slice 2 Snoop Engine
    // -------------------------------------------------------------------------
    l1d_victim_buffer #(
        .LINE_ADDR_W(LINE_ADDR_W),
        .LINE_W(LINE_W),
        .BEAT_W(BEAT_W)
    ) u_victim_buffer (
        .clk(clk),
        .rst_n(rst_n),
        .alloc_valid(vb_alloc_valid),
        .alloc_ready(vb_alloc_ready),
        .alloc_line_addr(victim_line_addr),
        .alloc_moesi_state(victim_moesi),
        .alloc_line_data(victim_line),
        .victim_valid(vb_victim_valid),
        .victim_line_addr(vb_victim_line_addr),
        .victim_moesi_state(vb_victim_moesi_state),
        .victim_line_data(vb_victim_line_data),
        .w_beat_idx(w_beat_idx_q),
        .w_beat_data(vb_w_beat_data),
        .victim_invalidated_by_snoop(vb_invalidated_by_snoop),
        .wack_pulse(vb_wack_pulse),
        .snoop_line_addr(vb_snoop_line_addr),
        .snoop_ac_op(vb_snoop_ac_op),
        .snoop_apply(vb_snoop_apply),
        .snoop_hit(vb_snoop_hit),
        .snoop_crresp(vb_snoop_crresp),
        .snoop_line_data(vb_snoop_line_data),
        .cd_beat_idx(2'd0),
        .cd_beat_data(vb_cd_beat_data)
    );

    wire [2:0] sc_eval_moesi = (m_state_q == M_CHECK) ?
                               (cpu_any_hit ? hit_moesi : `ACE_MOESI_I) :
                               req_way_moesi;

    l1d_atomic_bridge #(
        .ADDR_W(ADDR_W),
        .LINE_ADDR_W(LINE_ADDR_W)
    ) u_atomic_bridge (
        .clk(clk),
        .rst_n(rst_n),
        .cpu_flush(cpu_flush),
        .lr_commit(lr_commit),
        .lr_addr(s2_addr),
        .sc_req(s2_req && s2_sc),
        .sc_addr(s2_addr),
        .sc_line_moesi(sc_eval_moesi),
        .sc_commit(sc_commit),
        .snoop_valid(snoop_event_valid),
        .snoop_ac_op(snoop_event_ac_op),
        .snoop_line_addr(snoop_event_line_addr),
        .local_evict_valid(local_evict_valid),
        .local_evict_line_addr(victim_line_addr),
        .reservation_valid(mon_reservation_valid),
        .reservation_word_addr(ab_res_word_addr),
        .sc_hit(sc_hit),
        .sc_need_upgrade(sc_need_upgrade),
        .sc_can_write_now(sc_can_write_now),
        .sc_fail_local(sc_fail_local),
        .sc_result_word(sc_result_word),
        .mon_clear_valid(mon_reservation_clear_valid),
        .mon_clear_cause(mon_reservation_clear_cause),
        .amo_acquire_m(amo_acquire_m),
        .amo_line_addr(s2_line_addr),
        .amo_rmw_commit(amo_rmw_commit),
        .incoming_ac_valid(s_ace_acvalid),
        .incoming_ac_line_addr(s_ace_acaddr[ADDR_W-1:6]),
        .amo_lock_active(ab_amo_lock_active),
        .block_snoop_resp(block_snoop_resp)
    );

    l1d_snoop #(
        .ADDR_W(ADDR_W),
        .LINE_ADDR_W(LINE_ADDR_W),
        .INDEX_W(INDEX_W),
        .TAG_W(TAG_W),
        .NUM_WAYS(NUM_WAYS),
        .LINE_W(LINE_W),
        .BEAT_W(BEAT_W)
    ) u_snoop (
        .clk(clk),
        .rst_n(rst_n),
        .s_ace_acaddr(s_ace_acaddr),
        .s_ace_acsnoop(s_ace_acsnoop),
        .s_ace_acprot(s_ace_acprot),
        .s_ace_acvalid(s_ace_acvalid),
        .s_ace_acready(s_ace_acready),
        .s_ace_crresp(s_ace_crresp),
        .s_ace_crvalid(s_ace_crvalid),
        .s_ace_crready(s_ace_crready),
        .s_ace_cddata(s_ace_cddata),
        .s_ace_cdlast(s_ace_cdlast),
        .s_ace_cdvalid(s_ace_cdvalid),
        .s_ace_cdready(s_ace_cdready),
        .m_sram_write_active(m_sram_write_active),
        .block_snoop_resp(block_snoop_resp),
        .snoop_sram_read_en(snoop_sram_read_en),
        .snoop_sram_read_idx(snoop_sram_read_idx),
        .snoop_lookup_idx(snoop_lookup_idx),
        .snoop_busy(snoop_busy),
        .sram_tags_flat(sram_tags_flat),
        .sram_moesi_flat(sram_moesi_snoop_flat),
        .sram_lines_flat(sram_lines_flat),
        .sram_snoop_we(sram_snoop_we),
        .sram_snoop_idx(sram_snoop_idx),
        .sram_snoop_way_onehot(sram_snoop_way_onehot),
        .sram_snoop_next_moesi(sram_snoop_next_moesi),
        .vb_snoop_line_addr(vb_snoop_line_addr),
        .vb_snoop_ac_op(vb_snoop_ac_op),
        .vb_snoop_apply(vb_snoop_apply),
        .vb_snoop_hit(vb_snoop_hit),
        .vb_victim_moesi_state(vb_victim_moesi_state),
        .vb_snoop_crresp(vb_snoop_crresp),
        .vb_snoop_line_data(vb_snoop_line_data),
        .snoop_event_valid(snoop_event_valid),
        .snoop_inv_valid(snoop_inv_valid),
        .snoop_event_ac_op(snoop_event_ac_op),
        .snoop_event_line_addr(snoop_event_line_addr),
        .snoop_active_line_addr(snoop_active_line_addr),
        .mon_local_moesi_state(mon_local_moesi_state),
        .snoop_fault_valid(snoop_fault_valid),
        .snoop_fault_code(snoop_fault_code)
    );

    // -------------------------------------------------------------------------
    // ACE Master Channel Assignments (strictly registered-state driven)
    // -------------------------------------------------------------------------
    assign m_ace_awid = core_axi_id;
    assign m_ace_awaddr = {evict_line_addr_q, 6'b000000};
    assign m_ace_awlen = (awsnoop_q == `ACE_AW_EVICT) ? `ACE_AXLEN_DATALESS : `ACE_AXLEN_DATA;
    assign m_ace_awsize = `ACE_AXSIZE;
    assign m_ace_awburst = `ACE_AXBURST_INCR;
    assign m_ace_awsnoop = awsnoop_q;
    assign m_ace_awdomain = `ACE_AXDOMAIN_INNER;
    assign m_ace_awvalid = (m_state_q == M_AW_REQ);

    assign m_ace_wdata = vb_w_beat_data;
    assign m_ace_wstrb = {`ACE_STRB_W{1'b1}};
    assign m_ace_wlast = (w_beat_idx_q == 2'd3);
    assign m_ace_wvalid = (m_state_q == M_W_DATA);

    assign m_ace_bready = (m_state_q == M_B_WAIT);

    assign m_ace_arid = core_axi_id;
    assign m_ace_araddr = {s2_line_addr, 6'b000000};
    assign m_ace_arlen = (arsnoop_q == `ACE_AR_CLEAN_UNIQUE) ?
        `ACE_AXLEN_DATALESS
        : `ACE_AXLEN_DATA;
    assign m_ace_arsize = `ACE_AXSIZE;
    assign m_ace_arburst = `ACE_AXBURST_INCR;
    assign m_ace_arsnoop = arsnoop_q;
    assign m_ace_ardomain = `ACE_AXDOMAIN_INNER;
    assign m_ace_arvalid = (m_state_q == M_AR_REQ);

    assign m_ace_rready = (m_state_q == M_R_WAIT) && !(s2_amo && snoop_busy);

    assign m_ace_rack = (m_state_q == M_RACK_INSTALL);
    assign m_ace_wack = (m_state_q == M_WACK);

    assign l1d_fault_valid = master_fault_q || snoop_fault_valid;
    assign l1d_fault_code = master_fault_q ? master_fault_code_q : snoop_fault_code;

    assign mon_amo_active = ab_amo_lock_active || amo_rmw_commit;
    assign mon_amo_commit = amo_rmw_commit;
    assign mon_same_line_snoop_valid = (snoop_busy || s_ace_acvalid) &&
                                       (snoop_active_line_addr == s2_line_addr);

    wire _unused_ok = &{1'b0, NUM_CORES_U32, unused_tag_valid, unused_tag_moesi[0],
                        unused_tag_moesi[1], unused_tag_moesi[2], unused_tag_moesi[3],
                        vb_victim_valid, vb_victim_line_addr, vb_victim_line_data,
                        vb_invalidated_by_snoop, vb_cd_beat_data, ab_res_word_addr,
                        sc_need_upgrade};

`ifdef SIMULATION
    initial begin
        if (NUM_CORES < 1 || NUM_CORES > `ACE_MAX_CORES) begin
            $fatal(1, "l1d_ace_master: unsupported NUM_CORES=%0d", NUM_CORES);
        end
    end
`endif

    // -------------------------------------------------------------------------
    // Sequential Master FSM and Independent MOESI State Array Updates
    // -------------------------------------------------------------------------
    integer idx;
    integer w_idx;

    always @(posedge clk or negedge rst_n) begin
        if (!rst_n) begin
            for (idx = 0; idx < (NUM_WAYS * NUM_SETS); idx = idx + 1) begin
                moesi_state_q[idx] <= `ACE_MOESI_I;
            end
            m_state_q <= M_CHECK;
            sram_clobbered_q <= 1'b0;
            req_way_q <= 4'b0001;
            evict_line_addr_q <= {LINE_ADDR_W{1'b0}};
            awsnoop_q <= `ACE_AW_EVICT;
            arsnoop_q <= `ACE_AR_READ_SHARED;
            is_upgrade_q <= 1'b0;
            cu_snoop_inv_q <= 1'b0;
            w_beat_idx_q <= 2'd0;
            r_beat_idx_q <= 2'd0;
            rresp_is_shared_q <= 1'b1;
            refill_buf_q <= {LINE_W{1'b0}};
            fill_rdata_q <= {DATA_W{1'b0}};
            amo_old_word_q <= {DATA_W{1'b0}};
            amo_new_word_q <= {DATA_W{1'b0}};
            master_fault_q <= 1'b0;
            master_fault_code_q <= `ACE_FAULT_NONE;
        end else begin
            // Track 1-cycle SRAM clobber whenever snoop borrows read_index.
            sram_clobbered_q <= snoop_sram_read_en;

            // Independent sequential MOESI state updates (Snoop and Master).
            if (sram_snoop_we) begin
                for (w_idx = 0; w_idx < NUM_WAYS; w_idx = w_idx + 1) begin
                    if (sram_snoop_way_onehot[w_idx]) begin
                        moesi_state_q[w_idx*NUM_SETS+{{(32-INDEX_W){1'b0}}, sram_snoop_idx}] <=
                            sram_snoop_next_moesi;
                    end
                end
            end
            if (master_moesi_we) begin
                for (w_idx = 0; w_idx < NUM_WAYS; w_idx = w_idx + 1) begin
                    if (master_moesi_way_onehot[w_idx]) begin
                        moesi_state_q[w_idx*NUM_SETS+{{(32-INDEX_W){1'b0}}, s2_index}] <=
                            master_moesi_next;
                    end
                end
            end

            // Track intervening invalidating snoops during a pending CleanUnique.
            if (is_upgrade_q && same_line_inv_snoop_now &&
                ((m_state_q == M_AR_REQ) || (m_state_q == M_R_WAIT))) begin
                cu_snoop_inv_q <= 1'b1;
            end

            case (m_state_q)
                M_CHECK: begin
                    if (!sram_clobbered_q && !snoop_busy && s2_req && s2_amo && hit_is_writable) begin
                        req_way_q <= cpu_way_hit;
                        amo_old_word_q <= hit_word;
                        amo_new_word_q <= amo_alu_out;
                        m_state_q <= M_AMO_WRITE;
                    end else if (!m_check_sram_blocked && s2_req && !(s2_sc && sc_fail_local)) begin
                        if (cpu_any_hit) begin
                            if (s2_amo) begin
                                if (!hit_is_writable) begin
                                    req_way_q <= cpu_way_hit;
                                    arsnoop_q <= `ACE_AR_CLEAN_UNIQUE;
                                    is_upgrade_q <= 1'b1;
                                    cu_snoop_inv_q <= 1'b0;
                                    m_state_q <= M_AR_REQ;
                                end
                            end else if (is_write_op && !hit_is_writable) begin
                                req_way_q <= cpu_way_hit;
                                arsnoop_q <= `ACE_AR_CLEAN_UNIQUE;
                                is_upgrade_q <= 1'b1;
                                cu_snoop_inv_q <= 1'b0;
                                m_state_q <= M_AR_REQ;
                            end
                        end else begin
                            req_way_q <= victim_way_onehot;
                            is_upgrade_q <= 1'b0;
                            cu_snoop_inv_q <= 1'b0;
                            if (victim_is_valid) begin
                                evict_line_addr_q <= victim_line_addr;
                                if (victim_is_dirty) begin
                                    if (vb_alloc_ready) begin
                                        awsnoop_q <= `ACE_AW_WRITE_BACK;
                                        m_state_q <= M_AW_REQ;
                                    end
                                end else begin
                                    awsnoop_q <= `ACE_AW_EVICT;
                                    m_state_q <= M_AW_REQ;
                                end
                            end else begin
                                arsnoop_q <= is_write_op ?
                                `ACE_AR_READ_UNIQUE
                                : `ACE_AR_READ_SHARED;
                                m_state_q <= M_AR_REQ;
                            end
                        end
                    end
                end

                M_AW_REQ: begin
                    if (m_ace_awready) begin
                        w_beat_idx_q <= 2'd0;
                        if (awsnoop_q == `ACE_AW_EVICT) begin
                            m_state_q <= M_B_WAIT;
                        end else begin
                            m_state_q <= M_W_DATA;
                        end
                    end
                end

                M_W_DATA: begin
                    if (m_ace_wready) begin
                        if (w_beat_idx_q == 2'd3) begin
                            w_beat_idx_q <= 2'd0;
                            m_state_q <= M_B_WAIT;
                        end else begin
                            w_beat_idx_q <= w_beat_idx_q + 2'd1;
                        end
                    end
                end

                M_B_WAIT: begin
                    if (m_ace_bvalid) begin
                        if (b_status_err) begin
                            master_fault_q <= 1'b1;
                            master_fault_code_q <= `ACE_FAULT_AXI_RESPONSE;
                            m_state_q <= M_FAULT;
                        end else if (b_proto_err) begin
                            master_fault_q <= 1'b1;
                            master_fault_code_q <= `ACE_FAULT_PROTOCOL;
                            m_state_q <= M_FAULT;
                        end else begin
                            m_state_q <= M_WACK;
                        end
                    end
                end

                M_WACK: begin
                    arsnoop_q <= is_write_op ? `ACE_AR_READ_UNIQUE : `ACE_AR_READ_SHARED;
                    is_upgrade_q <= 1'b0;
                    cu_snoop_inv_q <= 1'b0;
                    m_state_q <= M_AR_REQ;
                end

                M_AR_REQ: begin
                    if (m_ace_arready) begin
                        r_beat_idx_q <= 2'd0;
                        m_state_q <= M_R_WAIT;
                    end
                end

                M_R_WAIT: begin
                    if (m_ace_rvalid && m_ace_rready) begin
                        if (r_status_err) begin
                            master_fault_q <= 1'b1;
                            master_fault_code_q <= `ACE_FAULT_AXI_RESPONSE;
                            m_state_q <= M_FAULT;
                        end else if (r_proto_err) begin
                            master_fault_q <= 1'b1;
                            master_fault_code_q <= `ACE_FAULT_PROTOCOL;
                            m_state_q <= M_FAULT;
                        end else begin
                            refill_buf_q[r_beat_idx_q*BEAT_W+:BEAT_W] <= m_ace_rdata;
                            if (r_beat_idx_q == 2'd0) begin
                                rresp_is_shared_q <= m_ace_rresp[3];
                            end
                            if (m_ace_rlast) begin
                                r_beat_idx_q <= 2'd0;
                                m_state_q <= M_RACK_INSTALL;
                            end else begin
                                r_beat_idx_q <= r_beat_idx_q + 2'd1;
                            end
                        end
                    end
                end

                M_RACK_INSTALL: begin
                    if (is_upgrade_q) begin
                        if (cu_snoop_inv_now) begin
                            cu_snoop_inv_q <= 1'b1;
                            if (s2_sc) begin
                                m_state_q <= M_FINISH_WRITE;
                            end else begin
                                is_upgrade_q <= 1'b0;
                                cu_snoop_inv_q <= 1'b0;
                                arsnoop_q <= `ACE_AR_READ_UNIQUE;
                                m_state_q <= M_AR_REQ;
                            end
                        end else if (s2_amo) begin
                            m_state_q <= M_AMO_CALC;
                        end else begin
                            m_state_q <= M_FINISH_WRITE;
                        end
                    end else if (s2_amo) begin
                        amo_old_word_q <= refill_word;
                        amo_new_word_q <= amo_alu_out;
                        m_state_q <= M_AMO_WRITE;
                    end else if (is_write_op) begin
                        m_state_q <= M_FINISH_WRITE;
                    end else begin
                        fill_rdata_q <= refill_word;
                        m_state_q <= M_FINISH_READ;
                    end
                end

                M_AMO_CALC: begin
                    amo_old_word_q <= req_way_word;
                    amo_new_word_q <= amo_alu_out;
                    m_state_q <= M_AMO_WRITE;
                end

                M_AMO_WRITE: begin
                    is_upgrade_q <= 1'b0;
                    cu_snoop_inv_q <= 1'b0;
                    m_state_q <= M_CHECK;
                end

                M_FINISH_READ: begin
                    is_upgrade_q <= 1'b0;
                    cu_snoop_inv_q <= 1'b0;
                    m_state_q <= M_CHECK;
                end

                M_FINISH_WRITE: begin
                    is_upgrade_q <= 1'b0;
                    cu_snoop_inv_q <= 1'b0;
                    m_state_q <= M_CHECK;
                end

                M_FAULT: begin
                    m_state_q <= M_FAULT;
                end

                default: begin
                    m_state_q <= M_CHECK;
                end
            endcase
        end
    end

endmodule
