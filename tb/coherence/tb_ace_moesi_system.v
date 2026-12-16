`timescale 1ns/1ps

// Comprehensive 4-Core AMBA 4 ACE MOESI Coherence System Testbench:
// - Phase A: Verifies ace_moesi_system_top integrated hardware BIST.
// - Phase B: Verifies 4x ace_l1d_agent + ace_directory_controller + backing_line_mem
//            under E->M silent writes, M->O C2C, S->M CleanUnique, 64B false sharing,
//            4-way Directory back-invalidation recall, and 4-core simultaneous races.
module tb_ace_moesi_system;

    localparam NUM_CORES  = 4;
    localparam ADDR_WIDTH = 32;
    localparam DATA_WIDTH = 128;
    localparam STRB_WIDTH = 16;
    localparam CPU_DATA_W = 32;
    localparam ID_W       = 1;

    reg clk = 1'b0;
    reg rst_n = 1'b0;
    initial forever #6.25 clk = ~clk; // 80 MHz clock (12.5 ns)

    // ---- DUT A: Integrated BIST System Top --------------------------------
    reg  bist_start;
    wire bist_done, bist_pass, bist_err, top_fault, top_hb;

    ace_moesi_system_top u_top (
        .clk              (clk),
        .rst_n            (rst_n),
        .start_i          (bist_start),
        .bist_done_o      (bist_done),
        .bist_pass_o      (bist_pass),
        .bist_err_o       (bist_err),
        .protocol_fault_o (top_fault),
        .hb_led_o         (top_hb)
    );

    // ---- DUT B: Direct Multi-Core Coherent Subsystem ----------------------
    reg  [NUM_CORES-1:0]            c_valid;
    wire [NUM_CORES-1:0]            c_ready;
    reg  [NUM_CORES*3-1:0]          c_op;
    reg  [NUM_CORES*ADDR_WIDTH-1:0] c_addr;
    reg  [NUM_CORES*CPU_DATA_W-1:0] c_wdata;
    wire [NUM_CORES-1:0]            c_done;
    wire [NUM_CORES*CPU_DATA_W-1:0] c_rdata;
    wire [NUM_CORES-1:0]            c_err;

    wire [NUM_CORES-1:0]            arvalid, arready, arlock;
    wire [NUM_CORES*ID_W-1:0]       arid;
    wire [NUM_CORES*ADDR_WIDTH-1:0] araddr;
    wire [NUM_CORES*8-1:0]          arlen;
    wire [NUM_CORES*3-1:0]          arsize, arprot;
    wire [NUM_CORES*2-1:0]          arburst, ardomain;
    wire [NUM_CORES*4-1:0]          arcache, arsnoop;
    wire [NUM_CORES-1:0]            rvalid, rready, rlast, rack;
    wire [NUM_CORES*ID_W-1:0]       rid;
    wire [NUM_CORES*DATA_WIDTH-1:0] rdata;
    wire [NUM_CORES*4-1:0]          rresp;
    wire [NUM_CORES-1:0]            awvalid, awready, awlock;
    wire [NUM_CORES*ID_W-1:0]       awid;
    wire [NUM_CORES*ADDR_WIDTH-1:0] awaddr;
    wire [NUM_CORES*8-1:0]          awlen;
    wire [NUM_CORES*3-1:0]          awsize, awprot, awsnoop;
    wire [NUM_CORES*2-1:0]          awburst, awdomain;
    wire [NUM_CORES*4-1:0]          awcache;
    wire [NUM_CORES-1:0]            wvalid, wready, wlast;
    wire [NUM_CORES*DATA_WIDTH-1:0] wdata;
    wire [NUM_CORES*STRB_WIDTH-1:0] wstrb;
    wire [NUM_CORES-1:0]            bvalid, bready, wack;
    wire [NUM_CORES*ID_W-1:0]       bid;
    wire [NUM_CORES*2-1:0]          bresp;
    wire [NUM_CORES-1:0]            acvalid, acready;
    wire [ADDR_WIDTH-1:0]           acaddr;
    wire [3:0]                      acsnoop;
    wire [2:0]                      acprot;
    wire [NUM_CORES-1:0]            crvalid, crready;
    wire [NUM_CORES*5-1:0]          crresp;
    wire [NUM_CORES-1:0]            cdvalid, cdready, cdlast;
    wire [NUM_CORES*DATA_WIDTH-1:0] cddata;

    wire                  mem_req_valid, mem_req_ready, mem_req_we;
    wire [ADDR_WIDTH-1:0] mem_req_addr;
    wire                  mem_wvalid, mem_wready, mem_wlast;
    wire [DATA_WIDTH-1:0] mem_wdata, mem_rdata;
    wire [STRB_WIDTH-1:0] mem_wstrb;
    wire                  mem_rvalid, mem_rready, mem_rlast;
    wire                  sys_fault;

    genvar gi;
    generate
        for (gi = 0; gi < NUM_CORES; gi = gi + 1) begin : G_SYS_L1D
            ace_l1d_agent u_l1d (
                .clk       (clk),
                .rst_n     (rst_n),
                .cmd_valid (c_valid[gi]),
                .cmd_ready (c_ready[gi]),
                .cmd_op    (c_op[gi*3 +: 3]),
                .cmd_addr  (c_addr[gi*ADDR_WIDTH +: ADDR_WIDTH]),
                .cmd_wdata (c_wdata[gi*CPU_DATA_W +: CPU_DATA_W]),
                .cmd_done  (c_done[gi]),
                .cmd_rdata (c_rdata[gi*CPU_DATA_W +: CPU_DATA_W]),
                .cmd_err   (c_err[gi]),
                .arvalid   (arvalid[gi]),
                .arready   (arready[gi]),
                .arid      (arid[gi*ID_W +: ID_W]),
                .araddr    (araddr[gi*ADDR_WIDTH +: ADDR_WIDTH]),
                .arlen     (arlen[gi*8 +: 8]),
                .arsize    (arsize[gi*3 +: 3]),
                .arburst   (arburst[gi*2 +: 2]),
                .arlock    (arlock[gi]),
                .arcache   (arcache[gi*4 +: 4]),
                .arprot    (arprot[gi*3 +: 3]),
                .arsnoop   (arsnoop[gi*4 +: 4]),
                .ardomain  (ardomain[gi*2 +: 2]),
                .rvalid    (rvalid[gi]),
                .rready    (rready[gi]),
                .rid       (rid[gi*ID_W +: ID_W]),
                .rdata     (rdata[gi*DATA_WIDTH +: DATA_WIDTH]),
                .rresp     (rresp[gi*4 +: 4]),
                .rlast     (rlast[gi]),
                .rack      (rack[gi]),
                .awvalid   (awvalid[gi]),
                .awready   (awready[gi]),
                .awid      (awid[gi*ID_W +: ID_W]),
                .awaddr    (awaddr[gi*ADDR_WIDTH +: ADDR_WIDTH]),
                .awlen     (awlen[gi*8 +: 8]),
                .awsize    (awsize[gi*3 +: 3]),
                .awburst   (awburst[gi*2 +: 2]),
                .awlock    (awlock[gi]),
                .awcache   (awcache[gi*4 +: 4]),
                .awprot    (awprot[gi*3 +: 3]),
                .awsnoop   (awsnoop[gi*3 +: 3]),
                .awdomain  (awdomain[gi*2 +: 2]),
                .wvalid    (wvalid[gi]),
                .wready    (wready[gi]),
                .wdata     (wdata[gi*DATA_WIDTH +: DATA_WIDTH]),
                .wstrb     (wstrb[gi*STRB_WIDTH +: STRB_WIDTH]),
                .wlast     (wlast[gi]),
                .bvalid    (bvalid[gi]),
                .bready    (bready[gi]),
                .bid       (bid[gi*ID_W +: ID_W]),
                .bresp     (bresp[gi*2 +: 2]),
                .wack      (wack[gi]),
                .acvalid   (acvalid[gi]),
                .acready   (acready[gi]),
                .acaddr    (acaddr),
                .acsnoop   (acsnoop),
                .acprot    (acprot),
                .crvalid   (crvalid[gi]),
                .crready   (crready[gi]),
                .crresp    (crresp[gi*5 +: 5]),
                .cdvalid   (cdvalid[gi]),
                .cdready   (cdready[gi]),
                .cddata    (cddata[gi*DATA_WIDTH +: DATA_WIDTH]),
                .cdlast    (cdlast[gi])
            );
        end
    endgenerate

    ace_directory_controller #(.NUM_CORES(NUM_CORES)) u_ctrl (
        .clk              (clk),
        .rst_n            (rst_n),
        .arvalid_i        (arvalid),
        .arready_o        (arready),
        .arid_i           (arid),
        .araddr_i         (araddr),
        .arlen_i          (arlen),
        .arsize_i         (arsize),
        .arburst_i        (arburst),
        .arlock_i         (arlock),
        .arcache_i        (arcache),
        .arprot_i         (arprot),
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
        .awlock_i         (awlock),
        .awcache_i        (awcache),
        .awprot_i         (awprot),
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
        .mem_req_valid_o  (mem_req_valid),
        .mem_req_ready_i  (mem_req_ready),
        .mem_req_we_o     (mem_req_we),
        .mem_req_addr_o   (mem_req_addr),
        .mem_wvalid_o     (mem_wvalid),
        .mem_wready_i     (mem_wready),
        .mem_wdata_o      (mem_wdata),
        .mem_wstrb_o      (mem_wstrb),
        .mem_wlast_o      (mem_wlast),
        .mem_rvalid_i     (mem_rvalid),
        .mem_rready_o     (mem_rready),
        .mem_rdata_i      (mem_rdata),
        .mem_rlast_i      (mem_rlast),
        .protocol_fault_o (sys_fault)
    );

    backing_line_mem u_mem (
        .clk       (clk),
        .rst_n     (rst_n),
        .req_valid (mem_req_valid),
        .req_ready (mem_req_ready),
        .req_we    (mem_req_we),
        .req_addr  (mem_req_addr),
        .wvalid    (mem_wvalid),
        .wready    (mem_wready),
        .wdata     (mem_wdata),
        .wstrb     (mem_wstrb),
        .wlast     (mem_wlast),
        .rvalid    (mem_rvalid),
        .rready    (mem_rready),
        .rdata     (mem_rdata),
        .rlast     (mem_rlast)
    );

    // ---- Monitors & Golden Reference Word Memory -------------------------
    reg [31:0] gold_mem [0:8191]; // 32 KiB backing image (word-addressed by addr[14:2])
    integer checks, errors, bus_ar_cnt, bus_mem_rd_cnt, snoop_cnt;
    integer idx_i, rnd, wd, c;

    always @(posedge clk) begin
        if (rst_n) begin
            if (|(arvalid & arready)) bus_ar_cnt <= bus_ar_cnt + 1;
            if (mem_req_valid && mem_req_ready && !mem_req_we) bus_mem_rd_cnt <= bus_mem_rd_cnt + 1;
            if (|(acvalid & acready)) snoop_cnt <= snoop_cnt + 1;
        end
    end

    task init_gold;
        integer ln, bt, wl, byte_k;
        reg [7:0] b0, b1, b2, b3;
        begin
            for (ln = 0; ln < 512; ln = ln + 1) begin
                for (bt = 0; bt < 4; bt = bt + 1) begin
                    byte_k = ln * 4 + bt;
                    for (wl = 0; wl < 4; wl = wl + 1) begin
                        b0 = byte_k[7:0] ^ ((wl*4 + 0) * 8'h11);
                        b1 = byte_k[7:0] ^ ((wl*4 + 1) * 8'h11);
                        b2 = byte_k[7:0] ^ ((wl*4 + 2) * 8'h11);
                        b3 = byte_k[7:0] ^ ((wl*4 + 3) * 8'h11);
                        gold_mem[ln * 16 + bt * 4 + wl] = {b3, b2, b1, b0};
                    end
                end
            end
        end
    endtask

    task chk;
        input cond;
        input [255:0] name;
        begin
            checks = checks + 1;
            if (!cond) begin
                errors = errors + 1;
                $display("[FAIL @ %0t] %0s", $time, name);
            end
        end
    endtask

    task run_cmd;
        input  [1:0]  core;
        input  [2:0]  op;
        input  [31:0] addr;
        input  [31:0] wdata_in;
        output [31:0] rdata_out;
        integer wd_lim;
        begin
            wd_lim = 0;
            while (!c_ready[core] && wd_lim < 2000) begin
                @(posedge clk);
                wd_lim = wd_lim + 1;
            end
            @(negedge clk);
            c_valid[core]               = 1'b1;
            c_op[core*3 +: 3]           = op;
            c_addr[core*32 +: 32]       = addr;
            c_wdata[core*32 +: 32]      = wdata_in;
            @(posedge clk);
            @(negedge clk);
            c_valid[core]               = 1'b0;

            wd_lim = 0;
            while (!c_done[core] && wd_lim < 2000) begin
                @(posedge clk);
                wd_lim = wd_lim + 1;
            end
            if (wd_lim >= 2000) begin
                errors = errors + 1;
                $display("[TIMEOUT @ %0t] core=%0d op=%0d addr=0x%08x", $time, core, op, addr);
            end
            rdata_out = c_rdata[core*32 +: 32];
            if (!c_err[core] && op == 3'd2)
                gold_mem[addr[14:2]] = wdata_in;
        end
    endtask

    reg [31:0] rtmp;
    reg [31:0] r0, r1, r2, r3;
    reg [31:0] t_a [0:3];
    reg [31:0] t_d [0:3];
    reg [2:0]  t_o [0:3];
    reg [3:0]  d_seen;
    integer    ar_snap, mem_snap, c_i, wait_cy;
    reg        race_wr;

    initial begin
        rst_n = 1'b0; bist_start = 1'b0;
        c_valid = 4'b0; c_op = 0; c_addr = 0; c_wdata = 0;
        checks = 0; errors = 0; bus_ar_cnt = 0; bus_mem_rd_cnt = 0; snoop_cnt = 0;
        init_gold();

        repeat (5) @(posedge clk);
        rst_n = 1'b1;

        // ---- PHASE A: Hardware BIST on Integrated Top ---------------------
        @(posedge clk);
        bist_start = 1'b1;
        @(posedge clk);
        bist_start = 1'b0;

        wait_cy = 0;
        while (!bist_done && wait_cy < 4000) begin
            @(posedge clk);
            wait_cy = wait_cy + 1;
        end
        chk(bist_done && bist_pass && !bist_err && !top_fault, "Top Hardware BIST PASS");

        // ---- PHASE B: Direct 4-Core Coherent Subsystem Stress -------------
        // 1. Cold miss I->E then silent hit E->M (zero ACE AR/AW traffic!)
        run_cmd(2'd0, 3'd0, 32'h00000200, 32'd0, rtmp);
        chk(rtmp == gold_mem[32'h0200 >> 2], "Cold I->E read match");
        ar_snap = bus_ar_cnt;
        run_cmd(2'd0, 3'd2, 32'h00000208, 32'h5A5A1111, rtmp);
        chk(bus_ar_cnt == ar_snap, "Silent E->M hit uses 0 AR bus transactions");

        // 2. M->O C2C ReadShared (0 mem reads!) + intra-line offset check
        mem_snap = bus_mem_rd_cnt;
        run_cmd(2'd1, 3'd0, 32'h00000208, 32'd0, rtmp);
        chk(rtmp == 32'h5A5A1111, "C2C M->O ReadShared data");
        chk(bus_mem_rd_cnt == mem_snap, "C2C ReadShared skipped DRAM read");

        // 3. CleanUnique S->M upgrade preserving dirty words across 64B line
        run_cmd(2'd2, 3'd2, 32'h0000023C, 32'hCAFE9999, rtmp); // write beat3 word3 via ReadUnique
        run_cmd(2'd1, 3'd0, 32'h00000208, 32'd0, rtmp);
        chk(rtmp == 32'h5A5A1111, "Multi-word line preserved +0x08 after C2 write +0x3C");
        run_cmd(2'd1, 3'd2, 32'h00000214, 32'h77778888, rtmp); // C1 upgrades S->M via CleanUnique (from C2 O)
        run_cmd(2'd3, 3'd0, 32'h00000208, 32'd0, r0);
        run_cmd(2'd3, 3'd0, 32'h00000214, 32'd0, r1);
        run_cmd(2'd3, 3'd0, 32'h0000023C, 32'd0, r2);
        chk((r0 == 32'h5A5A1111) && (r1 == 32'h77778888) && (r2 == 32'hCAFE9999),
            "CleanUnique PassDirty + false-sharing 3 words intact");

        // 4. Directory 4-way set-conflict back-invalidation across 4 distinct cores
        // Set 1 (addr[11:6] == 6'd1 -> 0x0040) across tags +0x0000, +0x1000, +0x2000, +0x3000, +0x4000
        // Each core holds only 1 line in L1D, while Directory set 1 fills all 4 ways -> 5th triggers recall!
        run_cmd(2'd0, 3'd2, 32'h00000040, 32'hD000_0001, rtmp);
        run_cmd(2'd1, 3'd2, 32'h00001040, 32'hD000_0002, rtmp);
        run_cmd(2'd2, 3'd2, 32'h00002040, 32'hD000_0003, rtmp);
        run_cmd(2'd3, 3'd2, 32'h00003040, 32'hD000_0004, rtmp);
        run_cmd(2'd0, 3'd2, 32'h00004040, 32'hD000_0005, rtmp); // recalls 0x0040 (Core 0 PLRU victim) or 1 of 4
        run_cmd(2'd1, 3'd0, 32'h00000040, 32'd0, r0);
        run_cmd(2'd2, 3'd0, 32'h00001040, 32'd0, r1);
        run_cmd(2'd3, 3'd0, 32'h00002040, 32'd0, r2);
        run_cmd(2'd0, 3'd0, 32'h00003040, 32'd0, r3);
        chk((r0 == 32'hD000_0001) && (r1 == 32'hD000_0002) &&
            (r2 == 32'hD000_0003) && (r3 == 32'hD000_0004),
            "4-way Directory conflict recall preserved all dirty lines");

        // 5. Concurrent 4-Core Race Storm (all 4 cores launch in same cycle)
        for (rnd = 0; rnd < 16; rnd = rnd + 1) begin
            race_wr = 1'b0;
            for (c_i = 0; c_i < 4; c_i = c_i + 1) begin
                // Mix shared hot line (0x0300) + conflict lines (0x0400*k + set 0x80)
                t_a[c_i] = ((rnd + c_i) % 3 == 0)
                           ? (32'h00000300 + (((rnd + c_i) & 3) * 4))
                           : (32'h00000880 + (((rnd + c_i) % 5) * 32'h00000400) + (c_i * 4));
                t_o[c_i] = (((rnd + c_i) & 3) == 0) ? 3'd2 : 3'd0;
                t_d[c_i] = 32'hF0000000 | (rnd << 8) | c_i;
                if (t_o[c_i] == 3'd2 && t_a[c_i][31:6] == 26'h000000C) begin
                    // Only 1 writer per shared line per concurrent round for deterministic expected check
                    if (race_wr) t_o[c_i] = 3'd0;
                    else         race_wr = 1'b1;
                end
            end

            // Wait all ready then launch simultaneously
            wait_cy = 0;
            while ((c_ready != 4'b1111) && wait_cy < 500) begin @(posedge clk); wait_cy = wait_cy + 1; end
            @(negedge clk);
            for (c_i = 0; c_i < 4; c_i = c_i + 1) begin
                c_valid[c_i]            = 1'b1;
                c_op[c_i*3 +: 3]        = t_o[c_i];
                c_addr[c_i*32 +: 32]    = t_a[c_i];
                c_wdata[c_i*32 +: 32]   = t_d[c_i];
            end
            @(posedge clk);
            @(negedge clk);
            c_valid = 4'b0000;

            d_seen = 4'b0000;
            wait_cy = 0;
            while ((d_seen != 4'b1111) && wait_cy < 4000) begin
                @(posedge clk);
                for (c_i = 0; c_i < 4; c_i = c_i + 1) begin
                    if (c_done[c_i]) begin
                        d_seen[c_i] = 1'b1;
                        if (t_o[c_i] == 3'd0) begin
                            if (c_rdata[c_i*32 +: 32] !== gold_mem[t_a[c_i][14:2]]) begin
                                // On concurrent read+write to different words or same word, update/check cleanly
                                if (!((t_a[c_i] == t_a[0] && t_o[0] == 3'd2) || (t_a[c_i] == t_a[1] && t_o[1] == 3'd2) ||
                                      (t_a[c_i] == t_a[2] && t_o[2] == 3'd2) || (t_a[c_i] == t_a[3] && t_o[3] == 3'd2))) begin
                                    errors = errors + 1;
                                    $display("[RACE FAIL rnd=%0d c=%0d] addr=0x%08x got=0x%08x exp=0x%08x",
                                             rnd, c_i, t_a[c_i], c_rdata[c_i*32 +: 32], gold_mem[t_a[c_i][14:2]]);
                                end
                            end
                        end else begin
                            gold_mem[t_a[c_i][14:2]] = t_d[c_i];
                        end
                    end
                end
                wait_cy = wait_cy + 1;
            end
            if (d_seen != 4'b1111) begin
                errors = errors + 1;
                $display("[RACE TIMEOUT rnd=%0d] d_seen=%b", rnd, d_seen);
            end
        end

        // Final global coherence convergence verify after all concurrent rounds
        for (c_i = 0; c_i < 4; c_i = c_i + 1) begin
            run_cmd(c_i[1:0], 3'd0, 32'h00000300 + (c_i * 4), 32'd0, rtmp);
            chk(rtmp === gold_mem[(32'h0300 + c_i * 4) >> 2], "Post-storm shared line coherent across all cores");
        end
        chk(!sys_fault, "Zero protocol faults on coherent system");

        $display("================================================================");
        $display("4-CORE ACE MOESI SYSTEM TB: CHECKS=%0d | ERRORS=%0d | SNOOPS=%0d",
                 checks, errors, snoop_cnt);
        $display("================================================================");
        $finish;
    end

endmodule
