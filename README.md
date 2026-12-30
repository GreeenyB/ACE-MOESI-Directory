# ACE-MOESI-Directory

Verilog-2001 implementation of a **4-core RV32IA cache-coherent SoC** combining private L1I/L1D caches, a 5-state MOESI sparse directory, an AMBA 4 ACE interconnect, a shared non-inclusive 16 KiB L2 cache, and a 32-bit AXI4-Full memory interface (CE206 coursework at UIT).

It preserves the standalone `ace_moesi_system_top.v` subsystem (plain `.v` files without `.vh`/`include`/`.sv`) and integrates the full 4-core RV32IA + `ace_core_tile.v` + `cache_L2.v` platform (`rv32ia_ace_soc_top.v`, reusing `define.vh` and `ace_defines.vh`).

## Why this exists

Accessible AMBA ACE / MOESI cache-coherence material is mostly proprietary IP, vendor-specific examples, or written in high-level HDL. This repository is a self-contained, synthesizable subset in plain Verilog-2001 that keeps the RTL, testbenches, simulation logs, and post-fit Quartus timing summaries together, so students, researchers, and FPGA engineers can simulate, reuse, and extend the design without a proprietary license.

## Architecture

Each core connects through a 4-way, 16-set private L1D agent (`ace_l1d_agent.v`) to a shared directory controller (`ace_directory_controller.v`) and a 128-bit burst backing memory (`backing_line_mem.v`). A 16-step BIST module (`bist_exerciser.v`) and top-level wrapper (`ace_moesi_system_top.v`) tie the subsystem together for FPGA synthesis and hardware self-checking.

Protocol and geometry settings follow [`Control.txt`](Control.txt):

| Parameter | Configuration |
| --- | --- |
| Cache line and beat width | 64-byte lines, 128-bit data (`wstrb[15:0]`), 4-beat `INCR` bursts (`AxLEN=3`, `AxSIZE=4`) for data ops; `AxLEN=0` dataless for `CleanUnique` and `Evict` |
| Shareability & pass-dirty knobs | Parameterized `DOMAIN_SH` (`2'b10` Outer for standalone TB, `2'b01` Inner for `ace_core_tile.v`) and `RRESP_PASS_DIRTY` (`1'b1` standalone, `1'b0` SoC flushing dirty `CD` to L2); `RID`/`BID` echoed from `ARID`/`AWID` |
| Sparse directory (`directory_table.v`) | 4-way, `64 * NUM_CORES` entries (256 at 4 cores, 512 at 8 cores), 3-bit Tree-PLRU, 1-cycle lookup register (`S_DIR_CMP`) |
| Standalone L1D (`ace_l1d_agent.v`) | 4-way, 16 sets (4 KiB per core), 4x32-bit M9K RAM banks, explicit `Evict` (`AxLEN=0`), `WriteBack` `WVALID` independent of `AWREADY`, `E->S` forwards `CD` |
| Integrated RV32IA tile (`ace_core_tile.v`) | RV32IA CPU + private L1I + atomic bridge (`LR/SC/AMO`) + uncached MMIO bypass (`0x00030000-0x000301FF`) + MOESI ACE L1D (`ID_W=4`) |
| Shared non-inclusive L2 (`cache_L2.v`) | 4-way, 64 sets, 16 KiB, 32-bit AXI4-Full 16-beat line master backing 256 KiB main memory (no L1D back-invalidation from L2) |
| Master & snoop ops | Master: `ReadShared`, `ReadUnique`, `CleanUnique` (1-beat `R`, `RLAST=1`, `IS=PD=0`, late no-op), `WriteBack`, `Evict`; Snoop: `ReadShared` (`E/M/O` forward `CD`), `ReadUnique`, `CleanInvalid`, `MakeInvalid` |
| Unsupported requests | Sticky `protocol_fault_o` and `SLVERR` response with no directory mutation |

## Files

```text
Control.txt                              Frozen protocol and geometry notes
docs/tracking/CONTROL_TXT_AUDIT_AND_IMPORT.md
rtl/ace/ace_directory_controller.v       AMBA 4 ACE controller FSM and shared 4x128b line_buf
rtl/cache/ace_l1d_agent.v                4-way L1D MOESI cache and ACE master/snooper
rtl/directory/directory_table.v          4-way sparse directory in synchronous M9K RAM
rtl/interconnect/request_arbiter.v       Round-robin request arbiter (parameterized NUM_CORES)
rtl/memory/backing_line_mem.v            16-lane byte-strobe M9K RAM slave
rtl/top/bist_exerciser.v                 16-step coherence self-test generator
rtl/top/ace_moesi_system_top.v           4-core standalone BIST wrapper (8 external FPGA pins)
rtl/top/rv32ia_ace_soc_top.v             Integrated 4-core RV32IA + ACE Directory + L2 + MMIO SoC top
rtl/cpu/                                 Qualified RV32IA CPU, L1I, and non-inclusive 16 KiB cache_L2
rtl/ace_tile/                            ace_core_tile.v, ACE L1D master, snoop, victim buf, AMO & MMIO bypass
tb/ace/tb_ace_directory_controller.v     Unit testbench for NUM_CORES=4 and NUM_CORES=8
tb/coherence/tb_ace_moesi_system.v       4-core standalone system testbench (BIST and concurrent stress)
tb/system/tb_rv32ia_ace_soc.v            4-core RV32IA SoC testbench (AMOADD.W, false sharing, MMIO signature)
sim/run_all.do, sim/run_soc.do           ModelSim .do scripts and saved logs
verify/quartus/                          Quartus II project, SDC (80 MHz), and summary reports
docs/TRINH_BAY_DIRECTORY_BASED_ACE.pdf   Diagram-rich presentation (9 pages, incl. merged RV32IA SoC, Vietnamese)
docs/GIAI_THICH_TUNG_DONG_CODE.pdf       151-page line-by-line walkthrough of the 16/12 baseline (Vietnamese)
docs/GIAI_THICH_PHAN_GOP_RV32IA_SOC.pdf  Supplement PDF explaining the ACE upgrade & RV32IA SoC merge (Vietnamese)
```

## Simulation

Compiled and simulated with ModelSim-Altera 10.1d (`vlog -lint` reports 0 errors). From `sim/`:

```tcl
vsim -c -do run_all.do
```

This runs three test passes:

- `tb_ace_directory_controller` (`NUM_CORES=4`): `CHECKS=25 | ERRORS=0 | SNOOPS=10`
- `tb_ace_directory_controller` (`NUM_CORES=8`): `CHECKS=25 | ERRORS=0 | SNOOPS=10`
- `tb_ace_moesi_system` (BIST, `E->M`, `M->O` cache-to-cache, `CleanUnique`, intra-line false sharing, 4-way directory recall, and 16 rounds of simultaneous 4-core traffic): `CHECKS=13 | ERRORS=0 | SNOOPS=46`

And to run the full **4-core RV32IA + ACE MOESI Directory + Shared L2 + AXI4 256 KiB SoC** test (real `AMOADD.W` shared counter + false sharing + MMIO barrier/signature):

```tcl
vsim -c -do run_soc.do
```

- `tb_rv32ia_ace_soc`: `CYCLES=233 | CHECKSUM=40 | MASK=0xf | SNOOPS=4 | ERRORS=0`

To run only the standalone directory unit tests (`N=4` and `N=8`), use `vsim -c -do run_ace_dir.do`.

## Synthesis and timing

Synthesized, placed, and timed in Quartus II 13.0sp1 for Cyclone IV E (`EP4CE115F29C7`) against a 12.500 ns (`80.0 MHz`) clock constraint from `verify/quartus/`:

```powershell
quartus_map ace_moesi_system_top
quartus_fit ace_moesi_system_top
quartus_sta ace_moesi_system_top
```

Post-fit TimeQuest results (`verify/quartus/ace_moesi_system_top.sta.summary` and `.fit.summary`):

- Slow 1200mV 85C Fmax (from `1000/(12.5 - slack)`): 82.91 MHz (setup slack +0.438 ns, hold slack +0.401 ns, TNS 0.000 ns)
- Slow 1200mV 0C Fmax: 90.09 MHz (setup slack +1.400 ns, hold slack +0.352 ns, TNS 0.000 ns)
- Fast 1200mV 0C slack: +6.399 ns setup, +0.154 ns hold
- Device usage: 5,680 / 114,480 LEs (5%), 2,767 registers (2%), 400,128 / 3,981,312 memory bits (10%)

## Documentation

- [`docs/TRINH_BAY_DIRECTORY_BASED_ACE.pdf`](docs/TRINH_BAY_DIRECTORY_BASED_ACE.pdf) ([source](docs/TRINH_BAY_DIRECTORY_BASED_ACE.md)) — 9-page diagram-rich presentation covering the Verilog-2001 AMBA 4 ACE implementation, directory-based design, and merged 4-core RV32IA + L2 SoC (Vietnamese).
- [`docs/GIAI_THICH_PHAN_GOP_RV32IA_SOC.pdf`](docs/GIAI_THICH_PHAN_GOP_RV32IA_SOC.pdf) — landscape PDF explaining the ACE contract upgrades, diff, and new RV32IA SoC modules (Vietnamese).
- [`docs/GIAI_THICH_TUNG_DONG_CODE.pdf`](docs/GIAI_THICH_TUNG_DONG_CODE.pdf) ([source](docs/GIAI_THICH_TUNG_DONG_CODE.md)) — 151-page line-by-line walkthrough of the 16/12 standalone baseline (Vietnamese).
- [`docs/tracking/CONTROL_TXT_AUDIT_AND_IMPORT.md`](docs/tracking/CONTROL_TXT_AUDIT_AND_IMPORT.md) — audit of the frozen protocol and geometry notes in `Control.txt`.

## Roadmap

- Port the testbenches and a simulation flow to open-source tools (Verilator, Icarus Verilog) so contributors do not need ModelSim or Quartus.
- Add randomized multi-core traffic and protocol assertions on top of the directed and BIST tests.
- Cross-check RTL transactions against a Python golden reference model.
- Document the ACE transaction sequences and directory FSM transitions for newcomers.

## Protocol subset and limits

The ACE bus omits `AxBAR` barriers, DVM, `ReadOnce`, `WriteUnique`, `MakeUnique`, `CleanShared`, `QoS`, `REGION`, and `USER` signals, and operates under a single global outstanding transaction.

Quartus II timing (`82.91 MHz`) covers the standalone `ace_moesi_system_top.v` subsystem on Cyclone IV E. The integrated `rv32ia_ace_soc_top.v` (4x RV32IA + L1I + ACE Directory + non-inclusive L2 + AXI4) is verified in ModelSim (`ERRORS=0`), while Vivado VC707 synthesis/bitstream/ILA capture remains next work (`Control.txt` lines 75-76 also have corrupted characters in the source file).
