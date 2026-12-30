`timescale 1ns/1ps

// AMBA ACE Sparse Directory Controller (Control.txt frozen spec):
// - 4 cores (elaborates up to 16), 64B cache lines, 128-bit 4-beat ACE transfers
// - AR/R/AW/W/B/AC/CR/CD + RACK/WACK; Outer Shareable, INCR, AxLEN=3, AxSIZE=4, ID=0
// - Master ops: ReadShared, ReadUnique, CleanUnique, WriteBack, Evict
// - Snoop ops : ReadShared, ReadUnique, CleanInvalid, MakeInvalid
// - Sticky protocol_fault_o without directory mutation on unsupported/invalid encodings
// - Single shared 4x128-bit line buffer to minimize flip-flops & mux area
module ace_directory_controller #(
    parameter NUM_CORES   = 4,
    parameter ADDR_WIDTH  = 32,
    parameter DATA_WIDTH  = 128,
    parameter STRB_WIDTH  = 16,
    parameter ID_W        = 1,
    parameter OFFSET_BITS = 6,
    parameter [1:0] DOMAIN_SH = 2'b10,
    parameter [0:0] RRESP_PASS_DIRTY = 1'b1,
    parameter ENTRIES     = 64 * NUM_CORES,
    parameter SETS        = ENTRIES / 4,
    parameter INDEX_BITS  = ((SETS > 1   ? 1 : 0) + (SETS > 2   ? 1 : 0) + (SETS > 4   ? 1 : 0) +
                             (SETS > 8   ? 1 : 0) + (SETS > 16  ? 1 : 0) + (SETS > 32  ? 1 : 0) +
                             (SETS > 64  ? 1 : 0) + (SETS > 128 ? 1 : 0) + (SETS > 256 ? 1 : 0)),
    parameter TAG_W       = ADDR_WIDTH - OFFSET_BITS - INDEX_BITS,
    parameter OWNER_W     = ((NUM_CORES > 1 ? 1 : 0) + (NUM_CORES > 2 ? 1 : 0) +
                             (NUM_CORES > 4 ? 1 : 0) + (NUM_CORES > 8 ? 1 : 0) +
                             (NUM_CORES > 16 ? 1 : 0))
)(
    input  wire                              clk,
    input  wire                              rst_n,

    // ---- AR Channel -------------------------------------------------------
    input  wire [NUM_CORES-1:0]              arvalid_i,
    output wire [NUM_CORES-1:0]              arready_o,
    input  wire [NUM_CORES*ID_W-1:0]         arid_i,
    input  wire [NUM_CORES*ADDR_WIDTH-1:0]   araddr_i,
    input  wire [NUM_CORES*8-1:0]            arlen_i,
    input  wire [NUM_CORES*3-1:0]            arsize_i,
    input  wire [NUM_CORES*2-1:0]            arburst_i,
    input  wire [NUM_CORES-1:0]              arlock_i,
    input  wire [NUM_CORES*4-1:0]            arcache_i,
    input  wire [NUM_CORES*3-1:0]            arprot_i,
    input  wire [NUM_CORES*4-1:0]            arsnoop_i,
    input  wire [NUM_CORES*2-1:0]            ardomain_i,

    // ---- R Channel + RACK -------------------------------------------------
    output wire [NUM_CORES-1:0]              rvalid_o,
    input  wire [NUM_CORES-1:0]              rready_i,
    output wire [NUM_CORES*ID_W-1:0]         rid_o,
    output wire [NUM_CORES*DATA_WIDTH-1:0]   rdata_o,
    output wire [NUM_CORES*4-1:0]            rresp_o,
    output wire [NUM_CORES-1:0]              rlast_o,
    input  wire [NUM_CORES-1:0]              rack_i,

    // ---- AW Channel -------------------------------------------------------
    input  wire [NUM_CORES-1:0]              awvalid_i,
    output wire [NUM_CORES-1:0]              awready_o,
    input  wire [NUM_CORES*ID_W-1:0]         awid_i,
    input  wire [NUM_CORES*ADDR_WIDTH-1:0]   awaddr_i,
    input  wire [NUM_CORES*8-1:0]            awlen_i,
    input  wire [NUM_CORES*3-1:0]            awsize_i,
    input  wire [NUM_CORES*2-1:0]            awburst_i,
    input  wire [NUM_CORES-1:0]              awlock_i,
    input  wire [NUM_CORES*4-1:0]            awcache_i,
    input  wire [NUM_CORES*3-1:0]            awprot_i,
    input  wire [NUM_CORES*3-1:0]            awsnoop_i,
    input  wire [NUM_CORES*2-1:0]            awdomain_i,

    // ---- W Channel --------------------------------------------------------
    input  wire [NUM_CORES-1:0]              wvalid_i,
    output wire [NUM_CORES-1:0]              wready_o,
    input  wire [NUM_CORES*DATA_WIDTH-1:0]   wdata_i,
    input  wire [NUM_CORES*STRB_WIDTH-1:0]   wstrb_i,
    input  wire [NUM_CORES-1:0]              wlast_i,

    // ---- B Channel + WACK -------------------------------------------------
    output wire [NUM_CORES-1:0]              bvalid_o,
    input  wire [NUM_CORES-1:0]              bready_i,
    output wire [NUM_CORES*ID_W-1:0]         bid_o,
    output wire [NUM_CORES*2-1:0]            bresp_o,
    input  wire [NUM_CORES-1:0]              wack_i,

    // ---- AC Channel -------------------------------------------------------
    output wire [NUM_CORES-1:0]              acvalid_o,
    input  wire [NUM_CORES-1:0]              acready_i,
    output wire [ADDR_WIDTH-1:0]             acaddr_o,
    output wire [3:0]                        acsnoop_o,
    output wire [2:0]                        acprot_o,

    // ---- CR Channel -------------------------------------------------------
    input  wire [NUM_CORES-1:0]              crvalid_i,
    output wire [NUM_CORES-1:0]              crready_o,
    input  wire [NUM_CORES*5-1:0]            crresp_i,

    // ---- CD Channel -------------------------------------------------------
    input  wire [NUM_CORES-1:0]              cdvalid_i,
    output wire [NUM_CORES-1:0]              cdready_o,
    input  wire [NUM_CORES*DATA_WIDTH-1:0]   cddata_i,
    input  wire [NUM_CORES-1:0]              cdlast_i,

    // ---- Downstream 64B Line Interface (to L2 / Backing AXI4 Memory) ------
    output wire                              mem_req_valid_o,
    input  wire                              mem_req_ready_i,
    output wire                              mem_req_we_o,
    output wire [ADDR_WIDTH-1:0]             mem_req_addr_o,
    output wire                              mem_wvalid_o,
    input  wire                              mem_wready_i,
    output wire [DATA_WIDTH-1:0]             mem_wdata_o,
    output wire [STRB_WIDTH-1:0]             mem_wstrb_o,
    output wire                              mem_wlast_o,
    input  wire                              mem_rvalid_i,
    output wire                              mem_rready_o,
    input  wire [DATA_WIDTH-1:0]             mem_rdata_i,
    input  wire                              mem_rlast_i,

    output reg                               protocol_fault_o
);

    // ---- AMBA ACE Encodings -----------------------------------------------
    localparam [3:0] ARSNOOP_READ_SHARED   = 4'b0001;
    localparam [3:0] ARSNOOP_READ_UNIQUE   = 4'b0111;
    localparam [3:0] ARSNOOP_CLEAN_UNIQUE  = 4'b1011;
    localparam [2:0] AWSNOOP_WRITE_BACK    = 3'b011;
    localparam [2:0] AWSNOOP_EVICT         = 3'b100;
    localparam [3:0] ACSNOOP_READ_SHARED   = 4'b0001;
    localparam [3:0] ACSNOOP_READ_UNIQUE   = 4'b0111;
    localparam [3:0] ACSNOOP_CLEAN_INVALID = 4'b1001;
    localparam [3:0] ACSNOOP_MAKE_INVALID  = 4'b1101;
    localparam [1:0] DOMAIN_OUTER_SH       = 2'b10;
    localparam [3:0] CACHE_WB_RWA          = 4'b1111;
    localparam [1:0] AXI_RESP_OKAY         = 2'b00;
    localparam [1:0] AXI_RESP_SLVERR       = 2'b10;

    // ---- FSM States (15 states, 4-bit) -------------------------------------
    localparam [3:0] S_IDLE      = 4'd0;
    localparam [3:0] S_W_WAIT    = 4'd1;
    localparam [3:0] S_LOOKUP    = 4'd2;
    localparam [3:0] S_SNOOP_REQ = 4'd3;
    localparam [3:0] S_SNOOP_CR  = 4'd4;
    localparam [3:0] S_SNOOP_CD  = 4'd5;
    localparam [3:0] S_MEM_REQ   = 4'd6;
    localparam [3:0] S_MEM_W     = 4'd7;
    localparam [3:0] S_MEM_R     = 4'd8;
    localparam [3:0] S_DIR_UPD   = 4'd9;
    localparam [3:0] S_R_RESP    = 4'd10;
    localparam [3:0] S_RACK_WAIT = 4'd11;
    localparam [3:0] S_B_RESP    = 4'd12;
    localparam [3:0] S_WACK_WAIT = 4'd13;
    localparam [3:0] S_DIR_CMP   = 4'd14;

    reg [3:0] state;

    // ---- Transaction Context ----------------------------------------------
    reg [NUM_CORES-1:0]  req_core_oh;
    reg [OWNER_W-1:0]    req_core_idx;
    reg [ID_W-1:0]       req_id_reg;
    reg [ADDR_WIDTH-1:0] req_addr_reg;
    reg [3:0]            req_arsnoop_reg;
    reg [2:0]            req_awsnoop_reg;
    reg [2:0]            req_prot_reg;
    reg [7:0]            req_len_reg;
    reg                  req_is_aw;
    reg                  tx_fault;
    reg                  tx_is_shared;
    reg                  tx_pass_dirty;
    reg                  skip_dir_upd;

    // Single shared 64B line buffer (reused across W, CD, MEM, and R)
    reg [DATA_WIDTH-1:0] line_buf  [0:3];
    reg [STRB_WIDTH-1:0] line_strb [0:3];
    reg [7:0]            beat_cnt;

    // Pending directory entry update & conflict recall context
    reg [1:0]            tx_way;
    reg                  n_valid;
    reg [NUM_CORES-1:0]  n_sharers;
    reg                  n_owner_valid;
    reg [OWNER_W-1:0]    n_owner_id;
    reg [TAG_W-1:0]      evict_tag_reg;
    reg                  evict_is_recall;
    reg                  evict_wb_needed;
    reg                  recall_done;

    // Snoop control
    reg                  snoop_owner_pend;
    reg [OWNER_W-1:0]    snoop_owner_id;
    reg [3:0]            snoop_owner_op;
    reg [NUM_CORES-1:0]  snoop_inv_mask;
    reg [3:0]            snoop_inv_op;
    reg                  data_from_snoop;
    reg                  need_mem_rd;
    reg                  need_mem_wr;

    wire [INDEX_BITS-1:0] req_set = req_addr_reg[OFFSET_BITS +: INDEX_BITS];
    wire [TAG_W-1:0]      req_tag = req_addr_reg[ADDR_WIDTH-1 : OFFSET_BITS + INDEX_BITS];
    wire [NUM_CORES-1:0]  one_core = {{(NUM_CORES-1){1'b0}}, 1'b1};
    integer m;

    // ---- Arbiter ----------------------------------------------------------
    wire [NUM_CORES-1:0] arb_req = awvalid_i | arvalid_i;
    wire [NUM_CORES-1:0] arb_grant;
    wire                 arb_grant_valid;
    wire                 arb_ack = (state == S_IDLE) && arb_grant_valid;

    request_arbiter #(
        .NUM_CORES (NUM_CORES),
        .PTR_W     (OWNER_W)
    ) u_arb (
        .clk         (clk),
        .rst_n       (rst_n),
        .ack         (arb_ack),
        .req         (arb_req),
        .grant       (arb_grant),
        .grant_valid (arb_grant_valid)
    );

    // ---- Flat One-Hot Input Extraction & Validation -----------------------
    reg [OWNER_W-1:0]    arb_core_idx_c;
    reg                  arb_is_aw_c;
    reg [ID_W-1:0]       arb_id_c;
    reg [ADDR_WIDTH-1:0] arb_addr_c;
    reg [7:0]            arb_len_c;
    reg [2:0]            arb_size_c;
    reg [1:0]            arb_burst_c;
    reg                  arb_lock_c;
    reg [3:0]            arb_cache_c;
    reg [2:0]            arb_prot_c;
    reg [3:0]            arb_arsnoop_c;
    reg [2:0]            arb_awsnoop_c;
    reg [1:0]            arb_domain_c;

    reg [NUM_CORES-1:0]  sn_target_oh;
    reg [4:0]            sel_crresp_c;
    reg [DATA_WIDTH-1:0] sel_beat_data_c;
    reg                  sel_cdlast_c;
    reg [STRB_WIDTH-1:0] sel_wstrb_c;
    reg                  sel_wlast_c;

    wire [NUM_CORES-1:0] owner_oh_c = one_core << snoop_owner_id;
    wire [NUM_CORES-1:0] inv_low_oh = snoop_inv_mask & (~snoop_inv_mask + one_core);
    wire                 cd_active  = (state == S_SNOOP_CD);
    wire [NUM_CORES-1:0] dat_sel_oh = cd_active ? sn_target_oh : req_core_oh;

    always @* begin
        arb_core_idx_c = {OWNER_W{1'b0}};
        arb_is_aw_c    = 1'b0;
        arb_id_c       = {ID_W{1'b0}};
        arb_addr_c     = {ADDR_WIDTH{1'b0}};
        arb_len_c      = 8'd0;
        arb_size_c     = 3'd0;
        arb_burst_c    = 2'd0;
        arb_lock_c     = 1'b0;
        arb_cache_c    = 4'd0;
        arb_prot_c     = 3'd0;
        arb_arsnoop_c  = 4'd0;
        arb_awsnoop_c  = 3'd0;
        arb_domain_c   = 2'd0;

        for (m = 0; m < NUM_CORES; m = m + 1) begin
            if (arb_grant[m]) begin
                arb_core_idx_c = arb_core_idx_c | m[OWNER_W-1:0];
                arb_is_aw_c    = arb_is_aw_c    | awvalid_i[m];
                arb_id_c       = arb_id_c       | (awvalid_i[m] ? awid_i[m*ID_W +: ID_W]     : arid_i[m*ID_W +: ID_W]);
                arb_addr_c     = arb_addr_c     | (awvalid_i[m] ? awaddr_i[m*ADDR_WIDTH +: ADDR_WIDTH] : araddr_i[m*ADDR_WIDTH +: ADDR_WIDTH]);
                arb_len_c      = arb_len_c      | (awvalid_i[m] ? awlen_i[m*8 +: 8]           : arlen_i[m*8 +: 8]);
                arb_size_c     = arb_size_c     | (awvalid_i[m] ? awsize_i[m*3 +: 3]          : arsize_i[m*3 +: 3]);
                arb_burst_c    = arb_burst_c    | (awvalid_i[m] ? awburst_i[m*2 +: 2]         : arburst_i[m*2 +: 2]);
                arb_lock_c     = arb_lock_c     | (awvalid_i[m] ? awlock_i[m]                 : arlock_i[m]);
                arb_cache_c    = arb_cache_c    | (awvalid_i[m] ? awcache_i[m*4 +: 4]         : arcache_i[m*4 +: 4]);
                arb_prot_c     = arb_prot_c     | (awvalid_i[m] ? awprot_i[m*3 +: 3]          : arprot_i[m*3 +: 3]);
                arb_domain_c   = arb_domain_c   | (awvalid_i[m] ? awdomain_i[m*2 +: 2]        : ardomain_i[m*2 +: 2]);
                arb_arsnoop_c  = arb_arsnoop_c  | arsnoop_i[m*4 +: 4];
                arb_awsnoop_c  = arb_awsnoop_c  | awsnoop_i[m*3 +: 3];
            end
        end

        sn_target_oh = snoop_owner_pend ? owner_oh_c : inv_low_oh;
        sel_crresp_c = 5'd0;
        sel_cdlast_c = 1'b0;
        for (m = 0; m < NUM_CORES; m = m + 1) begin
            if (sn_target_oh[m]) begin
                sel_crresp_c = sel_crresp_c | crresp_i[m*5 +: 5];
                sel_cdlast_c = sel_cdlast_c | cdlast_i[m];
            end
        end

        // Shared W/CD one-hot data OR network avoids duplicating two 128b N-to-1 muxes
        sel_beat_data_c = {DATA_WIDTH{1'b0}};
        sel_wstrb_c     = {STRB_WIDTH{1'b0}};
        sel_wlast_c     = 1'b0;
        for (m = 0; m < NUM_CORES; m = m + 1) begin
            if (dat_sel_oh[m])
                sel_beat_data_c = sel_beat_data_c | (cd_active ? cddata_i[m*DATA_WIDTH +: DATA_WIDTH]
                                                               : wdata_i[m*DATA_WIDTH +: DATA_WIDTH]);
            if (req_core_oh[m]) begin
                sel_wstrb_c = sel_wstrb_c | wstrb_i[m*STRB_WIDTH +: STRB_WIDTH];
                sel_wlast_c = sel_wlast_c | wlast_i[m];
            end
        end
    end

    wire fixed_ok_c = (arb_size_c == 3'd4) &&
                      (arb_burst_c == 2'b01) && !arb_lock_c &&
                      (arb_cache_c == CACHE_WB_RWA) &&
                      (arb_domain_c == DOMAIN_SH) &&
                      (arb_addr_c[OFFSET_BITS-1:0] == {OFFSET_BITS{1'b0}});

    wire ar_op_ok_c = (arb_arsnoop_c == ARSNOOP_READ_SHARED) ||
                      (arb_arsnoop_c == ARSNOOP_READ_UNIQUE) ||
                      (arb_arsnoop_c == ARSNOOP_CLEAN_UNIQUE);
    wire aw_op_ok_c = (arb_awsnoop_c == AWSNOOP_WRITE_BACK) ||
                      (arb_awsnoop_c == AWSNOOP_EVICT);
    wire len_ok_c   = arb_is_aw_c
                      ? ((arb_awsnoop_c == AWSNOOP_EVICT) ? (arb_len_c == 8'd0) : (arb_len_c == 8'd3))
                      : ((arb_arsnoop_c == ARSNOOP_CLEAN_UNIQUE) ? (arb_len_c == 8'd0) : (arb_len_c == 8'd3));
    wire req_ok_c   = fixed_ok_c && len_ok_c && (arb_is_aw_c ? aw_op_ok_c : ar_op_ok_c);

    // ---- 4-Way Sparse Directory Instance ----------------------------------
    wire                  dir_hit;
    wire [1:0]            dir_sel_way;
    wire                  dir_sel_valid;
    wire [TAG_W-1:0]      dir_sel_tag;
    wire [NUM_CORES-1:0]  dir_sel_sharers;
    wire                  dir_sel_owner_valid;
    wire [OWNER_W-1:0]    dir_sel_owner_id;

    wire w_done_set = (state == S_W_WAIT) && (|(req_core_oh & wvalid_i)) &&
                      (beat_cnt == 8'd3) && sel_wlast_c && !tx_fault;
    wire idle_ar_lk = (state == S_IDLE) && arb_grant_valid && req_ok_c &&
                      !(arb_is_aw_c && arb_awsnoop_c == AWSNOOP_WRITE_BACK);
    wire idle_aw_lk = w_done_set;

    directory_table #(
        .NUM_CORES   (NUM_CORES),
        .ADDR_WIDTH  (ADDR_WIDTH),
        .OFFSET_BITS (OFFSET_BITS)
    ) u_dir (
        .clk             (clk),
        .rst_n           (rst_n),
        .lookup_en       (idle_ar_lk || idle_aw_lk),
        .lookup_tag      (idle_aw_lk ? req_tag : arb_addr_c[ADDR_WIDTH-1 : OFFSET_BITS + INDEX_BITS]),
        .lookup_set      (idle_aw_lk ? req_set : arb_addr_c[OFFSET_BITS +: INDEX_BITS]),
        .hit             (dir_hit),
        .sel_way         (dir_sel_way),
        .sel_valid       (dir_sel_valid),
        .sel_tag         (dir_sel_tag),
        .sel_sharers     (dir_sel_sharers),
        .sel_owner_valid (dir_sel_owner_valid),
        .sel_owner_id    (dir_sel_owner_id),
        .upd_en          ((state == S_DIR_UPD) && !skip_dir_upd),
        .upd_way         (tx_way),
        .upd_set         (req_set),
        .upd_valid       (n_valid),
        .upd_tag         (req_tag),
        .upd_sharers     (n_sharers),
        .upd_owner_valid (n_owner_valid),
        .upd_owner_id    (n_owner_id)
    );

    // ---- Handshakes -------------------------------------------------------
    wire req_w_valid = |(req_core_oh & wvalid_i);
    wire req_r_ready = |(req_core_oh & rready_i);
    wire req_rack    = |(req_core_oh & rack_i);
    wire req_b_ready = |(req_core_oh & bready_i);
    wire req_wack    = |(req_core_oh & wack_i);
    wire sn_ac_ready = |(sn_target_oh & acready_i);
    wire sn_cr_valid = |(sn_target_oh & crvalid_i);
    wire sn_cd_valid = |(sn_target_oh & cdvalid_i);

    assign awready_o = (state == S_IDLE && arb_grant_valid) ? (arb_grant & awvalid_i) : {NUM_CORES{1'b0}};
    assign arready_o = (state == S_IDLE && arb_grant_valid && !(arb_grant & awvalid_i)) ? (arb_grant & arvalid_i) : {NUM_CORES{1'b0}};
    assign wready_o  = (state == S_W_WAIT) ? req_core_oh : {NUM_CORES{1'b0}};

    wire is_clean_unique = !req_is_aw && (req_arsnoop_reg == ARSNOOP_CLEAN_UNIQUE);
    wire rlast_beat_c = (beat_cnt == (tx_fault ? req_len_reg : (is_clean_unique ? 8'd0 : 8'd3)));
    assign rvalid_o = (state == S_R_RESP) ? req_core_oh : {NUM_CORES{1'b0}};
    assign rlast_o  = (state == S_R_RESP && rlast_beat_c) ? req_core_oh : {NUM_CORES{1'b0}};
    assign bvalid_o = (state == S_B_RESP) ? req_core_oh : {NUM_CORES{1'b0}};

    wire [3:0] rresp_val_c = tx_fault ? {2'b00, AXI_RESP_SLVERR}
                                      : (is_clean_unique ? {2'b00, AXI_RESP_OKAY}
                                                         : {tx_is_shared, tx_pass_dirty, AXI_RESP_OKAY});
    wire [1:0] bresp_val_c = tx_fault ? AXI_RESP_SLVERR : AXI_RESP_OKAY;
    wire [DATA_WIDTH-1:0] rdata_beat_c = (tx_fault || is_clean_unique) ? {DATA_WIDTH{1'b0}} : line_buf[beat_cnt[1:0]];

    genvar g;
    generate
        for (g = 0; g < NUM_CORES; g = g + 1) begin : G_RESP
            assign rid_o[g*ID_W +: ID_W]             = req_id_reg;
            assign bid_o[g*ID_W +: ID_W]             = req_id_reg;
            assign rdata_o[g*DATA_WIDTH +: DATA_WIDTH] = rdata_beat_c;
            assign rresp_o[g*4 +: 4]                 = rresp_val_c;
            assign bresp_o[g*2 +: 2]                 = bresp_val_c;
        end
    endgenerate

    assign acvalid_o = (state == S_SNOOP_REQ) ? sn_target_oh : {NUM_CORES{1'b0}};
    assign acaddr_o  = evict_is_recall ? {evict_tag_reg, req_set, {OFFSET_BITS{1'b0}}} : req_addr_reg;
    assign acsnoop_o = snoop_owner_pend ? snoop_owner_op : snoop_inv_op;
    assign acprot_o  = req_prot_reg;
    assign crready_o = (state == S_SNOOP_CR) ? sn_target_oh : {NUM_CORES{1'b0}};
    assign cdready_o = (state == S_SNOOP_CD) ? sn_target_oh : {NUM_CORES{1'b0}};

    assign mem_req_valid_o = (state == S_MEM_REQ);
    assign mem_req_we_o    = need_mem_wr;
    assign mem_req_addr_o  = evict_is_recall ? {evict_tag_reg, req_set, {OFFSET_BITS{1'b0}}} : req_addr_reg;
    assign mem_wvalid_o    = (state == S_MEM_W);
    assign mem_wdata_o     = line_buf[beat_cnt[1:0]];
    assign mem_wstrb_o     = (req_is_aw && !evict_is_recall) ? line_strb[beat_cnt[1:0]] : {STRB_WIDTH{1'b1}};
    assign mem_wlast_o     = (beat_cnt[1:0] == 2'd3);
    assign mem_rready_o    = (state == S_MEM_R);

    wire [NUM_CORES-1:0] dir_other_sharers = dir_sel_sharers & ~req_core_oh;
    wire [NUM_CORES-1:0] dir_dir_owner_oh  = one_core << dir_sel_owner_id;

    // ---- Main FSM ---------------------------------------------------------
    always @(posedge clk or negedge rst_n) begin
        if (!rst_n) begin
            state            <= S_IDLE;
            req_core_oh      <= {NUM_CORES{1'b0}};
            req_core_idx     <= {OWNER_W{1'b0}};
            req_id_reg       <= {ID_W{1'b0}};
            req_addr_reg     <= {ADDR_WIDTH{1'b0}};
            req_arsnoop_reg  <= 4'd0;
            req_awsnoop_reg  <= 3'd0;
            req_prot_reg     <= 3'd0;
            req_len_reg      <= 8'd0;
            req_is_aw        <= 1'b0;
            tx_fault         <= 1'b0;
            tx_is_shared     <= 1'b0;
            tx_pass_dirty    <= 1'b0;
            skip_dir_upd     <= 1'b0;
            beat_cnt         <= 8'd0;
            tx_way           <= 2'd0;
            n_valid          <= 1'b0;
            n_sharers        <= {NUM_CORES{1'b0}};
            n_owner_valid    <= 1'b0;
            n_owner_id       <= {OWNER_W{1'b0}};
            evict_tag_reg    <= {TAG_W{1'b0}};
            evict_is_recall  <= 1'b0;
            evict_wb_needed  <= 1'b0;
            recall_done      <= 1'b0;
            snoop_owner_pend <= 1'b0;
            snoop_owner_id   <= {OWNER_W{1'b0}};
            snoop_owner_op   <= 4'd0;
            snoop_inv_mask   <= {NUM_CORES{1'b0}};
            snoop_inv_op     <= 4'd0;
            data_from_snoop  <= 1'b0;
            need_mem_rd      <= 1'b0;
            need_mem_wr      <= 1'b0;
            protocol_fault_o <= 1'b0;
        end else begin
            case (state)
                S_IDLE: begin
                    beat_cnt        <= 8'd0;
                    skip_dir_upd    <= 1'b0;
                    tx_is_shared    <= 1'b0;
                    tx_pass_dirty   <= 1'b0;
                    evict_is_recall <= 1'b0;
                    evict_wb_needed <= 1'b0;
                    recall_done     <= 1'b0;
                    data_from_snoop <= 1'b0;
                    need_mem_rd     <= 1'b0;
                    need_mem_wr     <= 1'b0;
                    snoop_owner_pend<= 1'b0;
                    snoop_inv_mask  <= {NUM_CORES{1'b0}};

                    if (arb_grant_valid) begin
                        req_core_oh     <= arb_grant;
                        req_core_idx    <= arb_core_idx_c;
                        req_id_reg      <= arb_id_c;
                        req_addr_reg    <= arb_addr_c;
                        req_arsnoop_reg <= arb_arsnoop_c;
                        req_awsnoop_reg <= arb_awsnoop_c;
                        req_prot_reg    <= arb_prot_c;
                        req_len_reg     <= arb_len_c;
                        req_is_aw       <= arb_is_aw_c;

                        if (!req_ok_c) begin
                            protocol_fault_o <= 1'b1;
                            tx_fault         <= 1'b1;
                            if (arb_is_aw_c)
                                state <= (arb_awsnoop_c == AWSNOOP_EVICT) ? S_B_RESP : S_W_WAIT;
                            else
                                state <= S_R_RESP;
                        end else begin
                            tx_fault <= 1'b0;
                            if (arb_is_aw_c)
                                state <= (arb_awsnoop_c == AWSNOOP_WRITE_BACK) ? S_W_WAIT : S_DIR_CMP;
                            else
                                state <= S_DIR_CMP;
                        end
                    end
                end

                S_W_WAIT: begin
                    if (req_w_valid) begin
                        if (beat_cnt < 8'd4) begin
                            line_buf[beat_cnt[1:0]]  <= sel_beat_data_c;
                            line_strb[beat_cnt[1:0]] <= sel_wstrb_c;
                        end
                        if (tx_fault) begin
                            if (sel_wlast_c || (beat_cnt == req_len_reg)) begin
                                beat_cnt <= 8'd0;
                                state    <= S_B_RESP;
                            end else begin
                                beat_cnt <= beat_cnt + 8'd1;
                            end
                        end else if (sel_wlast_c != (beat_cnt == 8'd3)) begin
                            protocol_fault_o <= 1'b1;
                            tx_fault         <= 1'b1;
                            if (sel_wlast_c) begin
                                beat_cnt <= 8'd0;
                                state    <= S_B_RESP;
                            end else begin
                                beat_cnt <= beat_cnt + 8'd1;
                            end
                        end else if (beat_cnt == 8'd3) begin
                            beat_cnt <= 8'd0;
                            state    <= S_DIR_CMP;
                        end else begin
                            beat_cnt <= beat_cnt + 8'd1;
                        end
                    end
                end

                S_DIR_CMP: begin
                    // 1-cycle registered tag-compare & PLRU-select pipeline stage (for >= 80 MHz Fmax)
                    state <= S_LOOKUP;
                end

                S_LOOKUP: begin
                    tx_way <= dir_sel_way;
                    if (req_is_aw) begin
                        if (req_awsnoop_reg == AWSNOOP_WRITE_BACK) begin
                            if (dir_hit && dir_sel_owner_valid && (dir_sel_owner_id == req_core_idx)) begin
                                need_mem_wr   <= 1'b1;
                                n_sharers     <= dir_other_sharers;
                                n_valid       <= (dir_other_sharers != {NUM_CORES{1'b0}});
                                n_owner_valid <= 1'b0;
                                n_owner_id    <= {OWNER_W{1'b0}};
                                state         <= S_MEM_REQ;
                            end else begin
                                skip_dir_upd <= 1'b1;
                                state        <= S_B_RESP;
                            end
                        end else begin // AWSNOOP_EVICT
                            if (dir_hit && (|(dir_sel_sharers & req_core_oh))) begin
                                n_sharers <= dir_other_sharers;
                                n_valid   <= (dir_other_sharers != {NUM_CORES{1'b0}});
                                if (dir_sel_owner_valid && (dir_sel_owner_id == req_core_idx)) begin
                                    n_owner_valid <= 1'b0;
                                    n_owner_id    <= {OWNER_W{1'b0}};
                                end else begin
                                    n_owner_valid <= dir_sel_owner_valid;
                                    n_owner_id    <= dir_sel_owner_id;
                                end
                                state <= S_DIR_UPD;
                            end else begin
                                skip_dir_upd <= 1'b1;
                                state        <= S_B_RESP;
                            end
                        end
                    end else if (!dir_hit && dir_sel_valid && (dir_sel_sharers != {NUM_CORES{1'b0}}) && !recall_done) begin
                        // Blocking directory replacement back-invalidation before reusing victim way
                        evict_tag_reg    <= dir_sel_tag;
                        evict_is_recall  <= 1'b1;
                        evict_wb_needed  <= 1'b0;
                        recall_done      <= 1'b1;
                        snoop_owner_pend <= dir_sel_owner_valid;
                        snoop_owner_id   <= dir_sel_owner_id;
                        snoop_owner_op   <= ACSNOOP_CLEAN_INVALID;
                        snoop_inv_mask   <= dir_sel_owner_valid ? (dir_sel_sharers & ~dir_dir_owner_oh) : dir_sel_sharers;
                        snoop_inv_op     <= ACSNOOP_MAKE_INVALID;
                        state            <= S_SNOOP_REQ;
                    end else begin
                        case (req_arsnoop_reg)
                            ARSNOOP_READ_SHARED: begin
                                if (!dir_hit || recall_done) begin
                                    tx_is_shared    <= 1'b0;
                                    tx_pass_dirty   <= 1'b0;
                                    n_valid         <= 1'b1;
                                    n_sharers       <= req_core_oh;
                                    n_owner_valid   <= 1'b1;
                                    n_owner_id      <= req_core_idx;
                                    need_mem_rd     <= 1'b1;
                                    state           <= S_MEM_REQ;
                                end else if (dir_sel_owner_valid && (dir_sel_owner_id != req_core_idx)) begin
                                    tx_is_shared     <= 1'b1;
                                    tx_pass_dirty    <= 1'b0;
                                    snoop_owner_pend <= 1'b1;
                                    snoop_owner_id   <= dir_sel_owner_id;
                                    snoop_owner_op   <= ACSNOOP_READ_SHARED;
                                    snoop_inv_mask   <= {NUM_CORES{1'b0}};
                                    need_mem_rd      <= 1'b1;
                                    n_valid          <= 1'b1;
                                    n_sharers        <= dir_sel_sharers | req_core_oh;
                                    n_owner_valid    <= 1'b1;
                                    n_owner_id       <= dir_sel_owner_id;
                                    state            <= S_SNOOP_REQ;
                                end else begin
                                    tx_is_shared  <= (dir_other_sharers != {NUM_CORES{1'b0}});
                                    tx_pass_dirty <= 1'b0;
                                    n_valid       <= 1'b1;
                                    n_sharers     <= dir_sel_sharers | req_core_oh;
                                    if (dir_other_sharers == {NUM_CORES{1'b0}}) begin
                                        n_owner_valid <= 1'b1;
                                        n_owner_id    <= req_core_idx;
                                    end else begin
                                        n_owner_valid <= dir_sel_owner_valid;
                                        n_owner_id    <= dir_sel_owner_id;
                                    end
                                    need_mem_rd   <= 1'b1;
                                    state         <= S_MEM_REQ;
                                end
                            end

                            ARSNOOP_READ_UNIQUE: begin
                                tx_is_shared  <= 1'b0;
                                tx_pass_dirty <= 1'b0;
                                n_valid       <= 1'b1;
                                n_sharers     <= req_core_oh;
                                n_owner_valid <= 1'b1;
                                n_owner_id    <= req_core_idx;

                                if (!dir_hit || recall_done) begin
                                    need_mem_rd <= 1'b1;
                                    state       <= S_MEM_REQ;
                                end else begin
                                    need_mem_rd <= 1'b1;
                                    if (dir_sel_owner_valid && (dir_sel_owner_id != req_core_idx)) begin
                                        snoop_owner_pend <= 1'b1;
                                        snoop_owner_id   <= dir_sel_owner_id;
                                        snoop_owner_op   <= ACSNOOP_READ_UNIQUE;
                                        snoop_inv_mask   <= dir_other_sharers & ~dir_dir_owner_oh;
                                        snoop_inv_op     <= ACSNOOP_MAKE_INVALID;
                                        state            <= S_SNOOP_REQ;
                                    end else if (dir_other_sharers != {NUM_CORES{1'b0}}) begin
                                        snoop_owner_pend <= 1'b0;
                                        snoop_inv_mask   <= dir_other_sharers;
                                        snoop_inv_op     <= ACSNOOP_MAKE_INVALID;
                                        state            <= S_SNOOP_REQ;
                                    end else begin
                                        state <= S_MEM_REQ;
                                    end
                                end
                            end

                            ARSNOOP_CLEAN_UNIQUE: begin
                                // ARM IHI 0022E / ace-interface.md: AxLEN=0, 1-beat R (IsShared=0, PassDirty=0).
                                // Late CleanUnique (requester no longer in sharers) completes as benign OKAY no-op.
                                tx_is_shared  <= 1'b0;
                                tx_pass_dirty <= 1'b0;
                                need_mem_rd   <= 1'b0;
                                if (!dir_hit || !( |(dir_sel_sharers & req_core_oh) )) begin
                                    skip_dir_upd <= 1'b1;
                                    state        <= S_R_RESP;
                                end else begin
                                    n_valid       <= 1'b1;
                                    n_sharers     <= req_core_oh;
                                    n_owner_valid <= 1'b1;
                                    n_owner_id    <= req_core_idx;
                                    if (dir_sel_owner_valid && (dir_sel_owner_id != req_core_idx)) begin
                                        snoop_owner_pend <= 1'b1;
                                        snoop_owner_id   <= dir_sel_owner_id;
                                        snoop_owner_op   <= ACSNOOP_CLEAN_INVALID;
                                        snoop_inv_mask   <= dir_other_sharers & ~dir_dir_owner_oh;
                                        snoop_inv_op     <= ACSNOOP_MAKE_INVALID;
                                        state            <= S_SNOOP_REQ;
                                    end else if (dir_other_sharers != {NUM_CORES{1'b0}}) begin
                                        snoop_owner_pend <= 1'b0;
                                        snoop_inv_mask   <= dir_other_sharers;
                                        snoop_inv_op     <= ACSNOOP_MAKE_INVALID;
                                        state            <= S_SNOOP_REQ;
                                    end else begin
                                        state <= S_DIR_UPD;
                                    end
                                end
                            end

                            default: state <= S_IDLE;
                        endcase
                    end
                end

                S_SNOOP_REQ: begin
                    if (!snoop_owner_pend && (snoop_inv_mask == {NUM_CORES{1'b0}})) begin
                        if (evict_is_recall) begin
                            if (evict_wb_needed) begin
                                need_mem_wr <= 1'b1;
                                need_mem_rd <= 1'b0;
                                state       <= S_MEM_REQ;
                            end else begin
                                evict_is_recall <= 1'b0;
                                state           <= S_LOOKUP; // Re-enter S_LOOKUP to launch AR miss cleanly
                            end
                        end else if (need_mem_wr) begin
                            state <= S_MEM_REQ;
                        end else if (need_mem_rd && !data_from_snoop) begin
                            state <= S_MEM_REQ;
                        end else begin
                            state <= S_DIR_UPD;
                        end
                    end else if (sn_ac_ready) begin
                        beat_cnt <= 8'd0;
                        state    <= S_SNOOP_CR;
                    end
                end

                S_SNOOP_CR: begin
                    if (sn_cr_valid) begin
                        if (sel_crresp_c[1]) begin
                            protocol_fault_o <= 1'b1;
                            tx_fault         <= 1'b1;
                            skip_dir_upd     <= 1'b1;
                        end

                        if (evict_is_recall) begin
                            if (sel_crresp_c[0])
                                evict_wb_needed <= 1'b1;
                        end else if (req_arsnoop_reg == ARSNOOP_READ_SHARED) begin
                            if (sel_crresp_c[0]) begin
                                data_from_snoop <= 1'b1;
                                need_mem_rd     <= 1'b0;
                                if (sel_crresp_c[2]) begin
                                    // Owner relinquished dirty (e.g., MESI mode) -> flush to backing store
                                    need_mem_wr   <= 1'b1;
                                    n_owner_valid <= 1'b0;
                                    n_owner_id    <= {OWNER_W{1'b0}};
                                end else begin
                                    n_owner_valid <= 1'b1;
                                    n_owner_id    <= snoop_owner_id;
                                end
                            end else begin
                                // Clean E->S downgrade: drop stale owner pointer
                                n_owner_valid <= 1'b0;
                                n_owner_id    <= {OWNER_W{1'b0}};
                            end
                        end else if (req_arsnoop_reg == ARSNOOP_CLEAN_UNIQUE) begin
                            // Dirty CD from snooped owner is written back to backing memory (RRESP stays 0000).
                            if (sel_crresp_c[0]) begin
                                data_from_snoop <= 1'b1;
                                if (sel_crresp_c[2])
                                    need_mem_wr <= 1'b1;
                            end
                        end else begin // ReadUnique
                            if (sel_crresp_c[0]) begin
                                data_from_snoop <= 1'b1;
                                need_mem_rd     <= 1'b0;
                            end
                            if (sel_crresp_c[2]) begin
                                if (RRESP_PASS_DIRTY)
                                    tx_pass_dirty <= 1'b1;
                                else
                                    need_mem_wr   <= 1'b1; // flush dirty CD to L2 (ace-interface.md §6.2)
                            end
                        end

                        if (sel_crresp_c[0]) begin
                            beat_cnt <= 8'd0;
                            state    <= S_SNOOP_CD;
                        end else begin
                            if (snoop_owner_pend)
                                snoop_owner_pend <= 1'b0;
                            else
                                snoop_inv_mask <= snoop_inv_mask & ~sn_target_oh;
                            state <= S_SNOOP_REQ;
                        end
                    end
                end

                S_SNOOP_CD: begin
                    if (sn_cd_valid) begin
                        line_buf[beat_cnt[1:0]] <= sel_beat_data_c;
                        if (sel_cdlast_c != (beat_cnt == 8'd3)) begin
                            protocol_fault_o <= 1'b1;
                            tx_fault         <= 1'b1;
                            skip_dir_upd     <= 1'b1;
                        end
                        if (sel_cdlast_c || (beat_cnt == 8'd3)) begin
                            beat_cnt <= 8'd0;
                            if (snoop_owner_pend)
                                snoop_owner_pend <= 1'b0;
                            else
                                snoop_inv_mask <= snoop_inv_mask & ~sn_target_oh;
                            state <= S_SNOOP_REQ;
                        end else begin
                            beat_cnt <= beat_cnt + 8'd1;
                        end
                    end
                end

                S_MEM_REQ: begin
                    if (mem_req_ready_i) begin
                        beat_cnt <= 8'd0;
                        state    <= need_mem_wr ? S_MEM_W : S_MEM_R;
                    end
                end

                S_MEM_W: begin
                    if (mem_wready_i) begin
                        if (beat_cnt == 8'd3) begin
                            beat_cnt    <= 8'd0;
                            need_mem_wr <= 1'b0;
                            if (evict_is_recall) begin
                                evict_is_recall <= 1'b0;
                                evict_wb_needed <= 1'b0;
                                state           <= S_LOOKUP;
                            end else if (req_is_aw) begin
                                state <= skip_dir_upd ? S_B_RESP : S_DIR_UPD;
                            end else begin
                                state <= S_DIR_UPD;
                            end
                        end else begin
                            beat_cnt <= beat_cnt + 8'd1;
                        end
                    end
                end

                S_MEM_R: begin
                    if (mem_rvalid_i) begin
                        line_buf[beat_cnt[1:0]] <= mem_rdata_i;
                        if (mem_rlast_i || (beat_cnt == 8'd3)) begin
                            beat_cnt    <= 8'd0;
                            need_mem_rd <= 1'b0;
                            state       <= S_DIR_UPD;
                        end else begin
                            beat_cnt <= beat_cnt + 8'd1;
                        end
                    end
                end

                S_DIR_UPD: begin
                    beat_cnt <= 8'd0;
                    state    <= req_is_aw ? S_B_RESP : S_R_RESP;
                end

                S_R_RESP: begin
                    if (req_r_ready) begin
                        if (rlast_beat_c) begin
                            beat_cnt <= 8'd0;
                            state    <= S_RACK_WAIT;
                        end else begin
                            beat_cnt <= beat_cnt + 8'd1;
                        end
                    end
                end

                S_RACK_WAIT: begin
                    if (req_rack)
                        state <= S_IDLE;
                end

                S_B_RESP: begin
                    if (req_b_ready)
                        state <= S_WACK_WAIT;
                end

                S_WACK_WAIT: begin
                    if (req_wack)
                        state <= S_IDLE;
                end

                default: state <= S_IDLE;
            endcase
        end
    end

endmodule
