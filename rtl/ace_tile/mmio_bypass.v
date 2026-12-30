// Per-core uncached MMIO decode, fault classifier, I-fetch guard, and bypass mux.
// Key parameters: ADDR_W (32), DATA_W (32), CPU_SIZE_WORD (2'b00 per RV32IA MainDecoder).
// Invariants:
// - Zero-cycle combinational VA-to-PA shim (cpu_pa = cpu_va, icache_pa = icache_va).
// - Only aligned 32-bit LW/SW inside 0x00030000-0x000301FF reach mmio_req_valid.
// - Sub-word, atomic (LR/SC/AMO), misaligned, and I-fetch accesses to MMIO raise
//   deterministic ACE_FAULT_MMIO_* codes with zero L1D, L1I, ACE, or MMIO side effects.
// - mmio_req_valid never depends combinationally on mmio_req_ready.
`timescale 1ns / 1ps
`include "ace_defines.vh"

module mmio_bypass #(
    parameter integer ADDR_W = `ACE_ADDR_W,
    parameter integer DATA_W = 32,
    parameter [1:0] CPU_SIZE_WORD = 2'b00
) (
    input clk,
    input rst_n,

    // CPU instruction-fetch guard path (MMIO10)
    input icache_req,
    input [ADDR_W-1:0] icache_va,
    output [ADDR_W-1:0] icache_pa,
    output icache_req_to_l1i,

    // CPU data-access path (MMIO07-MMIO09, MMIO11, L1D35-L1D36)
    input cpu_req,
    input cpu_we,
    input [1:0] cpu_size,
    input [ADDR_W-1:0] cpu_va,
    input [DATA_W-1:0] cpu_wdata,
    input cpu_lr,
    input cpu_sc,
    input cpu_amo,
    output [ADDR_W-1:0] cpu_pa,
    output [DATA_W-1:0] cpu_rdata,
    output cpu_stall,

    // Coherent L1D side
    output l1d_req,
    input [DATA_W-1:0] l1d_rdata,
    input l1d_stall,

    // Uncached platform MMIO master interface
    output mmio_req_valid,
    input mmio_req_ready,
    output mmio_req_we,
    output [ADDR_W-1:0] mmio_req_addr,
    output [DATA_W-1:0] mmio_req_wdata,
    input mmio_resp_valid,
    input [DATA_W-1:0] mmio_resp_rdata,
    input [4:0] mmio_resp_fault,

    // Deterministic sticky-fault reporting
    output fault_valid,
    output [4:0] fault_code
);

    // -------------------------------------------------------------------------
    // Zero-cycle identity VA-to-PA translation shim (INV31)
    // -------------------------------------------------------------------------
    assign icache_pa = icache_va;
    assign cpu_pa = cpu_va;

    // -------------------------------------------------------------------------
    // Address window decode (0x00030000 - 0x000301FF)
    // -------------------------------------------------------------------------
    wire ifetch_mmio_hit = icache_req &&
                           ((icache_pa & `ACE_MMIO_DECODE_MASK) == `ACE_MMIO_DECODE_MATCH);
    wire data_mmio_hit = cpu_req && ((cpu_pa & `ACE_MMIO_DECODE_MASK) == `ACE_MMIO_DECODE_MATCH);

    wire is_atomic = cpu_lr || cpu_sc || cpu_amo;
    wire is_subword = (cpu_size != CPU_SIZE_WORD);
    wire is_misaligned = (cpu_pa[1:0] != 2'b00);

    // -------------------------------------------------------------------------
    // Deterministic fault classification (priority-ordered, side-effect-free)
    // -------------------------------------------------------------------------
    wire fault_mmio_atomic = data_mmio_hit && is_atomic;
    wire fault_mmio_subword = data_mmio_hit && !is_atomic && is_subword;
    wire fault_mmio_misaligned = data_mmio_hit && !is_atomic && !is_subword && is_misaligned;
    wire local_data_fault = fault_mmio_atomic || fault_mmio_subword || fault_mmio_misaligned;

    wire resp_has_fault = mmio_resp_valid && (mmio_resp_fault != `ACE_FAULT_NONE);

    reg [4:0] fault_code_r;
    always @(*) begin
        if (fault_mmio_atomic) begin
            fault_code_r = `ACE_FAULT_MMIO_ATOMIC;
        end else if (fault_mmio_subword) begin
            fault_code_r = `ACE_FAULT_MMIO_SUBWORD;
        end else if (fault_mmio_misaligned) begin
            fault_code_r = `ACE_FAULT_MMIO_MISALIGNED;
        end else if (ifetch_mmio_hit) begin
            fault_code_r = `ACE_FAULT_MMIO_IFETCH;
        end else if (resp_has_fault) begin
            fault_code_r = mmio_resp_fault;
        end else begin
            fault_code_r = `ACE_FAULT_NONE;
        end
    end

    assign fault_valid = local_data_fault || ifetch_mmio_hit || resp_has_fault;
    assign fault_code = fault_code_r;

    // -------------------------------------------------------------------------
    // Coherent cache request gating
    // -------------------------------------------------------------------------
    assign icache_req_to_l1i = icache_req && !ifetch_mmio_hit;
    assign l1d_req = cpu_req && !data_mmio_hit && !ifetch_mmio_hit;

    // -------------------------------------------------------------------------
    // Uncached MMIO request/response tracking (VALID independent of READY)
    // -------------------------------------------------------------------------
    wire legal_mmio_access = data_mmio_hit && !local_data_fault && !ifetch_mmio_hit;
    reg  req_accepted_q;

    always @(posedge clk or negedge rst_n) begin
        if (!rst_n) begin
            req_accepted_q <= 1'b0;
        end else begin
            if (!legal_mmio_access || mmio_resp_valid) begin
                req_accepted_q <= 1'b0;
            end else if (mmio_req_valid && mmio_req_ready) begin
                req_accepted_q <= 1'b1;
            end
        end
    end

    assign mmio_req_valid = legal_mmio_access && !req_accepted_q;
    assign mmio_req_we = cpu_we;
    assign mmio_req_addr = cpu_pa;
    assign mmio_req_wdata = cpu_wdata;

    // -------------------------------------------------------------------------
    // CPU return mux and stall control
    // -------------------------------------------------------------------------
    assign cpu_rdata = data_mmio_hit ? (mmio_resp_valid ? mmio_resp_rdata : {DATA_W{1'b0}})
                                     : l1d_rdata;
    assign cpu_stall = data_mmio_hit ? (legal_mmio_access && !mmio_resp_valid) : l1d_stall;

endmodule
