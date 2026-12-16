# ACE-MOESI-Directory

**4-Core AMBA 4 ACE Sparse Directory Cache-Coherence Subsystem (5-State MOESI, Pure Verilog-2001)**  
*CE206 (Kiến trúc Máy tính Nâng cao) — Trường Đại học Công nghệ Thông tin (UIT - ĐHQG-HCM)*

---

## Overview

A self-contained, hardware-verified **4-core cache-coherence subsystem** built strictly in **IEEE 1364-2001 Verilog (`.v` only — zero `.vh`, `` `include ``, or `.sv`)**. It implements a **5-state MOESI** coherence protocol over an **8-channel AMBA 4 ACE** bus (`AR`, `R + RACK`, `AW`, `W`, `B + WACK`, `AC`, `CR`, `CD`), backed by a **4-way set-associative pipelined sparse directory**, **4-way 16-set L1D cache agents**, a **128-bit 4-beat burst BRAM memory**, and an on-chip **16-step hardware BIST**.

### Key Architectural Parameters

| Feature | Specification |
| :--- | :--- |
| **HDL Standard** | Pure Verilog-2001 (`.v` only, inline `localparam` / sizing) |
| **Coherence Protocol** | 5-state **MOESI** (`M`, `O`, `E`, `S`, `I`) |
| **Bus Interface** | **AMBA 4 ACE** profile: `AR/R (+RACK)`, `AW/W/B (+WACK)`, `AC/CR/CD` |
| **Line & Beat Geometry** | `64B` cache lines, `128-bit` data (`16-bit` `WSTRB`), `4` beats/burst (`AxLEN=3`, `AxSIZE=4`, `INCR`) |
| **Domain & Attributes** | `Outer Shareable` (`2'b10`), `AxCACHE=4'b1111`, `ID=0`, `1` global outstanding transaction |
| **Sparse Directory** | **4-way**, `64 * NUM_CORES` entries (`256` @ 4 cores, `512` @ 8 cores), 3-bit **Tree-PLRU**, M9K `ALTSYNCRAM`, 1-cycle registered lookup pipeline (`S_DIR_CMP`) |
| **L1D Cache Agents** | **4-way, 16-set** (`4 KiB`/core), `4x32-bit` M9K BRAM data lanes, explicit `Evict` on clean replacement |
| **Master Operations** | `ReadShared`, `ReadUnique`, `CleanUnique`, `WriteBack`, `Evict` |
| **Snoop Operations** | `ReadShared`, `ReadUnique`, `CleanInvalid`, `MakeInvalid` + blocking replacement back-invalidation |
| **Fault Handling** | Sticky `protocol_fault_o` + `SLVERR` response without directory state mutation |

---

## Repository Structure

```text
├── Control.txt                              # Reference coherence specification
├── docs/
│   └── tracking/
│       └── CONTROL_TXT_AUDIT_AND_IMPORT.md  # Spec audit & module status table
├── rtl/
│   ├── interconnect/request_arbiter.v       # Masked Prefix Round-Robin arbiter (NUM_CORES = 4 / 8)
│   ├── directory/directory_table.v          # 4-way pipelined sparse directory + 3-bit Tree-PLRU
│   ├── ace/ace_directory_controller.v       # AMBA 4 ACE directory FSM + shared 4x128b line_buf
│   ├── cache/ace_l1d_agent.v                # 4-way 16-set 64B MOESI L1D ACE master/snooper
│   ├── memory/backing_line_mem.v            # 16-byte-lane M9K BRAM backing memory (128b burst)
│   └── top/
│       ├── bist_exerciser.v                 # 16-step hardware MOESI/C2C/conflict self-test FSM
│       └── ace_moesi_system_top.v           # Top-level 4-core subsystem + BIST (8 external pins)
├── tb/
│   ├── ace/tb_ace_directory_controller.v    # Controller unit testbench (elaborates N=4 & N=8)
│   └── coherence/tb_ace_moesi_system.v      # Full 4-core system TB (BIST + concurrent race storm)
├── sim/
│   ├── run_ace_dir.do                       # ModelSim script for unit TB (N=4 & N=8)
│   ├── run_all.do                           # ModelSim script for full regression suite
│   ├── ace_dir_sim.log
│   └── all_sim.log
└── verify/
    └── quartus/                             # Cyclone IV EP4CE115F29C7 QSF/SDC & STA summaries
```

---

## Verification & Synthesis Results

### 1. Functional Simulation (ModelSim-Altera `10.1d`, `vlog -lint` `0` errors)

Run from `sim/`:

```tcl
vsim -c -do run_all.do
```

Observed results across all 3 simulation runs:

| Suite | Scope | Result |
| :--- | :--- | :--- |
| `tb_ace_directory_controller` (`NUM_CORES=4`) | Cold miss, `E->S`, `M->O`, `CleanUnique`, `ReadUnique`, partial `WSTRB` `WriteBack`, `Evict`, 4-way recall, sticky `protocol_fault` | `CHECKS=24 \| ERRORS=0 \| SNOOPS=9` |
| `tb_ace_directory_controller` (`NUM_CORES=8`) | Full 8-core parameter elaboration + coherence regression (`512` directory entries) | `CHECKS=24 \| ERRORS=0 \| SNOOPS=9` |
| `tb_ace_moesi_system` | Integrated top Hardware BIST + silent `E->M` + `M->O` C2C (0 DRAM read) + 64B false sharing + 4-way Directory back-invalidation + 16×4 concurrent multi-core race storm | `CHECKS=13 \| ERRORS=0 \| SNOOPS=42` |

### 2. FPGA Synthesis & Static Timing Analysis (Quartus II `13.0sp1`, `EP4CE115F29C7`)

Run from `verify/quartus/` with target clock `12.500 ns` (`80.0 MHz`):

```powershell
quartus_map ace_moesi_system_top
quartus_fit ace_moesi_system_top
quartus_sta ace_moesi_system_top
```

| Metric | Measured Result |
| :--- | :--- |
| **Fmax (Slow 1200mV 85C)** | **`83.31 MHz`** (`Setup Slack = +0.497 ns`, `TNS = 0.000 ns`, `Hold Slack = +0.357 ns`) |
| **Fmax (Slow 1200mV 0C)** | **`90.42 MHz`** (`Setup Slack = +1.441 ns`, `TNS = 0.000 ns`) |
| **Fast 1200mV 0C** | `Setup Slack = +6.400 ns`, `Hold Slack = +0.136 ns` |
| **Logic Elements / Registers** | `5,578 / 114,480 LEs (5%)` · `2,763 registers (2%)` · `0` RTL latch warnings |
| **Memory Bits (`ALTSYNCRAM`)** | `400,128 / 3,981,312 (10%)` (L1D data, sparse directory metadata, backing memory) |

---

## Scope & Protocol Notes

- **Intentional ACE Profile Subset (per [`Control.txt`](Control.txt)):** Single global outstanding transaction, fixed `ID=0`, `AxLEN=3` (`4×128b`), `Outer Shareable`. Barrier (`AxBAR`), DVM, `ReadOnce`, `WriteUnique`, `MakeUnique`, `CleanShared`, `QoS`, `REGION`, and `USER` signals are excluded; unsupported legal ACE encodings trigger sticky `protocol_fault_o` and `SLVERR` without state mutation.
- **Standalone Subsystem Scope:** Does not include RV32IA CPU pipelines, L1I, non-inclusive L2, or Vivado VC707 project files (`vivado` was not run on this machine). Note that lines 75–76 of [`Control.txt`](Control.txt) contain corrupted source text.
