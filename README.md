# ACE-MOESI-Directory

Verilog-2001 implementation of a 4-core cache-coherence subsystem using a 5-state MOESI sparse directory and an AMBA 4 ACE bus (CE206 coursework at UIT). All RTL and testbench sources use plain `.v` files without `.vh`, `` `include ``, or `.sv`.

## Why this exists

Accessible AMBA ACE / MOESI cache-coherence material is mostly proprietary IP, vendor-specific examples, or written in high-level HDL. This repository is a self-contained, synthesizable subset in plain Verilog-2001 that keeps the RTL, testbenches, simulation logs, and post-fit Quartus timing summaries together, so students, researchers, and FPGA engineers can simulate, reuse, and extend the design without a proprietary license.

## Architecture

Each core connects through a 4-way, 16-set private L1D agent (`ace_l1d_agent.v`) to a shared directory controller (`ace_directory_controller.v`) and a 128-bit burst backing memory (`backing_line_mem.v`). A 16-step BIST module (`bist_exerciser.v`) and top-level wrapper (`ace_moesi_system_top.v`) tie the subsystem together for FPGA synthesis and hardware self-checking.

Protocol and geometry settings follow [`Control.txt`](Control.txt):

| Parameter | Configuration |
| --- | --- |
| Cache line and beat width | 64-byte lines, 128-bit data (`wstrb[15:0]`), 4-beat `INCR` bursts (`AxLEN=3`, `AxSIZE=4`) |
| Shareability and cache attributes | Outer Shareable (`2'b10`), `AxCACHE=4'b1111`, `ID=0`, 1 global outstanding transaction |
| Sparse directory (`directory_table.v`) | 4-way, `64 * NUM_CORES` entries (256 at 4 cores, 512 at 8 cores), 3-bit Tree-PLRU, 1-cycle lookup register (`S_DIR_CMP`) |
| L1D agents (`ace_l1d_agent.v`) | 4-way, 16 sets (4 KiB per core), 4x32-bit M9K RAM banks, explicit `Evict` on clean replacement |
| Master commands | `ReadShared`, `ReadUnique`, `CleanUnique`, `WriteBack`, `Evict` |
| Snoop commands | `ReadShared`, `ReadUnique`, `CleanInvalid`, `MakeInvalid` (plus blocking back-invalidation) |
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
rtl/top/ace_moesi_system_top.v           4-core top wrapper (8 external FPGA pins)
tb/ace/tb_ace_directory_controller.v     Unit testbench for NUM_CORES=4 and NUM_CORES=8
tb/coherence/tb_ace_moesi_system.v       4-core system testbench (BIST and concurrent stress)
sim/                                     ModelSim .do scripts and saved logs
verify/quartus/                          Quartus II project, SDC (80 MHz), and summary reports
docs/GIAI_THICH_TUNG_DONG_CODE.md        Line-by-line walkthrough of every source file (Vietnamese)
```

## Simulation

Compiled and simulated with ModelSim-Altera 10.1d (`vlog -lint` reports 0 errors). From `sim/`:

```tcl
vsim -c -do run_all.do
```

This runs three test passes:

- `tb_ace_directory_controller` (`NUM_CORES=4`): `CHECKS=24 | ERRORS=0 | SNOOPS=9`
- `tb_ace_directory_controller` (`NUM_CORES=8`): `CHECKS=24 | ERRORS=0 | SNOOPS=9`
- `tb_ace_moesi_system` (BIST, `E->M`, `M->O` cache-to-cache, `CleanUnique`, intra-line false sharing, 4-way directory recall, and 16 rounds of simultaneous 4-core traffic): `CHECKS=13 | ERRORS=0 | SNOOPS=42`

To run only the standalone directory unit tests (`N=4` and `N=8`), use `vsim -c -do run_ace_dir.do`.

## Synthesis and timing

Synthesized, placed, and timed in Quartus II 13.0sp1 for Cyclone IV E (`EP4CE115F29C7`) against a 12.500 ns (`80.0 MHz`) clock constraint from `verify/quartus/`:

```powershell
quartus_map ace_moesi_system_top
quartus_fit ace_moesi_system_top
quartus_sta ace_moesi_system_top
```

Post-fit TimeQuest results (`verify/quartus/ace_moesi_system_top.sta.summary` and `.fit.summary`):

- Slow 1200mV 85C Fmax: 83.31 MHz (setup slack +0.497 ns, hold slack +0.357 ns, TNS 0.000 ns)
- Slow 1200mV 0C Fmax: 90.42 MHz (setup slack +1.441 ns, TNS 0.000 ns)
- Fast 1200mV 0C slack: +6.400 ns setup, +0.136 ns hold
- Device usage: 5,578 / 114,480 LEs (5%), 2,763 registers (2%), 400,128 / 3,981,312 memory bits (10%), 0 RTL latch warnings

## Documentation

- [`docs/GIAI_THICH_TUNG_DONG_CODE.md`](docs/GIAI_THICH_TUNG_DONG_CODE.md) — line-by-line explanation of the RTL, testbenches, simulation scripts, and Quartus constraints, with the design constants and numbers decoded (Vietnamese).
- [`docs/tracking/CONTROL_TXT_AUDIT_AND_IMPORT.md`](docs/tracking/CONTROL_TXT_AUDIT_AND_IMPORT.md) — audit of the frozen protocol and geometry notes in `Control.txt`.

## Roadmap

- Port the testbenches and a simulation flow to open-source tools (Verilator, Icarus Verilog) so contributors do not need ModelSim or Quartus.
- Add randomized multi-core traffic and protocol assertions on top of the directed and BIST tests.
- Cross-check RTL transactions against a Python golden reference model.
- Document the ACE transaction sequences and directory FSM transitions for newcomers.

## Protocol subset and limits

The ACE bus omits `AxBAR` barriers, DVM, `ReadOnce`, `WriteUnique`, `MakeUnique`, `CleanShared`, `QoS`, `REGION`, and `USER` signals, and keeps `ID` tied to 0 under a single global outstanding transaction.

This repository covers the standalone 4-core cache-coherence subsystem for project milestone delivery. It does not contain RV32IA CPU pipelines, L1I, non-inclusive L2, or Vivado VC707 build files (`Control.txt` lines 75-76 also have corrupted characters in the source file).
