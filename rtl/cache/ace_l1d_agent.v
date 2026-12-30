`timescale 1ns/1ps

// Coherent 4-Way 16-Set 64B-Line L1D Cache Agent (AMBA 4 ACE Master + 5-State MOESI).
// - Data array stored in 4x32-bit synchronous M9K BRAM lanes (zero data FFs).
// - Enforces bidirectional sparse-directory inclusion via explicit Evict on clean replacement.
module ace_l1d_agent #(
    parameter ADDR_WIDTH  = 32,
    parameter DATA_WIDTH  = 128,
    parameter STRB_WIDTH  = 16,
    parameter ID_W        = 1,
    parameter CPU_DATA_W  = 32,
    parameter OFFSET_BITS = 6,
    parameter INDEX_BITS  = 4,
    parameter SETS        = 16,
    parameter TAG_W       = ADDR_WIDTH - OFFSET_BITS - INDEX_BITS
)(
    input  wire                    clk,
    input  wire                    rst_n,

    // ---- CPU / BIST 32-bit Command Port -----------------------------------
    input  wire                    cmd_valid,
    output wire                    cmd_ready,
    input  wire [2:0]              cmd_op,      // 0=Read, 1=ReadUnique, 2=Write32, 3=Evict
    input  wire [ADDR_WIDTH-1:0]   cmd_addr,
    input  wire [CPU_DATA_W-1:0]   cmd_wdata,
    output reg                     cmd_done,
    output reg  [CPU_DATA_W-1:0]   cmd_rdata,
    output reg                     cmd_err,

    // ---- AR Channel -------------------------------------------------------
    output reg                     arvalid,
    input  wire                    arready,
    output wire [ID_W-1:0]         arid,
    output reg  [ADDR_WIDTH-1:0]   araddr,
    output wire [7:0]              arlen,
    output wire [2:0]              arsize,
    output wire [1:0]              arburst,
    output wire                    arlock,
    output wire [3:0]              arcache,
    output wire [2:0]              arprot,
    output reg  [3:0]              arsnoop,
    output wire [1:0]              ardomain,

    // ---- R Channel + RACK -------------------------------------------------
    input  wire                    rvalid,
    output reg                     rready,
    input  wire [ID_W-1:0]         rid,
    input  wire [DATA_WIDTH-1:0]   rdata,
    input  wire [3:0]              rresp,
    input  wire                    rlast,
    output reg                     rack,

    // ---- AW Channel -------------------------------------------------------
    output reg                     awvalid,
    input  wire                    awready,
    output wire [ID_W-1:0]         awid,
    output reg  [ADDR_WIDTH-1:0]   awaddr,
    output wire [7:0]              awlen,
    output wire [2:0]              awsize,
    output wire [1:0]              awburst,
    output wire                    awlock,
    output wire [3:0]              awcache,
    output wire [2:0]              awprot,
    output reg  [2:0]              awsnoop,
    output wire [1:0]              awdomain,

    // ---- W Channel --------------------------------------------------------
    output reg                     wvalid,
    input  wire                    wready,
    output reg  [DATA_WIDTH-1:0]   wdata,
    output wire [STRB_WIDTH-1:0]   wstrb,
    output reg                     wlast,

    // ---- B Channel + WACK -------------------------------------------------
    input  wire                    bvalid,
    output reg                     bready,
    input  wire [ID_W-1:0]         bid,
    input  wire [1:0]              bresp,
    output reg                     wack,

    // ---- AC Channel -------------------------------------------------------
    input  wire                    acvalid,
    output wire                    acready,
    input  wire [ADDR_WIDTH-1:0]   acaddr,
    input  wire [3:0]              acsnoop,
    input  wire [2:0]              acprot,

    // ---- CR Channel -------------------------------------------------------
    output reg                     crvalid,
    input  wire                    crready,
    output reg  [4:0]              crresp,

    // ---- CD Channel -------------------------------------------------------
    output reg                     cdvalid,
    input  wire                    cdready,
    output reg  [DATA_WIDTH-1:0]   cddata,
    output reg                     cdlast
);

    // ---- MOESI & AMBA 4 ACE Encodings -------------------------------------
    localparam [2:0] CL_I = 3'd0;
    localparam [2:0] CL_S = 3'd1;
    localparam [2:0] CL_E = 3'd2;
    localparam [2:0] CL_O = 3'd3;
    localparam [2:0] CL_M = 3'd4;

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

    // ---- State, Tag, and 3-bit Tree-PLRU Arrays ---------------------------
    reg [2:0]         st_w0   [0:SETS-1];
    reg [2:0]         st_w1   [0:SETS-1];
    reg [2:0]         st_w2   [0:SETS-1];
    reg [2:0]         st_w3   [0:SETS-1];
    reg [TAG_W-1:0]   tag_w0  [0:SETS-1];
    reg [TAG_W-1:0]   tag_w1  [0:SETS-1];
    reg [TAG_W-1:0]   tag_w2  [0:SETS-1];
    reg [TAG_W-1:0]   tag_w3  [0:SETS-1];
    reg [2:0]         plru    [0:SETS-1];

    // ---- 4x32-bit Synchronous BRAM Data Banks (64 lines x 4 beats = 256) --
    reg [CPU_DATA_W-1:0] data_b0 [0:SETS*16-1];
    reg [CPU_DATA_W-1:0] data_b1 [0:SETS*16-1];
    reg [CPU_DATA_W-1:0] data_b2 [0:SETS*16-1];
    reg [CPU_DATA_W-1:0] data_b3 [0:SETS*16-1];

    // ---- FSM Definitions --------------------------------------------------
    localparam [3:0] M_IDLE     = 4'd0;
    localparam [3:0] M_CHK      = 4'd1;
    localparam [3:0] M_HIT_RD0  = 4'd2;
    localparam [3:0] M_HIT_RD   = 4'd3;
    localparam [3:0] M_HIT_WR   = 4'd4;
    localparam [3:0] M_AR_WAIT  = 4'd5;
    localparam [3:0] M_R_WAIT   = 4'd6;
    localparam [3:0] M_RACK     = 4'd7;
    localparam [3:0] M_AW_WAIT  = 4'd8;
    localparam [3:0] M_WB_RD    = 4'd9;
    localparam [3:0] M_W_WAIT   = 4'd10;
    localparam [3:0] M_B_WAIT   = 4'd11;
    localparam [3:0] M_WACK     = 4'd12;

    localparam [2:0] SN_IDLE   = 3'd0;
    localparam [2:0] SN_CR     = 3'd1;
    localparam [2:0] SN_RD0    = 3'd2;
    localparam [2:0] SN_RD     = 3'd3;
    localparam [2:0] SN_CD     = 3'd4;

    reg [3:0] m_state;
    reg [2:0] sn_state;

    // Master transaction context
    reg [2:0]            p_op;
    reg [ADDR_WIDTH-1:0] p_addr;
    reg [CPU_DATA_W-1:0] p_wdata;
    reg [1:0]            p_way;
    reg [1:0]            m_beat;
    reg                  p_need_refill;
    reg                  p_hit_kept;
    reg                  p_rerr;
    reg                  p_fetch_rdata;
    reg                  aw_done_q;
    reg                  p_reissue_ru;

    assign arid     = {ID_W{1'b0}};
    assign arlen    = (arsnoop == ARSNOOP_CLEAN_UNIQUE) ? 8'd0 : 8'd3;
    assign arsize   = 3'd4;
    assign arburst  = 2'b01;
    assign arlock   = 1'b0;
    assign arcache  = CACHE_WB_RWA;
    assign arprot   = 3'b000;
    assign ardomain = DOMAIN_OUTER_SH;
    assign awid     = {ID_W{1'b0}};
    assign awlen    = (awsnoop == AWSNOOP_EVICT) ? 8'd0 : 8'd3;
    assign awsize   = 3'd4;
    assign awburst  = 2'b01;
    assign awlock   = 1'b0;
    assign awcache  = CACHE_WB_RWA;
    assign awprot   = 3'b000;
    assign awdomain = DOMAIN_OUTER_SH;
    assign wstrb    = {STRB_WIDTH{1'b1}};

    wire [INDEX_BITS-1:0] p_set  = p_addr[OFFSET_BITS +: INDEX_BITS];
    wire [TAG_W-1:0]      p_tag  = p_addr[ADDR_WIDTH-1 : OFFSET_BITS + INDEX_BITS];
    wire [1:0]            p_beat = p_addr[5:4];
    wire [1:0]            p_lane = p_addr[3:2];

    // Master lookup decode on p_set
    wire [2:0] m_st0 = st_w0[p_set];
    wire [2:0] m_st1 = st_w1[p_set];
    wire [2:0] m_st2 = st_w2[p_set];
    wire [2:0] m_st3 = st_w3[p_set];
    wire       m_h0  = (m_st0 != CL_I) && (tag_w0[p_set] == p_tag);
    wire       m_h1  = (m_st1 != CL_I) && (tag_w1[p_set] == p_tag);
    wire       m_h2  = (m_st2 != CL_I) && (tag_w2[p_set] == p_tag);
    wire       m_h3  = (m_st3 != CL_I) && (tag_w3[p_set] == p_tag);
    wire       m_hit = m_h0 | m_h1 | m_h2 | m_h3;
    wire [2:0] m_pl  = plru[p_set];
    wire [1:0] m_plru_vic = m_pl[0] ? (m_pl[2] ? 2'd3 : 2'd2) : (m_pl[1] ? 2'd1 : 2'd0);

    reg [1:0]       m_hit_way_c, m_vic_way_c, m_pway_st_c_idx;
    reg [2:0]       m_hit_st_c,  m_vic_st_c,  p_cur_st_c;
    reg [TAG_W-1:0] m_vic_tag_c, p_cur_tag_c;

    always @* begin
        if      (m_h0) begin m_hit_way_c = 2'd0; m_hit_st_c = m_st0; end
        else if (m_h1) begin m_hit_way_c = 2'd1; m_hit_st_c = m_st1; end
        else if (m_h2) begin m_hit_way_c = 2'd2; m_hit_st_c = m_st2; end
        else           begin m_hit_way_c = 2'd3; m_hit_st_c = m_st3; end

        if      (m_st0 == CL_I) m_vic_way_c = 2'd0;
        else if (m_st1 == CL_I) m_vic_way_c = 2'd1;
        else if (m_st2 == CL_I) m_vic_way_c = 2'd2;
        else if (m_st3 == CL_I) m_vic_way_c = 2'd3;
        else                    m_vic_way_c = m_plru_vic;

        case (m_vic_way_c)
            2'd0: begin m_vic_st_c = m_st0; m_vic_tag_c = tag_w0[p_set]; end
            2'd1: begin m_vic_st_c = m_st1; m_vic_tag_c = tag_w1[p_set]; end
            2'd2: begin m_vic_st_c = m_st2; m_vic_tag_c = tag_w2[p_set]; end
            2'd3: begin m_vic_st_c = m_st3; m_vic_tag_c = tag_w3[p_set]; end
        endcase

        case (p_way)
            2'd0: begin p_cur_st_c = m_st0; p_cur_tag_c = tag_w0[p_set]; end
            2'd1: begin p_cur_st_c = m_st1; p_cur_tag_c = tag_w1[p_set]; end
            2'd2: begin p_cur_st_c = m_st2; p_cur_tag_c = tag_w2[p_set]; end
            2'd3: begin p_cur_st_c = m_st3; p_cur_tag_c = tag_w3[p_set]; end
        endcase
    end

    // ---- Snoop Context & Combinational Lookup ----------------------------
    reg [1:0]            sn_way;
    reg [INDEX_BITS-1:0] sn_set_reg;
    reg [1:0]            sn_beat;

    wire [INDEX_BITS-1:0] sn_set = acaddr[OFFSET_BITS +: INDEX_BITS];
    wire [TAG_W-1:0]      sn_tag = acaddr[ADDR_WIDTH-1 : OFFSET_BITS + INDEX_BITS];
    wire [2:0] s_st0 = st_w0[sn_set];
    wire [2:0] s_st1 = st_w1[sn_set];
    wire [2:0] s_st2 = st_w2[sn_set];
    wire [2:0] s_st3 = st_w3[sn_set];
    wire       s_h0  = (s_st0 != CL_I) && (tag_w0[sn_set] == sn_tag);
    wire       s_h1  = (s_st1 != CL_I) && (tag_w1[sn_set] == sn_tag);
    wire       s_h2  = (s_st2 != CL_I) && (tag_w2[sn_set] == sn_tag);
    wire       s_h3  = (s_st3 != CL_I) && (tag_w3[sn_set] == sn_tag);
    wire       s_hit = s_h0 | s_h1 | s_h2 | s_h3;

    reg [1:0] s_hit_way_c;
    reg [2:0] s_hit_st_c;
    reg [4:0] s_crresp_c;
    reg       s_send_cd_c;
    reg [2:0] s_next_st_c;
    reg       s_upd_st_c;

    always @* begin
        if      (s_h0) begin s_hit_way_c = 2'd0; s_hit_st_c = s_st0; end
        else if (s_h1) begin s_hit_way_c = 2'd1; s_hit_st_c = s_st1; end
        else if (s_h2) begin s_hit_way_c = 2'd2; s_hit_st_c = s_st2; end
        else           begin s_hit_way_c = 2'd3; s_hit_st_c = s_st3; end

        s_crresp_c  = 5'b00000;
        s_send_cd_c = 1'b0;
        s_next_st_c = s_hit_st_c;
        s_upd_st_c  = 1'b0;

        if (s_hit) begin
            case (acsnoop)
                ACSNOOP_READ_SHARED: begin
                    if (s_hit_st_c == CL_M) begin
                        // M->O: WasUnique=1, IsShared=1, PassDirty=0, DataTransfer=1
                        s_crresp_c  = 5'b11001;
                        s_send_cd_c = 1'b1;
                        s_next_st_c = CL_O;
                        s_upd_st_c  = 1'b1;
                    end else if (s_hit_st_c == CL_O) begin
                        // O->O: IsShared=1, PassDirty=0, DataTransfer=1
                        s_crresp_c  = 5'b01001;
                        s_send_cd_c = 1'b1;
                    end else if (s_hit_st_c == CL_E) begin
                        // E->S: WasUnique=1, IsShared=1, PassDirty=0, DataTransfer=1 (ace-interface.md §5.3)
                        s_crresp_c  = 5'b11001;
                        s_send_cd_c = 1'b1;
                        s_next_st_c = CL_S;
                        s_upd_st_c  = 1'b1;
                    end else begin // CL_S
                        s_crresp_c  = 5'b01000;
                    end
                end

                ACSNOOP_READ_UNIQUE,
                ACSNOOP_CLEAN_INVALID: begin
                    s_next_st_c = CL_I;
                    s_upd_st_c  = 1'b1;
                    if (s_hit_st_c == CL_M || s_hit_st_c == CL_O) begin
                        // PassDirty=1, DataTransfer=1 (+ WasUnique if M)
                        s_crresp_c  = {(s_hit_st_c == CL_M), 4'b0101};
                        s_send_cd_c = 1'b1;
                    end else begin
                        s_crresp_c  = {(s_hit_st_c == CL_E), 4'b0000};
                    end
                end

                ACSNOOP_MAKE_INVALID: begin
                    s_crresp_c  = {(s_hit_st_c == CL_M || s_hit_st_c == CL_E), 4'b0000};
                    s_next_st_c = CL_I;
                    s_upd_st_c  = 1'b1;
                end

                default: ;
            endcase
        end
    end

    // Lock BRAM only on exact clock cycles where Master uses BRAM (never stall AC during bus waits)
    wire m_ram_busy_c = (m_state == M_CHK) || (m_state == M_HIT_RD0) || (m_state == M_HIT_RD) || (m_state == M_HIT_WR) ||
                        ((m_state == M_R_WAIT) && rvalid) || (m_state == M_RACK) ||
                        ((m_state == M_AW_WAIT) && (awsnoop == AWSNOOP_WRITE_BACK)) ||
                        (m_state == M_WB_RD) || ((m_state == M_W_WAIT) && wready);
    assign acready    = (sn_state == SN_IDLE) && !m_ram_busy_c;
    wire sn_accept_c  = acvalid && acready;
    assign cmd_ready  = (m_state == M_IDLE) && (sn_state == SN_IDLE) && !acvalid;

    // ---- Shared Single-Port Synchronous BRAM Multiplexing -----------------
    wire p_still_valid_c   = (p_cur_st_c != CL_I) && (p_cur_tag_c == p_tag);
    wire cu_keep_data_c    = (arsnoop == ARSNOOP_CLEAN_UNIQUE) && p_hit_kept && p_still_valid_c;

    reg [7:0]            ram_addr_c;
    reg [3:0]            ram_we_c;
    reg [CPU_DATA_W-1:0] ram_w0_c, ram_w1_c, ram_w2_c, ram_w3_c;
    reg [CPU_DATA_W-1:0] ram_q0,   ram_q1,   ram_q2,   ram_q3;

    always @* begin
        ram_addr_c = {p_way, p_set, p_beat};
        ram_we_c   = 4'b0000;
        ram_w0_c   = rdata[31:0];
        ram_w1_c   = rdata[63:32];
        ram_w2_c   = rdata[95:64];
        ram_w3_c   = rdata[127:96];

        if (sn_state == SN_RD0) begin
            ram_addr_c = {sn_way, sn_set_reg, 2'd0};
        end else if ((sn_state == SN_CD) && cdready && (sn_beat != 2'd3)) begin
            ram_addr_c = {sn_way, sn_set_reg, sn_beat + 2'd1};
        end else if (m_state == M_HIT_WR) begin
            ram_addr_c = {p_way, p_set, p_beat};
            ram_we_c   = (4'b0001 << p_lane);
            ram_w0_c   = p_wdata;
            ram_w1_c   = p_wdata;
            ram_w2_c   = p_wdata;
            ram_w3_c   = p_wdata;
        end else if (m_state == M_HIT_RD0) begin
            ram_addr_c = {p_way, p_set, p_beat};
        end else if (m_state == M_R_WAIT) begin
            ram_addr_c = (arsnoop == ARSNOOP_CLEAN_UNIQUE) ? {p_way, p_set, p_beat} : {p_way, p_set, m_beat};
            if (rvalid && (rresp[1:0] == 2'b00)) begin
                if (arsnoop == ARSNOOP_CLEAN_UNIQUE) begin
                    if (cu_keep_data_c && (p_op == 3'd2)) begin
                        ram_we_c = (4'b0001 << p_lane);
                        ram_w0_c = p_wdata;
                        ram_w1_c = p_wdata;
                        ram_w2_c = p_wdata;
                        ram_w3_c = p_wdata;
                    end
                end else begin
                    ram_we_c = 4'b1111;
                    if ((p_op == 3'd2) && (m_beat == p_beat)) begin
                        if (p_lane == 2'd0) ram_w0_c = p_wdata;
                        if (p_lane == 2'd1) ram_w1_c = p_wdata;
                        if (p_lane == 2'd2) ram_w2_c = p_wdata;
                        if (p_lane == 2'd3) ram_w3_c = p_wdata;
                    end
                end
            end
        end else if ((m_state == M_CHK) && (((p_op == 3'd3) && m_hit && (m_hit_st_c == CL_M || m_hit_st_c == CL_O)) ||
                                             ((p_op != 3'd3) && !m_hit && (m_vic_st_c == CL_M || m_vic_st_c == CL_O)))) begin
            ram_addr_c = {((p_op == 3'd3) ? m_hit_way_c : m_vic_way_c), p_set, 2'd0};
        end else if ((m_state == M_W_WAIT) && wready && (m_beat != 2'd3)) begin
            ram_addr_c = {p_way, p_set, m_beat + 2'd1};
        end
    end

    always @(posedge clk) begin
        if (ram_we_c[0]) data_b0[ram_addr_c] <= ram_w0_c;
        if (ram_we_c[1]) data_b1[ram_addr_c] <= ram_w1_c;
        if (ram_we_c[2]) data_b2[ram_addr_c] <= ram_w2_c;
        if (ram_we_c[3]) data_b3[ram_addr_c] <= ram_w3_c;
        ram_q0 <= data_b0[ram_addr_c];
        ram_q1 <= data_b1[ram_addr_c];
        ram_q2 <= data_b2[ram_addr_c];
        ram_q3 <= data_b3[ram_addr_c];
    end

    // ---- Way State, Tag & PLRU Update Tasks -------------------------------
    reg                  st_we_c;
    reg [1:0]            st_way_c;
    reg [INDEX_BITS-1:0] st_set_c;
    reg [2:0]            st_val_c;
    reg                  tag_we_c;
    reg                  plru_we_c;

    genvar s_i;
    generate
        for (s_i = 0; s_i < SETS; s_i = s_i + 1) begin : G_SET
            always @(posedge clk or negedge rst_n) begin
                if (!rst_n) begin
                    st_w0[s_i] <= CL_I;
                    st_w1[s_i] <= CL_I;
                    st_w2[s_i] <= CL_I;
                    st_w3[s_i] <= CL_I;
                    plru[s_i]  <= 3'b000;
                end else begin
                    if (st_we_c && (st_set_c == s_i[INDEX_BITS-1:0])) begin
                        case (st_way_c)
                            2'd0: st_w0[s_i] <= st_val_c;
                            2'd1: st_w1[s_i] <= st_val_c;
                            2'd2: st_w2[s_i] <= st_val_c;
                            2'd3: st_w3[s_i] <= st_val_c;
                        endcase
                    end
                    if (plru_we_c && (st_set_c == s_i[INDEX_BITS-1:0])) begin
                        case (st_way_c)
                            2'd0: begin plru[s_i][0] <= 1'b1; plru[s_i][1] <= 1'b1; end
                            2'd1: begin plru[s_i][0] <= 1'b1; plru[s_i][1] <= 1'b0; end
                            2'd2: begin plru[s_i][0] <= 1'b0; plru[s_i][2] <= 1'b1; end
                            2'd3: begin plru[s_i][0] <= 1'b0; plru[s_i][2] <= 1'b0; end
                        endcase
                    end
                end
            end
        end
    endgenerate

    always @(posedge clk) begin
        if (tag_we_c) begin
            case (st_way_c)
                2'd0: tag_w0[st_set_c] <= p_tag;
                2'd1: tag_w1[st_set_c] <= p_tag;
                2'd2: tag_w2[st_set_c] <= p_tag;
                2'd3: tag_w3[st_set_c] <= p_tag;
            endcase
        end
    end

    always @* begin
        st_we_c   = 1'b0;
        st_way_c  = p_way;
        st_set_c  = p_set;
        st_val_c  = CL_I;
        tag_we_c  = 1'b0;
        plru_we_c = 1'b0;

        if ((sn_state == SN_IDLE) && sn_accept_c && s_upd_st_c) begin
            st_we_c  = 1'b1;
            st_way_c = s_hit_way_c;
            st_set_c = sn_set;
            st_val_c = s_next_st_c;
        end else if (m_state == M_CHK) begin
            if (m_hit && (p_op != 3'd3)) begin
                if (p_op == 3'd0 || ((p_op == 3'd1 || p_op == 3'd2) && (m_hit_st_c == CL_M || m_hit_st_c == CL_E))) begin
                    st_way_c  = m_hit_way_c;
                    plru_we_c = 1'b1;
                    if ((p_op == 3'd2) && (m_hit_st_c == CL_M || m_hit_st_c == CL_E)) begin
                        st_we_c  = 1'b1;
                        st_val_c = CL_M;
                    end
                end
            end
        end else if ((m_state == M_R_WAIT) && rvalid && rlast) begin
            if (!p_rerr && (rresp[1:0] == 2'b00)) begin
                if (arsnoop != ARSNOOP_CLEAN_UNIQUE || cu_keep_data_c) begin
                    st_we_c   = 1'b1;
                    tag_we_c  = 1'b1;
                    plru_we_c = 1'b1;
                    if (p_op == 3'd2)
                        st_val_c = CL_M;
                    else if (p_op == 3'd1)
                        st_val_c = (rresp[2] || (arsnoop == ARSNOOP_CLEAN_UNIQUE && (p_cur_st_c == CL_O))) ? CL_M : CL_E;
                    else
                        st_val_c = rresp[3] ? CL_S : CL_E;
                end
            end
        end else if ((m_state == M_B_WAIT) && bvalid && (bresp == 2'b00)) begin
            if (p_cur_st_c != CL_I) begin
                st_we_c  = 1'b1;
                st_val_c = CL_I;
            end
        end
    end

    // ---- Master Sequential FSM --------------------------------------------
    wire [CPU_DATA_W-1:0] rdata_word_c =
        (p_lane == 2'd0) ? rdata[31:0] :
        (p_lane == 2'd1) ? rdata[63:32] :
        (p_lane == 2'd2) ? rdata[95:64] : rdata[127:96];

    wire [CPU_DATA_W-1:0] ram_word_c =
        (p_lane == 2'd0) ? ram_q0 :
        (p_lane == 2'd1) ? ram_q1 :
        (p_lane == 2'd2) ? ram_q2 : ram_q3;

    always @(posedge clk or negedge rst_n) begin
        if (!rst_n) begin
            m_state       <= M_IDLE;
            cmd_done      <= 1'b0;
            cmd_rdata     <= {CPU_DATA_W{1'b0}};
            cmd_err       <= 1'b0;
            p_op          <= 3'd0;
            p_addr        <= {ADDR_WIDTH{1'b0}};
            p_wdata       <= {CPU_DATA_W{1'b0}};
            p_way         <= 2'd0;
            m_beat        <= 2'd0;
            p_need_refill <= 1'b0;
            p_hit_kept    <= 1'b0;
            p_rerr        <= 1'b0;
            p_fetch_rdata <= 1'b0;
            aw_done_q     <= 1'b0;
            p_reissue_ru  <= 1'b0;

            arvalid  <= 1'b0;
            araddr   <= {ADDR_WIDTH{1'b0}};
            arsnoop  <= 4'd0;
            rready   <= 1'b0;
            rack     <= 1'b0;

            awvalid  <= 1'b0;
            awaddr   <= {ADDR_WIDTH{1'b0}};
            awsnoop  <= 3'd0;
            wvalid   <= 1'b0;
            wdata    <= {DATA_WIDTH{1'b0}};
            wlast    <= 1'b0;
            bready   <= 1'b0;
            wack     <= 1'b0;
        end else begin
            cmd_done <= 1'b0;
            rack     <= 1'b0;
            wack     <= 1'b0;

            case (m_state)
                M_IDLE: begin
                    p_need_refill <= 1'b0;
                    p_hit_kept    <= 1'b0;
                    p_rerr        <= 1'b0;
                    p_fetch_rdata <= 1'b0;
                    aw_done_q     <= 1'b0;
                    p_reissue_ru  <= 1'b0;
                    if (cmd_valid && cmd_ready) begin
                        p_op    <= cmd_op;
                        p_addr  <= cmd_addr;
                        p_wdata <= cmd_wdata;
                        cmd_err <= 1'b0;
                        m_state <= M_CHK;
                    end
                end

                M_CHK: begin
                    if (p_op == 3'd3) begin // Evict
                        if (!m_hit) begin
                            cmd_done <= 1'b1;
                            m_state  <= M_IDLE;
                        end else begin
                            p_way     <= m_hit_way_c;
                            awvalid   <= 1'b1;
                            aw_done_q <= 1'b0;
                            awaddr    <= {p_tag, p_set, {OFFSET_BITS{1'b0}}};
                            awsnoop   <= (m_hit_st_c == CL_M || m_hit_st_c == CL_O) ? AWSNOOP_WRITE_BACK : AWSNOOP_EVICT;
                            m_beat    <= 2'd0;
                            // Decouple WriteBack WVALID from AWREADY (ARM IHI 0022H A3.3)
                            m_state   <= (m_hit_st_c == CL_M || m_hit_st_c == CL_O) ? M_WB_RD : M_AW_WAIT;
                        end
                    end else if (m_hit) begin
                        p_way <= m_hit_way_c;
                        if (p_op == 3'd0) begin
                            m_state <= M_HIT_RD0;
                        end else if (m_hit_st_c == CL_M || m_hit_st_c == CL_E) begin
                            if (p_op == 3'd1) begin
                                m_state <= M_HIT_RD0;
                            end else begin
                                m_state <= M_HIT_WR;
                            end
                        end else begin // CL_S or CL_O upgrade via CleanUnique
                            p_hit_kept <= 1'b1;
                            arvalid    <= 1'b1;
                            araddr     <= {p_tag, p_set, {OFFSET_BITS{1'b0}}};
                            arsnoop    <= ARSNOOP_CLEAN_UNIQUE;
                            m_state    <= M_AR_WAIT;
                        end
                    end else begin // Cache Miss
                        p_way <= m_vic_way_c;
                        if (m_vic_st_c != CL_I) begin
                            p_need_refill <= 1'b1;
                            awvalid       <= 1'b1;
                            aw_done_q     <= 1'b0;
                            awaddr        <= {m_vic_tag_c, p_set, {OFFSET_BITS{1'b0}}};
                            awsnoop       <= (m_vic_st_c == CL_M || m_vic_st_c == CL_O) ? AWSNOOP_WRITE_BACK : AWSNOOP_EVICT;
                            m_beat        <= 2'd0;
                            m_state       <= (m_vic_st_c == CL_M || m_vic_st_c == CL_O) ? M_WB_RD : M_AW_WAIT;
                        end else begin
                            arvalid <= 1'b1;
                            araddr  <= {p_tag, p_set, {OFFSET_BITS{1'b0}}};
                            arsnoop <= (p_op == 3'd0) ? ARSNOOP_READ_SHARED : ARSNOOP_READ_UNIQUE;
                            m_state <= M_AR_WAIT;
                        end
                    end
                end

                M_HIT_RD0: begin
                    m_state <= M_HIT_RD;
                end

                M_HIT_RD: begin
                    cmd_rdata <= ram_word_c;
                    cmd_done  <= 1'b1;
                    m_state   <= M_IDLE;
                end

                M_HIT_WR: begin
                    cmd_rdata <= p_wdata;
                    cmd_done  <= 1'b1;
                    m_state   <= M_IDLE;
                end

                M_AR_WAIT: begin
                    if (arready) begin
                        arvalid <= 1'b0;
                        rready  <= 1'b1;
                        m_beat  <= 2'd0;
                        m_state <= M_R_WAIT;
                    end
                end

                M_R_WAIT: begin
                    if (rvalid) begin
                        if (m_beat == 2'd0) begin
                            p_hit_kept <= (arsnoop == ARSNOOP_CLEAN_UNIQUE) && p_hit_kept && p_still_valid_c;
                        end
                        if (rresp[1:0] != 2'b00)
                            p_rerr <= 1'b1;

                        if (arsnoop == ARSNOOP_CLEAN_UNIQUE) begin
                            if (rresp[1:0] == 2'b00 && cu_keep_data_c) begin
                                if (p_op == 3'd2)
                                    cmd_rdata <= p_wdata;
                                else
                                    p_fetch_rdata <= 1'b1;
                            end else if (rresp[1:0] == 2'b00) begin
                                // Late CleanUnique invalidated while waiting: reissue ReadUnique
                                p_reissue_ru <= 1'b1;
                            end
                        end else if (p_op == 3'd2) begin
                            cmd_rdata <= p_wdata;
                        end else if (m_beat == p_beat) begin
                            cmd_rdata <= rdata_word_c;
                        end

                        if (rlast) begin
                            rready  <= 1'b0;
                            rack    <= 1'b1;
                            m_state <= M_RACK;
                        end else begin
                            m_beat <= m_beat + 2'd1;
                        end
                    end
                end

                M_RACK: begin
                    if (p_reissue_ru && !p_rerr) begin
                        p_reissue_ru <= 1'b0;
                        p_hit_kept   <= 1'b0;
                        arvalid      <= 1'b1;
                        araddr       <= {p_tag, p_set, {OFFSET_BITS{1'b0}}};
                        arsnoop      <= ARSNOOP_READ_UNIQUE;
                        m_state      <= M_AR_WAIT;
                    end else begin
                        if (p_fetch_rdata)
                            cmd_rdata <= ram_word_c;
                        cmd_err  <= p_rerr;
                        cmd_done <= 1'b1;
                        m_state  <= M_IDLE;
                    end
                end

                M_AW_WAIT: begin
                    if (awvalid && awready) begin
                        awvalid   <= 1'b0;
                        aw_done_q <= 1'b1;
                        bready    <= 1'b1;
                        m_state   <= M_B_WAIT;
                    end
                end

                M_WB_RD: begin
                    if (awvalid && awready) begin
                        awvalid   <= 1'b0;
                        aw_done_q <= 1'b1;
                    end
                    wdata   <= {ram_q3, ram_q2, ram_q1, ram_q0};
                    wlast   <= (m_beat == 2'd3);
                    wvalid  <= 1'b1;
                    m_state <= M_W_WAIT;
                end

                M_W_WAIT: begin
                    if (awvalid && awready) begin
                        awvalid   <= 1'b0;
                        aw_done_q <= 1'b1;
                    end
                    if (wready) begin
                        wvalid <= 1'b0;
                        if (m_beat == 2'd3) begin
                            if (aw_done_q || (awvalid && awready)) begin
                                bready  <= 1'b1;
                                m_state <= M_B_WAIT;
                            end else begin
                                m_state <= M_AW_WAIT;
                            end
                        end else begin
                            m_beat  <= m_beat + 2'd1;
                            m_state <= M_WB_RD;
                        end
                    end
                end

                M_B_WAIT: begin
                    if (bvalid) begin
                        bready <= 1'b0;
                        wack   <= 1'b1;
                        if (bresp != 2'b00)
                            cmd_err <= 1'b1;
                        m_state <= M_WACK;
                    end
                end

                M_WACK: begin
                    if (p_need_refill && !cmd_err) begin
                        p_need_refill <= 1'b0;
                        arvalid <= 1'b1;
                        araddr  <= {p_tag, p_set, {OFFSET_BITS{1'b0}}};
                        arsnoop <= (p_op == 3'd0) ? ARSNOOP_READ_SHARED : ARSNOOP_READ_UNIQUE;
                        m_state <= M_AR_WAIT;
                    end else begin
                        cmd_done <= 1'b1;
                        m_state  <= M_IDLE;
                    end
                end

                default: m_state <= M_IDLE;
            endcase
        end
    end

    // ---- Snoop Sequential FSM ---------------------------------------------
    always @(posedge clk or negedge rst_n) begin
        if (!rst_n) begin
            sn_state   <= SN_IDLE;
            sn_way     <= 2'd0;
            sn_set_reg <= {INDEX_BITS{1'b0}};
            sn_beat    <= 2'd0;
            crvalid    <= 1'b0;
            crresp     <= 5'd0;
            cdvalid    <= 1'b0;
            cddata     <= {DATA_WIDTH{1'b0}};
            cdlast     <= 1'b0;
        end else begin
            if (crvalid && crready)
                crvalid <= 1'b0;

            case (sn_state)
                SN_IDLE: begin
                    cdvalid <= 1'b0;
                    if (sn_accept_c) begin
                        crvalid    <= 1'b1;
                        crresp     <= s_crresp_c;
                        sn_way     <= s_hit_way_c;
                        sn_set_reg <= sn_set;
                        sn_beat    <= 2'd0;
                        sn_state   <= s_send_cd_c ? SN_RD0 : SN_CR;
                    end
                end

                SN_CR: begin
                    if (!crvalid || crready)
                        sn_state <= SN_IDLE;
                end

                SN_RD0: begin
                    sn_state <= SN_RD;
                end

                SN_RD: begin
                    cddata   <= {ram_q3, ram_q2, ram_q1, ram_q0};
                    cdlast   <= (sn_beat == 2'd3);
                    cdvalid  <= 1'b1;
                    sn_state <= SN_CD;
                end

                SN_CD: begin
                    if (cdready) begin
                        cdvalid <= 1'b0;
                        if (sn_beat == 2'd3)
                            sn_state <= (!crvalid || crready) ? SN_IDLE : SN_CR;
                        else begin
                            sn_beat  <= sn_beat + 2'd1;
                            sn_state <= SN_RD;
                        end
                    end
                end

                default: sn_state <= SN_IDLE;
            endcase
        end
    end

endmodule
