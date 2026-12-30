// ACE/MOESI-D shared contract.
// Encodings follow ARM IHI 0022E (AMBA AXI and ACE Protocol Specification,
// issue E). This header is the single source of truth for active RTL,
// testbenches, protocol checkers, and generated documentation examples.
`ifndef ACE_DEFINES_VH
`define ACE_DEFINES_VH

// -----------------------------------------------------------------------------
// Global geometry and channel parameters
// -----------------------------------------------------------------------------
`define ACE_ADDR_W 32
`define ACE_DATA_W 128
`define ACE_STRB_W 16
`define ACE_LINE_BYTES 64
`define ACE_BYTES_PER_BEAT 16
`define ACE_BEATS 4
`define ACE_AXSIZE 3'd4
`define ACE_AXLEN_DATA 8'd3
`define ACE_AXLEN_DATALESS 8'd0
`define ACE_DEFAULT_NUM_CORES 4
`define ACE_MAX_CORES 8
`define ACE_MAX_CORE_ID_W 3
`define ACE_AXI_ID_W 4

`define ACE_AXBURST_FIXED 2'b00
`define ACE_AXBURST_INCR 2'b01
`define ACE_AXBURST_WRAP 2'b10

`define ACE_AXCACHE_WRITE_BACK_ALLOC 4'b1111
`define ACE_AXPROT_DEFAULT 3'b000
`define ACE_ACPROT_DEFAULT 3'b000

`define ACE_AXDOMAIN_NON_SHAREABLE 2'b00
`define ACE_AXDOMAIN_INNER 2'b01
`define ACE_AXDOMAIN_OUTER 2'b10
`define ACE_AXDOMAIN_SYSTEM 2'b11

// -----------------------------------------------------------------------------
// ARSNOOP encodings (read address channel)
// ReadNoSnoop and ReadOnce both use 0b0000 and are distinguished by domain.
// -----------------------------------------------------------------------------
`define ACE_AR_READ_NO_SNOOP 4'b0000
`define ACE_AR_READ_ONCE 4'b0000
`define ACE_AR_READ_SHARED 4'b0001
`define ACE_AR_READ_CLEAN 4'b0010
`define ACE_AR_READ_NOT_SHARED_DIRTY 4'b0011
`define ACE_AR_READ_UNIQUE 4'b0111
`define ACE_AR_CLEAN_SHARED 4'b1000
`define ACE_AR_CLEAN_INVALID 4'b1001
`define ACE_AR_CLEAN_UNIQUE 4'b1011
`define ACE_AR_MAKE_UNIQUE 4'b1100
`define ACE_AR_MAKE_INVALID 4'b1101
`define ACE_AR_DVM_COMPLETE 4'b1110
`define ACE_AR_DVM_MESSAGE 4'b1111

// -----------------------------------------------------------------------------
// AWSNOOP encodings (write address channel)
// WriteNoSnoop and WriteUnique both use 0b000 and are distinguished by domain.
// -----------------------------------------------------------------------------
`define ACE_AW_WRITE_NO_SNOOP 3'b000
`define ACE_AW_WRITE_UNIQUE 3'b000
`define ACE_AW_WRITE_LINE_UNIQUE 3'b001
`define ACE_AW_WRITE_CLEAN 3'b010
`define ACE_AW_WRITE_BACK 3'b011
`define ACE_AW_EVICT 3'b100
`define ACE_AW_WRITE_EVICT 3'b101

// -----------------------------------------------------------------------------
// ACSNOOP encodings (snoop address channel)
// -----------------------------------------------------------------------------
`define ACE_AC_READ_ONCE 4'b0000
`define ACE_AC_READ_SHARED 4'b0001
`define ACE_AC_READ_CLEAN 4'b0010
`define ACE_AC_READ_NOT_SHARED_DIRTY 4'b0011
`define ACE_AC_READ_UNIQUE 4'b0111
`define ACE_AC_CLEAN_SHARED 4'b1000
`define ACE_AC_CLEAN_INVALID 4'b1001
`define ACE_AC_MAKE_INVALID 4'b1101
`define ACE_AC_DVM_COMPLETE 4'b1110
`define ACE_AC_DVM_MESSAGE 4'b1111

// -----------------------------------------------------------------------------
// Semester-supported operations and snoops
// Unsupported standard encodings remain reserved and fault deterministically.
// -----------------------------------------------------------------------------
`define ACE_AR_IS_SUPPORTED(op) \
    ((op) == `ACE_AR_READ_SHARED || (op) == `ACE_AR_READ_UNIQUE || \
     (op) == `ACE_AR_CLEAN_UNIQUE)
`define ACE_AW_IS_SUPPORTED(op) \
    ((op) == `ACE_AW_WRITE_BACK || (op) == `ACE_AW_EVICT)
`define ACE_AC_IS_SUPPORTED(op) \
    ((op) == `ACE_AC_READ_SHARED || (op) == `ACE_AC_READ_UNIQUE || \
     (op) == `ACE_AC_CLEAN_INVALID || (op) == `ACE_AC_MAKE_INVALID)
`define ACE_AR_IS_DATA_READ(op) \
    ((op) == `ACE_AR_READ_SHARED || (op) == `ACE_AR_READ_UNIQUE)
`define ACE_AR_EXPECTED_AXLEN(op) \
    ((op) == `ACE_AR_CLEAN_UNIQUE ? `ACE_AXLEN_DATALESS : `ACE_AXLEN_DATA)
`define ACE_AW_EXPECTED_AXLEN(op) \
    ((op) == `ACE_AW_EVICT ? `ACE_AXLEN_DATALESS : `ACE_AXLEN_DATA)

// -----------------------------------------------------------------------------
// RRESP and CRRESP encodings
// RRESP[1:0] is the AXI response. RRESP[3:2] carries ACE IsShared/PassDirty.
// CRRESP[4]=WasUnique, [3]=IsShared, [2]=PassDirty, [1]=Error, [0]=DataTransfer.
// -----------------------------------------------------------------------------
`define ACE_RRESP_OKAY 2'b00
`define ACE_RRESP_EXOKAY 2'b01
`define ACE_RRESP_SLVERR 2'b10
`define ACE_RRESP_DECERR 2'b11

`define ACE_RRESP_OKAY_CLEAN_UNIQUE 4'b0000
`define ACE_RRESP_OKAY_DIRTY_UNIQUE 4'b0100
`define ACE_RRESP_OKAY_CLEAN_SHARED 4'b1000
`define ACE_RRESP_OKAY_DIRTY_SHARED 4'b1100

`define ACE_CRRESP_DT_MASK 5'b00001
`define ACE_CRRESP_ERR_MASK 5'b00010
`define ACE_CRRESP_PD_MASK 5'b00100
`define ACE_CRRESP_IS_MASK 5'b01000
`define ACE_CRRESP_WU_MASK 5'b10000

`define ACE_CRRESP_INVALID 5'b00000
`define ACE_CRRESP_UNIQUE_INVALID 5'b10000
`define ACE_CRRESP_CLEAN_FORWARD 5'b00001
`define ACE_CRRESP_DIRTY_FORWARD 5'b10101
`define ACE_CRRESP_CLEAN_SHARED 5'b01000
`define ACE_CRRESP_CLEAN_SHARED_FORWARD 5'b01001
`define ACE_CRRESP_DIRTY_SHARED_FORWARD 5'b01101

// -----------------------------------------------------------------------------
// Local MOESI and directory metadata states
// A clean exclusive L1D line is represented by one directory sharer and no dirty
// owner. Directory `SHARED_OWNED` means owner_valid=1 and owner is a sharer.
// -----------------------------------------------------------------------------
`define ACE_MOESI_I 3'd0
`define ACE_MOESI_S 3'd1
`define ACE_MOESI_E 3'd2
`define ACE_MOESI_O 3'd3
`define ACE_MOESI_M 3'd4

`define ACE_DIR_INVALID 2'd0
`define ACE_DIR_SHARED_NO_OWNER 2'd1
`define ACE_DIR_SHARED_OWNED 2'd2

// Sparse directory geometry defaults.
// DIR_SETS is fixed at 64 sets (aligning addr[11:6] 1:1 with the 64-set L2).
// Associativity is NOT a fixed constant here: every directory instantiation
// parameterizes DIR_WAYS = NUM_CORES (4 ways only at ACE_DEFAULT_NUM_CORES = 4)
// so 0x1000-strided per-core stacks and 0x2000-strided per-core regions do not
// thrash at higher core counts.
`define ACE_DIR_SETS 64
`define ACE_DIR_INDEX_W 6
`define ACE_DIR_TAG_W 20

// Directory monitor request-kind encodings (simulation/verification contract)
`define ACE_DIR_REQ_READ_SHARED 3'd0
`define ACE_DIR_REQ_READ_UNIQUE 3'd1
`define ACE_DIR_REQ_CLEAN_UNIQUE 3'd2
`define ACE_DIR_REQ_WRITE_BACK 3'd3
`define ACE_DIR_REQ_EVICT 3'd4
`define ACE_DIR_REQ_LATE_RACE 3'd5

// Late-race classification codes
`define ACE_RACE_LATE_EVICT 2'd0
`define ACE_RACE_LATE_WRITEBACK 2'd1
`define ACE_RACE_LATE_CLEANUNIQUE 2'd2

// L1D LR.W reservation-clear cause encodings
`define ACE_RSV_CLEAR_INV_SNOOP 2'd0
`define ACE_RSV_CLEAR_LOCAL_EVICT 2'd1
`define ACE_RSV_CLEAR_SC_COMPLETE 2'd2
`define ACE_RSV_CLEAR_RS_ILLEGAL 2'd3

// -----------------------------------------------------------------------------
// Deterministic fault codes
// Faults suppress side effects and are latched by the platform/self-check logic.
// -----------------------------------------------------------------------------
`define ACE_FAULT_NONE 5'd0
`define ACE_FAULT_UNSUPPORTED_ACE 5'd1
`define ACE_FAULT_ILLEGAL_AXLEN 5'd2
`define ACE_FAULT_PROTOCOL 5'd3
`define ACE_FAULT_MMIO_SUBWORD 5'd4
`define ACE_FAULT_MMIO_ATOMIC 5'd5
`define ACE_FAULT_MMIO_MISALIGNED 5'd6
`define ACE_FAULT_MMIO_UNMAPPED 5'd7
`define ACE_FAULT_MMIO_IFETCH 5'd8
`define ACE_FAULT_MMIO_READ_ONLY 5'd9
`define ACE_FAULT_AXI_RESPONSE 5'd10
`define ACE_FAULT_DIRECTORY 5'd11
`define ACE_FAULT_LATE_RACE 5'd12
`define ACE_FAULT_UNSUPPORTED_CMO 5'd13
`define ACE_FAULT_UNSUPPORTED_DVM 5'd14

// -----------------------------------------------------------------------------
// Frozen 256 KiB memory map
// Every byte from 0x00000000 through 0x0003FFFF belongs to exactly one row.
// -----------------------------------------------------------------------------
`define ACE_MEM_BASE 32'h00000000
`define ACE_MEM_LIMIT 32'h0003FFFF

`define ACE_START_PC 32'h00000000
`define ACE_CORE_PC_STRIDE 32'h00002000
`define ACE_CORE_CODE_BYTES 32'h00002000
`define ACE_CORE_STACK_BASE 32'h00010000
`define ACE_CORE_STACK_STRIDE 32'h00001000
`define ACE_CORE_STACK_BYTES 32'h00001000
`define ACE_RESERVED_LOW_BASE 32'h00018000
`define ACE_RESERVED_LOW_LIMIT 32'h0001FFFF
`define ACE_SHARED_DATA_BASE 32'h00020000
`define ACE_SHARED_DATA_LIMIT 32'h0002FFFF

`define ACE_MMIO_BASE 32'h00030000
`define ACE_MMIO_LIMIT 32'h000301FF
`define ACE_MMIO_BYTES 32'h00000200
`define ACE_MMIO_DECODE_MASK 32'hFFFFFE00
`define ACE_MMIO_DECODE_MATCH 32'h00030000
`define ACE_MMIO_STATUS_BASE 32'h00030000
`define ACE_MMIO_STATUS_LIMIT 32'h0003000F
`define ACE_MMIO_STATUS_WORDS 4
`define ACE_MMIO_SIGNATURE_BASE 32'h00030100
`define ACE_MMIO_SIGNATURE_LIMIT 32'h0003013F
`define ACE_MMIO_SIGNATURE_WORDS 16
`define ACE_MMIO_RESERVED_A_BASE 32'h00030010
`define ACE_MMIO_RESERVED_A_LIMIT 32'h000300FF
`define ACE_MMIO_RESERVED_B_BASE 32'h00030140
`define ACE_MMIO_RESERVED_B_LIMIT 32'h000301FF
`define ACE_RESERVED_HIGH_BASE 32'h00030200
`define ACE_RESERVED_HIGH_LIMIT 32'h0003FFFF

// Signature word assignments. The remaining eight words are reserved storage.
`define ACE_SIG_DONE 32'h00030100
`define ACE_SIG_PASS 32'h00030104
`define ACE_SIG_FAIL_CODE 32'h00030108
`define ACE_SIG_TEST_ID 32'h0003010C
`define ACE_SIG_CORE_DONE_MASK 32'h00030110
`define ACE_SIG_CYCLES_LO 32'h00030114
`define ACE_SIG_CYCLES_HI 32'h00030118
`define ACE_SIG_CHECKSUM 32'h0003011C

// -----------------------------------------------------------------------------
// Future graduation-thesis hooks
// These encodings are reserved now and must fault as unsupported this semester.
// -----------------------------------------------------------------------------
`define ACE_FUTURE_CMO_ENABLE 1'b0
`define ACE_FUTURE_DVM_ENABLE 1'b0
`define ACE_FUTURE_CMO_CLEAN `ACE_AR_CLEAN_SHARED
`define ACE_FUTURE_CMO_FLUSH `ACE_AR_CLEAN_INVALID
`define ACE_FUTURE_CMO_INVALIDATE `ACE_AR_MAKE_INVALID
`define ACE_FUTURE_DVM_COMPLETE `ACE_AR_DVM_COMPLETE
`define ACE_FUTURE_DVM_MESSAGE `ACE_AR_DVM_MESSAGE

`endif
