`timescale 1ns/1ps

// Standalone 4-Core AMBA 4 ACE MOESI Cache-Coherent Subsystem Top (80 MHz FPGA target).
module ace_moesi_system_top #(
    parameter NUM_CORES  = 4,
    parameter ADDR_WIDTH = 32,
    parameter DATA_WIDTH = 128,
    parameter STRB_WIDTH = 16,
    parameter CPU_DATA_W = 32,
    parameter ID_W       = 1
)(
    input  wire clk,
    input  wire rst_n,
    input  wire start_i,

    output wire bist_done_o,
    output wire bist_pass_o,
    output wire bist_err_o,
    output wire protocol_fault_o,
    output wire hb_led_o
);

    reg [24:0] hb_cnt;
    always @(posedge clk or negedge rst_n) begin
        if (!rst_n) hb_cnt <= 25'd0;
        else        hb_cnt <= hb_cnt + 25'd1;
    end
    assign hb_led_o = hb_cnt[24];

    // ---- Command Wires (BIST -> 4x L1D) -----------------------------------
    wire [NUM_CORES-1:0]            cmd_valid, cmd_ready, cmd_done, cmd_err;
    wire [NUM_CORES*3-1:0]          cmd_op;
    wire [NUM_CORES*ADDR_WIDTH-1:0] cmd_addr;
    wire [NUM_CORES*CPU_DATA_W-1:0] cmd_wdata, cmd_rdata;

    // ---- 8-Channel AMBA 4 ACE Interconnect + RACK/WACK --------------------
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

    // ---- Downstream Backing Memory Channel --------------------------------
    wire                  mem_req_valid, mem_req_ready, mem_req_we;
    wire [ADDR_WIDTH-1:0] mem_req_addr;
    wire                  mem_wvalid, mem_wready, mem_wlast;
    wire [DATA_WIDTH-1:0] mem_wdata, mem_rdata;
    wire [STRB_WIDTH-1:0] mem_wstrb;
    wire                  mem_rvalid, mem_rready, mem_rlast;

    bist_exerciser #(
        .NUM_CORES  (NUM_CORES),
        .ADDR_WIDTH (ADDR_WIDTH),
        .CPU_DATA_W (CPU_DATA_W)
    ) u_bist (
        .clk         (clk),
        .rst_n       (rst_n),
        .start_i     (start_i),
        .cmd_valid_o (cmd_valid),
        .cmd_ready_i (cmd_ready),
        .cmd_op_o    (cmd_op),
        .cmd_addr_o  (cmd_addr),
        .cmd_wdata_o (cmd_wdata),
        .cmd_done_i  (cmd_done),
        .cmd_rdata_i (cmd_rdata),
        .cmd_err_i   (cmd_err),
        .bist_done_o (bist_done_o),
        .bist_pass_o (bist_pass_o),
        .bist_err_o  (bist_err_o)
    );

    genvar gi;
    generate
        for (gi = 0; gi < NUM_CORES; gi = gi + 1) begin : G_L1D
            ace_l1d_agent #(
                .ADDR_WIDTH (ADDR_WIDTH),
                .DATA_WIDTH (DATA_WIDTH),
                .STRB_WIDTH (STRB_WIDTH),
                .ID_W       (ID_W),
                .CPU_DATA_W (CPU_DATA_W)
            ) u_l1d (
                .clk       (clk),
                .rst_n     (rst_n),
                .cmd_valid (cmd_valid[gi]),
                .cmd_ready (cmd_ready[gi]),
                .cmd_op    (cmd_op[gi*3 +: 3]),
                .cmd_addr  (cmd_addr[gi*ADDR_WIDTH +: ADDR_WIDTH]),
                .cmd_wdata (cmd_wdata[gi*CPU_DATA_W +: CPU_DATA_W]),
                .cmd_done  (cmd_done[gi]),
                .cmd_rdata (cmd_rdata[gi*CPU_DATA_W +: CPU_DATA_W]),
                .cmd_err   (cmd_err[gi]),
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

    ace_directory_controller #(
        .NUM_CORES  (NUM_CORES),
        .ADDR_WIDTH (ADDR_WIDTH),
        .DATA_WIDTH (DATA_WIDTH),
        .STRB_WIDTH (STRB_WIDTH),
        .ID_W       (ID_W)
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
        .protocol_fault_o (protocol_fault_o)
    );

    backing_line_mem #(
        .ADDR_WIDTH (ADDR_WIDTH),
        .DATA_WIDTH (DATA_WIDTH),
        .STRB_WIDTH (STRB_WIDTH)
    ) u_mem (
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

endmodule
