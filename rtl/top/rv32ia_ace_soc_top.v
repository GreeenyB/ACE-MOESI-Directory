`timescale 1ns/1ps
`include "ace_defines.vh"

// Integrated 4-Core RV32IA + AMBA 4 ACE MOESI Sparse Directory + Shared Non-Inclusive L2 SoC Top.
// Reuses:
//   - NUM_CORES x ace_core_tile (RV32IA, private L1I, MOESI ACE L1D, LR/SC/AMO, MMIO bypass)
//   - ace_directory_controller #(.NUM_CORES(NUM_CORES), .ID_W(4))
//   - cache_L2 (unchanged 4-way 64-set 16 KiB non-inclusive shared L2, 32-bit AXI4-Full master)
// Adds:
//   - Lightweight L2 upstream arbiter (L1I refill ports + Directory 64B line port)
//   - Uncached MMIO status/signature block (0x00030000 - 0x000301FF)
module rv32ia_ace_soc_top #(
    parameter integer NUM_CORES  = 4,
    parameter integer ADDR_WIDTH = 32,
    parameter integer DATA_WIDTH = 128,
    parameter integer STRB_WIDTH = 16,
    parameter integer ID_W       = 4
)(
    input  wire                   clk,
    input  wire                   rst_n,

    // 32-bit AXI4-Full master (from non-inclusive L2 to external 256 KiB main memory)
    output wire [ADDR_WIDTH-1:0]  m_axi_awaddr,
    output wire [7:0]             m_axi_awlen,
    output wire [2:0]             m_axi_awsize,
    output wire [1:0]             m_axi_awburst,
    output wire                   m_axi_awvalid,
    input  wire                   m_axi_awready,
    output wire [31:0]            m_axi_wdata,
    output wire [3:0]             m_axi_wstrb,
    output wire                   m_axi_wlast,
    output wire                   m_axi_wvalid,
    input  wire                   m_axi_wready,
    input  wire [1:0]             m_axi_bresp,
    input  wire                   m_axi_bvalid,
    output wire                   m_axi_bready,
    output wire [ADDR_WIDTH-1:0]  m_axi_araddr,
    output wire [7:0]             m_axi_arlen,
    output wire [2:0]             m_axi_arsize,
    output wire [1:0]             m_axi_arburst,
    output wire                   m_axi_arvalid,
    input  wire                   m_axi_arready,
    input  wire [31:0]            m_axi_rdata,
    input  wire [1:0]             m_axi_rresp,
    input  wire                   m_axi_rlast,
    input  wire                   m_axi_rvalid,
    output wire                   m_axi_rready,

    // Platform signature & fault observability
    output reg                    sig_done_o,
    output reg  [31:0]            sig_pass_o,
    output reg  [31:0]            sig_fail_code_o,
    output reg  [31:0]            sig_core_done_mask_o,
    output reg  [31:0]            sig_checksum_o,
    output wire                   protocol_fault_o,
    output wire [NUM_CORES-1:0]   core_halted_o,
    output wire [NUM_CORES-1:0]   core_fault_o
);

    // ---- Per-core L1I, MMIO, and AMBA 4 ACE wires --------------------------
    wire [NUM_CORES-1:0]            i_req_valid, i_req_ready, i_resp_valid, i_resp_ready;
    wire [NUM_CORES*26-1:0]         i_req_addr;
    wire [NUM_CORES*512-1:0]        i_resp_data;

    wire [NUM_CORES-1:0]            mmio_req_valid, mmio_req_ready, mmio_req_we, mmio_resp_valid;
    wire [NUM_CORES*ADDR_WIDTH-1:0] mmio_req_addr;
    wire [NUM_CORES*32-1:0]         mmio_req_wdata, mmio_resp_rdata;
    wire [NUM_CORES*5-1:0]          mmio_resp_fault;

    wire [NUM_CORES-1:0]            awvalid, awready, wvalid, wready, wlast, bvalid, bready;
    wire [NUM_CORES*ID_W-1:0]       awid, bid, arid, rid;
    wire [NUM_CORES*ADDR_WIDTH-1:0] awaddr, araddr;
    wire [NUM_CORES*8-1:0]          awlen, arlen;
    wire [NUM_CORES*3-1:0]          awsize, awsnoop, arsize;
    wire [NUM_CORES*2-1:0]          awburst, awdomain, bresp, arburst, ardomain;
    wire [NUM_CORES*DATA_WIDTH-1:0] wdata, rdata, cddata;
    wire [NUM_CORES*STRB_WIDTH-1:0] wstrb;
    wire [NUM_CORES-1:0]            arvalid, arready, rvalid, rready, rlast, rack, wack;
    wire [NUM_CORES*4-1:0]          arsnoop, rresp;
    wire [NUM_CORES-1:0]            acvalid, acready, crvalid, crready, cdvalid, cdready, cdlast;
    wire [ADDR_WIDTH-1:0]           acaddr;
    wire [3:0]                      acsnoop;
    wire [2:0]                      acprot;
    wire [NUM_CORES*5-1:0]          crresp;

    // Directory controller <-> L2 64B line adapter wires
    wire                            dir_mem_req_valid, dir_mem_req_ready, dir_mem_req_we;
    wire [ADDR_WIDTH-1:0]           dir_mem_req_addr;
    wire                            dir_mem_wvalid, dir_mem_wready, dir_mem_wlast;
    wire [DATA_WIDTH-1:0]           dir_mem_wdata;
    wire [STRB_WIDTH-1:0]           dir_mem_wstrb;
    wire                            dir_mem_rvalid, dir_mem_rready, dir_mem_rlast;
    wire [DATA_WIDTH-1:0]           dir_mem_rdata;

    // Fixed ACE attributes omitted by ace_core_tile (Outer Shareable, WB RWA, non-exclusive)
    wire [NUM_CORES-1:0]   zero_lock  = {NUM_CORES{1'b0}};
    wire [NUM_CORES*4-1:0] wb_cache   = {NUM_CORES{4'b1111}};
    wire [NUM_CORES*3-1:0] zero_prot  = {NUM_CORES{3'b000}};

    genvar c;
    generate
        for (c = 0; c < NUM_CORES; c = c + 1) begin : G_CORE
            ace_core_tile #(
                .NUM_CORES (NUM_CORES),
                .CORE_ID   (c)
            ) u_tile (
                .clk                         (clk),
                .rst_n                       (rst_n),
                .debug_addr                  (5'd0),
                .debug_ren                   (1'b0),
                .debug_data                  (),
                .i_req_valid                 (i_req_valid[c]),
                .i_req_ready                 (i_req_ready[c]),
                .i_req_addr                  (i_req_addr[c*26 +: 26]),
                .i_resp_valid                (i_resp_valid[c]),
                .i_resp_ready                (i_resp_ready[c]),
                .i_resp_data                 (i_resp_data[c*512 +: 512]),
                .mmio_req_valid              (mmio_req_valid[c]),
                .mmio_req_ready              (mmio_req_ready[c]),
                .mmio_req_we                 (mmio_req_we[c]),
                .mmio_req_addr               (mmio_req_addr[c*ADDR_WIDTH +: ADDR_WIDTH]),
                .mmio_req_wdata              (mmio_req_wdata[c*32 +: 32]),
                .mmio_resp_valid             (mmio_resp_valid[c]),
                .mmio_resp_rdata             (mmio_resp_rdata[c*32 +: 32]),
                .mmio_resp_fault             (mmio_resp_fault[c*5 +: 5]),
                .m_ace_awid                  (awid[c*ID_W +: ID_W]),
                .m_ace_awaddr                (awaddr[c*ADDR_WIDTH +: ADDR_WIDTH]),
                .m_ace_awlen                 (awlen[c*8 +: 8]),
                .m_ace_awsize                (awsize[c*3 +: 3]),
                .m_ace_awburst               (awburst[c*2 +: 2]),
                .m_ace_awsnoop               (awsnoop[c*3 +: 3]),
                .m_ace_awdomain              (awdomain[c*2 +: 2]),
                .m_ace_awvalid               (awvalid[c]),
                .m_ace_awready               (awready[c]),
                .m_ace_wdata                 (wdata[c*DATA_WIDTH +: DATA_WIDTH]),
                .m_ace_wstrb                 (wstrb[c*STRB_WIDTH +: STRB_WIDTH]),
                .m_ace_wlast                 (wlast[c]),
                .m_ace_wvalid                (wvalid[c]),
                .m_ace_wready                (wready[c]),
                .m_ace_bid                   (bid[c*ID_W +: ID_W]),
                .m_ace_bresp                 (bresp[c*2 +: 2]),
                .m_ace_bvalid                (bvalid[c]),
                .m_ace_bready                (bready[c]),
                .m_ace_arid                  (arid[c*ID_W +: ID_W]),
                .m_ace_araddr                (araddr[c*ADDR_WIDTH +: ADDR_WIDTH]),
                .m_ace_arlen                 (arlen[c*8 +: 8]),
                .m_ace_arsize                (arsize[c*3 +: 3]),
                .m_ace_arburst               (arburst[c*2 +: 2]),
                .m_ace_arsnoop               (arsnoop[c*4 +: 4]),
                .m_ace_ardomain              (ardomain[c*2 +: 2]),
                .m_ace_arvalid               (arvalid[c]),
                .m_ace_arready               (arready[c]),
                .m_ace_rid                   (rid[c*ID_W +: ID_W]),
                .m_ace_rdata                 (rdata[c*DATA_WIDTH +: DATA_WIDTH]),
                .m_ace_rresp                 (rresp[c*4 +: 4]),
                .m_ace_rlast                 (rlast[c]),
                .m_ace_rvalid                (rvalid[c]),
                .m_ace_rready                (rready[c]),
                .s_ace_acaddr                (acaddr),
                .s_ace_acsnoop               (acsnoop),
                .s_ace_acprot                (acprot),
                .s_ace_acvalid               (acvalid[c]),
                .s_ace_acready               (acready[c]),
                .s_ace_crresp                (crresp[c*5 +: 5]),
                .s_ace_crvalid               (crvalid[c]),
                .s_ace_crready               (crready[c]),
                .s_ace_cddata                (cddata[c*DATA_WIDTH +: DATA_WIDTH]),
                .s_ace_cdlast                (cdlast[c]),
                .s_ace_cdvalid               (cdvalid[c]),
                .s_ace_cdready               (cdready[c]),
                .m_ace_rack                  (rack[c]),
                .m_ace_wack                  (wack[c]),
                .core_halted                 (core_halted_o[c]),
                .fault_valid                 (core_fault_o[c]),
                .fault_code                  (),
                .mon_local_moesi_state       (),
                .mon_reservation_valid       (),
                .mon_reservation_clear_valid (),
                .mon_reservation_clear_cause (),
                .mon_amo_active              (),
                .mon_amo_commit              (),
                .mon_same_line_snoop_valid   ()
            );
        end
    endgenerate

    // ---- Upgraded AMBA 4 ACE Sparse Directory Controller -------------------
    ace_directory_controller #(
        .NUM_CORES  (NUM_CORES),
        .ADDR_WIDTH (ADDR_WIDTH),
        .DATA_WIDTH (DATA_WIDTH),
        .STRB_WIDTH (STRB_WIDTH),
        .ID_W       (ID_W),
        .DOMAIN_SH  (`ACE_AXDOMAIN_INNER),
        .RRESP_PASS_DIRTY (1'b0)
    ) u_dir_ctrl (
        .clk              (clk),
        .rst_n            (rst_n),
        .arvalid_i        (arvalid),
        .arready_o        (arready),
        .arid_i           (arid),
        .araddr_i         (araddr),
        .arlen_i          (arlen),
        .arsize_i         (arsize),
        .arburst_i        (arburst),
        .arlock_i         (zero_lock),
        .arcache_i        (wb_cache),
        .arprot_i         (zero_prot),
        .arsnoop_i        (arsnoop),
        .ardomain_i       (ardomain),
        .rvalid_o         (rvalid),
        .rready_i         (rready),
        .rid_o            (rid),
        .rdata_o          (rdata),
        .rresp_o          (rresp),
        .rlast_o          (rlast),
        .rack_i           (rack),
        .awvalid_i        (awvalid),
        .awready_o        (awready),
        .awid_i           (awid),
        .awaddr_i         (awaddr),
        .awlen_i          (awlen),
        .awsize_i         (awsize),
        .awburst_i        (awburst),
        .awlock_i         (zero_lock),
        .awcache_i        (wb_cache),
        .awprot_i         (zero_prot),
        .awsnoop_i        (awsnoop),
        .awdomain_i       (awdomain),
        .wvalid_i         (wvalid),
        .wready_o         (wready),
        .wdata_i          (wdata),
        .wstrb_i          (wstrb),
        .wlast_i          (wlast),
        .bvalid_o         (bvalid),
        .bready_i         (bready),
        .bid_o            (bid),
        .bresp_o          (bresp),
        .wack_i           (wack),
        .acvalid_o        (acvalid),
        .acready_i        (acready),
        .acaddr_o         (acaddr),
        .acsnoop_o        (acsnoop),
        .acprot_o         (acprot),
        .crvalid_i        (crvalid),
        .crready_o        (crready),
        .crresp_i         (crresp),
        .cdvalid_i        (cdvalid),
        .cdready_o        (cdready),
        .cddata_i         (cddata),
        .cdlast_i         (cdlast),
        .mem_req_valid_o  (dir_mem_req_valid),
        .mem_req_ready_i  (dir_mem_req_ready),
        .mem_req_we_o     (dir_mem_req_we),
        .mem_req_addr_o   (dir_mem_req_addr),
        .mem_wvalid_o     (dir_mem_wvalid),
        .mem_wready_i     (dir_mem_wready),
        .mem_wdata_o      (dir_mem_wdata),
        .mem_wstrb_o      (dir_mem_wstrb),
        .mem_wlast_o      (dir_mem_wlast),
        .mem_rvalid_i     (dir_mem_rvalid),
        .mem_rready_o     (dir_mem_rready),
        .mem_rdata_i      (dir_mem_rdata),
        .mem_rlast_i      (dir_mem_rlast),
        .protocol_fault_o (protocol_fault_o)
    );

    // ---- Shared Non-Inclusive L2 Upstream Bridge (Dir 64B + 4x L1I 512b) ---
    localparam [2:0] L2B_IDLE      = 3'd0;
    localparam [2:0] L2B_DIR_W     = 3'd1;
    localparam [2:0] L2B_REQ       = 3'd2;
    localparam [2:0] L2B_DIR_R     = 3'd3;
    localparam [2:0] L2B_IC_RESP   = 3'd4;

    reg [2:0]   l2b_state;
    reg         l2b_is_dir;
    reg         l2b_rw;
    reg [2:0]   l2b_ic_idx;
    reg [31:0]  l2b_addr;
    reg [511:0] l2b_line;
    reg [1:0]   l2b_beat;

    wire        l2_req_ready, l2_resp_valid;
    wire [511:0] l2_resp_rdata;
    reg         l2b_req_sent;

    assign dir_mem_req_ready = (l2b_state == L2B_IDLE);
    assign dir_mem_wready    = (l2b_state == L2B_DIR_W);
    assign dir_mem_rvalid    = (l2b_state == L2B_DIR_R);
    assign dir_mem_rlast     = (l2b_state == L2B_DIR_R) && (l2b_beat == 2'd3);
    assign dir_mem_rdata     = l2b_line[l2b_beat*128 +: 128];

    reg [NUM_CORES-1:0] i_req_ready_r, i_resp_valid_r;
    assign i_req_ready  = i_req_ready_r;
    assign i_resp_valid = i_resp_valid_r;
    genvar ic;
    generate
        for (ic = 0; ic < NUM_CORES; ic = ic + 1) begin : G_IC_DATA
            assign i_resp_data[ic*512 +: 512] = l2b_line;
        end
    endgenerate

    wire l2_req_valid = (l2b_state == L2B_REQ) && !l2b_req_sent;

    integer ii;
    reg found_ic;
    always @(posedge clk or negedge rst_n) begin
        if (!rst_n) begin
            l2b_state      <= L2B_IDLE;
            l2b_is_dir     <= 1'b0;
            l2b_rw         <= 1'b0;
            l2b_ic_idx     <= 3'd0;
            l2b_addr       <= 32'd0;
            l2b_line       <= 512'd0;
            l2b_beat       <= 2'd0;
            l2b_req_sent   <= 1'b0;
            i_req_ready_r  <= {NUM_CORES{1'b0}};
            i_resp_valid_r <= {NUM_CORES{1'b0}};
        end else begin
            i_req_ready_r  <= {NUM_CORES{1'b0}};
            i_resp_valid_r <= {NUM_CORES{1'b0}};

            case (l2b_state)
                L2B_IDLE: begin
                    l2b_beat     <= 2'd0;
                    l2b_req_sent <= 1'b0;
                    if (dir_mem_req_valid) begin
                        l2b_is_dir <= 1'b1;
                        l2b_rw     <= dir_mem_req_we;
                        l2b_addr   <= {dir_mem_req_addr[31:6], 6'd0};
                        l2b_state  <= dir_mem_req_we ? L2B_DIR_W : L2B_REQ;
                    end else begin
                        found_ic = 1'b0;
                        for (ii = 0; ii < NUM_CORES; ii = ii + 1) begin
                            if (!found_ic && i_req_valid[ii]) begin
                                found_ic          = 1'b1;
                                l2b_is_dir        <= 1'b0;
                                l2b_rw            <= 1'b0;
                                l2b_ic_idx        <= ii[2:0];
                                l2b_addr          <= {i_req_addr[ii*26 +: 26], 6'd0};
                                i_req_ready_r[ii] <= 1'b1;
                                l2b_state         <= L2B_REQ;
                            end
                        end
                    end
                end

                L2B_DIR_W: begin
                    if (dir_mem_wvalid) begin
                        l2b_line[l2b_beat*128 +: 128] <= dir_mem_wdata;
                        if (dir_mem_wlast || (l2b_beat == 2'd3)) begin
                            l2b_beat  <= 2'd0;
                            l2b_state <= L2B_REQ;
                        end else begin
                            l2b_beat <= l2b_beat + 2'd1;
                        end
                    end
                end

                L2B_REQ: begin
                    if (l2_req_valid && l2_req_ready)
                        l2b_req_sent <= 1'b1;
                    if (l2_resp_valid) begin
                        l2b_req_sent <= 1'b0;
                        if (l2b_is_dir) begin
                            if (l2b_rw) begin
                                l2b_state <= L2B_IDLE;
                            end else begin
                                l2b_line  <= l2_resp_rdata;
                                l2b_beat  <= 2'd0;
                                l2b_state <= L2B_DIR_R;
                            end
                        end else begin
                            l2b_line <= l2_resp_rdata;
                            i_resp_valid_r[l2b_ic_idx] <= 1'b1;
                            l2b_state <= L2B_IC_RESP;
                        end
                    end
                end

                L2B_DIR_R: begin
                    if (dir_mem_rready) begin
                        if (l2b_beat == 2'd3) begin
                            l2b_beat  <= 2'd0;
                            l2b_state <= L2B_IDLE;
                        end else begin
                            l2b_beat <= l2b_beat + 2'd1;
                        end
                    end
                end

                L2B_IC_RESP: begin
                    if (i_resp_ready[l2b_ic_idx])
                        l2b_state <= L2B_IDLE;
                    else
                        i_resp_valid_r[l2b_ic_idx] <= 1'b1;
                end

                default: l2b_state <= L2B_IDLE;
            endcase
        end
    end

    // ---- Unchanged Non-Inclusive Shared L2 (4-way, 64 sets, 16 KiB) --------
    cache_L2 u_l2 (
        .clk             (clk),
        .rst_n           (rst_n),
        .o_l1_req_ready  (l2_req_ready),
        .i_l1_req_valid  (l2_req_valid),
        .i_l1_req_addr   (l2b_addr),
        .i_l1_req_rw     (l2b_rw),
        .i_l1_req_wdata  (l2b_line),
        .o_l1_resp_valid (l2_resp_valid),
        .o_l1_resp_rdata (l2_resp_rdata),
        .pipeline_stall  (),
        .iAWREADY        (m_axi_awready),
        .oAWADDR         (m_axi_awaddr),
        .oAWLEN          (m_axi_awlen),
        .oAWSIZE         (m_axi_awsize),
        .oAWBURST        (m_axi_awburst),
        .oAWVALID        (m_axi_awvalid),
        .iWREADY         (m_axi_wready),
        .oWDATA          (m_axi_wdata),
        .oWSTRB          (m_axi_wstrb),
        .oWLAST          (m_axi_wlast),
        .oWVALID         (m_axi_wvalid),
        .iBRESP          (m_axi_bresp),
        .iBVALID         (m_axi_bvalid),
        .oBREADY         (m_axi_bready),
        .iARREADY        (m_axi_arready),
        .oARADDR         (m_axi_araddr),
        .oARLEN          (m_axi_arlen),
        .oARSIZE         (m_axi_arsize),
        .oARBURST        (m_axi_arburst),
        .oARVALID        (m_axi_arvalid),
        .iRDATA          (m_axi_rdata),
        .iRRESP          (m_axi_rresp),
        .iRLAST          (m_axi_rlast),
        .iRVALID         (m_axi_rvalid),
        .oRREADY         (m_axi_rready)
    );

    // ---- Shared Uncached MMIO Platform Block (0x00030000 - 0x000301FF) -----
    reg [NUM_CORES-1:0] mmio_ready_r, mmio_rvalid_r;
    reg [31:0]          mmio_rdata_r;
    reg [4:0]           mmio_fault_r;
    assign mmio_req_ready  = mmio_ready_r;
    assign mmio_resp_valid = mmio_rvalid_r;
    genvar mi;
    generate
        for (mi = 0; mi < NUM_CORES; mi = mi + 1) begin : G_MMIO_RESP
            assign mmio_resp_rdata[mi*32 +: 32] = mmio_rdata_r;
            assign mmio_resp_fault[mi*5 +: 5]   = mmio_fault_r;
        end
    endgenerate

    integer mc;
    reg mmio_served;
    reg [31:0] m_addr, m_wdata;
    reg        m_we;
    always @(posedge clk or negedge rst_n) begin
        if (!rst_n) begin
            mmio_ready_r         <= {NUM_CORES{1'b0}};
            mmio_rvalid_r        <= {NUM_CORES{1'b0}};
            mmio_rdata_r         <= 32'd0;
            mmio_fault_r         <= 5'd0;
            sig_done_o           <= 1'b0;
            sig_pass_o           <= 32'd0;
            sig_fail_code_o      <= 32'd0;
            sig_core_done_mask_o <= 32'd0;
            sig_checksum_o       <= 32'd0;
        end else begin
            mmio_ready_r  <= {NUM_CORES{1'b0}};
            mmio_rvalid_r <= {NUM_CORES{1'b0}};
            mmio_fault_r  <= 5'd0;
            mmio_served   = 1'b0;

            for (mc = 0; mc < NUM_CORES; mc = mc + 1) begin
                if (!mmio_served && mmio_req_valid[mc]) begin
                    mmio_served       = 1'b1;
                    mmio_ready_r[mc]  <= 1'b1;
                    mmio_rvalid_r[mc] <= 1'b1;
                    m_addr            = mmio_req_addr[mc*ADDR_WIDTH +: ADDR_WIDTH];
                    m_wdata           = mmio_req_wdata[mc*32 +: 32];
                    m_we              = mmio_req_we[mc];

                    if (m_we) begin
                        case (m_addr)
                            `ACE_SIG_DONE:           sig_done_o           <= m_wdata[0];
                            `ACE_SIG_PASS:           sig_pass_o           <= m_wdata;
                            `ACE_SIG_FAIL_CODE:      sig_fail_code_o      <= m_wdata;
                            `ACE_SIG_CORE_DONE_MASK: sig_core_done_mask_o <= sig_core_done_mask_o | m_wdata;
                            `ACE_SIG_CHECKSUM:       sig_checksum_o       <= m_wdata;
                            default:                 mmio_fault_r         <= `ACE_FAULT_MMIO_UNMAPPED;
                        endcase
                    end else begin
                        case (m_addr)
                            `ACE_SIG_DONE:           mmio_rdata_r <= {31'd0, sig_done_o};
                            `ACE_SIG_PASS:           mmio_rdata_r <= sig_pass_o;
                            `ACE_SIG_FAIL_CODE:      mmio_rdata_r <= sig_fail_code_o;
                            `ACE_SIG_CORE_DONE_MASK: mmio_rdata_r <= sig_core_done_mask_o;
                            `ACE_SIG_CHECKSUM:       mmio_rdata_r <= sig_checksum_o;
                            default:                 mmio_fault_r <= `ACE_FAULT_MMIO_UNMAPPED;
                        endcase
                    end
                end
            end
        end
    end

endmodule
