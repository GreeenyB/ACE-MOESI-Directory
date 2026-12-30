`timescale 1ns/1ps

// Focused self-checking testbench for 4-way Sparse Directory + 128b 4-beat ACE Controller
// Tests N=4 (256 entries) & N=8 (512 entries): ReadShared (E->S, M->O, IsShared/PassDirty),
// ReadUnique, CleanUnique, Evict, WriteBack (+WSTRB), 4-way Tree-PLRU back-invalidation,
// VALID/READY backpressure, and sticky protocol_fault_o without directory state mutation.
module tb_ace_directory_controller;

    parameter NUM_CORES   = 4;
    parameter ADDR_WIDTH  = 32;
    parameter DATA_WIDTH  = 128;
    parameter STRB_WIDTH  = 16;
    parameter ID_W        = 1;
    parameter OFFSET_BITS = 6;

    localparam [3:0] ARS_RS = 4'b0001;
    localparam [3:0] ARS_RU = 4'b0111;
    localparam [3:0] ARS_CU = 4'b1011;
    localparam [3:0] ARS_MU = 4'b1100; // Unsupported legal op -> sticky fault
    localparam [2:0] AWS_WB = 3'b011;
    localparam [2:0] AWS_EV = 3'b100;
    localparam [3:0] ACS_RS = 4'b0001;
    localparam [3:0] ACS_RU = 4'b0111;
    localparam [3:0] ACS_CI = 4'b1001;
    localparam [3:0] ACS_MI = 4'b1101;
    localparam [1:0] DOM_OSH = 2'b10;
    localparam [1:0] DOM_ISH = 2'b01;
    localparam integer INDEX_BITS_TB = (NUM_CORES == 8) ? 7 : 6;
    localparam [31:0]  SET2_STRIDE   = 32'd1 << (OFFSET_BITS + INDEX_BITS_TB);

    reg clk, rst_n;
    initial clk = 1'b0;
    always #5 clk = ~clk;

    // Master ACE buses
    reg  [NUM_CORES-1:0]            arvalid;
    wire [NUM_CORES-1:0]            arready;
    reg  [NUM_CORES*ID_W-1:0]       arid;
    reg  [NUM_CORES*ADDR_WIDTH-1:0] araddr;
    reg  [NUM_CORES*8-1:0]          arlen;
    reg  [NUM_CORES*3-1:0]          arsize;
    reg  [NUM_CORES*2-1:0]          arburst;
    reg  [NUM_CORES-1:0]            arlock;
    reg  [NUM_CORES*4-1:0]          arcache;
    reg  [NUM_CORES*3-1:0]          arprot;
    reg  [NUM_CORES*4-1:0]          arsnoop;
    reg  [NUM_CORES*2-1:0]          ardomain;

    wire [NUM_CORES-1:0]            rvalid;
    reg  [NUM_CORES-1:0]            rready;
    wire [NUM_CORES*ID_W-1:0]       rid;
    wire [NUM_CORES*DATA_WIDTH-1:0] rdata;
    wire [NUM_CORES*4-1:0]          rresp;
    wire [NUM_CORES-1:0]            rlast;
    reg  [NUM_CORES-1:0]            rack;

    reg  [NUM_CORES-1:0]            awvalid;
    wire [NUM_CORES-1:0]            awready;
    reg  [NUM_CORES*ID_W-1:0]       awid;
    reg  [NUM_CORES*ADDR_WIDTH-1:0] awaddr;
    reg  [NUM_CORES*8-1:0]          awlen;
    reg  [NUM_CORES*3-1:0]          awsize;
    reg  [NUM_CORES*2-1:0]          awburst;
    reg  [NUM_CORES-1:0]            awlock;
    reg  [NUM_CORES*4-1:0]          awcache;
    reg  [NUM_CORES*3-1:0]          awprot;
    reg  [NUM_CORES*3-1:0]          awsnoop;
    reg  [NUM_CORES*2-1:0]          awdomain;

    reg  [NUM_CORES-1:0]            wvalid;
    wire [NUM_CORES-1:0]            wready;
    reg  [NUM_CORES*DATA_WIDTH-1:0] wdata;
    reg  [NUM_CORES*STRB_WIDTH-1:0] wstrb;
    reg  [NUM_CORES-1:0]            wlast;

    wire [NUM_CORES-1:0]            bvalid;
    reg  [NUM_CORES-1:0]            bready;
    wire [NUM_CORES*ID_W-1:0]       bid;
    wire [NUM_CORES*2-1:0]          bresp;
    reg  [NUM_CORES-1:0]            wack;

    wire [NUM_CORES-1:0]            acvalid;
    reg  [NUM_CORES-1:0]            acready;
    wire [ADDR_WIDTH-1:0]           acaddr;
    wire [3:0]                      acsnoop;
    wire [2:0]                      acprot;

    reg  [NUM_CORES-1:0]            crvalid;
    wire [NUM_CORES-1:0]            crready;
    reg  [NUM_CORES*5-1:0]          crresp;

    reg  [NUM_CORES-1:0]            cdvalid;
    wire [NUM_CORES-1:0]            cdready;
    reg  [NUM_CORES*DATA_WIDTH-1:0] cddata;
    reg  [NUM_CORES-1:0]            cdlast;

    // Backing 64B memory model
    wire                   mem_req_valid, mem_req_we, mem_wvalid, mem_wlast, mem_rready;
    wire [ADDR_WIDTH-1:0]  mem_req_addr;
    wire [DATA_WIDTH-1:0]  mem_wdata;
    wire [STRB_WIDTH-1:0]  mem_wstrb;
    reg                    mem_req_ready, mem_wready, mem_rvalid, mem_rlast;
    reg  [DATA_WIDTH-1:0]  mem_rdata;
    wire                   protocol_fault;

    ace_directory_controller #(
        .NUM_CORES(NUM_CORES)
    ) dut (
        .clk(clk), .rst_n(rst_n),
        .arvalid_i(arvalid), .arready_o(arready), .arid_i(arid), .araddr_i(araddr),
        .arlen_i(arlen), .arsize_i(arsize), .arburst_i(arburst), .arlock_i(arlock),
        .arcache_i(arcache), .arprot_i(arprot), .arsnoop_i(arsnoop), .ardomain_i(ardomain),
        .rvalid_o(rvalid), .rready_i(rready), .rid_o(rid), .rdata_o(rdata),
        .rresp_o(rresp), .rlast_o(rlast), .rack_i(rack),
        .awvalid_i(awvalid), .awready_o(awready), .awid_i(awid), .awaddr_i(awaddr),
        .awlen_i(awlen), .awsize_i(awsize), .awburst_i(awburst), .awlock_i(awlock),
        .awcache_i(awcache), .awprot_i(awprot), .awsnoop_i(awsnoop), .awdomain_i(awdomain),
        .wvalid_i(wvalid), .wready_o(wready), .wdata_i(wdata), .wstrb_i(wstrb), .wlast_i(wlast),
        .bvalid_o(bvalid), .bready_i(bready), .bid_o(bid), .bresp_o(bresp), .wack_i(wack),
        .acvalid_o(acvalid), .acready_i(acready), .acaddr_o(acaddr), .acsnoop_o(acsnoop), .acprot_o(acprot),
        .crvalid_i(crvalid), .crready_o(crready), .crresp_i(crresp),
        .cdvalid_i(cdvalid), .cdready_o(cdready), .cddata_i(cddata), .cdlast_i(cdlast),
        .mem_req_valid_o(mem_req_valid), .mem_req_ready_i(mem_req_ready),
        .mem_req_we_o(mem_req_we), .mem_req_addr_o(mem_req_addr),
        .mem_wvalid_o(mem_wvalid), .mem_wready_i(mem_wready), .mem_wdata_o(mem_wdata),
        .mem_wstrb_o(mem_wstrb), .mem_wlast_o(mem_wlast),
        .mem_rvalid_i(mem_rvalid), .mem_rready_o(mem_rready), .mem_rdata_i(mem_rdata), .mem_rlast_i(mem_rlast),
        .protocol_fault_o(protocol_fault)
    );

    // -----------------------------------------------------------------------
    // Simple Behavioral 64B Line Memory (512 blocks of 4x128b beats)
    // -----------------------------------------------------------------------
    reg [127:0] main_mem [0:4095];
    reg [1:0]   m_st;
    reg [1:0]   m_beat;
    reg [9:0]   m_blk;
    integer i, j;

    always @(posedge clk or negedge rst_n) begin
        if (!rst_n) begin
            m_st <= 2'd0; m_beat <= 2'd0; m_blk <= 10'd0;
            mem_req_ready <= 1'b1; mem_wready <= 1'b0; mem_rvalid <= 1'b0;
            mem_rlast <= 1'b0; mem_rdata <= 128'd0;
        end else begin
            case (m_st)
                2'd0: begin
                    mem_req_ready <= 1'b1; mem_wready <= 1'b0; mem_rvalid <= 1'b0; mem_rlast <= 1'b0;
                    if (mem_req_valid && mem_req_ready) begin
                        mem_req_ready <= 1'b0;
                        m_blk         <= mem_req_addr[15:6];
                        m_beat        <= 2'd0;
                        if (mem_req_we) begin
                            mem_wready <= 1'b1;
                            m_st       <= 2'd1;
                        end else begin
                            mem_rvalid <= 1'b1;
                            mem_rdata  <= main_mem[{mem_req_addr[15:6], 2'd0}];
                            mem_rlast  <= 1'b0;
                            m_st       <= 2'd2;
                        end
                    end
                end
                2'd1: begin
                    if (mem_wvalid && mem_wready) begin
                        for (j = 0; j < 16; j = j + 1)
                            if (mem_wstrb[j])
                                main_mem[{m_blk, m_beat}][j*8 +: 8] <= mem_wdata[j*8 +: 8];
                        if (mem_wlast || m_beat == 2'd3) begin
                            mem_wready    <= 1'b0;
                            mem_req_ready <= 1'b1;
                            m_st          <= 2'd0;
                        end else begin
                            m_beat <= m_beat + 2'd1;
                        end
                    end
                end
                2'd2: begin
                    if (mem_rvalid && mem_rready) begin
                        if (m_beat == 2'd3) begin
                            mem_rvalid    <= 1'b0;
                            mem_rlast     <= 1'b0;
                            mem_req_ready <= 1'b1;
                            m_st          <= 2'd0;
                        end else begin
                            m_beat    <= m_beat + 2'd1;
                            mem_rdata <= main_mem[{m_blk, m_beat + 2'd1}];
                            mem_rlast <= ((m_beat + 2'd1) == 2'd3);
                        end
                    end
                end
            endcase
        end
    end

    // -----------------------------------------------------------------------
    // Behavioral Coherent Core Snooper Responder (Tracks 512b L1D per core)
    // -----------------------------------------------------------------------
    reg [2:0]   c_st [0:NUM_CORES-1][0:31]; // addr[11:6] subset / slot lookup by tag
    reg [31:0]  c_tag[0:NUM_CORES-1][0:31]; // stores aligned block addr
    reg [511:0] c_dat[0:NUM_CORES-1][0:31]; // 0=I,1=E,2=M,3=S,4=O
    reg         sn_busy [0:NUM_CORES-1];
    reg [1:0]   sn_ph   [0:NUM_CORES-1];
    reg [1:0]   sn_bt   [0:NUM_CORES-1];
    reg [511:0] sn_buf  [0:NUM_CORES-1];
    reg [3:0]   last_acsnoop [0:NUM_CORES-1];
    reg [31:0]  snoop_count;

    // Backpressure test toggle on AC/R/B when enable_bp is set
    reg enable_bp;
    reg [3:0] cyc_cnt;
    always @(posedge clk or negedge rst_n) begin
        if (!rst_n) cyc_cnt <= 4'd0;
        else        cyc_cnt <= cyc_cnt + 4'd1;
    end

    function integer find_slot;
        input integer core;
        input [31:0] addr;
        integer k;
        begin
            find_slot = -1;
            for (k = 0; k < 32; k = k + 1)
                if (c_st[core][k] != 3'd0 && c_tag[core][k] == addr)
                    find_slot = k;
        end
    endfunction

    function integer alloc_slot;
        input integer core;
        input [31:0] addr;
        integer k, ex;
        begin
            ex = find_slot(core, addr);
            if (ex != -1) begin
                alloc_slot = ex;
            end else begin
                alloc_slot = 0;
                for (k = 31; k >= 0; k = k - 1)
                    if (c_st[core][k] == 3'd0) alloc_slot = k;
            end
        end
    endfunction

    integer sc, sl;
    always @(posedge clk or negedge rst_n) begin
        if (!rst_n) begin
            snoop_count <= 32'd0;
            for (sc = 0; sc < NUM_CORES; sc = sc + 1) begin
                sn_busy[sc] <= 1'b0; sn_ph[sc] <= 2'd0; sn_bt[sc] <= 2'd0;
                acready[sc] <= 1'b1; crvalid[sc] <= 1'b0; crresp[sc*5 +: 5] <= 5'd0;
                cdvalid[sc] <= 1'b0; cddata[sc*128 +: 128] <= 128'd0; cdlast[sc] <= 1'b0;
                last_acsnoop[sc] <= 4'd0;
                for (sl = 0; sl < 32; sl = sl + 1) begin
                    c_st[sc][sl] <= 3'd0; c_tag[sc][sl] <= 32'd0; c_dat[sc][sl] <= 512'd0;
                end
            end
        end else begin
            for (sc = 0; sc < NUM_CORES; sc = sc + 1) begin
                if (!sn_busy[sc]) begin
                    acready[sc] <= enable_bp ? (cyc_cnt[0] == 1'b0) : 1'b1;
                    if (acvalid[sc] && acready[sc]) begin
                        acready[sc]      <= 1'b0;
                        sn_busy[sc]      <= 1'b1;
                        snoop_count      <= snoop_count + 32'd1;
                        last_acsnoop[sc] <= acsnoop;
                        sl = find_slot(sc, acaddr);
                        crvalid[sc] <= 1'b1;
                        if (sl == -1) begin
                            crresp[sc*5 +: 5] <= 5'b00000;
                            sn_ph[sc] <= 2'd0;
                        end else begin
                            sn_buf[sc] <= c_dat[sc][sl];
                            case (acsnoop)
                                ACS_RS: begin
                                    if (c_st[sc][sl] == 3'd2) begin // M -> O (keeps dirty, PassDirty=0, DT=1, IsShared=1, WasUnique=1)
                                        c_st[sc][sl]      <= 3'd4;
                                        crresp[sc*5 +: 5] <= 5'b11001;
                                        sn_ph[sc]         <= 2'd1;
                                    end else if (c_st[sc][sl] == 3'd4) begin // O -> O
                                        crresp[sc*5 +: 5] <= 5'b01001;
                                        sn_ph[sc]         <= 2'd1;
                                    end else if (c_st[sc][sl] == 3'd1) begin // E -> S (clean, DT=1 per ace-interface.md §5.3)
                                        c_st[sc][sl]      <= 3'd3;
                                        crresp[sc*5 +: 5] <= 5'b11001;
                                        sn_ph[sc]         <= 2'd1;
                                    end else begin // S -> S
                                        crresp[sc*5 +: 5] <= 5'b01000;
                                        sn_ph[sc]         <= 2'd0;
                                    end
                                end
                                ACS_RU, ACS_CI: begin
                                    if (c_st[sc][sl] == 3'd2 || c_st[sc][sl] == 3'd4) begin
                                        crresp[sc*5 +: 5] <= (c_st[sc][sl] == 3'd2) ? 5'b10101 : 5'b00101;
                                        sn_ph[sc]         <= 2'd1;
                                    end else begin
                                        crresp[sc*5 +: 5] <= (c_st[sc][sl] == 3'd1) ? 5'b10000 : 5'b00000;
                                        sn_ph[sc]         <= 2'd0;
                                    end
                                    c_st[sc][sl] <= 3'd0;
                                end
                                ACS_MI: begin
                                    crresp[sc*5 +: 5] <= 5'b00000;
                                    sn_ph[sc]         <= 2'd0;
                                    c_st[sc][sl]      <= 3'd0;
                                end
                                default: begin
                                    crresp[sc*5 +: 5] <= 5'b00010;
                                    sn_ph[sc]         <= 2'd0;
                                end
                            endcase
                        end
                    end
                end else begin
                    if (crvalid[sc] && crready[sc]) begin
                        crvalid[sc] <= 1'b0;
                        if (sn_ph[sc] == 2'd1) begin
                            cdvalid[sc]             <= 1'b1;
                            cddata[sc*128 +: 128]   <= sn_buf[sc][127:0];
                            cdlast[sc]              <= 1'b0;
                            sn_bt[sc]               <= 2'd0;
                            sn_ph[sc]               <= 2'd2;
                        end else begin
                            sn_busy[sc] <= 1'b0;
                            acready[sc] <= 1'b1;
                        end
                    end else if (sn_ph[sc] == 2'd2 && cdvalid[sc] && cdready[sc]) begin
                        if (sn_bt[sc] == 2'd3) begin
                            cdvalid[sc] <= 1'b0;
                            cdlast[sc]  <= 1'b0;
                            sn_ph[sc]   <= 2'd0;
                            sn_busy[sc] <= 1'b0;
                            acready[sc] <= 1'b1;
                        end else begin
                            sn_bt[sc]             <= sn_bt[sc] + 2'd1;
                            cddata[sc*128 +: 128] <= sn_buf[sc][(sn_bt[sc] + 2'd1)*128 +: 128];
                            cdlast[sc]            <= ((sn_bt[sc] + 2'd1) == 2'd3);
                        end
                    end
                end
            end
        end
    end

    // -----------------------------------------------------------------------
    // Helper Tasks for issuing ACE transactions
    // -----------------------------------------------------------------------
    integer checks, errs;
    task check;
        input cond;
        input [8*64-1:0] msg;
        begin
            checks = checks + 1;
            if (cond !== 1'b1) begin
                errs = errs + 1;
                $display("[FAIL @ %0t] %0s", $time, msg);
            end
        end
    endtask

    task do_ar;
        input integer core;
        input [31:0]  addr;
        input [3:0]   op;
        input [1:0]   dom;
        input [7:0]   len;
        output [511:0] out_line;
        output [3:0]   out_resp;
        integer bt, slot;
        reg ar_done;
        begin
            @(negedge clk);
            arvalid[core]              = 1'b1;
            arid[core*ID_W +: ID_W]    = {ID_W{1'b0}};
            araddr[core*32 +: 32]      = addr;
            arlen[core*8 +: 8]         = len;
            arsize[core*3 +: 3]        = 3'd4;
            arburst[core*2 +: 2]       = 2'b01;
            arlock[core]               = 1'b0;
            arcache[core*4 +: 4]       = 4'b1111;
            arprot[core*3 +: 3]        = 3'b000;
            arsnoop[core*4 +: 4]       = op;
            ardomain[core*2 +: 2]      = dom;
            #1;
            while (!arready[core]) begin
                @(negedge clk);
                #1;
            end
            @(posedge clk);
            #1;
            arvalid[core] = 1'b0;

            bt = 0; out_line = 512'd0; out_resp = 4'd0; ar_done = 1'b0;
            while (!ar_done) begin
                @(negedge clk);
                rready[core] = enable_bp ? (bt[0] == 1'b0 || !rready[core]) : 1'b1;
                #1;
                if (rvalid[core] && rready[core]) begin
                    if (bt < 4) out_line[bt*128 +: 128] = rdata[core*128 +: 128];
                    out_resp = rresp[core*4 +: 4];
                    bt = bt + 1;
                    if (rlast[core]) ar_done = 1'b1;
                end
                @(posedge clk);
            end
            #1;
            rready[core] = 1'b0;
            if (enable_bp) @(posedge clk);
            @(negedge clk);
            rack[core] = 1'b1;
            @(posedge clk);
            #1;
            rack[core] = 1'b0;

            if (out_resp[1:0] == 2'b00 && op != ARS_CU) begin
                slot = alloc_slot(core, addr);
                c_tag[core][slot] = addr;
                c_dat[core][slot] = out_line;
                c_st[core][slot]  = out_resp[3] ? 3'd3 : (out_resp[2] ? 3'd2 : 3'd1);
            end else if (out_resp[1:0] == 2'b00 && op == ARS_CU) begin
                slot = alloc_slot(core, addr);
                c_tag[core][slot] = addr;
                if (out_resp[2]) c_dat[core][slot] = out_line;
                c_st[core][slot]  = 3'd2;
            end
        end
    endtask

    task do_aw;
        input integer core;
        input [31:0]  addr;
        input [2:0]   op;
        input [511:0] line_in;
        input [15:0]  strb_in;
        output [1:0]  out_bresp;
        integer bt;
        begin
            @(negedge clk);
            awvalid[core]            = 1'b1;
            awid[core*ID_W +: ID_W]  = {ID_W{1'b0}};
            awaddr[core*32 +: 32]    = addr;
            awlen[core*8 +: 8]       = (op == AWS_EV) ? 8'd0 : 8'd3;
            awsize[core*3 +: 3]      = 3'd4;
            awburst[core*2 +: 2]     = 2'b01;
            awlock[core]             = 1'b0;
            awcache[core*4 +: 4]     = 4'b1111;
            awprot[core*3 +: 3]      = 3'b000;
            awsnoop[core*3 +: 3]     = op;
            awdomain[core*2 +: 2]    = DOM_OSH;
            #1;
            while (!awready[core]) begin
                @(negedge clk);
                #1;
            end
            @(posedge clk);
            #1;
            awvalid[core] = 1'b0;

            if (op != AWS_EV) begin
                bt = 0;
                while (bt < 4) begin
                    @(negedge clk);
                    wvalid[core]            = 1'b1;
                    wdata[core*128 +: 128]  = line_in[bt*128 +: 128];
                    wstrb[core*16 +: 16]    = strb_in;
                    wlast[core]             = (bt == 3);
                    #1;
                    if (wready[core]) bt = bt + 1;
                    @(posedge clk);
                end
                #1;
                wvalid[core] = 1'b0; wlast[core] = 1'b0;
            end

            @(negedge clk);
            bready[core] = 1'b1;
            #1;
            while (!bvalid[core]) begin
                @(negedge clk);
                #1;
            end
            out_bresp = bresp[core*2 +: 2];
            @(posedge clk);
            #1;
            bready[core] = 1'b0;
            @(negedge clk);
            wack[core]   = 1'b1;
            @(posedge clk);
            #1;
            wack[core]   = 1'b0;
        end
    endtask

    // -----------------------------------------------------------------------
    // Main Verification Sequence
    // -----------------------------------------------------------------------
    reg [95:0] prev_hi;
    reg [511:0] ln, exp_ln;
    reg [3:0]   rr;
    reg [1:0]   br;
    integer s_idx, prev_snoops;

    initial begin
        #50000;
        $display("[TIMEOUT @ %0t] Simulation exceeded 50us watchdog!", $time);
        $finish;
    end

    initial begin
        checks = 0; errs = 0; enable_bp = 1'b0;
        arvalid = 0; arid = 0; araddr = 0; arlen = 0; arsize = 0; arburst = 0; arlock = 0; arcache = 0; arprot = 0; arsnoop = 0; ardomain = 0;
        rready = 0; rack = 0;
        awvalid = 0; awid = 0; awaddr = 0; awlen = 0; awsize = 0; awburst = 0; awlock = 0; awcache = 0; awprot = 0; awsnoop = 0; awdomain = 0;
        wvalid = 0; wdata = 0; wstrb = 0; wlast = 0; bready = 0; wack = 0;

        for (i = 0; i < 4096; i = i + 1)
            main_mem[i] = {96'hACE0_64B0_BEEF_0000_0000_0000, i[31:0]};

        rst_n = 1'b0;
        repeat (4) @(posedge clk);
        rst_n = 1'b1;
        repeat (2) @(posedge clk);

        // 1. Cold ReadShared (0x0040 -> set 1, tag 0): UniqueClean (E) + IsShared=0 + PassDirty=0
        do_ar(0, 32'h0000_0040, ARS_RS, DOM_OSH, 8'd3, ln, rr);
        check(rr == 4'b0000 && !protocol_fault, "1: Cold ReadShared IsShared=0 OKAY");
        check(ln[31:0] == 32'd4 && ln[415:384] == 32'd7, "1: Cold 4-beat 512b line matches");
        check(c_st[0][find_slot(0, 32'h0040)] == 3'd1, "1: C0 enters E");

        // 2. E->S Snoop requirement: C1 ReadShared on 0x0040 forces snoop to C0 (IsShared=1)
        prev_snoops = snoop_count;
        do_ar(1, 32'h0000_0040, ARS_RS, DOM_OSH, 8'd3, ln, rr);
        check(snoop_count == prev_snoops + 1, "2: E->S snooped C0");
        check(last_acsnoop[0] == ACS_RS, "2: C0 got ACSNOOP_READ_SHARED");
        check(rr == 4'b1000, "2: C1 gets IsShared=1 PassDirty=0");
        check(c_st[0][find_slot(0, 32'h0040)] == 3'd3, "2: C0 downgraded E->S");

        // 3. C2 CleanUnique on shared 0x0040 -> MakeInvalid peers, then silent M write + ReadShared C3 (M->O)
        do_ar(2, 32'h0000_0040, ARS_RS, DOM_OSH, 8'd3, ln, rr);
        check(rr == 4'b1000, "3a: C2 reads Shared");
        prev_snoops = snoop_count;
        do_ar(2, 32'h0000_0040, ARS_CU, DOM_OSH, 8'd0, ln, rr);
        check(rr == 4'b0000 && (snoop_count == prev_snoops + 2), "3b: CleanUnique (AxLEN=0) invalidated 2 peers via MakeInvalid");
        check(last_acsnoop[0] == ACS_MI && last_acsnoop[1] == ACS_MI, "3b: AC MakeInvalid used");
        // Late CleanUnique (C3 not in sharers) -> benign 1-beat OKAY no-op, preserves C2 ownership
        do_ar(3, 32'h0000_0040, ARS_CU, DOM_OSH, 8'd0, ln, rr);
        check(rr == 4'b0000 && !protocol_fault, "3b+: Late CleanUnique returns benign OKAY no-op");
        // C2 writes locally in M (dirty = 0xCAFE_BEEF_...)
        s_idx = find_slot(2, 32'h0040);
        c_st[2][s_idx] = 3'd2;
        exp_ln = {128'h4444_3333_2222_1111_AAAA_BBBB_CCCC_DDDD, 384'hDEAD_BEEF_0000_0001};
        c_dat[2][s_idx] = exp_ln;
        // C3 ReadShared -> C2 stays O (dirty retained, IsShared=1, 0 mem write)
        do_ar(3, 32'h0000_0040, ARS_RS, DOM_OSH, 8'd3, ln, rr);
        check(rr == 4'b1000 && ln == exp_ln, "3c: C3 receives dirty C2C line with IsShared=1 PassDirty=0");
        check(c_st[2][find_slot(2, 32'h0040)] == 3'd4, "3c: C2 stays Owner O (keeps dirty responsibility)");

        // 4. Backpressure + C0 ReadUnique from M/O/S: transfers ownership & PassDirty=1, IsShared=0
        enable_bp = 1'b1;
        do_ar(0, 32'h0000_0040, ARS_RU, DOM_OSH, 8'd3, ln, rr);
        check(rr == 4'b0100 && ln == exp_ln, "4: ReadUnique sets IsShared=0 PassDirty=1 and forwards dirty line");
        check(last_acsnoop[2] == ACS_RU && last_acsnoop[3] == ACS_MI, "4: AC ReadUnique to O + MakeInvalid to S");
        check(find_slot(2, 32'h0040) == -1 && find_slot(3, 32'h0040) == -1, "4: Other copies invalidated");
        enable_bp = 1'b0;

        // 5. Partial WSTRB WriteBack -> verify only masked bytes update backing memory, and Explicit Evict
        s_idx = find_slot(0, 32'h0040);
        prev_hi = main_mem[{10'd1, 2'd0}][127:32];
        do_aw(0, 32'h0000_0040, AWS_WB, {512{1'b0}}, 16'h000F, br);
        c_st[0][s_idx] = 3'd0;
        check(br == 2'b00 && main_mem[{10'd1, 2'd0}][31:0] == 32'h0, "5a: WriteBack respected WSTRB low 4B");
        check(main_mem[{10'd1, 2'd0}][127:32] == prev_hi, "5a: WSTRB partial preserved upper 12B");
        do_ar(1, 32'h0000_0080, ARS_RS, DOM_OSH, 8'd3, ln, rr);
        do_aw(1, 32'h0000_0080, AWS_EV, 512'd0, 16'hFFFF, br);
        c_st[1][find_slot(1, 32'h0080)] = 3'd0;
        check(br == 2'b00, "5b: Explicit Evict succeeds");

        // 6. 4-Way Sparse Directory & Blocking Back-Invalidation (5 addresses in Set 2)
        for (i = 0; i < 4; i = i + 1) begin
            do_ar(i % NUM_CORES, 32'h0000_0080 + (i * SET2_STRIDE), ARS_RS, DOM_OSH, 8'd3, ln, rr);
            if (i == 0) begin
                s_idx = find_slot(0, 32'h0080);
                c_st[0][s_idx]  = 3'd2;
                c_dat[0][s_idx] = {16{32'hCAFE_BABE}};
            end
        end
        // 5th address to Set 2 forces 4-way Tree-PLRU eviction + blocking back-invalidation of 0x0080 (dirty -> writes mem)
        do_ar(0, 32'h0000_0080 + (4 * SET2_STRIDE), ARS_RS, DOM_OSH, 8'd3, ln, rr);
        check(find_slot(0, 32'h0080) == -1, "6: Victim 0x0080 back-invalidated on 5th set-2 miss");
        // Reading 0x0080 again must recover 0xCAFE_BABE from backing memory!
        do_ar(1, 32'h0000_0080, ARS_RS, DOM_OSH, 8'd3, ln, rr);
        check(ln == {16{32'hCAFE_BABE}}, "6: Dirty victim data preserved via blocking back-invalidation writeback");

        // 7. Sticky Protocol Fault Test (MakeUnique or Inner Shareable raises fault, returns SLVERR, mutates ZERO state)
        check(!protocol_fault, "7a: protocol_fault still 0 before invalid request");
        do_ar(2, 32'h0000_0080, ARS_MU, DOM_OSH, 8'd3, ln, rr);
        check(protocol_fault && rr == 4'b0010, "7b: MakeUnique raises sticky protocol_fault + SLVERR");
        do_ar(3, 32'h0000_0080, ARS_RS, DOM_ISH, 8'd3, ln, rr);
        check(protocol_fault && rr == 4'b0010, "7c: Wrong domain raises SLVERR & fault stays sticky");
        // Existing clean entry at 0x0080 must still be readable (0 corruption)!
        do_ar(2, 32'h0000_0080, ARS_RS, DOM_OSH, 8'd3, ln, rr);
        check(rr == 4'b1000 && ln == {16{32'hCAFE_BABE}} && protocol_fault, "7d: Directory intact + fault sticky");

        $display("================================================================");
        $display("SPARSE DIR ACE TB (N=%0d): CHECKS=%0d | ERRORS=%0d | SNOOPS=%0d", NUM_CORES, checks, errs, snoop_count);
        $display("================================================================");
        $finish;
    end

endmodule
