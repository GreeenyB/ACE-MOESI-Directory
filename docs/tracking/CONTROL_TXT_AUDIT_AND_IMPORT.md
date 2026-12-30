# Đối Chiếu `Control.txt` & Báo Cáo Thực Thi `Directory Controller`

**Ngày cập nhật:** `2026-12-30`  
**Đặc tả tham chiếu:** [`Control.txt`](../../Control.txt) & `DA2_Core_Handover_20261230/rtl/ace/ace_defines.vh`  
**Nguồn tham khảo đã rà soát:** `CE206_MOESI_4Core_80MHz`, `DA2` (local archive)

---

## 1. Quy Tắc Mã Nguồn & Tiết Kiệm Phần Cứng
1. **100% Verilog-2001 `.v` thuần (IEEE 1364-2001):** Tuyệt đối `0` file `.vh`, `0` `` `include ``, `0` `.sv`. Mọi hằng số giao thức (`localparam`) và độ rộng bit (`OWNER_W`, `INDEX_BITS`, `TAG_W`) tự tính nội tuyến lúc elaboration.
2. **Thiết kế RTL gọn nhẹ, giảm chi phí phần cứng:**
   - **Dẫn xuất 4 trạng thái Directory** (`uncached`, `shared_no_owner`, `shared_owned`, `unique_owned`) từ `{valid, sharers, owner_valid, owner}` — **bỏ 2 mảng `state_mem` + `dirty_mem`** (tiết kiệm 768 bit lưu trữ).
   - **Tree-PLRU 3-bit/set (`192` FFs cho 64 set)** thay cho ma trận LRU.
   - **Đồng bộ hóa mảng metadata 4-way (`meta_w0..w3`)** để công cụ tổng hợp suy diễn Block RAM / Distributed RAM thay vì đốt hàng nghìn Flip-Flop.
   - **1 bộ đệm đường nhớ 64B dùng chung (`4×128b`) + 1 mạng chọn dữ liệu `W/CD` dùng chung** (`sel_beat_data_c`) thay vì tách nhiều buffer 512-bit hay 2 cây OR 512->128-bit song song.
   - Không mang các bộ đếm PMU 256-bit dư thừa ngoài đặc tả `Control.txt`.

---

## 2. Hiện Trạng Từng Thành Phần Trong `Directory Controller`

| Module / File | Nguồn gốc | Cấu hình theo `Control.txt` & Đồ án 2 | Trạng thái |
| :--- | :--- | :--- | :---: |
| `rtl/interconnect/request_arbiter.v` (`30` dòng) | Import nguyên bản từ `CE206_MOESI_4Core_80MHz` | Masked Prefix Round-Robin `NUM_CORES` (`4`/`8` lõi), 1 giao dịch toàn cục | **PASS (`0` sửa)** |
| `rtl/directory/directory_table.v` | **Code lại từ đầu (pipelined)** | **4-way**, `64*NUM_CORES` mục (`256` @ 4 lõi / `512` @ 8 lõi), đường nhớ `64B`, `valid`, `tag`, `sharers`, `owner_valid`, `owner`, **Tree-PLRU 3-bit**, suy diễn RAM `ALTSYNCRAM`, đăng ký ngõ ra 1 chu kỳ | **PASS (`N=4 & 8`)** |
| `rtl/ace/ace_directory_controller.v` | **Nâng cấp khớp hợp đồng `DA2_Core_Handover_20261230`** | **128-bit ACE** (`AxLEN=3` data ops, **`AxLEN=0` cho `CleanUnique`/`Evict`**, `CleanUnique` trả 1 beat `R` `RLAST=1` `IsShared=PassDirty=0` + `Late CleanUnique`, `RID/BID` echo `ARID/AWID`, `WSTRB[15:0]`, `RACK/WACK`); sticky `protocol_fault_o`; `S_DIR_CMP` pipeline; blocking back-invalidation | **PASS (`N=4 & 8`)** |
| `rtl/cache/ace_l1d_agent.v` | **Nâng cấp chuẩn 4-way 64B ACE L1D** | **4-way 16-set, `64B` line (`4×32b` M9K BRAM)**, MOESI 5 trạng thái (`M/O/E/S/I`), Tree-PLRU, `Evict` tường minh (`AxLEN=0`), `WriteBack WVALID` độc lập `AWREADY`, `E->S` forward `CD`, tự phát lại `ReadUnique` khi `Late CleanUnique` | **PASS (System TB)** |
| `rtl/memory/backing_line_mem.v` | **128-bit burst BRAM** | `16` bank đồng bộ theo byte (`WSTRB[15:0]`), suy diễn `ALTSYNCRAM` | **PASS (`82.91 MHz`)** |
| `rtl/top/bist_exerciser.v` & `rtl/top/ace_moesi_system_top.v` | **Tích hợp Top 4 lõi Đồ án 2 + BIST** | BIST 16 bước; tổng hợp Cyclone IV `EP4CE115F29C7` đạt **Slow 85C `Fmax = 82.91 MHz`** (`+0.438 ns` slack, `5,680` LEs, `2,767` regs) | **PASS (`82.91 MHz`)** |
| `tb/ace/tb_ace_directory_controller.v`, `tb/coherence/tb_ace_moesi_system.v`, `sim/run_all.do` | **Tự kiểm (4-state `!== 1'b1` ở Unit TB)** | Unit TB (`N=4` & `N=8`: `25/25`, `10` snoops) + System TB 4 lõi (`13/13` checks, `0` lỗi, `46` snoops) | **PASS (`0` lỗi)** |
| `rtl/cpu`, `rtl/ace_tile`, `rtl/top/rv32ia_ace_soc_top.v`, `tb/system/tb_rv32ia_ace_soc.v` | **Đã gộp xong 4 lõi RV32IA + L1I + L2 16 KiB + MMIO** | `ace_directory_controller` dùng `.ID_W(4)`, `.DOMAIN_SH(2'b01)`, `.RRESP_PASS_DIRTY(1'b0)` (flush `CD` bẩn xuống L2); chạy thật `AMOADD.W` + false sharing + barrier MMIO trên ModelSim | **PASS (`233 cyc`, `0` lỗi)** |

---

## 3. Hai Hạng Mục Cần Bạn Bổ Sung Khi Nối Toàn Hệ Thống

1. **Sửa 2 dòng cuối bị lỗi chữ ở [`Control.txt`](../../Control.txt#L75-L76)** để xác nhận nốt ràng buộc sau đoạn `"ReadUnique invalidates other copies, transfers ownership, sets IsShared=0..."`.
2. **Ghép gói `DA2_Core_Handover_20261230/`** (4× `ace_core_tile.v` RV32IA + L1I + L2 `16 KiB` non-inclusive + MMIO uncached) vào `ace_directory_controller.v` với `.ID_W(4)` và tổng hợp VC707 trên Vivado.
