# Trình Bày Chi Tiết Triển Khai Cache Coherence Directory-Based (MOESI + AMBA 4 ACE bằng Verilog-2001)

Tài liệu này bám sát yêu cầu giảng viên gồm hai phần:
1. Triển khai bằng Verilog sử dụng giao thức AMBA 4 ACE.
2. Trình bày chi tiết cách triển khai cơ chế Directory-based.

Mọi tên tín hiệu, số bit, số dòng và kết quả đo đều lấy trực tiếp từ mã nguồn `D:\UIT\CE206\Directory Controller` (bản theo `Control.txt`).

---

## Phần 1: Triển khai bằng Verilog sử dụng AMBA 4 ACE

### 1.1. Quy tắc mã nguồn & cấu trúc module
- Ngôn ngữ: **Verilog-2001 thuần (IEEE 1364-2001)**, gồm 7 file RTL `.v`, không dùng `.vh`, `` `include `` hay `.sv`. Độ rộng bus (`INDEX_BITS`, `TAG_W`, `OWNER_W`) tự tính lúc elaboration bằng biểu thức tham số để không phụ thuộc `$clog2`.
- Các khối chính trong hệ thống:

| File | Vai trò |
| :--- | :--- |
| `rtl/interconnect/request_arbiter.v` | Phân xử Masked Prefix Round-Robin cho `NUM_CORES` lõi (1 giao dịch toàn cục đang bay). |
| `rtl/directory/directory_table.v` | Bảng Sparse Directory 4-way, `64 * NUM_CORES` mục, Tree-PLRU 3-bit, pipeline tra cứu đồng bộ để suy diễn M9K RAM. |
| `rtl/ace/ace_directory_controller.v` | Bộ điều khiển giao thức AMBA 4 ACE 8 kênh + `RACK/WACK`, FSM 15 trạng thái, quản lý snoop, recall và lỗi giao thức. |
| `rtl/cache/ace_l1d_agent.v` | L1D cache riêng cho từng lõi: 4-way, 16 set (4 KiB), 5 trạng thái MOESI tường minh, 4 bank M9K × 32-bit, gửi `Evict` tường minh. |
| `rtl/memory/backing_line_mem.v` | Bộ nhớ chính burst 128-bit 4-beat, 16 lane byte đồng bộ (`WSTRB[15:0]`). |
| `rtl/top/bist_exerciser.v` | Bộ phát 16 bước tự kiểm tra phần cứng (cold read, `E->M`, `M->O` C2C, `CleanUnique`, conflict). |
| `rtl/top/ace_moesi_system_top.v` | Top wrapper ghép BIST + 4 L1D + controller + memory (8 chân FPGA). |

### 1.2. Cấu hình giao thức AMBA 4 ACE đã hiện thực
Hệ thống hỗ trợ đủ **8 kênh AMBA 4 ACE (`AR`, `R`, `AW`, `W`, `B`, `AC`, `CR`, `CD`) cộng 2 tín hiệu xác nhận `RACK`/`WACK`**:

| Thông số | Giá trị cố định | Ý nghĩa kỹ thuật |
| :--- | :--- | :--- |
| Kích thước cache line | `64 B` (`OFFSET_BITS = 6`) | Khớp `addr[5:0] = 0` cho mọi giao dịch ACE. |
| Độ rộng dữ liệu / strobe | `128-bit`, `WSTRB[15:0]` | `16` byte/beat. |
| Burst | `AxLEN=3` (`4` beat `INCR`, `AxSIZE=4`) cho `ReadShared`/`ReadUnique`/`WriteBack`; **`AxLEN=0`** cho `CleanUnique` (`1` beat `R`, `RLAST=1`, `IsShared=PassDirty=0`) và `Evict` (`0` beat `W`). | Khớp chuẩn ARM IHI 0022E & `DA2_Core_Handover_20261230/rtl/ace/ace_defines.vh`. |
| Thuộc tính shareability | `AxDOMAIN=2'b10` (Outer Shareable), `AxCACHE=4'b1111` | Write-back, read/write-allocate, modifiable. |
| ID & đồng thời | `RID`/`BID` echo từ `ARID`/`AWID` (`req_id_reg`), `1` giao dịch toàn cục đang bay | Tương thích `ID_W=4` của `ace_core_tile.v`; tránh deadlock khi chưa có MSHR. |
| Lệnh master hỗ trợ | `AR`: `ReadShared (0001)`, `ReadUnique (0111)`, `CleanUnique (1011)`<br>`AW`: `WriteBack (011)`, `Evict (100)` | Kiểm tra trực tiếp ở `ace_directory_controller.v`; `WriteBack` phát `WVALID` độc lập với `AWREADY`. |
| Lệnh snoop hỗ trợ | `AC`: `ReadShared (0001)` (`E/M/O` đều forward `CD`), `ReadUnique (0111)`, `CleanInvalid (1001)`, `MakeInvalid (1101)` | `CRRESP[4:0]` = `{WasUnique, IsShared, PassDirty, Error, DataTransfer}`. |

### 1.3. Luồng bắt tay kết thúc giao dịch (`RACK` / `WACK`)
Controller không quay về `S_IDLE` ngay khi vừa xong beat dữ liệu cuối, mà phải chờ master trả `RACK` (với `AR`, trạng thái `S_RACK_WAIT` dòng 801–804) hoặc `WACK` (với `AW`, trạng thái `S_WACK_WAIT` dòng 811–814). Nhờ vậy giao dịch mới chỉ được nhận sau khi master đã chốt xong dữ liệu/trạng thái ở cục bộ, tránh race giữa giao dịch cũ và snoop của giao dịch mới.

---

## Phần 2: Chi tiết cách triển khai Directory-Based

### 2.1. Tại sao dùng Sparse Directory & cách tính kích thước
Thay vì lưu bản ghi cho toàn bộ RAM chính (tốn bộ nhớ rất lớn), thiết kế dùng **Sparse Directory** chỉ theo dõi các dòng có khả năng đang nằm trong L1D:
- Công thức: `ENTRIES = 64 * NUM_CORES`, độ kết hợp `WAYS = 4`, suy ra `SETS = ENTRIES / 4`.
- Mỗi L1D có `4 way × 16 set = 64` dòng, nên tổng số dòng tối đa của `N` lõi là `64 * N`. Directory cấp đúng `64 * N` mục để tránh đầy giả khi tải bình thường.

| `NUM_CORES` | `ENTRIES` | `SETS` | `INDEX_BITS` | `TAG_W` (32-bit addr) | `OWNER_W` | `META_W` (bit/entry) |
| :---: | :---: | :---: | :---: | :---: | :---: | :---: |
| `4` | `256` | `64` | `6` (`addr[11:6]`) | `20` (`addr[31:12]`) | `2` | `20 + 4 + 1 + 2 = 27` |
| `8` | `512` | `128` | `7` (`addr[12:6]`) | `19` (`addr[31:13]`) | `3` | `19 + 8 + 1 + 3 = 31` |

Cấu trúc đóng gói 1 mục trong `directory_table.v:49,65`:
```verilog
localparam META_W = TAG_W + NUM_CORES + 1 + OWNER_W;
wire [META_W-1:0] upd_meta = {upd_owner_id, upd_owner_valid, upd_sharers, upd_tag};
```

### 2.2. Cách biểu diễn 5 trạng thái MOESI mà không cần mảng `state` / `dirty`
Điểm dễ nhầm khi đọc code là trong `directory_table.v` và `ace_directory_controller.v` không có `localparam M/O/E/S/I`. Thiết kế tách rõ hai tầng:
- **Tầng L1D (`ace_l1d_agent.v:101-105, 120-123`):** lưu tường minh 5 trạng thái `CL_I=0, CL_S=1, CL_E=2, CL_O=3, CL_M=4` cho từng way/set.
- **Tầng Directory (`directory_table.v:65`):** chỉ lưu `{valid, sharers[N-1:0], owner_valid, owner_id}` và **suy ra 4 lớp trạng thái**:

| `valid` | `owner_valid` | Số bit `1` trong `sharers` | Trạng thái suy ra ở Directory | Trạng thái tương ứng ở L1D |
| :---: | :---: | :---: | :--- | :--- |
| `0` | — | `0` | `uncached` | Mọi lõi đều `I` |
| `1` | `0` | `>= 1` | `shared_no_owner` | Các sharer đều `S` (sạch) |
| `1` | `1` | `> 1` | `shared_owned` | `owner_id` ở `O`, các sharer khác ở `S` |
| `1` | `1` | `= 1` | `unique_owned` | `owner_id` ở `E` hoặc `M` |

Lợi ích:
- Bỏ hoàn toàn 2 mảng `state_mem` và `dirty_mem` (tiết kiệm 768 bit cho bản 4 lõi theo ghi chú thiết kế).
- Việc nâng quyền `E -> M` khi ghi ở L1D diễn ra cục bộ tại `ace_l1d_agent.v:579-583`, **không cần báo lên Directory** vì quyền sở hữu duy nhất không đổi.

### 2.3. Tổ chức bộ nhớ tối ưu FPGA & Tree-PLRU 3-bit
Trong `directory_table.v:51-57`:
- **Tách `valid` và `plru` khỏi `meta`:** `valid_w0..w3` và `plru_b0..b2` khai báo dạng vector `reg [SETS-1:0]` nên reset về `0` chỉ mất 1 chu kỳ.
- **Payload `meta_w0..w3` không có reset bất đồng bộ** (`always @(posedge clk)` dòng 154–169), để Quartus II suy diễn thẳng vào khối **M9K Block RAM** thay vì hàng nghìn Flip-Flop.

Thuật toán **Tree-PLRU 3-bit/set** cho 4 way (`directory_table.v:70,143-148`):
- Chọn way nạn nhân khi cả 4 way đều valid (`plru_victim`):
  - `plru[0] == 0` -> chọn nhánh trái (`way 0/1`): `plru[1]` chọn `1` nếu `=1`, `0` nếu `=0`.
  - `plru[0] == 1` -> chọn nhánh phải (`way 2/3`): `plru[2]` chọn `3` nếu `=1`, `2` nếu `=0`.
- Cập nhật khi ghi mục valid (`upd_valid == 1`): lật bit gốc và bit nhánh trỏ sang phía đối diện way vừa truy cập (ví dụ truy cập `way 0` -> `b0=1, b1=1`).
- Ưu tiên điền way trống (`!q_valid[0..3]`) trước khi gọi `plru_victim` (dòng 84–88).

### 2.4. Pipeline tra cứu 2 nhịp để đóng timing `>= 80 MHz`
Nếu đọc RAM directory, so sánh tag 4 way, chọn PLRU và quyết định lệnh snoop cùng trong 1 chu kỳ thì critical path sẽ rất dài. Thiết kế tách thành 2 thanh ghi pipeline:
1. **Nhịp 0 (`S_IDLE` hoặc beat cuối `S_W_WAIT`):** `ace_directory_controller.v:322-337` bật `lookup_en` -> `directory_table` chốt `q_meta0..3`, `q_valid`, `q_plru`, `q_tag` và bật `cmp_en=1`.
2. **Nhịp 1 (`S_DIR_CMP`, dòng 518–521):** logic tổ hợp so sánh 4 way tag, tính `hit_c` và `sel_way_c`, rồi chốt ra `hit`, `sel_way`, `sel_valid`, `sel_tag`, `sel_sharers`, `sel_owner_valid`, `sel_owner_id`.
3. **Nhịp 2 (`S_LOOKUP`, dòng 523–647):** đọc các ngõ ra đã chốt để quyết định recall / snoop / memory / cập nhật directory.

Nhờ tầng `S_DIR_CMP` này, tổng hợp trên Cyclone IV E (`EP4CE115F29C7`) sau khi nâng cấp hợp đồng ACE vẫn đạt Slow 85°C `Fmax = 82.91 MHz` (vượt mục tiêu `80.0 MHz`, setup slack `+0.438 ns`, `TNS = 0.000 ns`).

### 2.5. FSM 15 trạng thái của `ace_directory_controller`
FSM dùng thanh ghi 4-bit (`4'd0 .. 4'd14`), gồm **15 trạng thái** (đã cập nhật comment dòng 132 thành `15 states`):

```mermaid
flowchart TD
    IDLE["S_IDLE (0)<br/>Arbiter & validate ACE"] -->|AR hop le hoac Evict| CMP["S_DIR_CMP (14)<br/>Pipeline tag/PLRU"]
    IDLE -->|WriteBack hoac AW loi| WWAIT["S_W_WAIT (1)<br/>Nhan 4 beat W"]
    IDLE -->|AR loi| RRESP["S_R_RESP (10)"]
    WWAIT -->|du 4 beat, khong loi| CMP
    WWAIT -->|loi| BRESP["S_B_RESP (12)"]
    CMP --> LK["S_LOOKUP (2)<br/>Quyet dinh hanh dong"]
    LK -->|Miss + victim co sharers| SNREQ["S_SNOOP_REQ (3)<br/>Recall / snoop owner & sharers"]
    LK -->|Can snoop| SNREQ
    LK -->|Can doc/ghi memory| MREQ["S_MEM_REQ (6)"]
    LK -->|Evict / CleanUnique hit| DUPD["S_DIR_UPD (9)<br/>Ghi directory"]
    LK -->|Stale WB/Evict| BRESP
    SNREQ -->|Gui AC| SNCR["S_SNOOP_CR (4)"]
    SNCR -->|DT=1| SNCD["S_SNOOP_CD (5)<br/>Nhan 4 beat CD"]
    SNCR -->|DT=0| SNREQ
    SNCD --> SNREQ
    SNREQ -->|Xong recall sach| LK
    SNREQ -->|Xong recall ban hoac WB| MREQ
    SNREQ -->|Da co du lieu C2C| DUPD
    MREQ -->|Write| MEMW["S_MEM_W (7)"]
    MREQ -->|Read| MEMR["S_MEM_R (8)"]
    MEMW -->|Xong recall ban| LK
    MEMW -->|WB thuong| DUPD
    MEMR --> DUPD
    DUPD -->|AR| RRESP
    DUPD -->|AW| BRESP
    RRESP --> RACK["S_RACK_WAIT (11)"] --> IDLE
    BRESP --> WACK["S_WACK_WAIT (13)"] --> IDLE
```

### 2.6. Xử lý chi tiết 5 giao dịch Master & cập nhật Directory
Tất cả nhánh xử lý nằm ở `ace_directory_controller.v:523-647` và `681-721`:

| Giao dịch | Trường hợp ở `S_LOOKUP` | Snoop phát ra | Truy cập Memory | Directory mới (`valid`, `sharers`, `owner_valid`, `owner_id`) |
| :--- | :--- | :--- | :--- | :--- |
| **`ReadShared`** | Miss (hoặc sau recall) | Không | Đọc 64B (`need_mem_rd=1`) | `1`, `req`, `1`, `req` (`IsShared=0` -> L1D vào `E`) |
| **`ReadShared`** | Hit, có owner khác | `AC=ReadShared` tới owner | Tắt nếu owner trả `DT=1` | `E/M/O` đều forward `CD` (`DT=1`); `M->O` giữ owner cũ (`PD=0`), `sharers |= req`, `IsShared=1` |
| **`ReadShared`** | Hit, không có owner khác | Không | Đọc 64B | `1`, `sharers \| req`, nếu không có sharer khác thì đặt `owner=req` |
| **`ReadUnique`** | Miss (hoặc sau recall) | Không | Đọc 64B | `1`, `req`, `1`, `req` (`IsShared=0` -> `M`/`E`) |
| **`ReadUnique`** | Hit, có owner khác / sharers khác | Owner: `AC=ReadUnique`<br>Sharer khác: `AC=MakeInvalid` | Bỏ đọc nếu nhận `CD` (`DT=1`) | `1`, `req`, `1`, `req`; nếu owner trả `PassDirty=1` thì `tx_pass_dirty=1` |
| **`CleanUnique`** | Hit, đang là sharer (`S`/`O`) | Owner khác: `AC=CleanInvalid`<br>Sharer khác: `AC=MakeInvalid` | Ghi `CD` bẩn nếu owner trả `PD=1`; không đọc | `1`, `req`, `1`, `req`; trả **1 beat `R`** (`RLAST=1`, `IsShared=PassDirty=0`) |
| **`CleanUnique`** | Late (không còn trong `sharers`) | Không | Không | `skip_dir_upd=1`, trả 1 beat `R=OKAY` an toàn (L1D tự phát lại `ReadUnique`) |
| **`WriteBack`** | Hit và đúng `owner_id` | Không | Ghi 64B kèm `line_strb` | Xóa `req` khỏi `sharers`; `owner_valid=0`; `valid = (other_sharers != 0)` |
| **`WriteBack`** | Miss hoặc không còn là owner (stale) | Không | Không ghi | `skip_dir_upd=1`, trả `B=OKAY` bỏ qua an toàn |
| **`Evict`** | Hit và có trong `sharers` | Không | Không | Xóa `req` khỏi `sharers`; chỉ xóa `owner_valid` nếu `req` là owner; `valid = (other_sharers != 0)` |
| **`Evict`** | Miss (đã bị invalidate trước) | Không | Không | `skip_dir_upd=1`, trả `B=OKAY` |

### 2.7. Cơ chế giữ bao hàm hai chiều (Bidirectional Inclusion)
Sparse Directory chỉ đảm bảo không mất dữ liệu nếu mọi dòng valid trong L1D đều có mục tương ứng trong Directory:
1. **Hướng L1D -> Directory (`Evict` tường minh):** khi L1D cần thay thế một way ở trạng thái sạch (`S` hoặc `E`), nó không tự xóa âm thầm mà gửi `AW` với `AWSNOOP=Evict` (`ace_l1d_agent.v:594-599`) để Directory xóa bit sharer tương ứng. (Dòng bẩn `M`/`O` thì gửi `WriteBack`.)
2. **Hướng Directory -> L1D (Blocking Back-Invalidation):** khi giao dịch `AR` miss vào một set mà cả 4 way Directory đều đang `valid` và còn `sharers` (`ace_directory_controller.v:555-566`):
   - Bật `evict_is_recall=1`, `recall_done=1`, lưu tag nạn nhân vào `evict_tag_reg`.
   - Gửi `AC=CleanInvalid` cho `owner` (nếu có) để thu hồi dữ liệu bẩn nếu còn.
   - Gửi `AC=MakeInvalid` tuần tự cho các `sharers` còn lại (tách từng bit thấp bằng `inv_low_oh = snoop_inv_mask & (~snoop_inv_mask + one_core)` ở dòng 237).
   - Nếu owner trả `DT=1` (`evict_wb_needed=1`), controller ghi 64B xuống memory qua `S_MEM_REQ -> S_MEM_W`.
   - Xong hết mới quay lại `S_LOOKUP` (`recall_done=1`) để chạy miss cho giao dịch `AR` ban đầu và ghi đè way nạn nhân.

### 2.8. Tối ưu phần cứng & xử lý lỗi giao thức
- **1 `line_buf[0:3]` (4×128 bit) dùng chung** (`ace_directory_controller.v:166`) cho cả `W`, `CD`, `MEM_R`, `MEM_W` và `R`.
- **1 mạng OR dữ liệu `sel_beat_data_c` dùng chung** (`ace_directory_controller.v:284-296`) cho cả `W` và `CD`, tránh nhân đôi hai mux 128-bit `N:1`.
- **Phân xử `AW` ưu tiên trước `AR`** khi cùng 1 lõi bật cả hai (`ace_directory_controller.v:259, 365-366`), giúp xả writeback/evict trước.
- **Sticky `protocol_fault_o`:** mọi giao dịch sai thuộc tính (`AxLEN` không khớp opcode `0`/`3`, `AxSIZE != 4`, `AxBURST != INCR`, `AxDOMAIN != OuterShareable`, `AxCACHE != 4'b1111`, không căn lề 64B, opcode không hỗ trợ, `wlast`/`cdlast` lệch beat 3, `CRRESP[1]` Error) đều bật `protocol_fault_o <= 1'b1`, trả `SLVERR` (`2'b10`) và **không sửa Directory**. Vẫn hút đủ beat `W` hoặc trả đủ `req_len_reg + 1` beat `R` để bus không bị treo handshake.

---

## Phần 3: Bằng chứng kiểm chứng & giới hạn hiện tại

### 3.1. Kết quả mô phỏng ModelSim-Altera 10.1d (`sim/all_sim.log`)
- `vlog -lint`: `0` error.
- `tb_ace_directory_controller` (`NUM_CORES=4`, 256 mục): `CHECKS=25 | ERRORS=0 | SNOOPS=10` (thêm `Late CleanUnique`, `AxLEN=0`, `E->S` forward `CD`, check 4-trạng-thái `!== 1'b1`).
- `tb_ace_directory_controller` (`NUM_CORES=8`, 512 mục): `CHECKS=25 | ERRORS=0 | SNOOPS=10`.
- `tb_ace_moesi_system` (BIST, `E->M`, `M->O` C2C, `CleanUnique`, false sharing trong line 64B, recall 4-way Directory, 16 vòng 4 lõi đồng thời): `CHECKS=13 | ERRORS=0 | SNOOPS=46`.

### 3.2. Kết quả tổng hợp Quartus II 13.0sp1 (`EP4CE115F29C7`, ràng buộc `80 MHz` / `12.500 ns`)
- **Timing:** Slow 1200mV 85°C `Fmax = 82.91 MHz` (setup `+0.438 ns`, hold `+0.401 ns`, `TNS = 0.000 ns`); Slow 0°C `90.09 MHz` (setup `+1.400 ns`, hold `+0.352 ns`); Fast 0°C setup `+6.399 ns`, hold `+0.154 ns`.
- **Tài nguyên:** `5,680 / 114,480` LEs (`5%`), `2,767` registers (`2%`), `400,128 / 3,981,312` memory bits (`10%`).

### 3.3. Gộp 4 lõi RV32IA thật + L1I + L2 16 KiB + AXI4 (`rv32ia_ace_soc_top.v`)
Đã tích hợp trực tiếp 4× `ace_core_tile.v` (từ `DA2_Core_Handover_20261230/`, copy sạch vào `rtl/cpu/` và `rtl/ace_tile/`) vào `ace_directory_controller.v` + `cache_L2.v` (non-inclusive 4-way 64-set 16 KiB) + khối MMIO chữ ký (`0x00030000–0x000301FF`):
- Truyền 3 tham số tương thích trên `ace_directory_controller`: `.ID_W(4)`, `.DOMAIN_SH(2'b01)` (Inner Shareable khớp `ace_core_tile.v`), `.RRESP_PASS_DIRTY(1'b0)` (flush `CD` bẩn xuống L2 thay vì trả `PassDirty=1` trên kênh `R`, khớp `l1d_ace_master.v:407`).
- Chạy chương trình RV32IA thật (`tb/system/tb_rv32ia_ace_soc.v` qua `sim/run_soc.do`): 4 lõi đồng thời thực thi `AMOADD.W +10` lên `0x00020000`, ghi false sharing vào `0x00020004..0x00020010`, đồng bộ barrier MMIO `0x00030110`, Core 0 kiểm tra `CHECKSUM == 40` và ghi `SIG_PASS = 1`.
- **Kết quả ModelSim 10.1d:** `CYCLES=233 | CHECKSUM=40 | MASK=0xf | SNOOPS=4 | ERRORS=0` (0 `protocol_fault`, 0 `core_fault`).

### 3.4. Giới hạn & việc tiếp theo (báo cáo trung thực)
1. Chỉ cho phép **1 giao dịch toàn cục đang bay** và **snoop tuần tự từng lõi một**; tăng lên 8–16 lõi sẽ bị nghẽn throughput.
2. Quartus II (`82.91 MHz`) hiện đo trên bản subsystem độc lập `ace_moesi_system_top.v` (Cyclone IV E); bản SoC đầy đủ `rv32ia_ace_soc_top.v` mới kiểm chứng chức năng trên ModelSim, chưa tổng hợp/nạp bitstream Vivado VC707.
3. Hai dòng cuối của `Control.txt` (dòng 75–76) bị lỗi ký tự, cần xác nhận lại.
4. Bản `docs/GIAI_THICH_TUNG_DONG_CODE.pdf` (151 trang) phản ánh mốc nền 16/12/2026; phần nâng cấp hợp đồng ACE và module SoC mới được giải thích bổ sung trong `docs/GIAI_THICH_PHAN_GOP_RV32IA_SOC.pdf`.
5. Một vài chi tiết nhỏ còn lại: cảnh báo `vsim-8233` tại `t=0 ps`, mã hóa trạng thái MOESI khác nhau giữa `ace_l1d_agent.v` và behavioral model trong `tb_ace_directory_controller.v`, comment `512 blocks` -> `1024 blocks` ở unit TB, và bộ nhớ backing store `32 KiB` ở bản BIST độc lập.
