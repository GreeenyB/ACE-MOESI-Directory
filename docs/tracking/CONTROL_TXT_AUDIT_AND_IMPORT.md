# Đối Chiếu `Control.txt` & Báo Cáo Thực Thi `Directory Controller`

**Ngày cập nhật:** `2026-12-16`  
**Đặc tả tham chiếu:** [`Control.txt`](file:///D:/UIT/CE206/Directory%20Controller/Control.txt)  
**Nguồn tham khảo đã rà soát:** [`CE206_MOESI_4Core_80MHz`](file:///D:/UIT/CE206/CE206_MOESI_4Core_80MHz), [`DA2`](file:///D:/UIT/CE206/DA2)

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
| `rtl/ace/ace_directory_controller.v` | **Tái cấu trúc từ nền `CE206` cho khớp `Control.txt`** | **128-bit 4-beat ACE** (`AxLEN=3, AxSIZE=4, INCR`, `Outer Shareable 2'b10`, `AxCACHE=4'b1111`, `ID=0`, `WSTRB[15:0]`, `RRESP[3:0]`, `RACK/WACK`); ops `{ReadShared, ReadUnique, CleanUnique, WriteBack, Evict}`; snoops `{ReadShared, ReadUnique, CleanInvalid, MakeInvalid}`; **sticky `protocol_fault_o`** (`SLVERR`, 0 đổi state); `S_DIR_CMP` pipeline; blocking replacement back-invalidation | **PASS (`N=4 & 8`)** |
| `rtl/cache/ace_l1d_agent.v` | **Viết mới chuẩn 4-way 64B ACE L1D** | **4-way 16-set, `64B` line (`4×32b` M9K BRAM)**, MOESI 5 trạng thái (`M/O/E/S/I`), Tree-PLRU, `Evict` tường minh khi thay thế line sạch | **PASS (System TB)** |
| `rtl/memory/backing_line_mem.v` | **Viết mới 128-bit burst BRAM** | `16` bank đồng bộ theo byte (`WSTRB[15:0]`), suy diễn `ALTSYNCRAM` | **PASS (`83.31 MHz`)** |
| `rtl/top/bist_exerciser.v` & `rtl/top/ace_moesi_system_top.v` | **Tích hợp Top 4 lõi Đồ án 2 + BIST** | BIST 16 bước kiểm tra toàn hệ thống; tổng hợp Cyclone IV `EP4CE115F29C7` đạt **Slow 85C `Fmax = 83.31 MHz`** (`+0.497 ns` slack, `5,578` LEs) | **PASS (`83.31 MHz`)** |
| `tb/ace/tb_ace_directory_controller.v`, `tb/coherence/tb_ace_moesi_system.v`, `sim/run_all.do` | **Viết mới tự kiểm** | Unit TB (`N=4` & `N=8`: `24/24`) + System TB 4 lõi (`13/13` checks, `0` lỗi, `42` snoops) | **PASS (`0` lỗi)** |
| `rtl/cpu`, L1I, L2 `16 KiB`, `fpga/vc707/` | Chưa có nền `v1` (`doan2-m6-final`) | Phần mở rộng ghép CPU RV32IA + L2 + Vivado VC707 ngoài phạm vi bản Đồ án 2 độc lập này | **Chờ mã nguồn `v1`** |

---

## 3. Hai Hạng Mục Cần Bạn Bổ Sung Khi Nối Toàn Hệ Thống

1. **Sửa 2 dòng cuối bị lỗi chữ ở [`Control.txt`](file:///D:/UIT/CE206/Directory%20Controller/Control.txt#L75-L76)** để xác nhận nốt ràng buộc sau đoạn `"ReadUnique invalidates other copies, transfers ownership, sets IsShared=0..."`.
2. **Đưa mã nguồn `v1` (`doan2-m6-final`) vào máy** (RV32IA CPU + L1I/L1D 4-way 64B + L2 `16 KiB` + AXI4 + `fpga/vc707/`) nếu muốn ghép phần Directory Controller đã chuẩn ở đây vào lõi CPU và tổng hợp VC707 trên Vivado.
