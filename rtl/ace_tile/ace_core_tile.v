// Parameterized single-core RV32IA tile with private L1I, MMIO bypass, and MOESI ACE L1D.
// Key parameters: NUM_CORES (2..8), CORE_ID, START_PC (defaults to CORE_ID * 0x2000).
// Invariants:
// - Zero-cycle identity VA-to-PA translation shim (pa = va) in both IF1 and MEM (INV31).
// - Lockstep EX->MEM (S1->S2) data pipeline register gated solely on !cpu_dcache_stall,
//   matching RV32IA EX_MEM (M_Stall = dcache_stall, M_Flush = 1'b0) while pre-reading
//   L1D SRAM at s1_index = cpu_data_addr[9:6].
// - Sticky deterministic fault halting freezes RV32IA at the offending instruction and
//   suppresses further L1I, L1D, ACE, and MMIO requests while keeping l1d_snoop active
//   so a faulted core never deadlocks coherent snoops from remaining cores.
`timescale 1ns / 1ps
`include "ace_defines.vh"

module ace_core_tile #(
    parameter integer NUM_CORES = `ACE_DEFAULT_NUM_CORES,
    parameter integer CORE_ID = 0,
    parameter [31:0] START_PC = `ACE_START_PC + (CORE_ID * `ACE_CORE_PC_STRIDE)
) (
    input clk,
    input rst_n,

    // Architectural register-file debug read port
    input [4:0] debug_addr,
    input debug_ren,
    output [31:0] debug_data,

    // Noncoherent L1I refill port (to L2 instruction arbiter)
    output i_req_valid,
    input i_req_ready,
    output [25:0] i_req_addr,
    input i_resp_valid,
    output i_resp_ready,
    input [511:0] i_resp_data,

    // Uncached platform MMIO master interface
    output mmio_req_valid,
    input mmio_req_ready,
    output mmio_req_we,
    output [`ACE_ADDR_W-1:0] mmio_req_addr,
    output [31:0] mmio_req_wdata,
    input mmio_resp_valid,
    input [31:0] mmio_resp_rdata,
    input [4:0] mmio_resp_fault,

    // ACE Write Address (AW)
    output [`ACE_AXI_ID_W-1:0] m_ace_awid,
    output [`ACE_ADDR_W-1:0] m_ace_awaddr,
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
    output [`ACE_ADDR_W-1:0] m_ace_araddr,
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
    input [`ACE_ADDR_W-1:0] s_ace_acaddr,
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

    // Core halt / sticky fault status & checker / ILA telemetry
    output core_halted,
    output fault_valid,
    output [4:0] fault_code,
    output [2:0] mon_local_moesi_state,
    output mon_reservation_valid,
    output mon_reservation_clear_valid,
    output [1:0] mon_reservation_clear_cause,
    output mon_amo_active,
    output mon_amo_commit,
    output mon_same_line_snoop_valid
);

    // -------------------------------------------------------------------------
    // CPU, I-Cache, S1->S2 Data Pipeline, and Fault Wires
    // -------------------------------------------------------------------------
    wire [31:0] imem_instr;
    wire [31:0] cpu_icache_addr;
    wire [31:0] icache_pa;
    wire [31:0] icache_l2_addr;
    wire cpu_icache_req;
    wire icache_req_to_l1i;
    wire icache_stall;
    wire fetch_stall;

    wire cpu_data_req;
    wire cpu_data_wr;
    wire [1:0] cpu_data_size;
    wire [31:0] cpu_data_addr;
    wire [31:0] cpu_data_wdata;
    wire [31:0] cpu_data_rdata;
    wire cpu_dcache_stall;
    wire cpu_flush;
    wire cpu_lr;
    wire cpu_sc;
    wire cpu_amo;
    wire [3:0] cpu_amo_op;
    wire cpu_aq;
    wire cpu_rl;

    reg s2_req_q;
    reg s2_we_q;
    reg [1:0] s2_size_q;
    reg [31:0] s2_va_q;
    reg [31:0] s2_wdata_q;
    reg s2_lr_q;
    reg s2_sc_q;
    reg s2_amo_q;
    reg [3:0] s2_amo_op_q;

    wire [31:0] s2_pa;
    wire mmio_cpu_stall;
    wire l1d_s2_req;
    wire [31:0] l1d_rdata;
    wire l1d_stall;

    wire mmio_fault_valid;
    wire [4:0] mmio_fault_code;
    wire l1d_fault_valid;
    wire [4:0] l1d_fault_code;

    reg fault_latched_q;
    reg [4:0] fault_code_q;

    wire any_fault_now = mmio_fault_valid || l1d_fault_valid;
    wire [4:0] active_fault_code = mmio_fault_valid ? mmio_fault_code : l1d_fault_code;

    assign fault_valid = fault_latched_q || any_fault_now;
    assign fault_code = fault_latched_q ? fault_code_q : active_fault_code;
    assign core_halted = fault_valid;
    assign cpu_dcache_stall = mmio_cpu_stall || core_halted;
    assign i_req_addr = icache_l2_addr[31:6];

    wire _unused_ok = &{1'b0, cpu_aq, cpu_rl, icache_l2_addr[5:0]};

    // -------------------------------------------------------------------------
    // Lockstep S1 (EX) -> S2 (MEM) Data Request Register & Sticky Fault Latch
    // -------------------------------------------------------------------------
    always @(posedge clk or negedge rst_n) begin
        if (!rst_n) begin
            s2_req_q <= 1'b0;
            s2_we_q <= 1'b0;
            s2_size_q <= 2'b00;
            s2_va_q <= 32'd0;
            s2_wdata_q <= 32'd0;
            s2_lr_q <= 1'b0;
            s2_sc_q <= 1'b0;
            s2_amo_q <= 1'b0;
            s2_amo_op_q <= 4'd0;
            fault_latched_q <= 1'b0;
            fault_code_q <= `ACE_FAULT_NONE;
        end else begin
            if (!fault_latched_q && any_fault_now) begin
                fault_latched_q <= 1'b1;
                fault_code_q <= active_fault_code;
            end

            if (!cpu_dcache_stall) begin
                s2_req_q <= cpu_data_req && !cpu_flush;
                s2_we_q <= cpu_data_wr;
                s2_size_q <= cpu_data_size;
                s2_va_q <= cpu_data_addr;
                s2_wdata_q <= cpu_data_wdata;
                s2_lr_q <= cpu_lr;
                s2_sc_q <= cpu_sc;
                s2_amo_q <= cpu_amo;
                s2_amo_op_q <= cpu_amo_op;
            end
        end
    end

    // -------------------------------------------------------------------------
    // Inherited Qualified RV32IA Core & Noncoherent L1I Cache
    // -------------------------------------------------------------------------
    RV32IA #(
        .CORE_ID (CORE_ID),
        .START_PC(START_PC)
    ) u_cpu (
        .clk(clk),
        .rst_n(rst_n),
        .data_rdata(cpu_data_rdata),
        .dcache_stall(cpu_dcache_stall),
        .data_req(cpu_data_req),
        .data_wr(cpu_data_wr),
        .data_size(cpu_data_size),
        .data_addr(cpu_data_addr),
        .data_wdata(cpu_data_wdata),
        .o_dcache_flush(cpu_flush),
        .cpu_lr(cpu_lr),
        .cpu_sc(cpu_sc),
        .cpu_amo(cpu_amo),
        .cpu_amo_op(cpu_amo_op),
        .cpu_aq(cpu_aq),
        .cpu_rl(cpu_rl),
        .icache_stall(icache_stall),
        .imem_instr(imem_instr),
        .fetch_stall(fetch_stall),
        .icache_req(cpu_icache_req),
        .icache_addr(cpu_icache_addr),
        .i_debug_reg_addr(debug_addr),
        .i_debug_ren(debug_ren),
        .o_debug_reg_data(debug_data)
    );

    icache u_icache (
        .clk(clk),
        .rst_n(rst_n),
        .cpu_req(icache_req_to_l1i),
        .fetch_stall(fetch_stall),
        .cpu_addr(icache_pa),
        .data_rdata(imem_instr),
        .pipeline_stall(icache_stall),
        .dcache_stall(cpu_dcache_stall),
        .i_l2_req_ready(i_req_ready),
        .o_l2_req_valid(i_req_valid),
        .o_l2_req_addr(icache_l2_addr),
        .i_l2_rdata_valid(i_resp_valid),
        .i_l2_rdata(i_resp_data),
        .o_l2_rdata_ready(i_resp_ready)
    );

    // -------------------------------------------------------------------------
    // Per-Core MMIO Bypass, I-Fetch Guard, and Identity VA-to-PA Shim
    // -------------------------------------------------------------------------
    mmio_bypass u_mmio_bypass (
        .clk(clk),
        .rst_n(rst_n),
        .icache_req(cpu_icache_req && !fault_latched_q),
        .icache_va(cpu_icache_addr),
        .icache_pa(icache_pa),
        .icache_req_to_l1i(icache_req_to_l1i),
        .cpu_req(s2_req_q && !fault_latched_q),
        .cpu_we(s2_we_q),
        .cpu_size(s2_size_q),
        .cpu_va(s2_va_q),
        .cpu_wdata(s2_wdata_q),
        .cpu_lr(s2_lr_q),
        .cpu_sc(s2_sc_q),
        .cpu_amo(s2_amo_q),
        .cpu_pa(s2_pa),
        .cpu_rdata(cpu_data_rdata),
        .cpu_stall(mmio_cpu_stall),
        .l1d_req(l1d_s2_req),
        .l1d_rdata(l1d_rdata),
        .l1d_stall(l1d_stall),
        .mmio_req_valid(mmio_req_valid),
        .mmio_req_ready(mmio_req_ready),
        .mmio_req_we(mmio_req_we),
        .mmio_req_addr(mmio_req_addr),
        .mmio_req_wdata(mmio_req_wdata),
        .mmio_resp_valid(mmio_resp_valid),
        .mmio_resp_rdata(mmio_resp_rdata),
        .mmio_resp_fault(mmio_resp_fault),
        .fault_valid(mmio_fault_valid),
        .fault_code(mmio_fault_code)
    );

    // -------------------------------------------------------------------------
    // Private MOESI L1D Cache & 128-Bit 8-Channel ACE Master
    // -------------------------------------------------------------------------
    l1d_ace_master #(
        .NUM_CORES(NUM_CORES),
        .CORE_ID  (CORE_ID)
    ) u_l1d (
        .clk(clk),
        .rst_n(rst_n),
        .s1_index(cpu_data_addr[9:6]),
        .cpu_flush(cpu_flush),
        .s2_req(l1d_s2_req),
        .s2_we(s2_we_q),
        .s2_size(s2_size_q),
        .s2_addr(s2_pa),
        .s2_wdata(s2_wdata_q),
        .s2_lr(s2_lr_q),
        .s2_sc(s2_sc_q),
        .s2_amo(s2_amo_q),
        .s2_amo_op(s2_amo_op_q),
        .l1d_rdata(l1d_rdata),
        .l1d_stall(l1d_stall),
        .m_ace_awid(m_ace_awid),
        .m_ace_awaddr(m_ace_awaddr),
        .m_ace_awlen(m_ace_awlen),
        .m_ace_awsize(m_ace_awsize),
        .m_ace_awburst(m_ace_awburst),
        .m_ace_awsnoop(m_ace_awsnoop),
        .m_ace_awdomain(m_ace_awdomain),
        .m_ace_awvalid(m_ace_awvalid),
        .m_ace_awready(m_ace_awready),
        .m_ace_wdata(m_ace_wdata),
        .m_ace_wstrb(m_ace_wstrb),
        .m_ace_wlast(m_ace_wlast),
        .m_ace_wvalid(m_ace_wvalid),
        .m_ace_wready(m_ace_wready),
        .m_ace_bid(m_ace_bid),
        .m_ace_bresp(m_ace_bresp),
        .m_ace_bvalid(m_ace_bvalid),
        .m_ace_bready(m_ace_bready),
        .m_ace_arid(m_ace_arid),
        .m_ace_araddr(m_ace_araddr),
        .m_ace_arlen(m_ace_arlen),
        .m_ace_arsize(m_ace_arsize),
        .m_ace_arburst(m_ace_arburst),
        .m_ace_arsnoop(m_ace_arsnoop),
        .m_ace_ardomain(m_ace_ardomain),
        .m_ace_arvalid(m_ace_arvalid),
        .m_ace_arready(m_ace_arready),
        .m_ace_rid(m_ace_rid),
        .m_ace_rdata(m_ace_rdata),
        .m_ace_rresp(m_ace_rresp),
        .m_ace_rlast(m_ace_rlast),
        .m_ace_rvalid(m_ace_rvalid),
        .m_ace_rready(m_ace_rready),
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
        .m_ace_rack(m_ace_rack),
        .m_ace_wack(m_ace_wack),
        .l1d_fault_valid(l1d_fault_valid),
        .l1d_fault_code(l1d_fault_code),
        .mon_local_moesi_state(mon_local_moesi_state),
        .mon_reservation_valid(mon_reservation_valid),
        .mon_reservation_clear_valid(mon_reservation_clear_valid),
        .mon_reservation_clear_cause(mon_reservation_clear_cause),
        .mon_amo_active(mon_amo_active),
        .mon_amo_commit(mon_amo_commit),
        .mon_same_line_snoop_valid(mon_same_line_snoop_valid)
    );

endmodule
