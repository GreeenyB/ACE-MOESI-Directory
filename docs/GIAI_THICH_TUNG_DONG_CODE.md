# Giải Thích Chi Tiết Từng Dòng Code — `Directory Controller` (Bản 16/12/2026)

> Tài liệu này trích **nguyên văn từng dòng** từ toàn bộ **13 file mã nguồn & cấu hình** (7 file RTL `.v`, 2 file Testbench `.v`, 2 script ModelSim `.do`, 2 file Quartus `.qsf`/`.sdc`) trong repository này, giữ nguyên số dòng khớp VS Code / ModelSim.

## Mục lục

- [Bảng giải thích ý nghĩa các con số & hằng số thiết kế](#bảng-giải-thích-ý-nghĩa-các-con-số--hằng-số-thiết-kế)
- [1. request_arbiter.v — Bộ phân xử Round-Robin (Masked Prefix) (`rtl/interconnect/request_arbiter.v`)](#1-request_arbiterv-bộ-phân-xử-round-robin-masked-prefix)
- [2. directory_table.v — Bảng Sparse Directory 4-way (Tree-PLRU + RAM đồng bộ) (`rtl/directory/directory_table.v`)](#2-directory_tablev-bảng-sparse-directory-4-way-tree-plru-+-ram-đồng-bộ)
- [3. backing_line_mem.v — Bộ nhớ chính 128-bit 4-beat (16 bank M9K theo byte) (`rtl/memory/backing_line_mem.v`)](#3-backing_line_memv-bộ-nhớ-chính-128-bit-4-beat-16-bank-m9k-theo-byte)
- [4. bist_exerciser.v — Bộ tự kiểm tra phần cứng 16 bước (BIST) (`rtl/top/bist_exerciser.v`)](#4-bist_exerciserv-bộ-tự-kiểm-tra-phần-cứng-16-bước-bist)
- [5. ace_moesi_system_top.v — Top wrapper hệ thống 4 lõi (8 chân FPGA) (`rtl/top/ace_moesi_system_top.v`)](#5-ace_moesi_system_topv-top-wrapper-hệ-thống-4-lõi-8-chân-fpga)
- [6. ace_l1d_agent.v — Bộ nhớ đệm L1D 4-way 16-set (4 KiB, MOESI 5 trạng thái) (`rtl/cache/ace_l1d_agent.v`)](#6-ace_l1d_agentv-bộ-nhớ-đệm-l1d-4-way-16-set-4-kib-moesi-5-trạng-thái)
- [7. ace_directory_controller.v — Bộ điều khiển Sparse Directory AMBA 4 ACE (821 dòng) (`rtl/ace/ace_directory_controller.v`)](#7-ace_directory_controllerv-bộ-điều-khiển-sparse-directory-amba-4-ace-821-dòng)
- [8. tb_ace_directory_controller.v — Unit Testbench cho N=4 & N=8 (607 dòng) (`tb/ace/tb_ace_directory_controller.v`)](#8-tb_ace_directory_controllerv-unit-testbench-cho-n4-n8-607-dòng)
- [9. tb_ace_moesi_system.v — System Testbench 4 lõi tích hợp (476 dòng) (`tb/coherence/tb_ace_moesi_system.v`)](#9-tb_ace_moesi_systemv-system-testbench-4-lõi-tích-hợp-476-dòng)
- [10. sim/run_ace_dir.do — Script ModelSim chạy Unit TB (N=4 & N=8) (`sim/run_ace_dir.do`)](#10-simrun_ace_dirdo-script-modelsim-chạy-unit-tb-n4-n8)
- [11. sim/run_all.do — Script ModelSim chạy toàn bộ 3 lượt kiểm chứng (`sim/run_all.do`)](#11-simrun_alldo-script-modelsim-chạy-toàn-bộ-3-lượt-kiểm-chứng)
- [12. verify/quartus/ace_moesi_system_top.qsf — Cấu hình project Quartus II (`verify/quartus/ace_moesi_system_top.qsf`)](#12-verifyquartusace_moesi_system_topqsf-cấu-hình-project-quartus-ii)
- [13. verify/quartus/ace_moesi_system_top.sdc — Ràng buộc timing 80 MHz (`verify/quartus/ace_moesi_system_top.sdc`)](#13-verifyquartusace_moesi_system_topsdc-ràng-buộc-timing-80-mhz)

---

## Bảng giải thích ý nghĩa các con số & hằng số thiết kế

Phần này để bạn trả lời nhanh khi thầy hỏi *"tại sao lại chọn số 64, 128, 4, 3, 2'b10, 4'b1111, 256, 80 MHz... mà không phải số khác?"*

### 1. Kích thước Cache Line, Bus dữ liệu và Burst

| Con số / Tín hiệu | Giá trị trong code | Ý nghĩa & lý do chọn |
| :--- | :---: | :--- |
| **Cache line** | **`64 byte`** (`OFFSET_BITS = 6`) | `2^6 = 64B`, kích thước cache line tiêu chuẩn của ARM/x86/RISC-V hiện đại và khớp với `Control.txt`. Nếu lớn hơn (128B) sẽ tăng false sharing và tốn thời gian truyền burst; nếu nhỏ hơn (16B/32B) thì tốn tag/directory entry và giảm spatial locality. |
| **Độ rộng bus ACE** | **`128 bit`** (`16 byte/beat`) | Chốt theo `Control.txt`. Mỗi nhịp clock truyền được `128 / 8 = 16` byte (`4` word 32-bit). Rộng hơn 32-bit (tốn 16 nhịp/line) để giảm độ trễ truyền cache line, nhưng gọn hơn 512-bit (tốn dây routing và MUX rất lớn trên FPGA). |
| **Số beat mỗi giao dịch** | **`4 beat`** (`AxLEN = 8'd3`) | `64B / 16B = 4 beat`. Trong chuẩn AXI4/ACE, `AxLEN = số beat - 1`, nên `4 beat` phải mã hóa là **`3`**. |
| **`AxSIZE`** | **`3'd4`** | Trong chuẩn AXI4/ACE, kích thước 1 beat = `2^AxSIZE` byte. Vì `2^4 = 16 byte = 128 bit`, nên **`AxSIZE = 4`**. |
| **`AxBURST`** | **`2'b01`** (`INCR`) | `2'b00 = FIXED`, **`2'b01 = INCR`**, `2'b10 = WRAP`. Dùng `INCR` để 4 beat liên tiếp quét tăng dần qua đúng `0x00, 0x10, 0x20, 0x30` trong 1 line 64B đã căn lề (`addr[5:0] == 0`). |
| **`WSTRB`** | **`16 bit`** (`STRB_WIDTH = 16`) | `128 bit / 8 bit = 16 byte`, nên mỗi beat cần 16 bit strobe cho phép ghi riêng từng byte (ví dụ `16'h000F` trong Unit TB chỉ ghi 4 byte thấp của beat 0). |
| **Tách bit địa chỉ 32-bit ở L1D** | `[31:10] \| [9:6] \| [5:4] \| [3:2] \| [1:0]` | `22` bit **Tag** (`TAG_W`), `4` bit **Set** (`16` set), `2` bit **Beat** (`0..3` trong 64B), `2` bit **Lane** (chọn 1 trong 4 word 32-bit trong 1 beat 128-bit), `2` bit **Byte offset** (CPU truy cập theo word 4B nên bỏ qua). |

### 2. Thuộc tính chuẩn AMBA 4 ACE

| Tín hiệu | Giá trị | Ý nghĩa theo đặc tả ARM AMBA 4 ACE |
| :--- | :---: | :--- |
| **`AxDOMAIN`** | **`2'b10`** | `00` Non-shareable, `01` Inner Shareable, **`10` Outer Shareable**, `11` System. `Control.txt` chốt profile Outer Shareable (TB dùng `2'b01` để test lỗi `SLVERR`). |
| **`AxCACHE`** | **`4'b1111`** | Bit `[3]=1` Write-Allocate, `[2]=1` Read-Allocate, `[1]=1` Modifiable, `[0]=1` Bufferable => bộ nhớ Write-Back, Read/Write-Allocate, Cacheable. |
| **`AxLOCK` / `AxPROT` / `AxID`** | **`0` / `3'b000` / `ID_W=1, ID=0`** | Không dùng exclusive monitor AXI (`LOCK=0`), quyền truy cập mặc định (`PROT=0`), và vì hệ thống chỉ cho phép **1 giao dịch toàn cục đang bay** nên không cần ID phân biệt (`ID=0`). |
| **`ARSNOOP`** | `4'b0001` / `4'b0111` / `4'b1011` | `0001` = **`ReadShared`**, `0111` = **`ReadUnique`**, `1011` = **`CleanUnique`**. TB cố tình bắn `4'b1100` (`MakeUnique`) để chứng minh mạch bật `protocol_fault_o` và trả `SLVERR`. |
| **`AWSNOOP`** | `3'b011` / `3'b100` | `011` = **`WriteBack`** (ghi trả dòng dirty `M`/`O`, kèm 4 beat `W`), `100` = **`Evict`** (thông báo đẩy dòng sạch `S`/`E`, không có kênh `W`). |
| **`ACSNOOP`** | `4'b0001` / `0111` / `1001` / `1101` | `0001` = **`ReadShared`**, `0111` = **`ReadUnique`**, `1001` = **`CleanInvalid`**, `1101` = **`MakeInvalid`**. |
| **`RRESP[3:0]`** | `{IsShared, PassDirty, Resp[1:0]}` | Bit 3 `IsShared` (`1` -> L1D vào `S`, `0` -> vào `E`/`M`), Bit 2 `PassDirty` (`1` -> chuyển trách nhiệm ghi trả về lõi mới), Bit `[1:0]` = `2'b00` (`OKAY`) hoặc `2'b10` (`SLVERR`). |
| **`CRRESP[4:0]`** | `{WasUnique, IsShared, PassDirty, Error, DataTransfer}` | Ví dụ `5'b11001` (`M->O`): từng Unique (`1`), vẫn Shared (`1`), không chuyển dirty (`0`), không lỗi (`0`), có gửi `CD` (`1`). `5'b11000` (`E->S`): sạch nên `DataTransfer=0`. `5'b01001` (`O->O`). `5'b10101` (`M->I` trên `ReadUnique`/`CleanInvalid`, `PassDirty=1, DT=1`). `5'b00101` (`O->I`). |

### 3. Hình học Sparse Directory, L1D và Backing Memory

| Thành phần | Công thức / Con số | Lý do chọn |
| :--- | :---: | :--- |
| **L1D mỗi lõi** | `4 way × 16 set × 64B = 4 KiB` (`64` line) | Vừa đủ kiểm chứng 4-way set-associative và xung đột set (`stride = 16 × 64B = 0x400`) mà chỉ tốn ít M9K trên Cyclone IV. |
| **Dữ liệu L1D** | `4 bank × 256 hàng × 32 bit` | Mỗi way có `16 set × 4 beat = 64` hàng, `4` way = `256` hàng (`8` bit địa chỉ `{way, set, beat}`). Mỗi beat `128 bit` chia thành `4` bank `32 bit` để hỗ trợ CPU đọc/ghi `1 word` và suy diễn M9K. |
| **Sparse Directory** | `ENTRIES = 64 * NUM_CORES`, `4 way` | 4 lõi: `256` mục (`64` set, `INDEX_BITS=6`, `TAG_W=20`, `OWNER_W=2`, `META_W=27` bit). 8 lõi: `512` mục (`128` set, `INDEX_BITS=7`, `TAG_W=19`, `OWNER_W=3`, `META_W=31` bit). Khớp tổng dung lượng L1D toàn hệ (`NUM_CORES × 64` line) nhưng vẫn là *sparse* (không phủ toàn bộ RAM 32 KiB = 512 line). |
| **Tree-PLRU 3-bit** | `3 bit / set` | Với `4 way` chỉ cần `4 - 1 = 3` bit (`b0` gốc, `b1` chọn nhánh `{0,1}`, `b2` chọn nhánh `{2,3}`), gọn hơn ma trận LRU đầy đủ (`6 bit/set`) hoặc 4 bộ đếm 2-bit (`8 bit/set`). Cho 64 set chỉ mất `192` FF. |
| **Backing Memory** | `512 line × 64B = 32 KiB` (`LINE_BITS=9`) | `2^9 = 512` line = `2048` beat × `128 bit`, tách `16` bank byte để hỗ trợ `wstrb[15:0]` và suy diễn M9K. Địa chỉ lớn nhất TB dùng là `0x4040` (~16.1 KiB) nên nằm gọn trong 32 KiB. |
| **Bước nhảy xung đột** | L1D: `0x400`; Dir `N=4`: `0x1000`; Dir `N=8`: `0x2000` | Bước nhảy bằng `SETS × 64B`: L1D (`16×64 = 1024 = 0x400`), Dir `N=4` (`64×64 = 4096 = 0x1000`), Dir `N=8` (`128×64 = 8192 = 0x2000`). Vì vậy 5 địa chỉ cách nhau đúng stride luôn rơi vào cùng 1 set! |

### 4. Tần số, Timing và Dữ liệu Mẫu trong BIST / Testbench

| Con số | Giá trị | Cách tính / Ý nghĩa |
| :--- | :---: | :--- |
| **Ràng buộc clock `.sdc`** | **`12.500 ns`** (`#6.25` nửa chu kỳ trong TB) | `1 / 12.5 ns = 80.0 MHz` (đúng mục tiêu Đồ án 2). Sau khi place & route trên `EP4CE115F29C7`, Slow 85°C đạt **`83.31 MHz`** (setup slack `+0.497 ns`, hold `+0.357 ns`, `TNS = 0`). |
| **Clock Unit TB** | `#5` nửa chu kỳ | `1 / 10 ns = 100 MHz` (kiểm thử hành vi chức năng độc lập). |
| **Heartbeat LED** | `hb_cnt[24]` (`25 bit`) | Ở `80 MHz`, bit 24 lật mỗi `2^24 / 80e6 ≈ 0.21 s` -> chu kỳ sáng/tắt `≈ 0.42 s` (`~2.38 Hz`). |
| **Mẫu khởi tạo memory** | `k[7:0] ^ {b[3:0], b[3:0]}` | Với `0x0100`: `line = 0x100/64 = 4`, `beat = 0` -> `k = 4×4 = 16 = 0x10`. Word 0 (`b=0..3`): `0x10^00=10`, `0x10^11=01`, `0x10^22=32`, `0x10^33=23` -> **`0x23320110`**. Word 1 (`0x0104`, `b=4..7`): `54, 45, 76, 67` -> **`0x67764554`**. |
| **Unit TB `0x0040` ra `4` và `7`** | `ln[31:0] == 4`, `ln[415:384] == 7` | `main_mem[i]` lưu chính chỉ số beat `i` ở 32 bit thấp. Địa chỉ `0x0040` là beat `0x40 / 16 = 4` (beat 0 = `4`, beat 3 = `7`). Bit `384 = 3 × 128` là đầu beat thứ 3 trong line 512-bit. |
| **Lưu ý mã hóa MOESI khác nhau** | RTL vs Unit TB | Trong `ace_l1d_agent.v`: `0=I, 1=S, 2=E, 3=O, 4=M`. Trong `tb_ace_directory_controller.v`: `0=I, 1=E, 2=M, 3=S, 4=O`. Hai file không dùng chung mã hóa trạng thái nội bộ nên không lỗi, chỉ cần chú ý khi đọc code trình bày. |
| **Chú ý 15 trạng thái FSM** | `S_IDLE(0) .. S_DIR_CMP(14)` | Comment dòng 132 trong `ace_directory_controller.v` ghi `13 states`, thực tế sau khi thêm `S_DIR_CMP (14)` thì có **15 trạng thái**. |
| **Chú ý `512` vs `1024` block** | `main_mem[0:4095]` | Comment dòng 132 trong `tb_ace_directory_controller.v` ghi `512 blocks`, thực tế `m_blk = addr[15:6]` (10 bit -> `1024` block × `4` beat = `4096` ô = `64 KiB`). |

---

## 1. request_arbiter.v — Bộ phân xử Round-Robin (Masked Prefix)

**Đường dẫn:** `rtl/interconnect/request_arbiter.v` (30 dòng)

**Tóm tắt:** Module 30 dòng chọn đúng 1 lõi trong `NUM_CORES` lõi đang đồng thời xin bus (`req`). Dùng kỹ thuật **Masked Prefix Round-Robin** (`x & (~x + 1)`) để tách bit `1` thấp nhất theo vòng tròn, vừa công bằng (không starvation) vừa gọn LUT/carry-chain.

### Thầy hay hỏi gì ở file này?

- **Tại sao không dùng priority cố định?** Vì lõi 0 sẽ luôn thắng khi tải cao, lõi 3 có thể bị đói (starvation). `mask_q` nhớ các lõi có chỉ số cao hơn lõi vừa thắng để ưu tiên ở lượt sau.
- **Công thức `x & (~x + 1)` làm gì?** Đây là phép bù 2 (`x & -x`), giữ lại duy nhất bit `1` thấp nhất (LSB). Ví dụ `0110 & (1001 + 1) = 0110 & 1010 = 0010`.
- **`next_mask = ~(grant | (grant - 1))` hoạt động thế nào?** Nếu `grant = 0010` (lõi 1 thắng), `grant - 1 = 0001`, OR thành `0011`, đảo bit thành `1100` (chỉ ưu tiên lõi 2, 3). Khi nhóm `{2,3}` không còn ai xin (`|req_masked == 0`), nó tự quay vòng dùng `grant_unmasked`.
- **`PTR_W` có dùng không?** Không dùng trong thân module, chỉ giữ ở danh sách tham số để tương thích giao diện khi instantiate.

### Giải thích từng dòng

| Dòng | Code | Giải thích |
| :---: | :--- | :--- |
| 1 | <code>module request_arbiter #(</code> | Khai báo module `request_arbiter` có tham số hóa (`#(...)`). |
| 2 | <code>    parameter NUM_CORES = 4,</code> | Số lõi mặc định là `4` (hệ thống 4 lõi; Unit TB có thể ghi đè thành `8`, thiết kế hỗ trợ mở rộng lên 16). |
| 3 | <code>    parameter PTR_W     = ((NUM_CORES &gt; 1 ? 1 : 0) + (NUM_CORES &gt; 2 ? 1 : 0) + (NUM_CORES &gt; 4 ? 1 : 0) + (NUM_CORES &gt; 8 ? 1 : 0) + (NUM_CORES &gt; 16 ? 1 : 0))</code> | Tự tính `PTR_W = ceil(log2(NUM_CORES))` nội tuyến (với 4->2 bit, 8->3 bit, 16->4 bit) thay vì `$clog2` để chạy được trên Verilog-2001 cũ; thực tế tham số này chưa dùng trong thân module. |
| 4 | <code>)(</code> | Đóng danh sách tham số, mở danh sách cổng. |
| 5 | <code>    input  wire                 clk,</code> | Xung clock hệ thống. |
| 6 | <code>    input  wire                 rst_n,</code> | Reset bất đồng bộ tích cực thấp (`rst_n = 0` thì đưa mạch về trạng thái đầu). |
| 7 | <code>    input  wire                 ack,</code> | Tín hiệu xác nhận đã nhận kết quả phân xử (chỉ xoay mặt nạ ưu tiên khi `ack = 1` và có người xin). |
| 8 | <code>    input  wire [NUM_CORES-1:0] req,</code> | Vector request từ các lõi (`NUM_CORES-1:0`, mỗi bit là 1 lõi). |
| 9 | <code>    output wire [NUM_CORES-1:0] grant,</code> | Ngõ ra one-hot `grant` (`NUM_CORES-1:0`, tối đa 1 bit bằng `1`). |
| 10 | <code>    output wire                 grant_valid</code> | Báo hiệu có ít nhất 1 lõi đang gửi request. |
| 11 | <code>);</code> | Đóng danh sách cổng. |
| 13 | <code>    reg  [NUM_CORES-1:0] mask_q;</code> | Thanh ghi mặt nạ `mask_q`: bit `1` đánh dấu các lõi còn lượt ưu tiên trong vòng hiện tại. |
| 14 | <code>    wire [NUM_CORES-1:0] one_vec        = {{(NUM_CORES-1){1'b0}}, 1'b1};</code> | Hằng số vector giá trị `1` độ rộng `NUM_CORES` bit (dùng `{{(NUM_CORES-1){1'b0}}, 1'b1}` tức `4'b0001` khi 4 lõi, để tránh cảnh báo khác độ rộng bit khi cộng/trừ). |
| 15 | <code>    wire [NUM_CORES-1:0] req_masked     = req &amp; mask_q;</code> | Lọc các request nằm trong vùng ưu tiên hiện tại (`req AND mask_q`). |
| 16 | <code>    wire [NUM_CORES-1:0] grant_masked   = req_masked &amp; (~req_masked + one_vec);</code> | Tách bit `1` thấp nhất trong `req_masked` bằng mẹo bù 2 (`x & (~x + 1)`). |
| 17 | <code>    wire [NUM_CORES-1:0] grant_unmasked = req &amp; (~req + one_vec);</code> | Dự phòng: tách bit `1` thấp nhất trong toàn bộ `req` (khi vòng ưu tiên hiện tại hết request). |
| 18 | <code>    wire [NUM_CORES-1:0] next_mask      = ~(grant &#124; (grant - one_vec));</code> | Tính mặt nạ mới: `grant - 1` biến mọi bit dưới `grant` thành `1`, OR với `grant` rồi đảo bit `~` để xóa chính `grant` và mọi bit thấp hơn, chỉ chừa các lõi chỉ số cao hơn. |
| 20 | <code>    assign grant_valid = &#124;req;</code> | Toán tử rút gọn OR (`\|req`): bằng `1` nếu có ít nhất 1 lõi xin bus. |
| 21 | <code>    assign grant       = (&#124;req_masked) ? grant_masked : grant_unmasked;</code> | Nếu còn request trong vùng mask (`\|req_masked == 1`) thì lấy `grant_masked`, hết thì quay vòng lấy `grant_unmasked`. |
| 23 | <code>    always @(posedge clk or negedge rst_n) begin</code> | Khối tuần tự nhạy cạnh lên `clk` hoặc cạnh xuống `rst_n`. |
| 24 | <code>        if (!rst_n)</code> | Khi reset tích cực thấp: |
| 25 | <code>            mask_q &lt;= {NUM_CORES{1'b1}};</code> | Mở toàn bộ `mask_q` thành toàn bit `1` (`4'b1111` khi 4 lõi) để lượt đầu tiên ưu tiên từ lõi 0. |
| 26 | <code>        else if (ack &amp;&amp; grant_valid)</code> | Chỉ khi controller thật sự chốt giao dịch (`ack == 1`) và có lõi xin (`grant_valid == 1`): |
| 27 | <code>            mask_q &lt;= next_mask;</code> | Nạp `next_mask` để xoay ưu tiên sang các lõi kế tiếp. |
| 28 | <code>    end</code> | Kết thúc khối `always`. |
| 30 | <code>endmodule</code> | Kết thúc module `request_arbiter`. |

---

## 2. directory_table.v — Bảng Sparse Directory 4-way (Tree-PLRU + RAM đồng bộ)

**Đường dẫn:** `rtl/directory/directory_table.v` (171 dòng)

**Tóm tắt:** Bảng tra cứu thưa **4-way set-associative**, `ENTRIES = 64 * NUM_CORES` (256 mục / 64 set ở 4 lõi; 512 mục / 128 set ở 8 lõi). Sở dĩ chọn `64 * NUM_CORES` vì mỗi L1D có 16 dòng × 4 way = 64 dòng (tương đương 4 KiB/lõi), nên directory chứa đủ bản ghi cho mọi dòng hợp lệ trên cả hệ thống (bao hàm hai chiều). Tách `valid`/`plru` (có reset 1 chu kỳ) ra khỏi `meta_w0..3` (không reset) để Quartus suy diễn Block RAM M9K (`ALTSYNCRAM`).

### Thầy hay hỏi gì ở file này?

- **Tại sao `ENTRIES = 64 * NUM_CORES`?** Mỗi L1D (`ace_l1d_agent.v`) có 4 way × 16 set = 64 cache line (64 × 64B = 4 KiB). Với 4 lõi, tổng số line L1D tối đa là 4 × 64 = 256 line. Directory sparse có 256 mục (4 way × 64 set) để đảm bảo dung lượng quản lý tương xứng, nhưng vẫn là sparse (không cần 1 mục cho mọi dòng RAM chính 32 KiB = 512 line, và khi 4 lõi dồn >4 tag vào cùng set vẫn kích hoạt back-invalidation!).
- **Tại sao tách `valid_w0..w3` và `plru_b0..b2` khỏi `meta_w0..w3`?** Vì `valid` và `plru` cần reset về 0 trong 1 nhịp (dùng FF). Còn `meta_w0..w3` (27 bit/mục ở 4 lõi) không có reset nên Quartus suy diễn thẳng thành M9K BRAM.
- **Tại sao `lookup_en` -> `cmp_en` tốn 2 nhịp?** Nhịp 1 đọc đồng bộ RAM vào `q_meta0..3`. Nhịp 2 so sánh tag 4 way + tính victim Tree-PLRU rồi đăng ký ra `hit/sel_*`. Đường tổ hợp ngắn giúp đạt 83.31 MHz.
- **Tree-PLRU 3-bit dùng thế nào?** Với 4 way cần `4 - 1 = 3` bit (`b0` gốc, `b1` trái `{0,1}`, `b2` phải `{2,3}`). Tiết kiệm hơn ma trận LRU đầy đủ (`4×3/2 = 6` bit hoặc 4 bộ đếm 2-bit = `8` bit/set).

### Giải thích từng dòng

| Dòng | Code | Giải thích |
| :---: | :--- | :--- |
| 1 | <code>`timescale 1ns/1ps</code> | Đơn vị thời gian mô phỏng: `1ns` là bước thời gian, `1ps` là độ chính xác. |
| 3 | <code>// 4-way set-associative sparse directory (Control.txt: 64*NUM_CORES entries,</code> | Ghi chú kiến trúc: sparse directory 4-way (`64*NUM_CORES` mục theo `Control.txt`), |
| 4 | <code>// 64B cache lines, explicit valid/tag/sharers/owner_valid/owner/PLRU).</code> | line 64B, lưu tường minh `valid/tag/sharers/owner_valid/owner/PLRU`. |
| 5 | <code>// Sync lookup on lookup_en hides BRAM/LUTRAM read latency in IDLE-&gt;LOOKUP.</code> | Đọc đồng bộ khi `lookup_en=1` giấu độ trễ BRAM vào nhịp chuyển `S_IDLE -> S_DIR_CMP -> S_LOOKUP`. |
| 6 | <code>module directory_table #(</code> | Khai báo module `directory_table` có tham số hóa. |
| 7 | <code>    parameter NUM_CORES   = 4,</code> | Số lõi hệ thống (mặc định `4`). |
| 8 | <code>    parameter ADDR_WIDTH  = 32,</code> | Độ rộng địa chỉ vật lý (`32` bit, không gian địa chỉ 4 GiB). |
| 9 | <code>    parameter OFFSET_BITS = 6,</code> | `OFFSET_BITS = 6` vì cache line rộng `64 byte` (`2^6 = 64`). |
| 10 | <code>    parameter WAYS        = 4,</code> | `WAYS = 4` (tổ hợp 4 đường để giảm conflict miss so với direct-mapped mà vẫn dễ so sánh song song). |
| 11 | <code>    parameter ENTRIES     = 64 * NUM_CORES,</code> | `ENTRIES = 64 * NUM_CORES` (4 lõi = `256` mục; 8 lõi = `512` mục) khớp tổng số line của `NUM_CORES` L1D 4 KiB (mỗi L1D 64 line). |
| 12 | <code>    parameter SETS        = ENTRIES / WAYS,</code> | `SETS = ENTRIES / WAYS` (4 lõi: `256/4 = 64` set; 8 lõi: `512/4 = 128` set). |
| 13 | <code>    parameter INDEX_BITS  = ((SETS &gt; 1   ? 1 : 0) + (SETS &gt; 2   ? 1 : 0) + (SETS &gt; 4   ? 1 : 0) +</code> | Tính `INDEX_BITS = ceil(log2(SETS))` nội tuyến bằng tổng các bit điều kiện: |
| 14 | <code>                             (SETS &gt; 8   ? 1 : 0) + (SETS &gt; 16  ? 1 : 0) + (SETS &gt; 32  ? 1 : 0) +</code> | Với `SETS = 64` thì 6 điều kiện đầu đúng (`>1, >2, >4, >8, >16, >32`) nên `INDEX_BITS = 6`; với `128` thì bằng `7`. |
| 15 | <code>                             (SETS &gt; 64  ? 1 : 0) + (SETS &gt; 128 ? 1 : 0) + (SETS &gt; 256 ? 1 : 0)),</code> | Mở rộng sẵn tới `SETS = 512` (`INDEX_BITS = 9`). |
| 16 | <code>    parameter TAG_W       = ADDR_WIDTH - OFFSET_BITS - INDEX_BITS,</code> | `TAG_W = 32 - 6 - INDEX_BITS` (4 lõi: `32 - 6 - 6 = 20` bit; 8 lõi: `19` bit). |
| 17 | <code>    parameter OWNER_W     = ((NUM_CORES &gt; 1 ? 1 : 0) + (NUM_CORES &gt; 2 ? 1 : 0) +</code> | Tính `OWNER_W = ceil(log2(NUM_CORES))` nội tuyến để đánh mã ID Owner: |
| 18 | <code>                             (NUM_CORES &gt; 4 ? 1 : 0) + (NUM_CORES &gt; 8 ? 1 : 0) +</code> | 4 lõi -> `OWNER_W = 2` bit (`0..3`); 8 lõi -> `3` bit (`0..7`). |
| 19 | <code>                             (NUM_CORES &gt; 16 ? 1 : 0))</code> | Hỗ trợ tối đa tới `NUM_CORES = 32` (`5` bit). |
| 20 | <code>)(</code> | Đóng danh sách tham số, mở danh sách cổng. |
| 21 | <code>    input  wire                  clk,</code> | Xung clock hệ thống. |
| 22 | <code>    input  wire                  rst_n,</code> | Reset bất đồng bộ tích cực thấp. |
| 24 | <code>    // Synchronous read launched one cycle before S_LOOKUP</code> | Nhóm tín hiệu đọc đồng bộ (bắn 1 chu kỳ trước `S_DIR_CMP`). |
| 25 | <code>    input  wire                  lookup_en,</code> | Kích hoạt đọc đồng bộ 4 mảng RAM metadata và bảng `valid/plru`. |
| 26 | <code>    input  wire [TAG_W-1:0]      lookup_tag,</code> | Tag `TAG_W` bit của địa chỉ cần tra cứu. |
| 27 | <code>    input  wire [INDEX_BITS-1:0] lookup_set,</code> | Chỉ số set (`INDEX_BITS` bit) cần đọc đồng thời cả 4 way. |
| 29 | <code>    // Resolved hit / victim outputs (valid during S_LOOKUP)</code> | Nhóm ngõ ra đã chốt thanh ghi (ổn định khi controller ở `S_LOOKUP`). |
| 30 | <code>    output reg                   hit,</code> | `hit = 1` nếu có 1 trong 4 way hợp lệ khớp `lookup_tag`. |
| 31 | <code>    output reg  [1:0]            sel_way,</code> | Chỉ số way 2-bit (`0..3`): way hit nếu `hit=1`, ngược lại là way trống hoặc way nạn nhân Tree-PLRU. |
| 32 | <code>    output reg                   sel_valid,</code> | Bit `valid` cũ của `sel_way` (để controller biết way nạn nhân có đang chứa dòng của lõi khác cần recall không). |
| 33 | <code>    output reg  [TAG_W-1:0]      sel_tag,</code> | Tag cũ của `sel_way` (dùng ghép thành địa chỉ recall khi thay thế). |
| 34 | <code>    output reg  [NUM_CORES-1:0]  sel_sharers,</code> | Bitmap `NUM_CORES` bit các lõi đang giữ bản sao dòng nhớ. |
| 35 | <code>    output reg                   sel_owner_valid,</code> | `1` nếu dòng đang có Owner (trạng thái `E`, `O`, hoặc `M` tại L1D). |
| 36 | <code>    output reg  [OWNER_W-1:0]    sel_owner_id,</code> | ID nhị phân của lõi đang giữ quyền Owner. |
| 38 | <code>    // Synchronous update (write-through to targeted way + Tree-PLRU)</code> | Nhóm tín hiệu ghi cập nhật đồng bộ (cập nhật 1 way + bit Tree-PLRU). |
| 39 | <code>    input  wire                  upd_en,</code> | Cờ cho phép ghi vào directory ở cạnh lên `clk`. |
| 40 | <code>    input  wire [1:0]            upd_way,</code> | Chỉ số way (`0..3`) cần ghi. |
| 41 | <code>    input  wire [INDEX_BITS-1:0] upd_set,</code> | Chỉ số set cần ghi. |
| 42 | <code>    input  wire                  upd_valid,</code> | Giá trị `valid` mới (`0` để giải phóng mục khi lõi cuối cùng `Evict`/`WriteBack`). |
| 43 | <code>    input  wire [TAG_W-1:0]      upd_tag,</code> | Tag mới. |
| 44 | <code>    input  wire [NUM_CORES-1:0]  upd_sharers,</code> | Bitmap `sharers` mới. |
| 45 | <code>    input  wire                  upd_owner_valid,</code> | Bit `owner_valid` mới. |
| 46 | <code>    input  wire [OWNER_W-1:0]    upd_owner_id</code> | ID `owner_id` mới. |
| 47 | <code>);</code> | Đóng danh sách cổng. |
| 49 | <code>    localparam META_W = TAG_W + NUM_CORES + 1 + OWNER_W;</code> | Độ rộng 1 mục metadata: `TAG_W + NUM_CORES + 1 + OWNER_W` (4 lõi: `20 + 4 + 1 + 2 = 27` bit; 8 lõi: `19 + 8 + 1 + 3 = 31` bit). |
| 51 | <code>    // Packed valid &amp; 3-bit Tree-PLRU reset cleanly in 1 cycle; payload omits reset for RAM inference</code> | Ghi chú tối ưu FPGA: tách `valid`/`PLRU` (có reset 1 chu kỳ) và `meta` (không reset -> suy diễn RAM). |
| 52 | <code>    reg [SETS-1:0]   valid_w0, valid_w1, valid_w2, valid_w3;</code> | 4 vector packed `valid_w0..w3`, mỗi vector `SETS` bit (`64` FF/way ở 4 lõi = `256` FF). |
| 53 | <code>    reg [SETS-1:0]   plru_b0, plru_b1, plru_b2;</code> | 3 vector packed `plru_b0..b2` (mỗi set 3 bit Tree-PLRU -> `64*3 = 192` FF ở 4 lõi). |
| 54 | <code>    reg [META_W-1:0] meta_w0 [0:SETS-1];</code> | Mảng RAM metadata way 0 (`SETS` dòng × `META_W` bit). |
| 55 | <code>    reg [META_W-1:0] meta_w1 [0:SETS-1];</code> | Mảng RAM metadata way 1. |
| 56 | <code>    reg [META_W-1:0] meta_w2 [0:SETS-1];</code> | Mảng RAM metadata way 2. |
| 57 | <code>    reg [META_W-1:0] meta_w3 [0:SETS-1];</code> | Mảng RAM metadata way 3. |
| 59 | <code>    reg [3:0]        q_valid;</code> | Thanh ghi tầng 1 giữ 4 bit `valid` của set vừa đọc. |
| 60 | <code>    reg [2:0]        q_plru;</code> | Thanh ghi tầng 1 giữ 3 bit Tree-PLRU của set vừa đọc. |
| 61 | <code>    reg [TAG_W-1:0]  q_tag;</code> | Thanh ghi tầng 1 giữ `lookup_tag` để sang tầng 2 so sánh đồng bộ với `q_meta0..3`. |
| 62 | <code>    reg [META_W-1:0] q_meta0, q_meta1, q_meta2, q_meta3;</code> | Thanh ghi tầng 1 hứng dữ liệu đọc đồng bộ từ 4 mảng RAM `meta_w0..w3`. |
| 63 | <code>    reg              cmp_en;</code> | Cờ báo pipeline tầng 1 vừa hoàn tất (`cmp_en` trễ 1 nhịp sau `lookup_en`). |
| 65 | <code>    wire [META_W-1:0] upd_meta = {upd_owner_id, upd_owner_valid, upd_sharers, upd_tag};</code> | Đóng gói dữ liệu ghi (MSB->LSB): `{upd_owner_id, upd_owner_valid, upd_sharers, upd_tag}`. |
| 66 | <code>    wire       hit_w0      = q_valid[0] &amp;&amp; (q_meta0[TAG_W-1:0] == q_tag);</code> | So sánh tag way 0 (`q_meta0[TAG_W-1:0]`), yêu cầu `q_valid[0] == 1`. |
| 67 | <code>    wire       hit_w1      = q_valid[1] &amp;&amp; (q_meta1[TAG_W-1:0] == q_tag);</code> | So sánh tag way 1. |
| 68 | <code>    wire       hit_w2      = q_valid[2] &amp;&amp; (q_meta2[TAG_W-1:0] == q_tag);</code> | So sánh tag way 2. |
| 69 | <code>    wire       hit_w3      = q_valid[3] &amp;&amp; (q_meta3[TAG_W-1:0] == q_tag);</code> | So sánh tag way 3. |
| 70 | <code>    wire [1:0] plru_victim = q_plru[0] ? (q_plru[2] ? 2'd3 : 2'd2) : (q_plru[1] ? 2'd1 : 2'd0);</code> | Giải mã Tree-PLRU: `q_plru[0]=0` chọn nhánh trái (`q_plru[1]` chọn way 0/1); `q_plru[0]=1` chọn nhánh phải (`q_plru[2]` chọn way 2/3). |
| 72 | <code>    reg              hit_c, sel_valid_c;</code> | Biến tổ hợp `hit_c` và `sel_valid_c`. |
| 73 | <code>    reg [1:0]        sel_way_c;</code> | Biến tổ hợp `sel_way_c` (0..3). |
| 74 | <code>    reg [META_W-1:0] sel_meta_comb;</code> | Biến tổ hợp `sel_meta_comb`. |
| 76 | <code>    always @* begin</code> | Khối tổ hợp tầng 2: quyết định HIT/MISS, chọn way và mux metadata. |
| 77 | <code>        hit_c = hit_w0 &#124; hit_w1 &#124; hit_w2 &#124; hit_w3;</code> | `hit_c = 1` nếu bất kỳ way nào trong 4 way hit. |
| 78 | <code>        if (hit_c) begin</code> | Nếu HIT: |
| 79 | <code>            if      (hit_w0) sel_way_c = 2'd0;</code> | Ưu tiên way 0 nếu `hit_w0=1`. |
| 80 | <code>            else if (hit_w1) sel_way_c = 2'd1;</code> | Ngược lại way 1 nếu `hit_w1=1`. |
| 81 | <code>            else if (hit_w2) sel_way_c = 2'd2;</code> | Ngược lại way 2 nếu `hit_w2=1`. |
| 82 | <code>            else             sel_way_c = 2'd3;</code> | Còn lại là way 3. |
| 83 | <code>        end else begin</code> | Nếu MISS (cần cấp phát chỗ mới): |
| 84 | <code>            if      (!q_valid[0]) sel_way_c = 2'd0;</code> | Ưu tiên way 0 nếu đang trống (`valid=0`). |
| 85 | <code>            else if (!q_valid[1]) sel_way_c = 2'd1;</code> | Ưu tiên way 1 nếu trống. |
| 86 | <code>            else if (!q_valid[2]) sel_way_c = 2'd2;</code> | Ưu tiên way 2 nếu trống. |
| 87 | <code>            else if (!q_valid[3]) sel_way_c = 2'd3;</code> | Ưu tiên way 3 nếu trống. |
| 88 | <code>            else                  sel_way_c = plru_victim;</code> | Cả 4 way đều đang bận -> thay thế way `plru_victim` theo cây Tree-PLRU. |
| 89 | <code>        end</code> | Kết thúc nhánh HIT/MISS. |
| 91 | <code>        case (sel_way_c)</code> | Mux lấy `valid` và `meta` đúng theo `sel_way_c`: |
| 92 | <code>            2'd0: begin sel_valid_c = q_valid[0]; sel_meta_comb = q_meta0; end</code> | Lấy `q_valid[0]` và `q_meta0`. |
| 93 | <code>            2'd1: begin sel_valid_c = q_valid[1]; sel_meta_comb = q_meta1; end</code> | Lấy `q_valid[1]` và `q_meta1`. |
| 94 | <code>            2'd2: begin sel_valid_c = q_valid[2]; sel_meta_comb = q_meta2; end</code> | Lấy `q_valid[2]` và `q_meta2`. |
| 95 | <code>            2'd3: begin sel_valid_c = q_valid[3]; sel_meta_comb = q_meta3; end</code> | Lấy `q_valid[3]` và `q_meta3`. |
| 96 | <code>        endcase</code> | Kết thúc `case (sel_way_c)`. |
| 97 | <code>    end</code> | Kết thúc `always @*`. |
| 99 | <code>    always @(posedge clk or negedge rst_n) begin</code> | Khối tuần tự có reset cho `valid`, `PLRU`, cờ pipeline và các ngõ ra đã chốt. |
| 100 | <code>        if (!rst_n) begin</code> | Khi reset tích cực thấp: |
| 101 | <code>            valid_w0        &lt;= {SETS{1'b0}};</code> | Xóa toàn bộ bit valid way 0 về `0`. |
| 102 | <code>            valid_w1        &lt;= {SETS{1'b0}};</code> | Xóa toàn bộ bit valid way 1 về `0`. |
| 103 | <code>            valid_w2        &lt;= {SETS{1'b0}};</code> | Xóa toàn bộ bit valid way 2 về `0`. |
| 104 | <code>            valid_w3        &lt;= {SETS{1'b0}};</code> | Xóa toàn bộ bit valid way 3 về `0`. |
| 105 | <code>            plru_b0         &lt;= {SETS{1'b0}};</code> | Reset bit PLRU gốc `b0` về `0`. |
| 106 | <code>            plru_b1         &lt;= {SETS{1'b0}};</code> | Reset bit PLRU nhánh trái `b1` về `0`. |
| 107 | <code>            plru_b2         &lt;= {SETS{1'b0}};</code> | Reset bit PLRU nhánh phải `b2` về `0`. |
| 108 | <code>            q_valid         &lt;= 4'b0000;</code> | Reset `q_valid` về `4'b0000`. |
| 109 | <code>            q_plru          &lt;= 3'b000;</code> | Reset `q_plru` về `3'b000`. |
| 110 | <code>            q_tag           &lt;= {TAG_W{1'b0}};</code> | Reset `q_tag` về `0`. |
| 111 | <code>            cmp_en          &lt;= 1'b0;</code> | Reset `cmp_en` về `0`. |
| 112 | <code>            hit             &lt;= 1'b0;</code> | Reset ngõ ra `hit` về `0`. |
| 113 | <code>            sel_way         &lt;= 2'd0;</code> | Reset ngõ ra `sel_way` về `0`. |
| 114 | <code>            sel_valid       &lt;= 1'b0;</code> | Reset ngõ ra `sel_valid` về `0`. |
| 115 | <code>            sel_tag         &lt;= {TAG_W{1'b0}};</code> | Reset ngõ ra `sel_tag` về `0`. |
| 116 | <code>            sel_sharers     &lt;= {NUM_CORES{1'b0}};</code> | Reset ngõ ra `sel_sharers` về `0`. |
| 117 | <code>            sel_owner_valid &lt;= 1'b0;</code> | Reset ngõ ra `sel_owner_valid` về `0`. |
| 118 | <code>            sel_owner_id    &lt;= {OWNER_W{1'b0}};</code> | Reset ngõ ra `sel_owner_id` về `0`. |
| 119 | <code>        end else begin</code> | Khi hoạt động bình thường: |
| 120 | <code>            cmp_en &lt;= lookup_en;</code> | Chuyển tiếp `lookup_en` sang `cmp_en` (để nhịp sau chốt kết quả so sánh). |
| 121 | <code>            if (lookup_en) begin</code> | Nếu tầng 1 đang đọc (`lookup_en=1`): |
| 122 | <code>                q_valid &lt;= {valid_w3[lookup_set], valid_w2[lookup_set], valid_w1[lookup_set], valid_w0[lookup_set]};</code> | Gom 4 bit valid tại `lookup_set` vào `q_valid`. |
| 123 | <code>                q_plru  &lt;= {plru_b2[lookup_set], plru_b1[lookup_set], plru_b0[lookup_set]};</code> | Gom 3 bit Tree-PLRU tại `lookup_set` vào `q_plru`. |
| 124 | <code>                q_tag   &lt;= lookup_tag;</code> | Chốt `lookup_tag` vào `q_tag`. |
| 125 | <code>            end</code> | Kết thúc `if (lookup_en)`. |
| 126 | <code>            if (cmp_en) begin</code> | Nếu tầng 2 đang so sánh (`cmp_en=1`): |
| 127 | <code>                hit             &lt;= hit_c;</code> | Đăng ký ngõ ra `hit <= hit_c`. |
| 128 | <code>                sel_way         &lt;= sel_way_c;</code> | Đăng ký ngõ ra `sel_way <= sel_way_c`. |
| 129 | <code>                sel_valid       &lt;= sel_valid_c;</code> | Đăng ký ngõ ra `sel_valid <= sel_valid_c`. |
| 130 | <code>                sel_tag         &lt;= sel_meta_comb[TAG_W-1:0];</code> | Tách `sel_tag` từ các bit `[TAG_W-1:0]`. |
| 131 | <code>                sel_sharers     &lt;= sel_meta_comb[TAG_W +: NUM_CORES];</code> | Tách `sel_sharers` từ `NUM_CORES` bit bắt đầu ở vị trí `TAG_W` (toán tử part-select `+:` của Verilog-2001). |
| 132 | <code>                sel_owner_valid &lt;= sel_meta_comb[TAG_W + NUM_CORES];</code> | Tách bit `sel_owner_valid` ở vị trí `TAG_W + NUM_CORES`. |
| 133 | <code>                sel_owner_id    &lt;= sel_meta_comb[TAG_W + NUM_CORES + 1 +: OWNER_W];</code> | Tách `sel_owner_id` (`OWNER_W` bit cao nhất). |
| 134 | <code>            end</code> | Kết thúc `if (cmp_en)`. |
| 135 | <code>            if (upd_en) begin</code> | Nếu có lệnh ghi cập nhật (`upd_en=1`): |
| 136 | <code>                case (upd_way)</code> | Chọn way cần cập nhật `valid`: |
| 137 | <code>                    2'd0: valid_w0[upd_set] &lt;= upd_valid;</code> | Ghi `valid` mới vào way 0 tại `upd_set`. |
| 138 | <code>                    2'd1: valid_w1[upd_set] &lt;= upd_valid;</code> | Ghi `valid` mới vào way 1 tại `upd_set`. |
| 139 | <code>                    2'd2: valid_w2[upd_set] &lt;= upd_valid;</code> | Ghi `valid` mới vào way 2 tại `upd_set`. |
| 140 | <code>                    2'd3: valid_w3[upd_set] &lt;= upd_valid;</code> | Ghi `valid` mới vào way 3 tại `upd_set`. |
| 141 | <code>                endcase</code> | Kết thúc `case (upd_way)`. |
| 142 | <code>                if (upd_valid) begin</code> | Chỉ cập nhật Tree-PLRU khi entry ghi vào là hợp lệ (`upd_valid=1`; nếu xóa entry thì không đánh dấu MRU): |
| 143 | <code>                    case (upd_way)</code> | Xoay bit PLRU trỏ ra XA way vừa truy cập (coi way này là mới dùng nhất): |
| 144 | <code>                        2'd0: begin plru_b0[upd_set] &lt;= 1'b1; plru_b1[upd_set] &lt;= 1'b1; end</code> | Way 0 vừa dùng -> `b0=1` (trỏ sang `{2,3}`), `b1=1` (trỏ sang way 1). |
| 145 | <code>                        2'd1: begin plru_b0[upd_set] &lt;= 1'b1; plru_b1[upd_set] &lt;= 1'b0; end</code> | Way 1 vừa dùng -> `b0=1` (trỏ sang `{2,3}`), `b1=0` (trỏ sang way 0). |
| 146 | <code>                        2'd2: begin plru_b0[upd_set] &lt;= 1'b0; plru_b2[upd_set] &lt;= 1'b1; end</code> | Way 2 vừa dùng -> `b0=0` (trỏ sang `{0,1}`), `b2=1` (trỏ sang way 3). |
| 147 | <code>                        2'd3: begin plru_b0[upd_set] &lt;= 1'b0; plru_b2[upd_set] &lt;= 1'b0; end</code> | Way 3 vừa dùng -> `b0=0` (trỏ sang `{0,1}`), `b2=0` (trỏ sang way 2). |
| 148 | <code>                    endcase</code> | Kết thúc `case (upd_way)` PLRU. |
| 149 | <code>                end</code> | Kết thúc `if (upd_valid)`. |
| 150 | <code>            end</code> | Kết thúc `if (upd_en)`. |
| 151 | <code>        end</code> | Kết thúc `else`. |
| 152 | <code>    end</code> | Kết thúc `always` có reset. |
| 154 | <code>    always @(posedge clk) begin</code> | Khối tuần tự riêng KHÔNG reset để Quartus suy diễn 4 khối RAM đồng bộ (`ALTSYNCRAM`) cho `meta_w0..w3`. |
| 155 | <code>        if (lookup_en) begin</code> | Khi `lookup_en=1`: |
| 156 | <code>            q_meta0 &lt;= meta_w0[lookup_set];</code> | Đọc đồng bộ `meta_w0[lookup_set]` vào `q_meta0`. |
| 157 | <code>            q_meta1 &lt;= meta_w1[lookup_set];</code> | Đọc đồng bộ `meta_w1[lookup_set]` vào `q_meta1`. |
| 158 | <code>            q_meta2 &lt;= meta_w2[lookup_set];</code> | Đọc đồng bộ `meta_w2[lookup_set]` vào `q_meta2`. |
| 159 | <code>            q_meta3 &lt;= meta_w3[lookup_set];</code> | Đọc đồng bộ `meta_w3[lookup_set]` vào `q_meta3`. |
| 160 | <code>        end</code> | Kết thúc `if (lookup_en)`. |
| 161 | <code>        if (upd_en) begin</code> | Khi `upd_en=1`: |
| 162 | <code>            case (upd_way)</code> | Chọn mảng RAM của way cần ghi: |
| 163 | <code>                2'd0: meta_w0[upd_set] &lt;= upd_meta;</code> | Ghi `upd_meta` vào way 0. |
| 164 | <code>                2'd1: meta_w1[upd_set] &lt;= upd_meta;</code> | Ghi `upd_meta` vào way 1. |
| 165 | <code>                2'd2: meta_w2[upd_set] &lt;= upd_meta;</code> | Ghi `upd_meta` vào way 2. |
| 166 | <code>                2'd3: meta_w3[upd_set] &lt;= upd_meta;</code> | Ghi `upd_meta` vào way 3. |
| 167 | <code>            endcase</code> | Kết thúc `case (upd_way)`. |
| 168 | <code>        end</code> | Kết thúc `if (upd_en)`. |
| 169 | <code>    end</code> | Kết thúc `always @(posedge clk)`. |
| 171 | <code>endmodule</code> | Kết thúc module `directory_table`. |

---

## 3. backing_line_mem.v — Bộ nhớ chính 128-bit 4-beat (16 bank M9K theo byte)

**Đường dẫn:** `rtl/memory/backing_line_mem.v` (109 dòng)

**Tóm tắt:** Mô phỏng bộ nhớ chính **32 KiB** (`MEM_LINES=512` line × `64B` = `2048` beat × `128 bit`). Tách thành **16 bank byte (`G_BYTE[0..15]`)** để hỗ trợ `wstrb[15:0]` và suy diễn M9K `ALTSYNCRAM`. Đọc burst 4 beat liên tục không bị khoảng trống nhờ `rd_idx` nhìn trước `beat_cnt + 1`.

### Thầy hay hỏi gì ở file này?

- **Tại sao `MEM_LINES=512` và `LINE_BITS=9`?** `2^9 = 512` line × `64B` = `32 KiB` — vừa đủ cho testbench/BIST (các địa chỉ từ `0x0000` tới `0x4040` đều lọt gọn trong 32 KiB) và chiếm ít khối M9K trên Cyclone IV.
- **Tại sao `wstrb` rộng 16 bit?** Vì mỗi beat rộng `128 bit = 16 byte`, nên cần 1 bit cho phép ghi ứng với từng byte (`16` lane `G_BYTE`).
- **Tính ra `0x23320110` ở địa chỉ `0x0100` thế nào?** `0x0100` nằm ở line `4` (`0x100 >> 6 = 4`), beat `0`, nên `k = 4*4 + 0 = 16 = 0x10`. Với 4 byte đầu `b = 0,1,2,3`: `0x10^0x00 = 0x10`, `0x10^0x11 = 0x01`, `0x10^0x22 = 0x32`, `0x10^0x33 = 0x23`. Xếp little-endian `{b3,b2,b1,b0}` ra đúng `0x23320110`!

### Giải thích từng dòng

| Dòng | Code | Giải thích |
| :---: | :--- | :--- |
| 1 | <code>`timescale 1ns/1ps</code> | Đơn vị thời gian mô phỏng `1ns/1ps`. |
| 3 | <code>// 128-bit 4-Beat Burst Backing Memory Slave (64B lines, byte-strobe writes).</code> | Ghi chú: Slave memory 128-bit 4-beat (64B line, ghi theo `wstrb`). |
| 4 | <code>// Uses 16 byte-wide synchronous M9K BRAM lanes so Quartus infers ALTSYNCRAM.</code> | Dùng 16 bank byte M9K đồng bộ để Quartus suy diễn `ALTSYNCRAM`. |
| 5 | <code>module backing_line_mem #(</code> | Khai báo module `backing_line_mem`. |
| 6 | <code>    parameter ADDR_WIDTH = 32,</code> | Độ rộng địa chỉ vật lý (`32` bit). |
| 7 | <code>    parameter DATA_WIDTH = 128,</code> | Độ rộng mỗi beat dữ liệu (`128` bit = `16` byte, nên `4` beat = `64B`). |
| 8 | <code>    parameter STRB_WIDTH = 16,</code> | `STRB_WIDTH = 16` = `DATA_WIDTH / 8` (1 bit strobe cho mỗi byte). |
| 9 | <code>    parameter MEM_LINES  = 512,</code> | `MEM_LINES = 512` dòng nhớ (`512 × 64B = 32 KiB`). |
| 10 | <code>    parameter LINE_BITS  = 9</code> | `LINE_BITS = 9` vì `2^9 = 512` line. |
| 11 | <code>)(</code> | Đóng tham số, mở cổng. |
| 12 | <code>    input  wire                  clk,</code> | Xung clock hệ thống. |
| 13 | <code>    input  wire                  rst_n,</code> | Reset tích cực thấp. |
| 15 | <code>    input  wire                  req_valid,</code> | Controller phát yêu cầu đọc/ghi 1 line 64B. |
| 16 | <code>    output wire                  req_ready,</code> | Memory sẵn sàng nhận lệnh mới. |
| 17 | <code>    input  wire                  req_we,</code> | `1` = ghi, `0` = đọc. |
| 18 | <code>    input  wire [ADDR_WIDTH-1:0] req_addr,</code> | Địa chỉ byte đầu line (chỉ dùng bit `[14:6]`). |
| 20 | <code>    input  wire                  wvalid,</code> | Beat dữ liệu ghi hợp lệ. |
| 21 | <code>    output wire                  wready,</code> | Memory sẵn sàng nhận beat ghi. |
| 22 | <code>    input  wire [DATA_WIDTH-1:0] wdata,</code> | 128-bit dữ liệu ghi. |
| 23 | <code>    input  wire [STRB_WIDTH-1:0] wstrb,</code> | Mặt nạ byte `wstrb[15:0]`. |
| 24 | <code>    input  wire                  wlast,</code> | Cờ báo beat ghi cuối cùng của burst. |
| 26 | <code>    output wire                  rvalid,</code> | Beat dữ liệu đọc hợp lệ. |
| 27 | <code>    input  wire                  rready,</code> | Controller sẵn sàng nhận beat đọc. |
| 28 | <code>    output wire [DATA_WIDTH-1:0] rdata,</code> | 128-bit dữ liệu đọc trả về. |
| 29 | <code>    output wire                  rlast</code> | Cờ báo beat đọc cuối cùng (`beat 3`). |
| 30 | <code>);</code> | Đóng danh sách cổng. |
| 32 | <code>    localparam [1:0] M_IDLE  = 2'd0;</code> | Trạng thái `0` (`M_IDLE`): chờ lệnh mới. |
| 33 | <code>    localparam [1:0] M_WRITE = 2'd1;</code> | Trạng thái `1` (`M_WRITE`): nhận 4 beat ghi. |
| 34 | <code>    localparam [1:0] M_RD_1  = 2'd2;</code> | Trạng thái `2` (`M_RD_1`): chờ 1 nhịp pipeline đọc BRAM cho beat 0. |
| 35 | <code>    localparam [1:0] M_READ  = 2'd3;</code> | Trạng thái `3` (`M_READ`): xuất liên tiếp 4 beat đọc. |
| 37 | <code>    reg [1:0]           state;</code> | Thanh ghi trạng thái 2-bit. |
| 38 | <code>    reg [LINE_BITS-1:0] line_idx;</code> | Chốt chỉ số line 9-bit. |
| 39 | <code>    reg [1:0]           beat_cnt;</code> | Bộ đếm beat 2-bit (`0..3`, vì `4` beat/line). |
| 41 | <code>    assign req_ready = (state == M_IDLE);</code> | Chỉ nhận yêu cầu mới khi đang ở `M_IDLE`. |
| 42 | <code>    assign wready    = (state == M_WRITE);</code> | Chỉ nhận dữ liệu ghi khi đang ở `M_WRITE`. |
| 43 | <code>    assign rvalid    = (state == M_READ);</code> | Chỉ phát `rvalid=1` khi dữ liệu beat đầu đã ra khỏi thanh ghi BRAM (`M_READ`). |
| 44 | <code>    assign rlast     = (state == M_READ) &amp;&amp; (beat_cnt == 2'd3);</code> | Bật `rlast=1` ở đúng beat cuối (`beat_cnt == 2'd3`). |
| 46 | <code>    wire [LINE_BITS+1:0] cur_idx = (state == M_IDLE) ? {req_addr[6 +: LINE_BITS], 2'd0}</code> | Địa chỉ hàng BRAM hiện tại: khi `M_IDLE` ghép `{req_addr[14:6], 2'd0}` để đọc trước beat 0 ngay lúc nhận lệnh, |
| 47 | <code>                                                     : {line_idx, beat_cnt};</code> | còn khi đang chạy burst thì ghép `{line_idx, beat_cnt}`. |
| 48 | <code>    wire [LINE_BITS+1:0] rd_idx  = (state == M_READ &amp;&amp; rready &amp;&amp; beat_cnt != 2'd3)</code> | Địa chỉ đọc nhìn trước: nếu đang `M_READ`, `rready=1` và chưa tới beat 3, |
| 49 | <code>                                   ? {line_idx, beat_cnt + 2'd1} : cur_idx;</code> | trỏ sẵn sang `beat_cnt + 1` để nhịp clock sau không bị rỗng dữ liệu; còn lại giữ `cur_idx`. |
| 51 | <code>    genvar b;</code> | Biến sinh vòng lặp `generate`. |
| 52 | <code>    generate</code> | Mở khối `generate`. |
| 53 | <code>        for (b = 0; b &lt; STRB_WIDTH; b = b + 1) begin : G_BYTE</code> | Sinh 16 bank byte song song (`b = 0..15`). |
| 54 | <code>            reg [7:0] mem [0:MEM_LINES*4-1];</code> | Mỗi bank có `512 * 4 = 2048` byte (`MEM_LINES * 4` beat), tổng 16 bank = `32 KiB`. |
| 55 | <code>            reg [7:0] q_byte;</code> | Thanh ghi ngõ ra đọc đồng bộ của bank `b`. |
| 56 | <code>            integer k;</code> | Biến lặp khởi tạo dữ liệu. |
| 57 | <code>            initial begin</code> | Khối `initial` nạp mẫu xác định sẵn (Quartus đưa thẳng vào file khởi tạo M9K): |
| 58 | <code>                for (k = 0; k &lt; MEM_LINES*4; k = k + 1)</code> | Duyệt qua 2048 hàng beat (`k = 0..2047`). |
| 59 | <code>                    mem[k] = k[7:0] ^ {b[3:0], b[3:0]};</code> | Gán `mem[k] = k[7:0] ^ {b[3:0], b[3:0]}` (tức `k ^ (b * 0x11)`) để mỗi byte, mỗi word, mỗi line đều có giá trị khác nhau dễ phát hiện lỗi lệch địa chỉ/lane. |
| 60 | <code>            end</code> | Kết thúc `initial`. |
| 61 | <code>            always @(posedge clk) begin</code> | Khối đồng bộ BRAM (không dùng reset để suy diễn M9K): |
| 62 | <code>                if ((state == M_WRITE) &amp;&amp; wvalid &amp;&amp; wstrb[b])</code> | Khi ở `M_WRITE`, `wvalid=1` và byte `b` được phép ghi (`wstrb[b]=1`): |
| 63 | <code>                    mem[cur_idx] &lt;= wdata[b*8 +: 8];</code> | Ghi 8 bit `wdata[b*8 +: 8]` vào `mem[cur_idx]`. |
| 64 | <code>                q_byte &lt;= mem[rd_idx];</code> | Đọc đồng bộ `mem[rd_idx]` ra thanh ghi `q_byte`. |
| 65 | <code>            end</code> | Kết thúc `always` của bank `b`. |
| 66 | <code>            assign rdata[b*8 +: 8] = q_byte;</code> | Đưa `q_byte` ra đúng lát 8 bit của bus `rdata[127:0]`. |
| 67 | <code>        end</code> | Kết thúc vòng `for`. |
| 68 | <code>    endgenerate</code> | Kết thúc `generate`. |
| 70 | <code>    always @(posedge clk or negedge rst_n) begin</code> | FSM điều khiển burst đọc/ghi: |
| 71 | <code>        if (!rst_n) begin</code> | Khi reset tích cực thấp: |
| 72 | <code>            state    &lt;= M_IDLE;</code> | Đưa về `M_IDLE`. |
| 73 | <code>            line_idx &lt;= {LINE_BITS{1'b0}};</code> | Xóa `line_idx` về 0. |
| 74 | <code>            beat_cnt &lt;= 2'd0;</code> | Xóa `beat_cnt` về 0. |
| 75 | <code>        end else begin</code> | Khi chạy bình thường: |
| 76 | <code>            case (state)</code> | Rẽ nhánh theo `state`: |
| 77 | <code>                M_IDLE: begin</code> | Nhánh `M_IDLE`: |
| 78 | <code>                    beat_cnt &lt;= 2'd0;</code> | Đặt `beat_cnt = 0`. |
| 79 | <code>                    if (req_valid) begin</code> | Nếu có yêu cầu `req_valid=1`: |
| 80 | <code>                        line_idx &lt;= req_addr[6 +: LINE_BITS];</code> | Chốt 9 bit chỉ số line từ `req_addr[14:6]` (bỏ 6 bit offset byte trong line 64B). |
| 81 | <code>                        state    &lt;= req_we ? M_WRITE : M_RD_1;</code> | Nếu ghi (`req_we=1`) sang `M_WRITE`, nếu đọc sang `M_RD_1`. |
| 82 | <code>                    end</code> | Kết thúc `if (req_valid)`. |
| 83 | <code>                end</code> | Kết thúc `M_IDLE`. |
| 84 | <code>                M_WRITE: begin</code> | Nhánh `M_WRITE`: |
| 85 | <code>                    if (wvalid) begin</code> | Nếu nhận beat ghi hợp lệ (`wvalid=1`): |
| 86 | <code>                        if (wlast &#124;&#124; (beat_cnt == 2'd3))</code> | Nếu gặp `wlast=1` hoặc đã ghi xong beat thứ 4 (`beat_cnt == 2'd3`): |
| 87 | <code>                            state &lt;= M_IDLE;</code> | Quay về `M_IDLE`. |
| 88 | <code>                        else</code> | Ngược lại (chưa đủ 4 beat): |
| 89 | <code>                            beat_cnt &lt;= beat_cnt + 2'd1;</code> | Tăng `beat_cnt` thêm 1. |
| 90 | <code>                    end</code> | Kết thúc `if (wvalid)`. |
| 91 | <code>                end</code> | Kết thúc `M_WRITE`. |
| 92 | <code>                M_RD_1: begin</code> | Nhánh `M_RD_1`: |
| 93 | <code>                    // 1-cycle synchronous BRAM read pipeline before asserting rvalid</code> | Ghi chú: trễ đúng 1 chu kỳ để `q_byte` chốt xong beat 0 từ M9K. |
| 94 | <code>                    state &lt;= M_READ;</code> | Sang `M_READ`. |
| 95 | <code>                end</code> | Kết thúc `M_RD_1`. |
| 96 | <code>                M_READ: begin</code> | Nhánh `M_READ`: |
| 97 | <code>                    if (rready) begin</code> | Nếu controller đã lấy beat hiện tại (`rready=1`): |
| 98 | <code>                        if (beat_cnt == 2'd3)</code> | Nếu vừa xuất beat cuối (`beat_cnt == 2'd3`): |
| 99 | <code>                            state &lt;= M_IDLE;</code> | Quay về `M_IDLE`. |
| 100 | <code>                        else</code> | Ngược lại: |
| 101 | <code>                            beat_cnt &lt;= beat_cnt + 2'd1;</code> | Tăng `beat_cnt` thêm 1. |
| 102 | <code>                    end</code> | Kết thúc `if (rready)`. |
| 103 | <code>                end</code> | Kết thúc `M_READ`. |
| 104 | <code>                default: state &lt;= M_IDLE;</code> | Nhánh mặc định an toàn đưa về `M_IDLE`. |
| 105 | <code>            endcase</code> | Kết thúc `case (state)`. |
| 106 | <code>        end</code> | Kết thúc `else`. |
| 107 | <code>    end</code> | Kết thúc `always`. |
| 109 | <code>endmodule</code> | Kết thúc module `backing_line_mem`. |

---

## 4. bist_exerciser.v — Bộ tự kiểm tra phần cứng 16 bước (BIST)

**Đường dẫn:** `rtl/top/bist_exerciser.v` (135 dòng)

**Tóm tắt:** Đóng vai trò 4 lõi CPU mini để tự kiểm tra toàn bộ subsystem 4 lõi trên FPGA khi chưa ghép RV32IA. Thực thi tuần tự 16 bước (`0..15`): `I->E`, silent `E->M`, C2C `M->O`, false-sharing trong line 64B, `CleanUnique`, `Evict` dòng `O`, lấp đầy 4 way Set 0 của L1D (`stride 0x400 = 16 set × 64B`), ép eviction WriteBack xuống memory và đọc kiểm chứng lại.

### Thầy hay hỏi gì ở file này?

- **Tại sao các địa chỉ bước 9–13 cách nhau `0x400` (`0x0000, 0x0400, 0x0800, 0x0C00, 0x1000`)?** Vì L1D có `16 set × 64B = 1024 byte = 0x400`! Nên 5 địa chỉ cách nhau `0x400` đều rơi vào **Set 0** của L1D, ép thay thế PLRU ở bước 13.
- **Tại sao bước 6 dùng `0x013C`?** Vì line `0x0100..0x013F` dài 64B, offset `0x3C` (= 60) là word 32-bit cuối cùng (beat 3, lane 3) của line đó!
- **Tại sao bước 8 `s_core=3, op=3 (Evict)` lại ghi WriteBack?** Vì ở bước 6 lõi 3 ghi `0x013C` (giữ `M`), bước 7 lõi 0 đọc `0x0104` (lõi 3 hạ `M->O`, lõi 0 vào `S`), nên bước 8 lõi 3 Evict line `0x0100` sẽ phải `WriteBack` dữ liệu bẩn về memory, còn lõi 0 vẫn giữ `S`.

### Giải thích từng dòng

| Dòng | Code | Giải thích |
| :---: | :--- | :--- |
| 1 | <code>`timescale 1ns/1ps</code> | Đơn vị thời gian mô phỏng `1ns/1ps`. |
| 3 | <code>// Compact 4-Core MOESI BIST Exerciser (64B-line, 4-way set-conflict &amp; C2C test).</code> | Ghi chú: BIST 4 lõi kiểm tra line 64B, conflict 4-way và C2C. |
| 4 | <code>module bist_exerciser #(</code> | Khai báo module `bist_exerciser`. |
| 5 | <code>    parameter NUM_CORES  = 4,</code> | Số lõi (`4`). |
| 6 | <code>    parameter ADDR_WIDTH = 32,</code> | Độ rộng địa chỉ (`32` bit). |
| 7 | <code>    parameter CPU_DATA_W = 32</code> | Độ rộng word lệnh CPU (`32` bit). |
| 8 | <code>)(</code> | Đóng tham số, mở cổng. |
| 9 | <code>    input  wire                             clk,</code> | Clock hệ thống. |
| 10 | <code>    input  wire                             rst_n,</code> | Reset tích cực thấp. |
| 11 | <code>    input  wire                             start_i,</code> | Xung bắt đầu chạy 16 bước BIST. |
| 13 | <code>    output reg  [NUM_CORES-1:0]             cmd_valid_o,</code> | Vector `cmd_valid_o` tới 4 L1D agent. |
| 14 | <code>    input  wire [NUM_CORES-1:0]             cmd_ready_i,</code> | Vector `cmd_ready_i` từ 4 L1D agent. |
| 15 | <code>    output reg  [NUM_CORES*3-1:0]           cmd_op_o,</code> | Mã lệnh 3-bit/lõi (`0=Read, 1=ReadUnique, 2=Write32, 3=Evict`). |
| 16 | <code>    output reg  [NUM_CORES*ADDR_WIDTH-1:0]  cmd_addr_o,</code> | Địa chỉ 32-bit ghép phẳng cho 4 lõi (`4*32 = 128` bit). |
| 17 | <code>    output reg  [NUM_CORES*CPU_DATA_W-1:0]  cmd_wdata_o,</code> | Dữ liệu ghi 32-bit ghép phẳng cho 4 lõi. |
| 18 | <code>    input  wire [NUM_CORES-1:0]             cmd_done_i,</code> | Vector báo hoàn tất lệnh từ 4 L1D. |
| 19 | <code>    input  wire [NUM_CORES*CPU_DATA_W-1:0]  cmd_rdata_i,</code> | Dữ liệu đọc trả về ghép phẳng. |
| 20 | <code>    input  wire [NUM_CORES-1:0]             cmd_err_i,</code> | Vector báo lỗi giao thức/bus từ 4 L1D. |
| 22 | <code>    output reg                              bist_done_o,</code> | Cờ báo hoàn tất cả 16 bước. |
| 23 | <code>    output reg                              bist_pass_o,</code> | Cờ báo PASS toàn bộ (0 lỗi). |
| 24 | <code>    output reg                              bist_err_o</code> | Cờ báo FAIL (ít nhất 1 bước sai hoặc lỗi). |
| 25 | <code>);</code> | Đóng danh sách cổng. |
| 27 | <code>    localparam [1:0] B_IDLE  = 2'd0;</code> | `B_IDLE (0)`: chờ `start_i=1`. |
| 28 | <code>    localparam [1:0] B_ISSUE = 2'd1;</code> | `B_ISSUE (1)`: phát lệnh `step` hiện tại và đợi `cmd_ready`. |
| 29 | <code>    localparam [1:0] B_WAIT  = 2'd2;</code> | `B_WAIT (2)`: đợi `cmd_done` và kiểm tra kết quả. |
| 30 | <code>    localparam [1:0] B_DONE  = 2'd3;</code> | `B_DONE (3)`: chốt ngõ ra done/pass/err. |
| 32 | <code>    reg [1:0] b_state;</code> | Thanh ghi trạng thái 2-bit. |
| 33 | <code>    reg [3:0] step;</code> | Bộ đếm bước 4-bit (`0..15`, tức 16 bước kiểm thử). |
| 34 | <code>    reg       err_flag;</code> | Cờ ghi nhận lỗi (sticky trong 1 lượt chạy BIST). |
| 36 | <code>    reg [1:0]            s_core;</code> | Lõi thực hiện bước hiện tại (`0..3`). |
| 37 | <code>    reg [2:0]            s_op;</code> | Mã lệnh bước hiện tại. |
| 38 | <code>    reg [ADDR_WIDTH-1:0] s_addr;</code> | Địa chỉ bước hiện tại. |
| 39 | <code>    reg [CPU_DATA_W-1:0] s_wdata;</code> | Dữ liệu ghi bước hiện tại. |
| 40 | <code>    reg [CPU_DATA_W-1:0] s_exp;</code> | Dữ liệu đọc kỳ vọng. |
| 41 | <code>    reg                  s_chk;</code> | `1` nếu bước hiện tại cần so sánh `cmd_rdata` với `s_exp`. |
| 43 | <code>    always @* begin</code> | Bảng ROM tổ hợp mô tả 16 bước kiểm tra: |
| 44 | <code>        s_core  = 2'd0;</code> | Mặc định `s_core = 0`. |
| 45 | <code>        s_op    = 3'd0;</code> | Mặc định `s_op = 0` (Read). |
| 46 | <code>        s_addr  = 32'h00000100;</code> | Mặc định `s_addr = 0x00000100`. |
| 47 | <code>        s_wdata = 32'd0;</code> | Mặc định `s_wdata = 0`. |
| 48 | <code>        s_exp   = 32'd0;</code> | Mặc định `s_exp = 0`. |
| 49 | <code>        s_chk   = 1'b0;</code> | Mặc định không kiểm tra kết quả đọc. |
| 51 | <code>        case (step)</code> | Rẽ nhánh theo `step`: |
| 52 | <code>            4'd0:  begin s_core = 2'd0; s_op = 3'd0; s_addr = 32'h00000100; s_chk = 1'b1; s_exp = 32'h23320110; end // I-&gt;E cold read</code> | Bước 0: C0 đọc lạnh `0x0100` (`I->E`); kỳ vọng `0x23320110` (tính từ công thức khởi tạo `backing_line_mem` tại `k=0x10`, byte `0..3`). |
| 53 | <code>            4'd1:  begin s_core = 2'd0; s_op = 3'd2; s_addr = 32'h00000100; s_wdata = 32'hDEADBEEF; end               // E-&gt;M silent write</code> | Bước 1: C0 ghi `0xDEADBEEF` vào `0x0100` (nâng im lặng `E->M`, không phát `AR`). |
| 54 | <code>            4'd2:  begin s_core = 2'd1; s_op = 3'd0; s_addr = 32'h00000100; s_chk = 1'b1; s_exp = 32'hDEADBEEF; end // M-&gt;O + I-&gt;S C2C</code> | Bước 2: C1 đọc `0x0100` (C0 hạ `M->O` và chuyển C2C `0xDEADBEEF`, C1 vào `S`). |
| 55 | <code>            4'd3:  begin s_core = 2'd2; s_op = 3'd0; s_addr = 32'h00000104; s_chk = 1'b1; s_exp = 32'h67764554; end // Word 1 of 64B line</code> | Bước 3: C2 đọc `0x0104` (word 1 của cùng line 64B), kỳ vọng `0x67764554` (`0x10^44=54, 0x10^55=45, 0x10^66=76, 0x10^77=67`). |
| 56 | <code>            4'd4:  begin s_core = 2'd2; s_op = 3'd2; s_addr = 32'h00000104; s_wdata = 32'hCAFE0002; end               // S-&gt;M CleanUnique + PassDirty</code> | Bước 4: C2 ghi `0xCAFE0002` vào `0x0104` (đang `S` nên phát `CleanUnique` để nâng `S->M` và lấy `PassDirty`). |
| 57 | <code>            4'd5:  begin s_core = 2'd1; s_op = 3'd0; s_addr = 32'h00000100; s_chk = 1'b1; s_exp = 32'hDEADBEEF; end // Preserves word 0</code> | Bước 5: C1 đọc lại `0x0100`, kỳ vọng word 0 vẫn là `0xDEADBEEF` (không mất dữ liệu anh em trong cùng line 64B). |
| 58 | <code>            4'd6:  begin s_core = 2'd3; s_op = 3'd2; s_addr = 32'h0000013C; s_wdata = 32'hABCD1234; end               // Beat 3 word 3 ReadUnique</code> | Bước 6: C3 ghi `0xABCD1234` vào `0x013C` (word cuối, beat 3 lane 3 của line `0x0100..0x013F`, dùng `ReadUnique`). |
| 59 | <code>            4'd7:  begin s_core = 2'd0; s_op = 3'd0; s_addr = 32'h00000104; s_chk = 1'b1; s_exp = 32'hCAFE0002; end // M-&gt;O C2C check</code> | Bước 7: C0 đọc `0x0104`, kỳ vọng nhận C2C `0xCAFE0002` từ C3 (C3 hạ `M->O`). |
| 60 | <code>            4'd8:  begin s_core = 2'd3; s_op = 3'd3; s_addr = 32'h00000100; end                                       // O-&gt;I WriteBack (C0 stays S)</code> | Bước 8: C3 `Evict` line `0x0100` (đang `O` nên gửi `WriteBack` ghi memory, C0 vẫn giữ `S`). |
| 61 | <code>            4'd9:  begin s_core = 2'd0; s_op = 3'd2; s_addr = 32'h00000000; s_wdata = 32'h11110000; end               // Fill 4-way set 0 way 0</code> | Bước 9: C0 ghi `0x11110000` vào `0x0000` (Set 0, Way 0 của L1D). |
| 62 | <code>            4'd10: begin s_core = 2'd0; s_op = 3'd2; s_addr = 32'h00000400; s_wdata = 32'h11110001; end               // Fill set 0 way 1</code> | Bước 10: C0 ghi `0x11110001` vào `0x0400` (`+0x400` = `16 set × 64B` -> vẫn Set 0, Way 1). |
| 63 | <code>            4'd11: begin s_core = 2'd0; s_op = 3'd2; s_addr = 32'h00000800; s_wdata = 32'h11110002; end               // Fill set 0 way 2</code> | Bước 11: C0 ghi `0x11110002` vào `0x0800` (Set 0, Way 2). |
| 64 | <code>            4'd12: begin s_core = 2'd0; s_op = 3'd2; s_addr = 32'h00000C00; s_wdata = 32'h11110003; end               // Fill set 0 way 3</code> | Bước 12: C0 ghi `0x11110003` vào `0x0C00` (Set 0, Way 3 — đầy 4 way). |
| 65 | <code>            4'd13: begin s_core = 2'd0; s_op = 3'd0; s_addr = 32'h00001000; s_chk = 1'b0; end                         // L1D conflict WB (0x0000-&gt;mem)</code> | Bước 13: C0 đọc `0x1000` (vẫn Set 0!) ép L1D thay thế PLRU đẩy `0x0000` WriteBack xuống memory. |
| 66 | <code>            4'd14: begin s_core = 2'd1; s_op = 3'd0; s_addr = 32'h00000000; s_chk = 1'b1; s_exp = 32'h11110000; end // Verify WB reached memory</code> | Bước 14: C1 đọc `0x0000`, kỳ vọng `0x11110000` (xác nhận dữ liệu victim đã xuống memory đúng). |
| 67 | <code>            4'd15: begin s_core = 2'd2; s_op = 3'd0; s_addr = 32'h0000013C; s_chk = 1'b1; s_exp = 32'hABCD1234; end // Final C2C/mem integrity</code> | Bước 15: C2 đọc `0x013C`, kỳ vọng `0xABCD1234` (kiểm chứng toàn vẹn cuối cùng trên line chia sẻ). |
| 68 | <code>        endcase</code> | Kết thúc `case (step)`. |
| 69 | <code>    end</code> | Kết thúc khối `always @*`. |
| 71 | <code>    integer ci;</code> | Biến nguyên duyệt qua `NUM_CORES`. |
| 72 | <code>    always @(posedge clk or negedge rst_n) begin</code> | FSM tuần tự điều khiển BIST: |
| 73 | <code>        if (!rst_n) begin</code> | Khi reset tích cực thấp: |
| 74 | <code>            b_state     &lt;= B_IDLE;</code> | Đưa FSM về `B_IDLE`. |
| 75 | <code>            step        &lt;= 4'd0;</code> | Đặt `step = 0`. |
| 76 | <code>            err_flag    &lt;= 1'b0;</code> | Xóa `err_flag`. |
| 77 | <code>            cmd_valid_o &lt;= {NUM_CORES{1'b0}};</code> | Xóa `cmd_valid_o` toàn bộ lõi. |
| 78 | <code>            cmd_op_o    &lt;= {(NUM_CORES*3){1'b0}};</code> | Xóa `cmd_op_o` toàn bộ lõi. |
| 79 | <code>            cmd_addr_o  &lt;= {(NUM_CORES*ADDR_WIDTH){1'b0}};</code> | Xóa `cmd_addr_o` toàn bộ lõi. |
| 80 | <code>            cmd_wdata_o &lt;= {(NUM_CORES*CPU_DATA_W){1'b0}};</code> | Xóa `cmd_wdata_o` toàn bộ lõi. |
| 81 | <code>            bist_done_o &lt;= 1'b0;</code> | Xóa `bist_done_o`. |
| 82 | <code>            bist_pass_o &lt;= 1'b0;</code> | Xóa `bist_pass_o`. |
| 83 | <code>            bist_err_o  &lt;= 1'b0;</code> | Xóa `bist_err_o`. |
| 84 | <code>        end else begin</code> | Khi hoạt động bình thường: |
| 85 | <code>            case (b_state)</code> | Rẽ nhánh theo `b_state`: |
| 86 | <code>                B_IDLE: begin</code> | Nhánh `B_IDLE`: |
| 87 | <code>                    cmd_valid_o &lt;= {NUM_CORES{1'b0}};</code> | Giữ `cmd_valid_o = 0`. |
| 88 | <code>                    if (start_i) begin</code> | Khi nhận xung kích `start_i=1`: |
| 89 | <code>                        step        &lt;= 4'd0;</code> | Reset `step` về 0. |
| 90 | <code>                        err_flag    &lt;= 1'b0;</code> | Reset `err_flag` về 0. |
| 91 | <code>                        bist_done_o &lt;= 1'b0;</code> | Xóa `bist_done_o`. |
| 92 | <code>                        bist_pass_o &lt;= 1'b0;</code> | Xóa `bist_pass_o`. |
| 93 | <code>                        bist_err_o  &lt;= 1'b0;</code> | Xóa `bist_err_o`. |
| 94 | <code>                        b_state     &lt;= B_ISSUE;</code> | Sang `B_ISSUE` phát bước 0. |
| 95 | <code>                    end</code> | Kết thúc `if (start_i)`. |
| 96 | <code>                end</code> | Kết thúc `B_IDLE`. |
| 98 | <code>                B_ISSUE: begin</code> | Nhánh `B_ISSUE`: |
| 99 | <code>                    for (ci = 0; ci &lt; NUM_CORES; ci = ci + 1) begin</code> | Duyệt qua 4 lõi `ci = 0..NUM_CORES-1`: |
| 100 | <code>                        cmd_valid_o[ci] &lt;= (ci[1:0] == s_core) &amp;&amp; !(cmd_valid_o[s_core] &amp;&amp; cmd_ready_i[s_core]);</code> | Bật `cmd_valid_o[ci]` cho đúng `s_core` và hạ ngay khi `cmd_valid_o[s_core] && cmd_ready_i[s_core]`. |
| 101 | <code>                        cmd_op_o[ci*3 +: 3]                  &lt;= s_op;</code> | Ghi `s_op` vào lát 3 bit của lõi `ci`. |
| 102 | <code>                        cmd_addr_o[ci*ADDR_WIDTH +: ADDR_WIDTH] &lt;= s_addr;</code> | Ghi `s_addr` vào lát 32 bit của lõi `ci`. |
| 103 | <code>                        cmd_wdata_o[ci*CPU_DATA_W +: CPU_DATA_W] &lt;= s_wdata;</code> | Ghi `s_wdata` vào lát 32 bit của lõi `ci`. |
| 104 | <code>                    end</code> | Kết thúc vòng `for`. |
| 105 | <code>                    if (cmd_valid_o[s_core] &amp;&amp; cmd_ready_i[s_core]) begin</code> | Nếu bắt tay lệnh thành công (`valid && ready`): |
| 106 | <code>                        cmd_valid_o &lt;= {NUM_CORES{1'b0}};</code> | Hạ toàn bộ `cmd_valid_o`. |
| 107 | <code>                        b_state     &lt;= B_WAIT;</code> | Sang `B_WAIT` chờ `cmd_done`. |
| 108 | <code>                    end</code> | Kết thúc `if`. |
| 109 | <code>                end</code> | Kết thúc `B_ISSUE`. |
| 111 | <code>                B_WAIT: begin</code> | Nhánh `B_WAIT`: |
| 112 | <code>                    if (cmd_done_i[s_core]) begin</code> | Khi lõi `s_core` báo `cmd_done_i[s_core]=1`: |
| 113 | <code>                        if (cmd_err_i[s_core] &#124;&#124;</code> | Nếu có báo lỗi `cmd_err_i[s_core]=1`, HOẶC |
| 114 | <code>                            (s_chk &amp;&amp; (cmd_rdata_i[s_core*CPU_DATA_W +: CPU_DATA_W] != s_exp)))</code> | bước này yêu cầu so sánh (`s_chk=1`) mà `cmd_rdata != s_exp`: |
| 115 | <code>                            err_flag &lt;= 1'b1;</code> | Bật `err_flag = 1`. |
| 117 | <code>                        if (step == 4'd15)</code> | Nếu vừa xong bước 15 (bước cuối): |
| 118 | <code>                            b_state &lt;= B_DONE;</code> | Sang `B_DONE`. |
| 119 | <code>                        else begin</code> | Ngược lại: |
| 120 | <code>                            step    &lt;= step + 4'd1;</code> | Tăng `step` lên 1. |
| 121 | <code>                            b_state &lt;= B_ISSUE;</code> | Quay lại `B_ISSUE` chạy bước kế. |
| 122 | <code>                        end</code> | Kết thúc `else`. |
| 123 | <code>                    end</code> | Kết thúc `if (cmd_done_i)`. |
| 124 | <code>                end</code> | Kết thúc `B_WAIT`. |
| 126 | <code>                B_DONE: begin</code> | Nhánh `B_DONE`: |
| 127 | <code>                    bist_done_o &lt;= 1'b1;</code> | Bật `bist_done_o = 1`. |
| 128 | <code>                    bist_pass_o &lt;= ~err_flag;</code> | `bist_pass_o = ~err_flag` (1 nếu 0 lỗi). |
| 129 | <code>                    bist_err_o  &lt;= err_flag;</code> | `bist_err_o = err_flag` (1 nếu có lỗi). |
| 130 | <code>                end</code> | Kết thúc `B_DONE`. |
| 131 | <code>            endcase</code> | Kết thúc `case (b_state)`. |
| 132 | <code>        end</code> | Kết thúc `else`. |
| 133 | <code>    end</code> | Kết thúc `always`. |
| 135 | <code>endmodule</code> | Kết thúc module `bist_exerciser`. |

---

## 5. ace_moesi_system_top.v — Top wrapper hệ thống 4 lõi (8 chân FPGA)

**Đường dẫn:** `rtl/top/ace_moesi_system_top.v` (283 dòng)

**Tóm tắt:** Module đỉnh đóng gói 1 `bist_exerciser` + 4 `ace_l1d_agent` + 1 `ace_directory_controller` + 1 `backing_line_mem`. Chỉ đưa **8 chân vật lý** ra ngoài (`clk`, `rst_n`, `start_i`, `bist_done_o`, `bist_pass_o`, `bist_err_o`, `protocol_fault_o`, `hb_led_o`) để tổng hợp vừa vặn trên Cyclone IV E `EP4CE115F29C7` (80 MHz).

### Thầy hay hỏi gì ở file này?

- **Tại sao `hb_cnt` rộng 25 bit (`[24:0]`)?** Ở 80 MHz, 1 chu kỳ là `12.5 ns`. Bit 24 đảo trạng thái sau `2^24 = 16,777,216` chu kỳ ≈ `0.21 s` (chu kỳ sáng-tắt `0.42 s`, tức `~2.38 Hz` — mắt người nhìn thấy LED nháy đều).
- **Tại sao `acaddr/acsnoop/acprot` không nhân `NUM_CORES`?** Kênh AC broadcast chung địa chỉ/opcode/prot cho mọi lõi, chỉ có `acvalid`/`acready` là riêng từng lõi.
- **Tại sao dùng part-select `[gi*W +: W]`?** Chuẩn Verilog-2001 không cho truyền mảng 2D (`wire [W-1:0] arr [0:N-1]`) qua cổng module, nên phải ghép phẳng thành 1 vector lớn rồi cắt lát cho từng instance `gi`.

### Giải thích từng dòng

| Dòng | Code | Giải thích |
| :---: | :--- | :--- |
| 1 | <code>`timescale 1ns/1ps</code> | Đơn vị thời gian mô phỏng `1ns/1ps`. |
| 3 | <code>// Standalone 4-Core AMBA 4 ACE MOESI Cache-Coherent Subsystem Top (80 MHz FPGA target).</code> | Ghi chú: Top wrapper độc lập 4 lõi AMBA 4 ACE MOESI (mục tiêu 80 MHz). |
| 4 | <code>module ace_moesi_system_top #(</code> | Khai báo module đỉnh `ace_moesi_system_top`. |
| 5 | <code>    parameter NUM_CORES  = 4,</code> | `NUM_CORES = 4` lõi. |
| 6 | <code>    parameter ADDR_WIDTH = 32,</code> | `ADDR_WIDTH = 32` bit. |
| 7 | <code>    parameter DATA_WIDTH = 128,</code> | `DATA_WIDTH = 128` bit (16 byte/beat × 4 beat = 64B line). |
| 8 | <code>    parameter STRB_WIDTH = 16,</code> | `STRB_WIDTH = 16` bit (1 bit/byte). |
| 9 | <code>    parameter CPU_DATA_W = 32,</code> | `CPU_DATA_W = 32` bit (mỗi truy cập từ BIST/CPU là 1 word 4 byte). |
| 10 | <code>    parameter ID_W       = 1</code> | `ID_W = 1` bit (ID luôn buộc bằng 0 theo profile 1 outstanding transaction). |
| 11 | <code>)(</code> | Đóng tham số, mở cổng. |
| 12 | <code>    input  wire clk,</code> | Chân xung clock hệ thống (constraint `80 MHz` / `12.500 ns`). |
| 13 | <code>    input  wire rst_n,</code> | Chân reset tích cực thấp. |
| 14 | <code>    input  wire start_i,</code> | Chân kích chạy BIST. |
| 16 | <code>    output wire bist_done_o,</code> | Chân báo BIST chạy xong. |
| 17 | <code>    output wire bist_pass_o,</code> | Chân báo BIST đạt (PASS). |
| 18 | <code>    output wire bist_err_o,</code> | Chân báo BIST lỗi (FAIL). |
| 19 | <code>    output wire protocol_fault_o,</code> | Chân báo lỗi giao thức sticky từ Directory Controller. |
| 20 | <code>    output wire hb_led_o</code> | Chân LED heartbeat. |
| 21 | <code>);</code> | Đóng danh sách cổng. |
| 23 | <code>    reg [24:0] hb_cnt;</code> | Thanh ghi đếm 25-bit (`0..33,554,431`) tạo nhịp nháy LED. |
| 24 | <code>    always @(posedge clk or negedge rst_n) begin</code> | Cạnh lên `clk` hoặc reset bất đồng bộ: |
| 25 | <code>        if (!rst_n) hb_cnt &lt;= 25'd0;</code> | Reset bộ đếm về 0. |
| 26 | <code>        else        hb_cnt &lt;= hb_cnt + 25'd1;</code> | Tăng 1 mỗi chu kỳ clock. |
| 27 | <code>    end</code> | Kết thúc `always`. |
| 28 | <code>    assign hb_led_o = hb_cnt[24];</code> | Xuất MSB `hb_cnt[24]` ra LED (~`2.38 Hz` ở 80 MHz). |
| 30 | <code>    // ---- Command Wires (BIST -&gt; 4x L1D) -----------------------------------</code> | Dây nối giao diện lệnh giữa `u_bist` và 4 `ace_l1d_agent`: |
| 31 | <code>    wire [NUM_CORES-1:0]            cmd_valid, cmd_ready, cmd_done, cmd_err;</code> | Các tín hiệu 1-bit/lõi: `cmd_valid`, `cmd_ready`, `cmd_done`, `cmd_err`. |
| 32 | <code>    wire [NUM_CORES*3-1:0]          cmd_op;</code> | Mã lệnh 3-bit/lõi (`4×3 = 12` bit). |
| 33 | <code>    wire [NUM_CORES*ADDR_WIDTH-1:0] cmd_addr;</code> | Địa chỉ 32-bit/lõi (`4×32 = 128` bit). |
| 34 | <code>    wire [NUM_CORES*CPU_DATA_W-1:0] cmd_wdata, cmd_rdata;</code> | Dữ liệu ghi và đọc 32-bit/lõi (`4×32 = 128` bit). |
| 36 | <code>    // ---- 8-Channel AMBA 4 ACE Interconnect + RACK/WACK --------------------</code> | Dây nối 8 kênh AMBA 4 ACE + `RACK/WACK`: |
| 37 | <code>    wire [NUM_CORES-1:0]            arvalid, arready, arlock;</code> | AR: `arvalid`, `arready`, `arlock` (1 bit/lõi). |
| 38 | <code>    wire [NUM_CORES*ID_W-1:0]       arid;</code> | AR: `arid` (`ID_W` bit/lõi). |
| 39 | <code>    wire [NUM_CORES*ADDR_WIDTH-1:0] araddr;</code> | AR: `araddr` (32 bit/lõi). |
| 40 | <code>    wire [NUM_CORES*8-1:0]          arlen;</code> | AR: `arlen` (8 bit/lõi — theo chuẩn AXI4/ACE, `AxLEN` rộng 8 bit). |
| 41 | <code>    wire [NUM_CORES*3-1:0]          arsize, arprot;</code> | AR: `arsize` và `arprot` (3 bit/lõi). |
| 42 | <code>    wire [NUM_CORES*2-1:0]          arburst, ardomain;</code> | AR: `arburst` và `ardomain` (2 bit/lõi). |
| 43 | <code>    wire [NUM_CORES*4-1:0]          arcache, arsnoop;</code> | AR: `arcache` và `arsnoop` (4 bit/lõi). |
| 45 | <code>    wire [NUM_CORES-1:0]            rvalid, rready, rlast, rack;</code> | R: `rvalid`, `rready`, `rlast`, `rack` (1 bit/lõi). |
| 46 | <code>    wire [NUM_CORES*ID_W-1:0]       rid;</code> | R: `rid` (`ID_W` bit/lõi). |
| 47 | <code>    wire [NUM_CORES*DATA_WIDTH-1:0] rdata;</code> | R: `rdata` (128 bit/lõi). |
| 48 | <code>    wire [NUM_CORES*4-1:0]          rresp;</code> | R: `rresp` (4 bit/lõi: `{IsShared, PassDirty, Resp[1:0]}`). |
| 50 | <code>    wire [NUM_CORES-1:0]            awvalid, awready, awlock;</code> | AW: `awvalid`, `awready`, `awlock` (1 bit/lõi). |
| 51 | <code>    wire [NUM_CORES*ID_W-1:0]       awid;</code> | AW: `awid` (`ID_W` bit/lõi). |
| 52 | <code>    wire [NUM_CORES*ADDR_WIDTH-1:0] awaddr;</code> | AW: `awaddr` (32 bit/lõi). |
| 53 | <code>    wire [NUM_CORES*8-1:0]          awlen;</code> | AW: `awlen` (8 bit/lõi). |
| 54 | <code>    wire [NUM_CORES*3-1:0]          awsize, awprot, awsnoop;</code> | AW: `awsize`, `awprot`, `awsnoop` (3 bit/lõi — `AWSNOOP` theo ACE chỉ rộng 3 bit). |
| 55 | <code>    wire [NUM_CORES*2-1:0]          awburst, awdomain;</code> | AW: `awburst`, `awdomain` (2 bit/lõi). |
| 56 | <code>    wire [NUM_CORES*4-1:0]          awcache;</code> | AW: `awcache` (4 bit/lõi). |
| 58 | <code>    wire [NUM_CORES-1:0]            wvalid, wready, wlast;</code> | W: `wvalid`, `wready`, `wlast` (1 bit/lõi). |
| 59 | <code>    wire [NUM_CORES*DATA_WIDTH-1:0] wdata;</code> | W: `wdata` (128 bit/lõi). |
| 60 | <code>    wire [NUM_CORES*STRB_WIDTH-1:0] wstrb;</code> | W: `wstrb` (16 bit/lõi). |
| 62 | <code>    wire [NUM_CORES-1:0]            bvalid, bready, wack;</code> | B: `bvalid`, `bready`, `wack` (1 bit/lõi). |
| 63 | <code>    wire [NUM_CORES*ID_W-1:0]       bid;</code> | B: `bid` (`ID_W` bit/lõi). |
| 64 | <code>    wire [NUM_CORES*2-1:0]          bresp;</code> | B: `bresp` (2 bit/lõi: `00=OKAY, 10=SLVERR`). |
| 66 | <code>    wire [NUM_CORES-1:0]            acvalid, acready;</code> | AC: `acvalid`, `acready` riêng từng lõi (chọn đích snoop). |
| 67 | <code>    wire [ADDR_WIDTH-1:0]           acaddr;</code> | AC: `acaddr` 32-bit dùng chung broadcast. |
| 68 | <code>    wire [3:0]                      acsnoop;</code> | AC: `acsnoop` 4-bit dùng chung broadcast. |
| 69 | <code>    wire [2:0]                      acprot;</code> | AC: `acprot` 3-bit dùng chung broadcast. |
| 71 | <code>    wire [NUM_CORES-1:0]            crvalid, crready;</code> | CR: `crvalid`, `crready` riêng từng lõi. |
| 72 | <code>    wire [NUM_CORES*5-1:0]          crresp;</code> | CR: `crresp` 5 bit/lõi. |
| 74 | <code>    wire [NUM_CORES-1:0]            cdvalid, cdready, cdlast;</code> | CD: `cdvalid`, `cdready`, `cdlast` riêng từng lõi. |
| 75 | <code>    wire [NUM_CORES*DATA_WIDTH-1:0] cddata;</code> | CD: `cddata` 128 bit/lõi. |
| 77 | <code>    // ---- Downstream Backing Memory Channel --------------------------------</code> | Dây nối kênh backing memory (64B burst 4×128b): |
| 78 | <code>    wire                  mem_req_valid, mem_req_ready, mem_req_we;</code> | `mem_req_valid`, `mem_req_ready`, `mem_req_we`. |
| 79 | <code>    wire [ADDR_WIDTH-1:0] mem_req_addr;</code> | `mem_req_addr` 32-bit. |
| 80 | <code>    wire                  mem_wvalid, mem_wready, mem_wlast;</code> | `mem_wvalid`, `mem_wready`, `mem_wlast`. |
| 81 | <code>    wire [DATA_WIDTH-1:0] mem_wdata, mem_rdata;</code> | `mem_wdata` và `mem_rdata` 128-bit. |
| 82 | <code>    wire [STRB_WIDTH-1:0] mem_wstrb;</code> | `mem_wstrb` 16-bit. |
| 83 | <code>    wire                  mem_rvalid, mem_rready, mem_rlast;</code> | `mem_rvalid`, `mem_rready`, `mem_rlast`. |
| 85 | <code>    bist_exerciser #(</code> | Khởi tạo `bist_exerciser`: |
| 86 | <code>        .NUM_CORES  (NUM_CORES),</code> | Gán tham số `NUM_CORES`. |
| 87 | <code>        .ADDR_WIDTH (ADDR_WIDTH),</code> | Gán tham số `ADDR_WIDTH`. |
| 88 | <code>        .CPU_DATA_W (CPU_DATA_W)</code> | Gán tham số `CPU_DATA_W`. |
| 89 | <code>    ) u_bist (</code> | Đặt tên instance `u_bist`. |
| 90 | <code>        .clk         (clk),</code> | Nối clock `clk`. |
| 91 | <code>        .rst_n       (rst_n),</code> | Nối reset `rst_n`. |
| 92 | <code>        .start_i     (start_i),</code> | Nối chân kích `start_i`. |
| 93 | <code>        .cmd_valid_o (cmd_valid),</code> | Nối `cmd_valid_o` vào dây `cmd_valid`. |
| 94 | <code>        .cmd_ready_i (cmd_ready),</code> | Nối `cmd_ready_i` từ dây `cmd_ready`. |
| 95 | <code>        .cmd_op_o    (cmd_op),</code> | Nối `cmd_op_o` vào `cmd_op`. |
| 96 | <code>        .cmd_addr_o  (cmd_addr),</code> | Nối `cmd_addr_o` vào `cmd_addr`. |
| 97 | <code>        .cmd_wdata_o (cmd_wdata),</code> | Nối `cmd_wdata_o` vào `cmd_wdata`. |
| 98 | <code>        .cmd_done_i  (cmd_done),</code> | Nối `cmd_done_i` từ `cmd_done`. |
| 99 | <code>        .cmd_rdata_i (cmd_rdata),</code> | Nối `cmd_rdata_i` từ `cmd_rdata`. |
| 100 | <code>        .cmd_err_i   (cmd_err),</code> | Nối `cmd_err_i` từ `cmd_err`. |
| 101 | <code>        .bist_done_o (bist_done_o),</code> | Đưa `bist_done_o` thẳng ra chân top. |
| 102 | <code>        .bist_pass_o (bist_pass_o),</code> | Đưa `bist_pass_o` thẳng ra chân top. |
| 103 | <code>        .bist_err_o  (bist_err_o)</code> | Đưa `bist_err_o` thẳng ra chân top. |
| 104 | <code>    );</code> | Kết thúc khởi tạo `u_bist`. |
| 106 | <code>    genvar gi;</code> | Biến sinh vòng lặp `generate` `gi`. |
| 107 | <code>    generate</code> | Mở khối `generate`. |
| 108 | <code>        for (gi = 0; gi &lt; NUM_CORES; gi = gi + 1) begin : G_L1D</code> | Lặp `gi = 0..NUM_CORES-1` tạo 4 L1D cache agent tên khối `G_L1D`: |
| 109 | <code>            ace_l1d_agent #(</code> | Khởi tạo module `ace_l1d_agent`: |
| 110 | <code>                .ADDR_WIDTH (ADDR_WIDTH),</code> | Gán `ADDR_WIDTH`. |
| 111 | <code>                .DATA_WIDTH (DATA_WIDTH),</code> | Gán `DATA_WIDTH`. |
| 112 | <code>                .STRB_WIDTH (STRB_WIDTH),</code> | Gán `STRB_WIDTH`. |
| 113 | <code>                .ID_W       (ID_W),</code> | Gán `ID_W`. |
| 114 | <code>                .CPU_DATA_W (CPU_DATA_W)</code> | Gán `CPU_DATA_W`. |
| 115 | <code>            ) u_l1d (</code> | Đặt tên instance `u_l1d`. |
| 116 | <code>                .clk       (clk),</code> | Nối `clk`. |
| 117 | <code>                .rst_n     (rst_n),</code> | Nối `rst_n`. |
| 118 | <code>                .cmd_valid (cmd_valid[gi]),</code> | Nối bit `cmd_valid[gi]` cho lõi `gi`. |
| 119 | <code>                .cmd_ready (cmd_ready[gi]),</code> | Nối bit `cmd_ready[gi]`. |
| 120 | <code>                .cmd_op    (cmd_op[gi*3 +: 3]),</code> | Cắt 3 bit `cmd_op` của lõi `gi`. |
| 121 | <code>                .cmd_addr  (cmd_addr[gi*ADDR_WIDTH +: ADDR_WIDTH]),</code> | Cắt 32 bit `cmd_addr` của lõi `gi`. |
| 122 | <code>                .cmd_wdata (cmd_wdata[gi*CPU_DATA_W +: CPU_DATA_W]),</code> | Cắt 32 bit `cmd_wdata` của lõi `gi`. |
| 123 | <code>                .cmd_done  (cmd_done[gi]),</code> | Nối bit `cmd_done[gi]`. |
| 124 | <code>                .cmd_rdata (cmd_rdata[gi*CPU_DATA_W +: CPU_DATA_W]),</code> | Cắt 32 bit `cmd_rdata` của lõi `gi`. |
| 125 | <code>                .cmd_err   (cmd_err[gi]),</code> | Nối bit `cmd_err[gi]`. |
| 126 | <code>                .arvalid   (arvalid[gi]),</code> | Nối bit `arvalid[gi]`. |
| 127 | <code>                .arready   (arready[gi]),</code> | Nối bit `arready[gi]`. |
| 128 | <code>                .arid      (arid[gi*ID_W +: ID_W]),</code> | Cắt `arid` của lõi `gi`. |
| 129 | <code>                .araddr    (araddr[gi*ADDR_WIDTH +: ADDR_WIDTH]),</code> | Cắt 32 bit `araddr` của lõi `gi`. |
| 130 | <code>                .arlen     (arlen[gi*8 +: 8]),</code> | Cắt 8 bit `arlen` của lõi `gi`. |
| 131 | <code>                .arsize    (arsize[gi*3 +: 3]),</code> | Cắt 3 bit `arsize` của lõi `gi`. |
| 132 | <code>                .arburst   (arburst[gi*2 +: 2]),</code> | Cắt 2 bit `arburst` của lõi `gi`. |
| 133 | <code>                .arlock    (arlock[gi]),</code> | Nối bit `arlock[gi]`. |
| 134 | <code>                .arcache   (arcache[gi*4 +: 4]),</code> | Cắt 4 bit `arcache` của lõi `gi`. |
| 135 | <code>                .arprot    (arprot[gi*3 +: 3]),</code> | Cắt 3 bit `arprot` của lõi `gi`. |
| 136 | <code>                .arsnoop   (arsnoop[gi*4 +: 4]),</code> | Cắt 4 bit `arsnoop` của lõi `gi`. |
| 137 | <code>                .ardomain  (ardomain[gi*2 +: 2]),</code> | Cắt 2 bit `ardomain` của lõi `gi`. |
| 138 | <code>                .rvalid    (rvalid[gi]),</code> | Nối bit `rvalid[gi]`. |
| 139 | <code>                .rready    (rready[gi]),</code> | Nối bit `rready[gi]`. |
| 140 | <code>                .rid       (rid[gi*ID_W +: ID_W]),</code> | Cắt `rid` của lõi `gi`. |
| 141 | <code>                .rdata     (rdata[gi*DATA_WIDTH +: DATA_WIDTH]),</code> | Cắt 128 bit `rdata` của lõi `gi`. |
| 142 | <code>                .rresp     (rresp[gi*4 +: 4]),</code> | Cắt 4 bit `rresp` của lõi `gi`. |
| 143 | <code>                .rlast     (rlast[gi]),</code> | Nối bit `rlast[gi]`. |
| 144 | <code>                .rack      (rack[gi]),</code> | Nối bit `rack[gi]`. |
| 145 | <code>                .awvalid   (awvalid[gi]),</code> | Nối bit `awvalid[gi]`. |
| 146 | <code>                .awready   (awready[gi]),</code> | Nối bit `awready[gi]`. |
| 147 | <code>                .awid      (awid[gi*ID_W +: ID_W]),</code> | Cắt `awid` của lõi `gi`. |
| 148 | <code>                .awaddr    (awaddr[gi*ADDR_WIDTH +: ADDR_WIDTH]),</code> | Cắt 32 bit `awaddr` của lõi `gi`. |
| 149 | <code>                .awlen     (awlen[gi*8 +: 8]),</code> | Cắt 8 bit `awlen` của lõi `gi`. |
| 150 | <code>                .awsize    (awsize[gi*3 +: 3]),</code> | Cắt 3 bit `awsize` của lõi `gi`. |
| 151 | <code>                .awburst   (awburst[gi*2 +: 2]),</code> | Cắt 2 bit `awburst` của lõi `gi`. |
| 152 | <code>                .awlock    (awlock[gi]),</code> | Nối bit `awlock[gi]`. |
| 153 | <code>                .awcache   (awcache[gi*4 +: 4]),</code> | Cắt 4 bit `awcache` của lõi `gi`. |
| 154 | <code>                .awprot    (awprot[gi*3 +: 3]),</code> | Cắt 3 bit `awprot` của lõi `gi`. |
| 155 | <code>                .awsnoop   (awsnoop[gi*3 +: 3]),</code> | Cắt 3 bit `awsnoop` của lõi `gi`. |
| 156 | <code>                .awdomain  (awdomain[gi*2 +: 2]),</code> | Cắt 2 bit `awdomain` của lõi `gi`. |
| 157 | <code>                .wvalid    (wvalid[gi]),</code> | Nối bit `wvalid[gi]`. |
| 158 | <code>                .wready    (wready[gi]),</code> | Nối bit `wready[gi]`. |
| 159 | <code>                .wdata     (wdata[gi*DATA_WIDTH +: DATA_WIDTH]),</code> | Cắt 128 bit `wdata` của lõi `gi`. |
| 160 | <code>                .wstrb     (wstrb[gi*STRB_WIDTH +: STRB_WIDTH]),</code> | Cắt 16 bit `wstrb` của lõi `gi`. |
| 161 | <code>                .wlast     (wlast[gi]),</code> | Nối bit `wlast[gi]`. |
| 162 | <code>                .bvalid    (bvalid[gi]),</code> | Nối bit `bvalid[gi]`. |
| 163 | <code>                .bready    (bready[gi]),</code> | Nối bit `bready[gi]`. |
| 164 | <code>                .bid       (bid[gi*ID_W +: ID_W]),</code> | Cắt `bid` của lõi `gi`. |
| 165 | <code>                .bresp     (bresp[gi*2 +: 2]),</code> | Cắt 2 bit `bresp` của lõi `gi`. |
| 166 | <code>                .wack      (wack[gi]),</code> | Nối bit `wack[gi]`. |
| 167 | <code>                .acvalid   (acvalid[gi]),</code> | Nối bit `acvalid[gi]`. |
| 168 | <code>                .acready   (acready[gi]),</code> | Nối bit `acready[gi]`. |
| 169 | <code>                .acaddr    (acaddr),</code> | Nối bus `acaddr` dùng chung. |
| 170 | <code>                .acsnoop   (acsnoop),</code> | Nối bus `acsnoop` dùng chung. |
| 171 | <code>                .acprot    (acprot),</code> | Nối bus `acprot` dùng chung. |
| 172 | <code>                .crvalid   (crvalid[gi]),</code> | Nối bit `crvalid[gi]`. |
| 173 | <code>                .crready   (crready[gi]),</code> | Nối bit `crready[gi]`. |
| 174 | <code>                .crresp    (crresp[gi*5 +: 5]),</code> | Cắt 5 bit `crresp` của lõi `gi`. |
| 175 | <code>                .cdvalid   (cdvalid[gi]),</code> | Nối bit `cdvalid[gi]`. |
| 176 | <code>                .cdready   (cdready[gi]),</code> | Nối bit `cdready[gi]`. |
| 177 | <code>                .cddata    (cddata[gi*DATA_WIDTH +: DATA_WIDTH]),</code> | Cắt 128 bit `cddata` của lõi `gi`. |
| 178 | <code>                .cdlast    (cdlast[gi])</code> | Nối bit `cdlast[gi]`. |
| 179 | <code>            );</code> | Kết thúc khởi tạo `u_l1d`. |
| 180 | <code>        end</code> | Kết thúc vòng lặp `for (gi)`. |
| 181 | <code>    endgenerate</code> | Kết thúc khối `generate`. |
| 183 | <code>    ace_directory_controller #(</code> | Khởi tạo bộ điều khiển `ace_directory_controller`: |
| 184 | <code>        .NUM_CORES  (NUM_CORES),</code> | Gán `NUM_CORES`. |
| 185 | <code>        .ADDR_WIDTH (ADDR_WIDTH),</code> | Gán `ADDR_WIDTH`. |
| 186 | <code>        .DATA_WIDTH (DATA_WIDTH),</code> | Gán `DATA_WIDTH`. |
| 187 | <code>        .STRB_WIDTH (STRB_WIDTH),</code> | Gán `STRB_WIDTH`. |
| 188 | <code>        .ID_W       (ID_W)</code> | Gán `ID_W`. |
| 189 | <code>    ) u_dir_ctrl (</code> | Đặt tên instance `u_dir_ctrl`. |
| 190 | <code>        .clk              (clk),</code> | Nối `clk`. |
| 191 | <code>        .rst_n            (rst_n),</code> | Nối `rst_n`. |
| 192 | <code>        .arvalid_i        (arvalid),</code> | Nối `arvalid_i`. |
| 193 | <code>        .arready_o        (arready),</code> | Nối `arready_o`. |
| 194 | <code>        .arid_i           (arid),</code> | Nối `arid_i`. |
| 195 | <code>        .araddr_i         (araddr),</code> | Nối `araddr_i`. |
| 196 | <code>        .arlen_i          (arlen),</code> | Nối `arlen_i`. |
| 197 | <code>        .arsize_i         (arsize),</code> | Nối `arsize_i`. |
| 198 | <code>        .arburst_i        (arburst),</code> | Nối `arburst_i`. |
| 199 | <code>        .arlock_i         (arlock),</code> | Nối `arlock_i`. |
| 200 | <code>        .arcache_i        (arcache),</code> | Nối `arcache_i`. |
| 201 | <code>        .arprot_i         (arprot),</code> | Nối `arprot_i`. |
| 202 | <code>        .arsnoop_i        (arsnoop),</code> | Nối `arsnoop_i`. |
| 203 | <code>        .ardomain_i       (ardomain),</code> | Nối `ardomain_i`. |
| 204 | <code>        .rvalid_o         (rvalid),</code> | Nối `rvalid_o`. |
| 205 | <code>        .rready_i         (rready),</code> | Nối `rready_i`. |
| 206 | <code>        .rid_o            (rid),</code> | Nối `rid_o`. |
| 207 | <code>        .rdata_o          (rdata),</code> | Nối `rdata_o`. |
| 208 | <code>        .rresp_o          (rresp),</code> | Nối `rresp_o`. |
| 209 | <code>        .rlast_o          (rlast),</code> | Nối `rlast_o`. |
| 210 | <code>        .rack_i           (rack),</code> | Nối `rack_i`. |
| 211 | <code>        .awvalid_i        (awvalid),</code> | Nối `awvalid_i`. |
| 212 | <code>        .awready_o        (awready),</code> | Nối `awready_o`. |
| 213 | <code>        .awid_i           (awid),</code> | Nối `awid_i`. |
| 214 | <code>        .awaddr_i         (awaddr),</code> | Nối `awaddr_i`. |
| 215 | <code>        .awlen_i          (awlen),</code> | Nối `awlen_i`. |
| 216 | <code>        .awsize_i         (awsize),</code> | Nối `awsize_i`. |
| 217 | <code>        .awburst_i        (awburst),</code> | Nối `awburst_i`. |
| 218 | <code>        .awlock_i         (awlock),</code> | Nối `awlock_i`. |
| 219 | <code>        .awcache_i        (awcache),</code> | Nối `awcache_i`. |
| 220 | <code>        .awprot_i         (awprot),</code> | Nối `awprot_i`. |
| 221 | <code>        .awsnoop_i        (awsnoop),</code> | Nối `awsnoop_i`. |
| 222 | <code>        .awdomain_i       (awdomain),</code> | Nối `awdomain_i`. |
| 223 | <code>        .wvalid_i         (wvalid),</code> | Nối `wvalid_i`. |
| 224 | <code>        .wready_o         (wready),</code> | Nối `wready_o`. |
| 225 | <code>        .wdata_i          (wdata),</code> | Nối `wdata_i`. |
| 226 | <code>        .wstrb_i          (wstrb),</code> | Nối `wstrb_i`. |
| 227 | <code>        .wlast_i          (wlast),</code> | Nối `wlast_i`. |
| 228 | <code>        .bvalid_o         (bvalid),</code> | Nối `bvalid_o`. |
| 229 | <code>        .bready_i         (bready),</code> | Nối `bready_i`. |
| 230 | <code>        .bid_o            (bid),</code> | Nối `bid_o`. |
| 231 | <code>        .bresp_o          (bresp),</code> | Nối `bresp_o`. |
| 232 | <code>        .wack_i           (wack),</code> | Nối `wack_i`. |
| 233 | <code>        .acvalid_o        (acvalid),</code> | Nối `acvalid_o`. |
| 234 | <code>        .acready_i        (acready),</code> | Nối `acready_i`. |
| 235 | <code>        .acaddr_o         (acaddr),</code> | Nối `acaddr_o`. |
| 236 | <code>        .acsnoop_o        (acsnoop),</code> | Nối `acsnoop_o`. |
| 237 | <code>        .acprot_o         (acprot),</code> | Nối `acprot_o`. |
| 238 | <code>        .crvalid_i        (crvalid),</code> | Nối `crvalid_i`. |
| 239 | <code>        .crready_o        (crready),</code> | Nối `crready_o`. |
| 240 | <code>        .crresp_i         (crresp),</code> | Nối `crresp_i`. |
| 241 | <code>        .cdvalid_i        (cdvalid),</code> | Nối `cdvalid_i`. |
| 242 | <code>        .cdready_o        (cdready),</code> | Nối `cdready_o`. |
| 243 | <code>        .cddata_i         (cddata),</code> | Nối `cddata_i`. |
| 244 | <code>        .cdlast_i         (cdlast),</code> | Nối `cdlast_i`. |
| 245 | <code>        .mem_req_valid_o  (mem_req_valid),</code> | Nối `mem_req_valid_o` xuống memory. |
| 246 | <code>        .mem_req_ready_i  (mem_req_ready),</code> | Nối `mem_req_ready_i` từ memory. |
| 247 | <code>        .mem_req_we_o     (mem_req_we),</code> | Nối `mem_req_we_o` xuống memory. |
| 248 | <code>        .mem_req_addr_o   (mem_req_addr),</code> | Nối `mem_req_addr_o` xuống memory. |
| 249 | <code>        .mem_wvalid_o     (mem_wvalid),</code> | Nối `mem_wvalid_o` xuống memory. |
| 250 | <code>        .mem_wready_i     (mem_wready),</code> | Nối `mem_wready_i` từ memory. |
| 251 | <code>        .mem_wdata_o      (mem_wdata),</code> | Nối `mem_wdata_o` xuống memory. |
| 252 | <code>        .mem_wstrb_o      (mem_wstrb),</code> | Nối `mem_wstrb_o` xuống memory. |
| 253 | <code>        .mem_wlast_o      (mem_wlast),</code> | Nối `mem_wlast_o` xuống memory. |
| 254 | <code>        .mem_rvalid_i     (mem_rvalid),</code> | Nối `mem_rvalid_i` từ memory. |
| 255 | <code>        .mem_rready_o     (mem_rready),</code> | Nối `mem_rready_o` xuống memory. |
| 256 | <code>        .mem_rdata_i      (mem_rdata),</code> | Nối `mem_rdata_i` từ memory. |
| 257 | <code>        .mem_rlast_i      (mem_rlast),</code> | Nối `mem_rlast_i` từ memory. |
| 258 | <code>        .protocol_fault_o (protocol_fault_o)</code> | Đưa cờ lỗi sticky `protocol_fault_o` thẳng ra chân top. |
| 259 | <code>    );</code> | Kết thúc khởi tạo `u_dir_ctrl`. |
| 261 | <code>    backing_line_mem #(</code> | Khởi tạo bộ nhớ chính `backing_line_mem`: |
| 262 | <code>        .ADDR_WIDTH (ADDR_WIDTH),</code> | Gán `ADDR_WIDTH`. |
| 263 | <code>        .DATA_WIDTH (DATA_WIDTH),</code> | Gán `DATA_WIDTH`. |
| 264 | <code>        .STRB_WIDTH (STRB_WIDTH)</code> | Gán `STRB_WIDTH`. |
| 265 | <code>    ) u_mem (</code> | Đặt tên instance `u_mem`. |
| 266 | <code>        .clk       (clk),</code> | Nối `clk`. |
| 267 | <code>        .rst_n     (rst_n),</code> | Nối `rst_n`. |
| 268 | <code>        .req_valid (mem_req_valid),</code> | Nối `req_valid`. |
| 269 | <code>        .req_ready (mem_req_ready),</code> | Nối `req_ready`. |
| 270 | <code>        .req_we    (mem_req_we),</code> | Nối `req_we`. |
| 271 | <code>        .req_addr  (mem_req_addr),</code> | Nối `req_addr`. |
| 272 | <code>        .wvalid    (mem_wvalid),</code> | Nối `wvalid`. |
| 273 | <code>        .wready    (mem_wready),</code> | Nối `wready`. |
| 274 | <code>        .wdata     (mem_wdata),</code> | Nối `wdata`. |
| 275 | <code>        .wstrb     (mem_wstrb),</code> | Nối `wstrb`. |
| 276 | <code>        .wlast     (mem_wlast),</code> | Nối `wlast`. |
| 277 | <code>        .rvalid    (mem_rvalid),</code> | Nối `rvalid`. |
| 278 | <code>        .rready    (mem_rready),</code> | Nối `rready`. |
| 279 | <code>        .rdata     (mem_rdata),</code> | Nối `rdata`. |
| 280 | <code>        .rlast     (mem_rlast)</code> | Nối `rlast`. |
| 281 | <code>    );</code> | Kết thúc khởi tạo `u_mem`. |
| 283 | <code>endmodule</code> | Kết thúc module `ace_moesi_system_top`. |

---

## 6. ace_l1d_agent.v — Bộ nhớ đệm L1D 4-way 16-set (4 KiB, MOESI 5 trạng thái)

**Đường dẫn:** `rtl/cache/ace_l1d_agent.v` (793 dòng)

**Tóm tắt:** Mỗi lõi sở hữu 1 `ace_l1d_agent`: **4 way × 16 set × 64 byte = 4,096 byte (4 KiB)**, thay thế bằng **Tree-PLRU 3-bit**, 5 trạng thái **MOESI** (`I=0, S=1, E=2, O=3, M=4`). Mảng dữ liệu chia thành **4 bank M9K × 32-bit** (`data_b0..b3`, mỗi bank 256 word vì `4 way × 16 set × 4 beat = 256`). Gửi **`Evict` tường minh** khi thay thế dòng sạch (`S`/`E`) để duy trì bao hàm hai chiều với sparse directory. Có 2 FSM chạy song song: **Master FSM** (`M_*`, 13 trạng thái) và **Snoop FSM** (`SN_*`, 5 trạng thái).

### Thầy hay hỏi gì ở file này?

- **Tại sao `addr[5:4]` là `p_beat`, `addr[3:2]` là `p_lane`, `addr[1:0]` bỏ qua?** 1 cache line `64B` = `4` beat × `16` byte. Bit `[1:0]` chọn byte trong word 32-bit (cổng CPU chỉ đọc/ghi word 32-bit căn lề 4B). Bit `[3:2]` chọn word `0..3` trong 1 beat 128-bit (`p_lane` -> bank `data_b0..b3`). Bit `[5:4]` chọn beat `0..3` trong line 64B (`p_beat`). Bit `[9:6]` chọn set `0..15` (`INDEX_BITS=4`). Bit `[31:10]` là tag `22` bit.
- **Tại sao dùng `m_ram_busy_c` khóa `acready`?** Vì 4 bank BRAM `data_b0..b3` là single-port (dùng chung cho cả Master và Snoop để tiết kiệm RAM). Thay vì khóa `acready` suốt lúc chờ bus (dễ deadlock!), nó chỉ hạ `acready=0` đúng vào những chu kỳ Master đang thật sự đọc/ghi BRAM.
- **`cu_keep_data_c` và `p_still_valid_c` chống race gì?** Khi L1D giữ `S`/`O` và gửi `CleanUnique` lên controller, trong lúc chờ có thể lõi khác đã kịp snoop-invalidate mất dòng đó (`p_cur_st_c` về `CL_I`). Ở `m_beat==0` của `R`, `p_still_valid_c` kiểm tra dòng còn hợp lệ không: nếu còn và `!cur_rdirty_c` thì giữ nguyên dữ liệu local (không lấy `rdata` rỗng ghi đè); nếu đã bị mất hoặc có `PassDirty=1` thì nhận line mới từ `rdata`!
- **Các lưu ý nhỏ / edge case nếu thầy soi kỹ code:**
  1. Dòng 208 có biến `m_pway_st_c_idx` khai báo dư không dùng.
  2. Cảnh báo `vsim-8233` (`Index xxxx`) trong `all_sim.log` lúc `0 ps` đến từ dòng 196-205 & 246-253 khi `p_addr`/`acaddr` chưa reset; sau khi `rst_n` lên 1 chạy hoàn toàn bình thường.
  3. Dòng 322-325 (`m_ram_busy_c`) chưa chặn `M_B_WAIT && bvalid`, nên về lý thuyết nếu đúng chu kỳ nhận `bvalid` của Evict/WB mà có snoop khớp tag chen vào, nhánh ưu tiên snoop ở dòng 465 sẽ đè lệnh `st_we_c = CL_I` của `M_B_WAIT` (nếu là snoop `MakeInvalid`/`CleanInvalid` thì vẫn về `CL_I`).

### Giải thích từng dòng

| Dòng | Code | Giải thích |
| :---: | :--- | :--- |
| 1 | <code>`timescale 1ns/1ps</code> | Đơn vị thời gian mô phỏng `1ns/1ps`. |
| 3 | <code>// Coherent 4-Way 16-Set 64B-Line L1D Cache Agent (AMBA 4 ACE Master + 5-State MOESI).</code> | Ghi chú: L1D 4-way 16-set, line 64B, AMBA 4 ACE master + MOESI 5 trạng thái. |
| 4 | <code>// - Data array stored in 4x32-bit synchronous M9K BRAM lanes (zero data FFs).</code> | Dữ liệu lưu trong 4 bank M9K × 32-bit (không tốn FF lưu data). |
| 5 | <code>// - Enforces bidirectional sparse-directory inclusion via explicit Evict on clean replacement.</code> | Đảm bảo bao hàm hai chiều với sparse directory bằng `Evict` tường minh khi thay line sạch. |
| 6 | <code>module ace_l1d_agent #(</code> | Khai báo module `ace_l1d_agent`. |
| 7 | <code>    parameter ADDR_WIDTH  = 32,</code> | `ADDR_WIDTH = 32` bit. |
| 8 | <code>    parameter DATA_WIDTH  = 128,</code> | `DATA_WIDTH = 128` bit/beat. |
| 9 | <code>    parameter STRB_WIDTH  = 16,</code> | `STRB_WIDTH = 16` bit/beat. |
| 10 | <code>    parameter ID_W        = 1,</code> | `ID_W = 1` bit (buộc bằng `0`). |
| 11 | <code>    parameter CPU_DATA_W  = 32,</code> | `CPU_DATA_W = 32` bit (1 word). |
| 12 | <code>    parameter OFFSET_BITS = 6,</code> | `OFFSET_BITS = 6` (`2^6 = 64B` / cache line). |
| 13 | <code>    parameter INDEX_BITS  = 4,</code> | `INDEX_BITS = 4` (`2^4 = 16` set). |
| 14 | <code>    parameter SETS        = 16,</code> | `SETS = 16` set (4 way × 16 set × 64B = `4 KiB` / lõi). |
| 15 | <code>    parameter TAG_W       = ADDR_WIDTH - OFFSET_BITS - INDEX_BITS</code> | `TAG_W = 32 - 6 - 4 = 22` bit. |
| 16 | <code>)(</code> | Đóng tham số, mở cổng. |
| 17 | <code>    input  wire                    clk,</code> | Clock hệ thống. |
| 18 | <code>    input  wire                    rst_n,</code> | Reset tích cực thấp. |
| 20 | <code>    // ---- CPU / BIST 32-bit Command Port -----------------------------------</code> | Giao diện lệnh 32-bit phía CPU / BIST: |
| 21 | <code>    input  wire                    cmd_valid,</code> | `cmd_valid`: CPU/BIST báo có lệnh mới. |
| 22 | <code>    output wire                    cmd_ready,</code> | `cmd_ready`: L1D sẵn sàng nhận lệnh mới. |
| 23 | <code>    input  wire [2:0]              cmd_op,      // 0=Read, 1=ReadUnique, 2=Write32, 3=Evict</code> | `cmd_op`: `0=Read`, `1=ReadUnique`, `2=Write32`, `3=Evict`. |
| 24 | <code>    input  wire [ADDR_WIDTH-1:0]   cmd_addr,</code> | `cmd_addr`: địa chỉ byte 32-bit. |
| 25 | <code>    input  wire [CPU_DATA_W-1:0]   cmd_wdata,</code> | `cmd_wdata`: dữ liệu ghi 32-bit. |
| 26 | <code>    output reg                     cmd_done,</code> | `cmd_done`: xung 1 chu kỳ báo xong lệnh. |
| 27 | <code>    output reg  [CPU_DATA_W-1:0]   cmd_rdata,</code> | `cmd_rdata`: dữ liệu đọc trả về (hoặc echo `p_wdata` khi ghi). |
| 28 | <code>    output reg                     cmd_err,</code> | `cmd_err`: báo lỗi từ `RRESP`/`BRESP` khác `OKAY`. |
| 30 | <code>    // ---- AR Channel -------------------------------------------------------</code> | Kênh AR (L1D là master phát yêu cầu đọc/upgrade): |
| 31 | <code>    output reg                     arvalid,</code> | `arvalid`. |
| 32 | <code>    input  wire                    arready,</code> | `arready`. |
| 33 | <code>    output wire [ID_W-1:0]         arid,</code> | `arid` (luôn `0`). |
| 34 | <code>    output reg  [ADDR_WIDTH-1:0]   araddr,</code> | `araddr` (luôn căn lề 64B). |
| 35 | <code>    output wire [7:0]              arlen,</code> | `arlen` (luôn `3` = 4 beat). |
| 36 | <code>    output wire [2:0]              arsize,</code> | `arsize` (luôn `4` = 16 byte/beat). |
| 37 | <code>    output wire [1:0]              arburst,</code> | `arburst` (luôn `2'b01` = `INCR`). |
| 38 | <code>    output wire                    arlock,</code> | `arlock` (luôn `0`). |
| 39 | <code>    output wire [3:0]              arcache,</code> | `arcache` (luôn `4'b1111` = WB/RWA). |
| 40 | <code>    output wire [2:0]              arprot,</code> | `arprot` (luôn `3'b000`). |
| 41 | <code>    output reg  [3:0]              arsnoop,</code> | `arsnoop`: `ReadShared`, `ReadUnique`, hoặc `CleanUnique`. |
| 42 | <code>    output wire [1:0]              ardomain,</code> | `ardomain`: luôn `2'b10` (Outer Shareable). |
| 44 | <code>    // ---- R Channel + RACK -------------------------------------------------</code> | Kênh R + `RACK`: |
| 45 | <code>    input  wire                    rvalid,</code> | `rvalid`. |
| 46 | <code>    output reg                     rready,</code> | `rready`. |
| 47 | <code>    input  wire [ID_W-1:0]         rid,</code> | `rid` (không dùng do `ID=0`). |
| 48 | <code>    input  wire [DATA_WIDTH-1:0]   rdata,</code> | `rdata` 128-bit/beat. |
| 49 | <code>    input  wire [3:0]              rresp,</code> | `rresp[3:0]` = `{IsShared, PassDirty, Resp[1:0]}`. |
| 50 | <code>    input  wire                    rlast,</code> | `rlast`. |
| 51 | <code>    output reg                     rack,</code> | `rack` (bắt tay xác nhận kết thúc đọc chuẩn ACE). |
| 53 | <code>    // ---- AW Channel -------------------------------------------------------</code> | Kênh AW (`WriteBack` / `Evict`): |
| 54 | <code>    output reg                     awvalid,</code> | `awvalid`. |
| 55 | <code>    input  wire                    awready,</code> | `awready`. |
| 56 | <code>    output wire [ID_W-1:0]         awid,</code> | `awid` (luôn `0`). |
| 57 | <code>    output reg  [ADDR_WIDTH-1:0]   awaddr,</code> | `awaddr` (địa chỉ line 64B). |
| 58 | <code>    output wire [7:0]              awlen,</code> | `awlen` (luôn `3`). |
| 59 | <code>    output wire [2:0]              awsize,</code> | `awsize` (luôn `4`). |
| 60 | <code>    output wire [1:0]              awburst,</code> | `awburst` (luôn `2'b01`). |
| 61 | <code>    output wire                    awlock,</code> | `awlock` (luôn `0`). |
| 62 | <code>    output wire [3:0]              awcache,</code> | `awcache` (luôn `4'b1111`). |
| 63 | <code>    output wire [2:0]              awprot,</code> | `awprot` (luôn `3'b000`). |
| 64 | <code>    output reg  [2:0]              awsnoop,</code> | `awsnoop`: `WriteBack (011)` hoặc `Evict (100)`. |
| 65 | <code>    output wire [1:0]              awdomain,</code> | `awdomain`: luôn `2'b10` (Outer Shareable). |
| 67 | <code>    // ---- W Channel --------------------------------------------------------</code> | Kênh W (4 beat dữ liệu `WriteBack`): |
| 68 | <code>    output reg                     wvalid,</code> | `wvalid`. |
| 69 | <code>    input  wire                    wready,</code> | `wready`. |
| 70 | <code>    output reg  [DATA_WIDTH-1:0]   wdata,</code> | `wdata` 128-bit. |
| 71 | <code>    output wire [STRB_WIDTH-1:0]   wstrb,</code> | `wstrb` (luôn `16'hFFFF` khi WriteBack cả line). |
| 72 | <code>    output reg                     wlast,</code> | `wlast`. |
| 74 | <code>    // ---- B Channel + WACK -------------------------------------------------</code> | Kênh B + `WACK`: |
| 75 | <code>    input  wire                    bvalid,</code> | `bvalid`. |
| 76 | <code>    output reg                     bready,</code> | `bready`. |
| 77 | <code>    input  wire [ID_W-1:0]         bid,</code> | `bid`. |
| 78 | <code>    input  wire [1:0]              bresp,</code> | `bresp[1:0]`. |
| 79 | <code>    output reg                     wack,</code> | `wack`. |
| 81 | <code>    // ---- AC Channel -------------------------------------------------------</code> | Kênh AC (L1D nhận snoop từ controller): |
| 82 | <code>    input  wire                    acvalid,</code> | `acvalid`. |
| 83 | <code>    output wire                    acready,</code> | `acready`. |
| 84 | <code>    input  wire [ADDR_WIDTH-1:0]   acaddr,</code> | `acaddr`. |
| 85 | <code>    input  wire [3:0]              acsnoop,</code> | `acsnoop`. |
| 86 | <code>    input  wire [2:0]              acprot,</code> | `acprot`. |
| 88 | <code>    // ---- CR Channel -------------------------------------------------------</code> | Kênh CR (L1D trả phản hồi snoop): |
| 89 | <code>    output reg                     crvalid,</code> | `crvalid`. |
| 90 | <code>    input  wire                    crready,</code> | `crready`. |
| 91 | <code>    output reg  [4:0]              crresp,</code> | `crresp[4:0]` = `{WasUnique, IsShared, PassDirty, Error, DataTransfer}`. |
| 93 | <code>    // ---- CD Channel -------------------------------------------------------</code> | Kênh CD (L1D gửi 4 beat dữ liệu snoop): |
| 94 | <code>    output reg                     cdvalid,</code> | `cdvalid`. |
| 95 | <code>    input  wire                    cdready,</code> | `cdready`. |
| 96 | <code>    output reg  [DATA_WIDTH-1:0]   cddata,</code> | `cddata` 128-bit. |
| 97 | <code>    output reg                     cdlast</code> | `cdlast`. |
| 98 | <code>);</code> | Đóng danh sách cổng. |
| 100 | <code>    // ---- MOESI &amp; AMBA 4 ACE Encodings -------------------------------------</code> | Mã hóa 5 trạng thái MOESI (lưu ý: khác mã hóa dùng trong `tb_ace_directory_controller.v`!): |
| 101 | <code>    localparam [2:0] CL_I = 3'd0;</code> | `CL_I = 0` (Invalid). |
| 102 | <code>    localparam [2:0] CL_S = 3'd1;</code> | `CL_S = 1` (Shared, sạch, có thể nhiều lõi giữ). |
| 103 | <code>    localparam [2:0] CL_E = 3'd2;</code> | `CL_E = 2` (Exclusive, sạch, chỉ mình lõi này giữ -> được phép ghi im lặng lên `M`). |
| 104 | <code>    localparam [2:0] CL_O = 3'd3;</code> | `CL_O = 3` (Owned, dirty, vẫn chia sẻ với lõi khác -> phải trả `CD` khi bị snoop và `WriteBack` khi bị đuổi). |
| 105 | <code>    localparam [2:0] CL_M = 3'd4;</code> | `CL_M = 4` (Modified, dirty, độc quyền). |
| 107 | <code>    localparam [3:0] ARSNOOP_READ_SHARED   = 4'b0001;</code> | `ARSNOOP_READ_SHARED = 4'b0001`. |
| 108 | <code>    localparam [3:0] ARSNOOP_READ_UNIQUE   = 4'b0111;</code> | `ARSNOOP_READ_UNIQUE = 4'b0111`. |
| 109 | <code>    localparam [3:0] ARSNOOP_CLEAN_UNIQUE  = 4'b1011;</code> | `ARSNOOP_CLEAN_UNIQUE = 4'b1011`. |
| 110 | <code>    localparam [2:0] AWSNOOP_WRITE_BACK    = 3'b011;</code> | `AWSNOOP_WRITE_BACK = 3'b011`. |
| 111 | <code>    localparam [2:0] AWSNOOP_EVICT         = 3'b100;</code> | `AWSNOOP_EVICT = 3'b100`. |
| 112 | <code>    localparam [3:0] ACSNOOP_READ_SHARED   = 4'b0001;</code> | `ACSNOOP_READ_SHARED = 4'b0001`. |
| 113 | <code>    localparam [3:0] ACSNOOP_READ_UNIQUE   = 4'b0111;</code> | `ACSNOOP_READ_UNIQUE = 4'b0111`. |
| 114 | <code>    localparam [3:0] ACSNOOP_CLEAN_INVALID = 4'b1001;</code> | `ACSNOOP_CLEAN_INVALID = 4'b1001`. |
| 115 | <code>    localparam [3:0] ACSNOOP_MAKE_INVALID  = 4'b1101;</code> | `ACSNOOP_MAKE_INVALID = 4'b1101`. |
| 116 | <code>    localparam [1:0] DOMAIN_OUTER_SH       = 2'b10;</code> | `DOMAIN_OUTER_SH = 2'b10`. |
| 117 | <code>    localparam [3:0] CACHE_WB_RWA          = 4'b1111;</code> | `CACHE_WB_RWA = 4'b1111`. |
| 119 | <code>    // ---- State, Tag, and 3-bit Tree-PLRU Arrays ---------------------------</code> | Mảng trạng thái MOESI, Tag và Tree-PLRU của 4 way × 16 set: |
| 120 | <code>    reg [2:0]         st_w0   [0:SETS-1];</code> | Trạng thái MOESI 3-bit way 0 (16 set). |
| 121 | <code>    reg [2:0]         st_w1   [0:SETS-1];</code> | Trạng thái way 1. |
| 122 | <code>    reg [2:0]         st_w2   [0:SETS-1];</code> | Trạng thái way 2. |
| 123 | <code>    reg [2:0]         st_w3   [0:SETS-1];</code> | Trạng thái way 3. |
| 124 | <code>    reg [TAG_W-1:0]   tag_w0  [0:SETS-1];</code> | Tag 22-bit way 0 (không reset để tối ưu FF/LUTRAM). |
| 125 | <code>    reg [TAG_W-1:0]   tag_w1  [0:SETS-1];</code> | Tag way 1. |
| 126 | <code>    reg [TAG_W-1:0]   tag_w2  [0:SETS-1];</code> | Tag way 2. |
| 127 | <code>    reg [TAG_W-1:0]   tag_w3  [0:SETS-1];</code> | Tag way 3. |
| 128 | <code>    reg [2:0]         plru    [0:SETS-1];</code> | Tree-PLRU 3-bit cho 16 set (`16×3 = 48` FF/lõi). |
| 130 | <code>    // ---- 4x32-bit Synchronous BRAM Data Banks (64 lines x 4 beats = 256) --</code> | 4 bank dữ liệu M9K × 32-bit (tổng `4 × 256 × 32b = 32,768 bit = 4 KiB`/lõi): |
| 131 | <code>    reg [CPU_DATA_W-1:0] data_b0 [0:SETS*16-1];</code> | Bank word `0` (`byte 0..3` của mỗi beat 128-bit); địa chỉ `8` bit = `{way[1:0], set[3:0], beat[1:0]}` -> `256` hàng. |
| 132 | <code>    reg [CPU_DATA_W-1:0] data_b1 [0:SETS*16-1];</code> | Bank word `1` (`byte 4..7`). |
| 133 | <code>    reg [CPU_DATA_W-1:0] data_b2 [0:SETS*16-1];</code> | Bank word `2` (`byte 8..11`). |
| 134 | <code>    reg [CPU_DATA_W-1:0] data_b3 [0:SETS*16-1];</code> | Bank word `3` (`byte 12..15`). |
| 136 | <code>    // ---- FSM Definitions --------------------------------------------------</code> | Khai báo trạng thái Master FSM (13 trạng thái) và Snoop FSM (5 trạng thái): |
| 137 | <code>    localparam [3:0] M_IDLE     = 4'd0;</code> | `M_IDLE (0)`: chờ lệnh từ CPU/BIST. |
| 138 | <code>    localparam [3:0] M_CHK      = 4'd1;</code> | `M_CHK (1)`: kiểm tra hit/miss và chọn nhánh hit/upgrade/evict/refill. |
| 139 | <code>    localparam [3:0] M_HIT_RD0  = 4'd2;</code> | `M_HIT_RD0 (2)`: đợi 1 nhịp đọc đồng bộ BRAM khi hit đọc. |
| 140 | <code>    localparam [3:0] M_HIT_RD   = 4'd3;</code> | `M_HIT_RD (3)`: chốt `ram_word_c` ra `cmd_rdata`, báo `cmd_done`. |
| 141 | <code>    localparam [3:0] M_HIT_WR   = 4'd4;</code> | `M_HIT_WR (4)`: ghi 1 word vào BRAM khi hit `M`/`E`, báo `cmd_done`. |
| 142 | <code>    localparam [3:0] M_AR_WAIT  = 4'd5;</code> | `M_AR_WAIT (5)`: chờ `arready`. |
| 143 | <code>    localparam [3:0] M_R_WAIT   = 4'd6;</code> | `M_R_WAIT (6)`: nhận 4 beat đọc từ kênh R và nạp vào BRAM (hoặc giữ local khi `CleanUnique`). |
| 144 | <code>    localparam [3:0] M_RACK     = 4'd7;</code> | `M_RACK (7)`: gửi xung `rack`, chốt dữ liệu nếu `p_fetch_rdata=1`, báo `cmd_done`. |
| 145 | <code>    localparam [3:0] M_AW_WAIT  = 4'd8;</code> | `M_AW_WAIT (8)`: chờ `awready` cho `WriteBack` hoặc `Evict`. |
| 146 | <code>    localparam [3:0] M_WB_RD    = 4'd9;</code> | `M_WB_RD (9)`: lấy dữ liệu beat từ thanh ghi ngõ ra BRAM đẩy lên `wdata`. |
| 147 | <code>    localparam [3:0] M_W_WAIT   = 4'd10;</code> | `M_W_WAIT (10)`: chờ `wready`, nạp địa chỉ beat kế cho BRAM. |
| 148 | <code>    localparam [3:0] M_B_WAIT   = 4'd11;</code> | `M_B_WAIT (11)`: chờ `bvalid` từ controller. |
| 149 | <code>    localparam [3:0] M_WACK     = 4'd12;</code> | `M_WACK (12)`: gửi xung `wack`, xong thì quay lại `AR` (nếu miss cần refill) hoặc `M_IDLE`. |
| 151 | <code>    localparam [2:0] SN_IDLE   = 3'd0;</code> | `SN_IDLE (0)`: chờ yêu cầu `AC` từ controller. |
| 152 | <code>    localparam [2:0] SN_CR     = 3'd1;</code> | `SN_CR (1)`: chờ gửi xong `CR` (khi không phải gửi `CD`). |
| 153 | <code>    localparam [2:0] SN_RD0    = 3'd2;</code> | `SN_RD0 (2)`: đợi 1 nhịp đọc BRAM cho beat 0 của `CD`. |
| 154 | <code>    localparam [2:0] SN_RD     = 3'd3;</code> | `SN_RD (3)`: chốt 128-bit từ BRAM vào `cddata` và bật `cdvalid`. |
| 155 | <code>    localparam [2:0] SN_CD     = 3'd4;</code> | `SN_CD (4)`: chờ `cdready`, chuẩn bị địa chỉ beat kế cho BRAM. |
| 157 | <code>    reg [3:0] m_state;</code> | Thanh ghi trạng thái Master FSM. |
| 158 | <code>    reg [2:0] sn_state;</code> | Thanh ghi trạng thái Snoop FSM. |
| 160 | <code>    // Master transaction context</code> | Thanh ghi ngữ cảnh lệnh Master: |
| 161 | <code>    reg [2:0]            p_op;</code> | Opcode lệnh CPU/BIST (`0..3`). |
| 162 | <code>    reg [ADDR_WIDTH-1:0] p_addr;</code> | Địa chỉ lệnh 32-bit. |
| 163 | <code>    reg [CPU_DATA_W-1:0] p_wdata;</code> | Dữ liệu ghi 32-bit. |
| 164 | <code>    reg [1:0]            p_way;</code> | Way đang thao tác (hit hoặc victim). |
| 165 | <code>    reg [1:0]            m_beat;</code> | Bộ đếm beat 2-bit (`0..3`). |
| 166 | <code>    reg                  p_need_refill;</code> | `1` nếu sau khi `WriteBack`/`Evict` victim xong phải quay lại phát `AR` nạp dòng mới (miss). |
| 167 | <code>    reg                  p_hit_kept;</code> | `1` nếu `CleanUnique` đang hy vọng giữ lại dữ liệu local (`S`/`O`) không bị snoop xóa mất. |
| 168 | <code>    reg                  p_rerr;</code> | Chốt lỗi `RRESP[1:0] != OKAY` trong suốt 4 beat. |
| 169 | <code>    reg                  p_rdirty;</code> | Chốt bit `PassDirty` (`rresp[2]`) từ beat 0 của kênh R. |
| 170 | <code>    reg                  p_fetch_rdata;</code> | `1` nếu lệnh `ReadUnique` qua `CleanUnique` giữ data local nên phải đọc lại word từ BRAM ở `M_RACK`. |
| 172 | <code>    assign arid     = {ID_W{1'b0}};</code> | Gán cố định các thuộc tính AR theo `Control.txt`: `arid=0`, |
| 173 | <code>    assign arlen    = 8'd3;</code> | `arlen=3` (4 beat), |
| 174 | <code>    assign arsize   = 3'd4;</code> | `arsize=4` (16 byte/beat), |
| 175 | <code>    assign arburst  = 2'b01;</code> | `arburst=2'b01` (`INCR`), |
| 176 | <code>    assign arlock   = 1'b0;</code> | `arlock=0`, |
| 177 | <code>    assign arcache  = CACHE_WB_RWA;</code> | `arcache=4'b1111` (WB/RWA), |
| 178 | <code>    assign arprot   = 3'b000;</code> | `arprot=0`, |
| 179 | <code>    assign ardomain = DOMAIN_OUTER_SH;</code> | `ardomain=2'b10` (Outer Shareable). |
| 180 | <code>    assign awid     = {ID_W{1'b0}};</code> | Gán cố định thuộc tính AW tương tự: `awid=0`, |
| 181 | <code>    assign awlen    = 8'd3;</code> | `awlen=3`, |
| 182 | <code>    assign awsize   = 3'd4;</code> | `awsize=4`, |
| 183 | <code>    assign awburst  = 2'b01;</code> | `awburst=2'b01`, |
| 184 | <code>    assign awlock   = 1'b0;</code> | `awlock=0`, |
| 185 | <code>    assign awcache  = CACHE_WB_RWA;</code> | `awcache=4'b1111`, |
| 186 | <code>    assign awprot   = 3'b000;</code> | `awprot=0`, |
| 187 | <code>    assign awdomain = DOMAIN_OUTER_SH;</code> | `awdomain=2'b10`. |
| 188 | <code>    assign wstrb    = {STRB_WIDTH{1'b1}};</code> | `wstrb` luôn `16'hFFFF` (ghi trả nguyên line 64B khi WriteBack). |
| 190 | <code>    wire [INDEX_BITS-1:0] p_set  = p_addr[OFFSET_BITS +: INDEX_BITS];</code> | Tách trường địa chỉ `p_addr`: `p_set = [9:6]` (16 set), |
| 191 | <code>    wire [TAG_W-1:0]      p_tag  = p_addr[ADDR_WIDTH-1 : OFFSET_BITS + INDEX_BITS];</code> | `p_tag = [31:10]` (22 bit), |
| 192 | <code>    wire [1:0]            p_beat = p_addr[5:4];</code> | `p_beat = [5:4]` (chọn beat `0..3` trong line 64B), |
| 193 | <code>    wire [1:0]            p_lane = p_addr[3:2];</code> | `p_lane = [3:2]` (chọn word `0..3` trong beat 128-bit). |
| 195 | <code>    // Master lookup decode on p_set</code> | Giải mã tra cứu tổ hợp trên `p_set` cho Master: |
| 196 | <code>    wire [2:0] m_st0 = st_w0[p_set];</code> | Trạng thái way 0 tại `p_set` (cảnh báo `vsim-8233` ở `0 ps` do `p_addr` chưa reset). |
| 197 | <code>    wire [2:0] m_st1 = st_w1[p_set];</code> | Trạng thái way 1. |
| 198 | <code>    wire [2:0] m_st2 = st_w2[p_set];</code> | Trạng thái way 2. |
| 199 | <code>    wire [2:0] m_st3 = st_w3[p_set];</code> | Trạng thái way 3. |
| 200 | <code>    wire       m_h0  = (m_st0 != CL_I) &amp;&amp; (tag_w0[p_set] == p_tag);</code> | Kiểm tra hit way 0 (`!= CL_I` và tag khớp). |
| 201 | <code>    wire       m_h1  = (m_st1 != CL_I) &amp;&amp; (tag_w1[p_set] == p_tag);</code> | Kiểm tra hit way 1. |
| 202 | <code>    wire       m_h2  = (m_st2 != CL_I) &amp;&amp; (tag_w2[p_set] == p_tag);</code> | Kiểm tra hit way 2. |
| 203 | <code>    wire       m_h3  = (m_st3 != CL_I) &amp;&amp; (tag_w3[p_set] == p_tag);</code> | Kiểm tra hit way 3. |
| 204 | <code>    wire       m_hit = m_h0 &#124; m_h1 &#124; m_h2 &#124; m_h3;</code> | `m_hit = 1` nếu bất kỳ way nào hit. |
| 205 | <code>    wire [2:0] m_pl  = plru[p_set];</code> | Đọc 3 bit Tree-PLRU tại `p_set`. |
| 206 | <code>    wire [1:0] m_plru_vic = m_pl[0] ? (m_pl[2] ? 2'd3 : 2'd2) : (m_pl[1] ? 2'd1 : 2'd0);</code> | Giải mã way nạn nhân theo Tree-PLRU 3-bit. |
| 208 | <code>    reg [1:0]       m_hit_way_c, m_vic_way_c, m_pway_st_c_idx;</code> | Biến tổ hợp chọn way hit/victim (chú ý: `m_pway_st_c_idx` khai báo dư, chưa dùng). |
| 209 | <code>    reg [2:0]       m_hit_st_c,  m_vic_st_c,  p_cur_st_c;</code> | Biến tổ hợp trạng thái way hit/victim/hiện tại (`p_way`). |
| 210 | <code>    reg [TAG_W-1:0] m_vic_tag_c, p_cur_tag_c;</code> | Biến tổ hợp tag victim/hiện tại. |
| 212 | <code>    always @* begin</code> | Khối tổ hợp lấy thông tin way hit, victim và way `p_way` hiện tại: |
| 213 | <code>        if      (m_h0) begin m_hit_way_c = 2'd0; m_hit_st_c = m_st0; end</code> | Nếu hit way 0 -> lấy way 0 và `m_st0`. |
| 214 | <code>        else if (m_h1) begin m_hit_way_c = 2'd1; m_hit_st_c = m_st1; end</code> | Nếu hit way 1. |
| 215 | <code>        else if (m_h2) begin m_hit_way_c = 2'd2; m_hit_st_c = m_st2; end</code> | Nếu hit way 2. |
| 216 | <code>        else           begin m_hit_way_c = 2'd3; m_hit_st_c = m_st3; end</code> | Còn lại là way 3. |
| 218 | <code>        if      (m_st0 == CL_I) m_vic_way_c = 2'd0;</code> | Chọn victim: ưu tiên way trống `CL_I` (way 0 trước), |
| 219 | <code>        else if (m_st1 == CL_I) m_vic_way_c = 2'd1;</code> | way 1 nếu trống, |
| 220 | <code>        else if (m_st2 == CL_I) m_vic_way_c = 2'd2;</code> | way 2 nếu trống, |
| 221 | <code>        else if (m_st3 == CL_I) m_vic_way_c = 2'd3;</code> | way 3 nếu trống, |
| 222 | <code>        else                    m_vic_way_c = m_plru_vic;</code> | không còn way trống mới dùng `m_plru_vic`. |
| 224 | <code>        case (m_vic_way_c)</code> | Mux lấy trạng thái và tag của `m_vic_way_c`: |
| 225 | <code>            2'd0: begin m_vic_st_c = m_st0; m_vic_tag_c = tag_w0[p_set]; end</code> | Way 0. |
| 226 | <code>            2'd1: begin m_vic_st_c = m_st1; m_vic_tag_c = tag_w1[p_set]; end</code> | Way 1. |
| 227 | <code>            2'd2: begin m_vic_st_c = m_st2; m_vic_tag_c = tag_w2[p_set]; end</code> | Way 2. |
| 228 | <code>            2'd3: begin m_vic_st_c = m_st3; m_vic_tag_c = tag_w3[p_set]; end</code> | Way 3. |
| 229 | <code>        endcase</code> | Kết thúc khối `case`. |
| 231 | <code>        case (p_way)</code> | Way 0. |
| 232 | <code>            2'd0: begin p_cur_st_c = m_st0; p_cur_tag_c = tag_w0[p_set]; end</code> | Way 1. |
| 233 | <code>            2'd1: begin p_cur_st_c = m_st1; p_cur_tag_c = tag_w1[p_set]; end</code> | Way 2. |
| 234 | <code>            2'd2: begin p_cur_st_c = m_st2; p_cur_tag_c = tag_w2[p_set]; end</code> | Way 3. |
| 235 | <code>            2'd3: begin p_cur_st_c = m_st3; p_cur_tag_c = tag_w3[p_set]; end</code> | Kết thúc `case (p_way)`. |
| 236 | <code>        endcase</code> | Kết thúc `always @*`. |
| 237 | <code>    end</code> | Kết thúc khối `begin ... end`. |
| 239 | <code>    // ---- Snoop Context &amp; Combinational Lookup ----------------------------</code> | Ngữ cảnh và tra cứu tổ hợp phía Snoop: |
| 240 | <code>    reg [1:0]            sn_way;</code> | Way đang bị snoop. |
| 241 | <code>    reg [INDEX_BITS-1:0] sn_set_reg;</code> | Chốt set đang bị snoop. |
| 242 | <code>    reg [1:0]            sn_beat;</code> | Bộ đếm beat `CD` (`0..3`). |
| 244 | <code>    wire [INDEX_BITS-1:0] sn_set = acaddr[OFFSET_BITS +: INDEX_BITS];</code> | Tách `sn_set = acaddr[9:6]`. |
| 245 | <code>    wire [TAG_W-1:0]      sn_tag = acaddr[ADDR_WIDTH-1 : OFFSET_BITS + INDEX_BITS];</code> | Tách `sn_tag = acaddr[31:10]`. |
| 246 | <code>    wire [2:0] s_st0 = st_w0[sn_set];</code> | Đọc trạng thái way 0 tại `sn_set`. |
| 247 | <code>    wire [2:0] s_st1 = st_w1[sn_set];</code> | Trạng thái way 1. |
| 248 | <code>    wire [2:0] s_st2 = st_w2[sn_set];</code> | Trạng thái way 2. |
| 249 | <code>    wire [2:0] s_st3 = st_w3[sn_set];</code> | Trạng thái way 3. |
| 250 | <code>    wire       s_h0  = (s_st0 != CL_I) &amp;&amp; (tag_w0[sn_set] == sn_tag);</code> | Kiểm tra hit snoop way 0. |
| 251 | <code>    wire       s_h1  = (s_st1 != CL_I) &amp;&amp; (tag_w1[sn_set] == sn_tag);</code> | Hit snoop way 1. |
| 252 | <code>    wire       s_h2  = (s_st2 != CL_I) &amp;&amp; (tag_w2[sn_set] == sn_tag);</code> | Hit snoop way 2. |
| 253 | <code>    wire       s_h3  = (s_st3 != CL_I) &amp;&amp; (tag_w3[sn_set] == sn_tag);</code> | Hit snoop way 3. |
| 254 | <code>    wire       s_hit = s_h0 &#124; s_h1 &#124; s_h2 &#124; s_h3;</code> | `s_hit = 1` nếu có bản sao trong L1D. |
| 256 | <code>    reg [1:0] s_hit_way_c;</code> | Biến tổ hợp way hit snoop. |
| 257 | <code>    reg [2:0] s_hit_st_c;</code> | Trạng thái MOESI của dòng bị snoop. |
| 258 | <code>    reg [4:0] s_crresp_c;</code> | Mã `CRRESP` 5-bit sẽ trả về. |
| 259 | <code>    reg       s_send_cd_c;</code> | `1` nếu cần gửi 4 beat dữ liệu qua kênh `CD`. |
| 260 | <code>    reg [2:0] s_next_st_c;</code> | Trạng thái MOESI mới sau snoop. |
| 261 | <code>    reg       s_upd_st_c;</code> | `1` nếu cần ghi cập nhật trạng thái. |
| 263 | <code>    always @* begin</code> | Khối tổ hợp giải mã bảng chuyển trạng thái MOESI khi nhận snoop: |
| 264 | <code>        if      (s_h0) begin s_hit_way_c = 2'd0; s_hit_st_c = s_st0; end</code> | Nếu hit snoop way 0. |
| 265 | <code>        else if (s_h1) begin s_hit_way_c = 2'd1; s_hit_st_c = s_st1; end</code> | Nếu hit snoop way 1. |
| 266 | <code>        else if (s_h2) begin s_hit_way_c = 2'd2; s_hit_st_c = s_st2; end</code> | Nếu hit snoop way 2. |
| 267 | <code>        else           begin s_hit_way_c = 2'd3; s_hit_st_c = s_st3; end</code> | Còn lại way 3. |
| 269 | <code>        s_crresp_c  = 5'b00000;</code> | Mặc định `CRRESP = 0` (không hit). |
| 270 | <code>        s_send_cd_c = 1'b0;</code> | Mặc định không gửi `CD`. |
| 271 | <code>        s_next_st_c = s_hit_st_c;</code> | Mặc định giữ nguyên trạng thái. |
| 272 | <code>        s_upd_st_c  = 1'b0;</code> | Mặc định không cập nhật mảng trạng thái. |
| 274 | <code>        if (s_hit) begin</code> | Chỉ xử lý nếu L1D đang có dòng (`s_hit=1`): |
| 275 | <code>            case (acsnoop)</code> | Rẽ nhánh theo `acsnoop`: |
| 276 | <code>                ACSNOOP_READ_SHARED: begin</code> | Trường hợp **`ACSNOOP_READ_SHARED`**: |
| 277 | <code>                    if (s_hit_st_c == CL_M) begin</code> | Nếu đang `CL_M` (dirty độc quyền): |
| 278 | <code>                        // M-&gt;O: WasUnique=1, IsShared=1, PassDirty=0, DataTransfer=1</code> | Hạ `M->O`: `CRRESP = 5'b11001` (`WasUnique=1, IsShared=1, PassDirty=0, DataTransfer=1`). |
| 279 | <code>                        s_crresp_c  = 5'b11001;</code> | Gán `s_crresp_c = 5'b11001`. |
| 280 | <code>                        s_send_cd_c = 1'b1;</code> | Phải gửi `CD` cho controller chuyển tiếp C2C. |
| 281 | <code>                        s_next_st_c = CL_O;</code> | Trạng thái mới là `CL_O` (giữ quyền Owner dirty). |
| 282 | <code>                        s_upd_st_c  = 1'b1;</code> | Cần cập nhật state. |
| 283 | <code>                    end else if (s_hit_st_c == CL_O) begin</code> | Nếu đang `CL_O` (dirty chia sẻ): |
| 284 | <code>                        // O-&gt;O: IsShared=1, PassDirty=0, DataTransfer=1</code> | Giữ `O->O`: `5'b01001` (`WasUnique=0, IsShared=1, PassDirty=0, DataTransfer=1`). |
| 285 | <code>                        s_crresp_c  = 5'b01001;</code> | Gán `s_crresp_c = 5'b01001`. |
| 286 | <code>                        s_send_cd_c = 1'b1;</code> | Phải gửi `CD`. |
| 287 | <code>                    end else if (s_hit_st_c == CL_E) begin</code> | Nếu đang `CL_E` (sạch độc quyền): |
| 288 | <code>                        // E-&gt;S: WasUnique=1, IsShared=1, DataTransfer=0</code> | Hạ `E->S`: `5'b11000` (`WasUnique=1, IsShared=1, DataTransfer=0` — không cần gửi `CD`). |
| 289 | <code>                        s_crresp_c  = 5'b11000;</code> | Gán `s_crresp_c = 5'b11000`. |
| 290 | <code>                        s_next_st_c = CL_S;</code> | Chuyển sang `CL_S`. |
| 291 | <code>                        s_upd_st_c  = 1'b1;</code> | Cần cập nhật state. |
| 292 | <code>                    end else begin // CL_S</code> | Nếu đang `CL_S`: |
| 293 | <code>                        s_crresp_c  = 5'b01000;</code> | Giữ `S->S`: `5'b01000` (`IsShared=1`). |
| 294 | <code>                    end</code> | Kết thúc các nhánh `READ_SHARED`. |
| 295 | <code>                end</code> | Kết thúc case `READ_SHARED`. |
| 297 | <code>                ACSNOOP_READ_UNIQUE,</code> | Trường hợp **`ACSNOOP_READ_UNIQUE`** |
| 298 | <code>                ACSNOOP_CLEAN_INVALID: begin</code> | hoặc **`ACSNOOP_CLEAN_INVALID`**: |
| 299 | <code>                    s_next_st_c = CL_I;</code> | Đều phải invalidate về `CL_I`. |
| 300 | <code>                    s_upd_st_c  = 1'b1;</code> | Bật `s_upd_st_c = 1`. |
| 301 | <code>                    if (s_hit_st_c == CL_M &#124;&#124; s_hit_st_c == CL_O) begin</code> | Nếu đang giữ bản dirty (`CL_M` hoặc `CL_O`): |
| 302 | <code>                        // PassDirty=1, DataTransfer=1 (+ WasUnique if M)</code> | Phải chuyển giao trách nhiệm dirty (`PassDirty=1`) và gửi dữ liệu (`DataTransfer=1`), thêm `WasUnique=1` nếu từ `M`: |
| 303 | <code>                        s_crresp_c  = {(s_hit_st_c == CL_M), 4'b0101};</code> | `s_crresp_c = {is_M, 4'b0101}` (`10101` cho `M`, `00101` cho `O`). |
| 304 | <code>                        s_send_cd_c = 1'b1;</code> | Phải gửi `CD`. |
| 305 | <code>                    end else begin</code> | Nếu sạch (`CL_E` hoặc `CL_S`): |
| 306 | <code>                        s_crresp_c  = {(s_hit_st_c == CL_E), 4'b0000};</code> | Không gửi data (`10000` nếu `E`, `00000` nếu `S`). |
| 307 | <code>                    end</code> | Kết thúc nhánh dirty/clean. |
| 308 | <code>                end</code> | Kết thúc case `READ_UNIQUE`/`CLEAN_INVALID`. |
| 310 | <code>                ACSNOOP_MAKE_INVALID: begin</code> | Trường hợp **`ACSNOOP_MAKE_INVALID`** (xóa không trả data): |
| 311 | <code>                    s_crresp_c  = {(s_hit_st_c == CL_M &#124;&#124; s_hit_st_c == CL_E), 4'b0000};</code> | Đặt `WasUnique=1` nếu từ `M` hoặc `E`, các bit còn lại `0`. |
| 312 | <code>                    s_next_st_c = CL_I;</code> | Về `CL_I`. |
| 313 | <code>                    s_upd_st_c  = 1'b1;</code> | Bật `s_upd_st_c = 1`. |
| 314 | <code>                end</code> | Kết thúc case `MAKE_INVALID`. |
| 316 | <code>                default: ;</code> | Các opcode khác bỏ qua. |
| 317 | <code>            endcase</code> | Kết thúc `case (acsnoop)`. |
| 318 | <code>        end</code> | Kết thúc `if (s_hit)`. |
| 319 | <code>    end</code> | Kết thúc `always @*` snoop. |
| 321 | <code>    // Lock BRAM only on exact clock cycles where Master uses BRAM (never stall AC during bus waits)</code> | Chỉ khóa cổng BRAM đúng vào chu kỳ Master thật sự dùng BRAM (không chặn `AC` khi đang chờ bus -> tránh deadlock): |
| 322 | <code>    wire m_ram_busy_c = (m_state == M_CHK) &#124;&#124; (m_state == M_HIT_RD0) &#124;&#124; (m_state == M_HIT_RD) &#124;&#124; (m_state == M_HIT_WR) &#124;&#124;</code> | `M_CHK`, `M_HIT_RD0`, `M_HIT_RD`, `M_HIT_WR`, |
| 323 | <code>                        ((m_state == M_R_WAIT) &amp;&amp; rvalid) &#124;&#124; (m_state == M_RACK) &#124;&#124;</code> | `M_R_WAIT` có `rvalid`, `M_RACK`, |
| 324 | <code>                        ((m_state == M_AW_WAIT) &amp;&amp; awvalid &amp;&amp; awready &amp;&amp; (awsnoop == AWSNOOP_WRITE_BACK)) &#124;&#124;</code> | `M_AW_WAIT` khi bắt tay `WriteBack`, |
| 325 | <code>                        (m_state == M_WB_RD) &#124;&#124; ((m_state == M_W_WAIT) &amp;&amp; wready);</code> | `M_WB_RD`, hoặc `M_W_WAIT` khi `wready=1`. |
| 326 | <code>    assign acready    = (sn_state == SN_IDLE) &amp;&amp; !m_ram_busy_c;</code> | Nhận `AC` khi Snoop rảnh (`SN_IDLE`) và Master không chiếm BRAM. |
| 327 | <code>    wire sn_accept_c  = acvalid &amp;&amp; acready;</code> | `sn_accept_c = 1` ở đúng chu kỳ bắt tay nhận snoop. |
| 328 | <code>    assign cmd_ready  = (m_state == M_IDLE) &amp;&amp; (sn_state == SN_IDLE) &amp;&amp; !acvalid;</code> | Chỉ nhận lệnh CPU/BIST mới khi cả Master và Snoop rảnh và không có `acvalid` đến. |
| 330 | <code>    // ---- Shared Single-Port Synchronous BRAM Multiplexing -----------------</code> | Khối ghép kênh cho 4 bank BRAM single-port đồng bộ: |
| 331 | <code>    wire p_still_valid_c   = (p_cur_st_c != CL_I) &amp;&amp; (p_cur_tag_c == p_tag);</code> | `p_still_valid_c`: kiểm tra dòng tại `p_way` vẫn còn hợp lệ & đúng tag (chưa bị snoop xóa). |
| 332 | <code>    wire cur_rdirty_c      = (m_beat == 2'd0) ? rresp[2] : p_rdirty;</code> | `cur_rdirty_c`: ở beat 0 xem trực tiếp `rresp[2]`, các beat sau xem thanh ghi `p_rdirty`. |
| 333 | <code>    wire cu_keep_data_c    = (arsnoop == ARSNOOP_CLEAN_UNIQUE) &amp;&amp;</code> | `cu_keep_data_c = 1` khi đang là `CleanUnique`, |
| 334 | <code>                             ((m_beat == 2'd0) ? (p_hit_kept &amp;&amp; p_still_valid_c) : p_hit_kept) &amp;&amp;</code> | dòng local vẫn còn nguyên (không bị snoop xóa trước khi beat 0 về), |
| 335 | <code>                             !cur_rdirty_c;</code> | và `!cur_rdirty_c` (controller không gửi dữ liệu dirty mới đè lên). |
| 337 | <code>    reg [7:0]            ram_addr_c;</code> | Địa chỉ hàng BRAM 8-bit (`{way[1:0], set[3:0], beat[1:0]}` -> 256 hàng). |
| 338 | <code>    reg [3:0]            ram_we_c;</code> | Cờ ghi 4-bit cho 4 bank `data_b0..b3`. |
| 339 | <code>    reg [CPU_DATA_W-1:0] ram_w0_c, ram_w1_c, ram_w2_c, ram_w3_c;</code> | 4 word dữ liệu ghi vào 4 bank. |
| 340 | <code>    reg [CPU_DATA_W-1:0] ram_q0,   ram_q1,   ram_q2,   ram_q3;</code> | 4 word dữ liệu đọc ra từ thanh ghi đồng bộ của 4 bank. |
| 342 | <code>    always @* begin</code> | Khối tổ hợp chọn địa chỉ/dữ liệu cho BRAM theo độ ưu tiên: |
| 343 | <code>        ram_addr_c = {p_way, p_set, p_beat};</code> | Mặc định trỏ `{p_way, p_set, p_beat}`. |
| 344 | <code>        ram_we_c   = 4'b0000;</code> | Mặc định không ghi. |
| 345 | <code>        ram_w0_c   = rdata[31:0];</code> | Mặc định nối word 0 của `rdata` (`[31:0]`). |
| 346 | <code>        ram_w1_c   = rdata[63:32];</code> | Word 1 (`[63:32]`). |
| 347 | <code>        ram_w2_c   = rdata[95:64];</code> | Word 2 (`[95:64]`). |
| 348 | <code>        ram_w3_c   = rdata[127:96];</code> | Word 3 (`[127:96]`). |
| 350 | <code>        if (sn_state == SN_RD0) begin</code> | Snoop đang bắt đầu đọc beat 0 cho `CD` (`SN_RD0`): |
| 351 | <code>            ram_addr_c = {sn_way, sn_set_reg, 2'd0};</code> | Trỏ `{sn_way, sn_set_reg, 2'd0}`. |
| 352 | <code>        end else if ((sn_state == SN_CD) &amp;&amp; cdready &amp;&amp; (sn_beat != 2'd3)) begin</code> | Snoop đang gửi beat hiện tại (`cdready=1`) và chưa hết beat 3: |
| 353 | <code>            ram_addr_c = {sn_way, sn_set_reg, sn_beat + 2'd1};</code> | Trỏ trước sang `sn_beat + 1` để nhịp sau có sẵn dữ liệu. |
| 354 | <code>        end else if (m_state == M_HIT_WR) begin</code> | Master ghi hit 1 word (`M_HIT_WR`): |
| 355 | <code>            ram_addr_c = {p_way, p_set, p_beat};</code> | Trỏ `{p_way, p_set, p_beat}`. |
| 356 | <code>            ram_we_c   = (4'b0001 &lt;&lt; p_lane);</code> | Chỉ bật cờ ghi đúng 1 bank theo `p_lane` (`4'b0001 << p_lane`). |
| 357 | <code>            ram_w0_c   = p_wdata;</code> | Đưa `p_wdata` vào bank 0. |
| 358 | <code>            ram_w1_c   = p_wdata;</code> | Đưa `p_wdata` vào bank 1. |
| 359 | <code>            ram_w2_c   = p_wdata;</code> | Đưa `p_wdata` vào bank 2. |
| 360 | <code>            ram_w3_c   = p_wdata;</code> | Đưa `p_wdata` vào bank 3. |
| 361 | <code>        end else if (m_state == M_HIT_RD0) begin</code> | Master đọc hit (`M_HIT_RD0`): |
| 362 | <code>            ram_addr_c = {p_way, p_set, p_beat};</code> | Trỏ `{p_way, p_set, p_beat}`. |
| 363 | <code>        end else if (m_state == M_R_WAIT) begin</code> | Master đang nhận 4 beat kênh R (`M_R_WAIT`): |
| 364 | <code>            ram_addr_c = {p_way, p_set, m_beat};</code> | Trỏ `{p_way, p_set, m_beat}`. |
| 365 | <code>            if (rvalid &amp;&amp; (rresp[1:0] == 2'b00)) begin</code> | Nếu có beat hợp lệ và `Resp == OKAY`: |
| 366 | <code>                if (cu_keep_data_c) begin</code> | Nếu giữ dữ liệu local (`cu_keep_data_c = 1`): |
| 367 | <code>                    if ((p_op == 3'd2) &amp;&amp; (m_beat == p_beat)) begin</code> | Nếu là lệnh ghi (`p_op==2`) và đang đúng beat cần ghi (`m_beat == p_beat`): |
| 368 | <code>                        ram_we_c = (4'b0001 &lt;&lt; p_lane);</code> | Chỉ ghi đè đúng 1 word `p_lane` bằng `p_wdata` (bảo toàn 15 word khác trong line 64B!). |
| 369 | <code>                        ram_w0_c = p_wdata;</code> | Dữ liệu ghi bank 0. |
| 370 | <code>                        ram_w1_c = p_wdata;</code> | Dữ liệu ghi bank 1. |
| 371 | <code>                        ram_w2_c = p_wdata;</code> | Dữ liệu ghi bank 2. |
| 372 | <code>                        ram_w3_c = p_wdata;</code> | Dữ liệu ghi bank 3. |
| 373 | <code>                    end</code> | Kết thúc `if` ghi 1 word. |
| 374 | <code>                end else begin</code> | Nếu KHÔNG giữ local (refill line mới từ bus): |
| 375 | <code>                    ram_we_c = 4'b1111;</code> | Ghi cả 4 bank (`4'b1111`). |
| 376 | <code>                    if ((p_op == 3'd2) &amp;&amp; (m_beat == p_beat)) begin</code> | Nếu là lệnh ghi và đang đúng beat cần ghi: |
| 377 | <code>                        if (p_lane == 2'd0) ram_w0_c = p_wdata;</code> | Trộn `p_wdata` vào bank 0 nếu `p_lane==0` (write-merge ngay lúc refill!). |
| 378 | <code>                        if (p_lane == 2'd1) ram_w1_c = p_wdata;</code> | Trộn vào bank 1 nếu `p_lane==1`. |
| 379 | <code>                        if (p_lane == 2'd2) ram_w2_c = p_wdata;</code> | Trộn vào bank 2 nếu `p_lane==2`. |
| 380 | <code>                        if (p_lane == 2'd3) ram_w3_c = p_wdata;</code> | Trộn vào bank 3 nếu `p_lane==3`. |
| 381 | <code>                    end</code> | Kết thúc write-merge. |
| 382 | <code>                end</code> | Kết thúc nhánh `cu_keep_data_c`. |
| 383 | <code>            end</code> | Kết thúc nhánh `rvalid && OKAY`. |
| 384 | <code>            if (rvalid &amp;&amp; rlast &amp;&amp; (p_op == 3'd1) &amp;&amp; cu_keep_data_c) begin</code> | Riêng `ReadUnique` (`p_op==1`) giữ data local (`CleanUnique`), tại `rlast`: |
| 385 | <code>                ram_addr_c = {p_way, p_set, p_beat};</code> | Trỏ lại đúng beat `p_beat` để nhịp sau (`M_RACK`) có sẵn word đọc cho CPU! |
| 386 | <code>                ram_we_c   = 4'b0000;</code> | Không ghi BRAM. |
| 387 | <code>            end</code> | Kết thúc `if`. |
| 388 | <code>        end else if ((m_state == M_AW_WAIT) &amp;&amp; awready &amp;&amp; (awsnoop == AWSNOOP_WRITE_BACK)) begin</code> | Master bắt tay xong `AW WriteBack`: |
| 389 | <code>            ram_addr_c = {p_way, p_set, 2'd0};</code> | Đọc trước beat 0 của line cần writeback. |
| 390 | <code>        end else if ((m_state == M_W_WAIT) &amp;&amp; wready &amp;&amp; (m_beat != 2'd3)) begin</code> | Master đang gửi `W` (`wready=1`) và chưa hết beat 3: |
| 391 | <code>            ram_addr_c = {p_way, p_set, m_beat + 2'd1};</code> | Đọc trước beat kế `m_beat + 1`. |
| 392 | <code>        end</code> | Kết thúc chuỗi `if/else`. |
| 393 | <code>    end</code> | Kết thúc `always @*` mux BRAM. |
| 395 | <code>    always @(posedge clk) begin</code> | Khối đồng bộ 4 bank BRAM (không reset -> Quartus suy diễn M9K): |
| 396 | <code>        if (ram_we_c[0]) data_b0[ram_addr_c] &lt;= ram_w0_c;</code> | Ghi bank 0 nếu `ram_we_c[0]`. |
| 397 | <code>        if (ram_we_c[1]) data_b1[ram_addr_c] &lt;= ram_w1_c;</code> | Ghi bank 1 nếu `ram_we_c[1]`. |
| 398 | <code>        if (ram_we_c[2]) data_b2[ram_addr_c] &lt;= ram_w2_c;</code> | Ghi bank 2 nếu `ram_we_c[2]`. |
| 399 | <code>        if (ram_we_c[3]) data_b3[ram_addr_c] &lt;= ram_w3_c;</code> | Ghi bank 3 nếu `ram_we_c[3]`. |
| 400 | <code>        ram_q0 &lt;= data_b0[ram_addr_c];</code> | Đọc đồng bộ bank 0 ra `ram_q0`. |
| 401 | <code>        ram_q1 &lt;= data_b1[ram_addr_c];</code> | Đọc đồng bộ bank 1 ra `ram_q1`. |
| 402 | <code>        ram_q2 &lt;= data_b2[ram_addr_c];</code> | Đọc đồng bộ bank 2 ra `ram_q2`. |
| 403 | <code>        ram_q3 &lt;= data_b3[ram_addr_c];</code> | Đọc đồng bộ bank 3 ra `ram_q3`. |
| 404 | <code>    end</code> | Kết thúc khối BRAM. |
| 406 | <code>    // ---- Way State, Tag &amp; PLRU Update Tasks -------------------------------</code> | Tín hiệu điều khiển cập nhật mảng trạng thái, tag và Tree-PLRU: |
| 407 | <code>    reg                  st_we_c;</code> | `st_we_c`: cho phép ghi trạng thái MOESI. |
| 408 | <code>    reg [1:0]            st_way_c;</code> | `st_way_c`: way cần cập nhật. |
| 409 | <code>    reg [INDEX_BITS-1:0] st_set_c;</code> | `st_set_c`: set cần cập nhật. |
| 410 | <code>    reg [2:0]            st_val_c;</code> | `st_val_c`: trạng thái MOESI mới. |
| 411 | <code>    reg                  tag_we_c;</code> | `tag_we_c`: cho phép ghi tag mới. |
| 412 | <code>    reg                  plru_we_c;</code> | `plru_we_c`: cho phép cập nhật Tree-PLRU. |
| 414 | <code>    genvar s_i;</code> | Biến sinh `generate` `s_i`. |
| 415 | <code>    generate</code> | Mở khối `generate`. |
| 416 | <code>        for (s_i = 0; s_i &lt; SETS; s_i = s_i + 1) begin : G_SET</code> | Sinh 16 khối `always` ứng với 16 set (`s_i = 0..15`): |
| 417 | <code>            always @(posedge clk or negedge rst_n) begin</code> | Cạnh lên `clk` hoặc reset tích cực thấp: |
| 418 | <code>                if (!rst_n) begin</code> | Khi reset: |
| 419 | <code>                    st_w0[s_i] &lt;= CL_I;</code> | Đặt trạng thái way 0 về `CL_I`. |
| 420 | <code>                    st_w1[s_i] &lt;= CL_I;</code> | Way 1 về `CL_I`. |
| 421 | <code>                    st_w2[s_i] &lt;= CL_I;</code> | Way 2 về `CL_I`. |
| 422 | <code>                    st_w3[s_i] &lt;= CL_I;</code> | Way 3 về `CL_I`. |
| 423 | <code>                    plru[s_i]  &lt;= 3'b000;</code> | Tree-PLRU của set về `3'b000`. |
| 424 | <code>                end else begin</code> | Khi hoạt động bình thường: |
| 425 | <code>                    if (st_we_c &amp;&amp; (st_set_c == s_i[INDEX_BITS-1:0])) begin</code> | Nếu có ghi trạng thái trúng set `s_i`: |
| 426 | <code>                        case (st_way_c)</code> | Chọn way: |
| 427 | <code>                            2'd0: st_w0[s_i] &lt;= st_val_c;</code> | Cập nhật way 0. |
| 428 | <code>                            2'd1: st_w1[s_i] &lt;= st_val_c;</code> | Cập nhật way 1. |
| 429 | <code>                            2'd2: st_w2[s_i] &lt;= st_val_c;</code> | Cập nhật way 2. |
| 430 | <code>                            2'd3: st_w3[s_i] &lt;= st_val_c;</code> | Cập nhật way 3. |
| 431 | <code>                        endcase</code> | Kết thúc `case (st_way_c)`. |
| 432 | <code>                    end</code> | Kết thúc nhánh cập nhật state. |
| 433 | <code>                    if (plru_we_c &amp;&amp; (st_set_c == s_i[INDEX_BITS-1:0])) begin</code> | Nếu có cập nhật PLRU trúng set `s_i`: |
| 434 | <code>                        case (st_way_c)</code> | Cập nhật 3 bit Tree-PLRU trỏ xa way vừa dùng: |
| 435 | <code>                            2'd0: begin plru[s_i][0] &lt;= 1'b1; plru[s_i][1] &lt;= 1'b1; end</code> | Way 0 -> `b0=1, b1=1`. |
| 436 | <code>                            2'd1: begin plru[s_i][0] &lt;= 1'b1; plru[s_i][1] &lt;= 1'b0; end</code> | Way 1 -> `b0=1, b1=0`. |
| 437 | <code>                            2'd2: begin plru[s_i][0] &lt;= 1'b0; plru[s_i][2] &lt;= 1'b1; end</code> | Way 2 -> `b0=0, b2=1`. |
| 438 | <code>                            2'd3: begin plru[s_i][0] &lt;= 1'b0; plru[s_i][2] &lt;= 1'b0; end</code> | Way 3 -> `b0=0, b2=0`. |
| 439 | <code>                        endcase</code> | Kết thúc `case` PLRU. |
| 440 | <code>                    end</code> | Kết thúc nhánh PLRU. |
| 441 | <code>                end</code> | Kết thúc `else`. |
| 442 | <code>            end</code> | Kết thúc `always` của set `s_i`. |
| 443 | <code>        end</code> | Kết thúc `for (s_i)`. |
| 444 | <code>    endgenerate</code> | Kết thúc `generate`. |
| 446 | <code>    always @(posedge clk) begin</code> | Khối ghi mảng tag (không reset để gọn phần cứng): |
| 447 | <code>        if (tag_we_c) begin</code> | Khi `tag_we_c = 1` (lúc hoàn tất refill `R`): |
| 448 | <code>            case (st_way_c)</code> | Chọn way: |
| 449 | <code>                2'd0: tag_w0[st_set_c] &lt;= p_tag;</code> | Ghi `p_tag` vào way 0. |
| 450 | <code>                2'd1: tag_w1[st_set_c] &lt;= p_tag;</code> | Ghi vào way 1. |
| 451 | <code>                2'd2: tag_w2[st_set_c] &lt;= p_tag;</code> | Ghi vào way 2. |
| 452 | <code>                2'd3: tag_w3[st_set_c] &lt;= p_tag;</code> | Ghi vào way 3. |
| 453 | <code>            endcase</code> | Kết thúc `case`. |
| 454 | <code>        end</code> | Kết thúc `if (tag_we_c)`. |
| 455 | <code>    end</code> | Kết thúc `always` tag. |
| 457 | <code>    always @* begin</code> | Khối tổ hợp trọng tài cập nhật state/tag/PLRU (Snoop ưu tiên cao nhất): |
| 458 | <code>        st_we_c   = 1'b0;</code> | Mặc định `st_we_c = 0`. |
| 459 | <code>        st_way_c  = p_way;</code> | Mặc định `st_way_c = p_way`. |
| 460 | <code>        st_set_c  = p_set;</code> | Mặc định `st_set_c = p_set`. |
| 461 | <code>        st_val_c  = CL_I;</code> | Mặc định `st_val_c = CL_I`. |
| 462 | <code>        tag_we_c  = 1'b0;</code> | Mặc định `tag_we_c = 0`. |
| 463 | <code>        plru_we_c = 1'b0;</code> | Mặc định `plru_we_c = 0`. |
| 465 | <code>        if ((sn_state == SN_IDLE) &amp;&amp; sn_accept_c &amp;&amp; s_upd_st_c) begin</code> | Ưu tiên 1 — Snoop vừa được nhận và cần đổi trạng thái: |
| 466 | <code>            st_we_c  = 1'b1;</code> | Bật `st_we_c = 1`. |
| 467 | <code>            st_way_c = s_hit_way_c;</code> | Cập nhật `s_hit_way_c`. |
| 468 | <code>            st_set_c = sn_set;</code> | Tại `sn_set`. |
| 469 | <code>            st_val_c = s_next_st_c;</code> | Ghi `s_next_st_c`. |
| 470 | <code>        end else if (m_state == M_CHK) begin</code> | Ưu tiên 2 — Master ở `M_CHK`: |
| 471 | <code>            if (m_hit &amp;&amp; (p_op != 3'd3)) begin</code> | Nếu HIT và không phải lệnh `Evict` (`3'd3`): |
| 472 | <code>                if (p_op == 3'd0 &#124;&#124; ((p_op == 3'd1 &#124;&#124; p_op == 3'd2) &amp;&amp; (m_hit_st_c == CL_M &#124;&#124; m_hit_st_c == CL_E))) begin</code> | Nếu đọc (`op=0`), hoặc `ReadUnique`/`Write32` đang ở `CL_M` hay `CL_E`: |
| 473 | <code>                    st_way_c  = m_hit_way_c;</code> | Chọn way hit `m_hit_way_c`. |
| 474 | <code>                    plru_we_c = 1'b1;</code> | Đánh dấu MRU (cập nhật PLRU). |
| 475 | <code>                    if ((p_op == 3'd2) &amp;&amp; (m_hit_st_c == CL_M &#124;&#124; m_hit_st_c == CL_E)) begin</code> | Nếu là ghi (`op=2`) đang ở `M` hoặc `E` (silent `E->M` upgrade!): |
| 476 | <code>                        st_we_c  = 1'b1;</code> | Bật `st_we_c = 1`. |
| 477 | <code>                        st_val_c = CL_M;</code> | Chuyển sang `CL_M` (không cần giao dịch bus nào!). |
| 478 | <code>                    end</code> | Kết thúc nhánh `E->M`. |
| 479 | <code>                end</code> | Kết thúc nhánh cập nhật hit. |
| 480 | <code>            end</code> | Kết thúc nhánh `m_hit`. |
| 481 | <code>        end else if ((m_state == M_R_WAIT) &amp;&amp; rvalid &amp;&amp; rlast) begin</code> | Ưu tiên 3 — Master nhận xong beat cuối kênh R (`rlast=1`): |
| 482 | <code>            if (rresp[1:0] == 2'b00) begin</code> | Chỉ cập nhật nếu `Resp == OKAY` (`2'b00`): |
| 483 | <code>                st_we_c   = 1'b1;</code> | Bật `st_we_c = 1`. |
| 484 | <code>                tag_we_c  = 1'b1;</code> | Bật `tag_we_c = 1`. |
| 485 | <code>                plru_we_c = 1'b1;</code> | Bật `plru_we_c = 1`. |
| 486 | <code>                if (p_op == 3'd2)</code> | Nếu lệnh là `Write32` (`op=2`): |
| 487 | <code>                    st_val_c = CL_M;</code> | Vào trạng thái `CL_M`. |
| 488 | <code>                else if (p_op == 3'd1)</code> | Nếu lệnh là `ReadUnique` (`op=1`): |
| 489 | <code>                    st_val_c = (rresp[2] &#124;&#124; (arsnoop == ARSNOOP_CLEAN_UNIQUE &amp;&amp; p_hit_kept &amp;&amp; (p_cur_st_c == CL_O))) ? CL_M : CL_E;</code> | Vào `CL_M` nếu nhận `PassDirty` (`rresp[2]`) HOẶC giữ lại dòng `CL_O` dirty qua `CleanUnique`; ngược lại vào `CL_E`. |
| 490 | <code>                else</code> | Nếu lệnh là `Read` (`op=0`): |
| 491 | <code>                    st_val_c = rresp[3] ? CL_S : CL_E;</code> | Vào `CL_S` nếu `IsShared` (`rresp[3]==1`), ngược lại vào `CL_E`. |
| 492 | <code>            end</code> | Kết thúc `if (OKAY)`. |
| 493 | <code>        end else if ((m_state == M_B_WAIT) &amp;&amp; bvalid) begin</code> | Ưu tiên 4 — Master nhận xong `bvalid` của `WriteBack`/`Evict`: |
| 494 | <code>            if (p_cur_st_c != CL_I) begin</code> | Nếu way nạn nhân vẫn chưa bị snoop xóa trước đó: |
| 495 | <code>                st_we_c  = 1'b1;</code> | Bật `st_we_c = 1`. |
| 496 | <code>                st_val_c = CL_I;</code> | Đặt về `CL_I` (giải phóng way). |
| 497 | <code>            end</code> | Kết thúc `if (p_cur_st_c != CL_I)`. |
| 498 | <code>        end</code> | Kết thúc chuỗi ưu tiên. |
| 499 | <code>    end</code> | Kết thúc `always @*`. |
| 501 | <code>    // ---- Master Sequential FSM --------------------------------------------</code> | Phần Master Sequential FSM: |
| 502 | <code>    wire [CPU_DATA_W-1:0] rdata_word_c =</code> | Chọn word 32-bit từ `rdata[127:0]` theo `p_lane`: |
| 503 | <code>        (p_lane == 2'd0) ? rdata[31:0] :</code> | Lane 0 -> `[31:0]`. |
| 504 | <code>        (p_lane == 2'd1) ? rdata[63:32] :</code> | Lane 1 -> `[63:32]`. |
| 505 | <code>        (p_lane == 2'd2) ? rdata[95:64] : rdata[127:96];</code> | Lane 2 -> `[95:64]`, lane 3 -> `[127:96]`. |
| 507 | <code>    wire [CPU_DATA_W-1:0] ram_word_c =</code> | Chọn word 32-bit từ 4 ngõ ra BRAM `ram_q0..3` theo `p_lane`: |
| 508 | <code>        (p_lane == 2'd0) ? ram_q0 :</code> | Lane 0 -> `ram_q0`. |
| 509 | <code>        (p_lane == 2'd1) ? ram_q1 :</code> | Lane 1 -> `ram_q1`. |
| 510 | <code>        (p_lane == 2'd2) ? ram_q2 : ram_q3;</code> | Lane 2 -> `ram_q2`, lane 3 -> `ram_q3`. |
| 512 | <code>    always @(posedge clk or negedge rst_n) begin</code> | Khối tuần tự Master FSM (13 trạng thái): |
| 513 | <code>        if (!rst_n) begin</code> | Khi reset tích cực thấp: |
| 514 | <code>            m_state       &lt;= M_IDLE;</code> | Về `M_IDLE`. |
| 515 | <code>            cmd_done      &lt;= 1'b0;</code> | Xóa `cmd_done`. |
| 516 | <code>            cmd_rdata     &lt;= {CPU_DATA_W{1'b0}};</code> | Xóa `cmd_rdata`. |
| 517 | <code>            cmd_err       &lt;= 1'b0;</code> | Xóa `cmd_err`. |
| 518 | <code>            p_op          &lt;= 3'd0;</code> | Xóa `p_op`. |
| 519 | <code>            p_addr        &lt;= {ADDR_WIDTH{1'b0}};</code> | Xóa `p_addr`. |
| 520 | <code>            p_wdata       &lt;= {CPU_DATA_W{1'b0}};</code> | Xóa `p_wdata`. |
| 521 | <code>            p_way         &lt;= 2'd0;</code> | Xóa `p_way`. |
| 522 | <code>            m_beat        &lt;= 2'd0;</code> | Xóa `m_beat`. |
| 523 | <code>            p_need_refill &lt;= 1'b0;</code> | Xóa `p_need_refill`. |
| 524 | <code>            p_hit_kept    &lt;= 1'b0;</code> | Xóa `p_hit_kept`. |
| 525 | <code>            p_rerr        &lt;= 1'b0;</code> | Xóa `p_rerr`. |
| 526 | <code>            p_rdirty      &lt;= 1'b0;</code> | Xóa `p_rdirty`. |
| 527 | <code>            p_fetch_rdata &lt;= 1'b0;</code> | Xóa `p_fetch_rdata`. |
| 529 | <code>            arvalid  &lt;= 1'b0;</code> | Xóa `arvalid`. |
| 530 | <code>            araddr   &lt;= {ADDR_WIDTH{1'b0}};</code> | Xóa `araddr`. |
| 531 | <code>            arsnoop  &lt;= 4'd0;</code> | Xóa `arsnoop`. |
| 532 | <code>            rready   &lt;= 1'b0;</code> | Xóa `rready`. |
| 533 | <code>            rack     &lt;= 1'b0;</code> | Xóa `rack`. |
| 535 | <code>            awvalid  &lt;= 1'b0;</code> | Xóa `awvalid`. |
| 536 | <code>            awaddr   &lt;= {ADDR_WIDTH{1'b0}};</code> | Xóa `awaddr`. |
| 537 | <code>            awsnoop  &lt;= 3'd0;</code> | Xóa `awsnoop`. |
| 538 | <code>            wvalid   &lt;= 1'b0;</code> | Xóa `wvalid`. |
| 539 | <code>            wdata    &lt;= {DATA_WIDTH{1'b0}};</code> | Xóa `wdata`. |
| 540 | <code>            wlast    &lt;= 1'b0;</code> | Xóa `wlast`. |
| 541 | <code>            bready   &lt;= 1'b0;</code> | Xóa `bready`. |
| 542 | <code>            wack     &lt;= 1'b0;</code> | Xóa `wack`. |
| 543 | <code>        end else begin</code> | Khi chạy bình thường: |
| 544 | <code>            cmd_done &lt;= 1'b0;</code> | Tự động hạ xung 1 chu kỳ `cmd_done`. |
| 545 | <code>            rack     &lt;= 1'b0;</code> | Tự động hạ xung `rack`. |
| 546 | <code>            wack     &lt;= 1'b0;</code> | Tự động hạ xung `wack`. |
| 548 | <code>            case (m_state)</code> | Rẽ nhánh theo `m_state`: |
| 549 | <code>                M_IDLE: begin</code> | Nhánh **`M_IDLE`**: |
| 550 | <code>                    p_need_refill &lt;= 1'b0;</code> | Dọn `p_need_refill = 0`. |
| 551 | <code>                    p_hit_kept    &lt;= 1'b0;</code> | Dọn `p_hit_kept = 0`. |
| 552 | <code>                    p_rerr        &lt;= 1'b0;</code> | Dọn `p_rerr = 0`. |
| 553 | <code>                    p_fetch_rdata &lt;= 1'b0;</code> | Dọn `p_fetch_rdata = 0`. |
| 554 | <code>                    if (cmd_valid &amp;&amp; cmd_ready) begin</code> | Khi có lệnh mới và sẵn sàng (`cmd_valid && cmd_ready`): |
| 555 | <code>                        p_op    &lt;= cmd_op;</code> | Chốt `p_op`. |
| 556 | <code>                        p_addr  &lt;= cmd_addr;</code> | Chốt `p_addr`. |
| 557 | <code>                        p_wdata &lt;= cmd_wdata;</code> | Chốt `p_wdata`. |
| 558 | <code>                        cmd_err &lt;= 1'b0;</code> | Xóa `cmd_err`. |
| 559 | <code>                        m_state &lt;= M_CHK;</code> | Sang `M_CHK`. |
| 560 | <code>                    end</code> | Kết thúc `if`. |
| 561 | <code>                end</code> | Kết thúc `M_IDLE`. |
| 563 | <code>                M_CHK: begin</code> | Nhánh **`M_CHK`**: |
| 564 | <code>                    if (p_op == 3'd3) begin // Evict</code> | Nếu là lệnh `Evict` tường minh (`p_op == 3`): |
| 565 | <code>                        if (!m_hit) begin</code> | Nếu dòng không còn trong cache (miss): |
| 566 | <code>                            cmd_done &lt;= 1'b1;</code> | Báo `cmd_done = 1` ngay (no-op). |
| 567 | <code>                            m_state  &lt;= M_IDLE;</code> | Quay về `M_IDLE`. |
| 568 | <code>                        end else begin</code> | Nếu có trong cache: |
| 569 | <code>                            p_way   &lt;= m_hit_way_c;</code> | Chốt `p_way = m_hit_way_c`. |
| 570 | <code>                            awvalid &lt;= 1'b1;</code> | Bật `awvalid = 1`. |
| 571 | <code>                            awaddr  &lt;= {p_tag, p_set, {OFFSET_BITS{1'b0}}};</code> | Địa chỉ căn lề 64B `{p_tag, p_set, 6'b0}`. |
| 572 | <code>                            awsnoop &lt;= (m_hit_st_c == CL_M &#124;&#124; m_hit_st_c == CL_O) ? AWSNOOP_WRITE_BACK : AWSNOOP_EVICT;</code> | Nếu dòng dirty (`M`/`O`) gửi `WriteBack`, nếu sạch (`E`/`S`) gửi `Evict`. |
| 573 | <code>                            m_state &lt;= M_AW_WAIT;</code> | Sang `M_AW_WAIT`. |
| 574 | <code>                        end</code> | Kết thúc `if/else`. |
| 575 | <code>                    end else if (m_hit) begin</code> | Ngược lại nếu Cache HIT (`op = 0, 1, 2`): |
| 576 | <code>                        p_way &lt;= m_hit_way_c;</code> | Chốt `p_way = m_hit_way_c`. |
| 577 | <code>                        if (p_op == 3'd0) begin</code> | Nếu là Read (`op=0`): |
| 578 | <code>                            m_state &lt;= M_HIT_RD0;</code> | Sang `M_HIT_RD0` (đọc BRAM 1 nhịp). |
| 579 | <code>                        end else if (m_hit_st_c == CL_M &#124;&#124; m_hit_st_c == CL_E) begin</code> | Nếu đang có quyền ghi độc quyền (`M` hoặc `E`): |
| 580 | <code>                            if (p_op == 3'd1) begin</code> | Nếu là `ReadUnique` (`op=1`): |
| 581 | <code>                                m_state &lt;= M_HIT_RD0;</code> | Sang `M_HIT_RD0`. |
| 582 | <code>                            end else begin</code> | Nếu là `Write32` (`op=2`): |
| 583 | <code>                                m_state &lt;= M_HIT_WR;</code> | Sang `M_HIT_WR` (silent `E->M` hoặc hit `M`, 0 giao dịch bus!). |
| 584 | <code>                            end</code> | Kết thúc `if/else`. |
| 585 | <code>                        end else begin // CL_S or CL_O upgrade via CleanUnique</code> | Nếu HIT nhưng chỉ đang ở `CL_S` hoặc `CL_O` (chưa có quyền ghi): |
| 586 | <code>                            p_hit_kept &lt;= 1'b1;</code> | Đánh dấu `p_hit_kept = 1` (muốn giữ data local khi upgrade). |
| 587 | <code>                            arvalid    &lt;= 1'b1;</code> | Bật `arvalid = 1`. |
| 588 | <code>                            araddr     &lt;= {p_tag, p_set, {OFFSET_BITS{1'b0}}};</code> | Địa chỉ căn lề 64B. |
| 589 | <code>                            arsnoop    &lt;= ARSNOOP_CLEAN_UNIQUE;</code> | Gửi `ARSNOOP_CLEAN_UNIQUE` để xin độc quyền và invalidate peers. |
| 590 | <code>                            m_state    &lt;= M_AR_WAIT;</code> | Sang `M_AR_WAIT`. |
| 591 | <code>                        end</code> | Kết thúc nhánh `m_hit`. |
| 592 | <code>                    end else begin // Cache Miss</code> | Ngược lại là Cache MISS: |
| 593 | <code>                        p_way &lt;= m_vic_way_c;</code> | Chốt `p_way = m_vic_way_c`. |
| 594 | <code>                        if (m_vic_st_c != CL_I) begin</code> | Nếu way nạn nhân đang chứa dòng hợp lệ (`!= CL_I`): |
| 595 | <code>                            p_need_refill &lt;= 1'b1;</code> | Bật `p_need_refill = 1` (để sau khi đuổi victim xong sẽ quay lại phát `AR`). |
| 596 | <code>                            awvalid &lt;= 1'b1;</code> | Bật `awvalid = 1`. |
| 597 | <code>                            awaddr  &lt;= {m_vic_tag_c, p_set, {OFFSET_BITS{1'b0}}};</code> | Địa chỉ của victim `{m_vic_tag_c, p_set, 6'b0}`. |
| 598 | <code>                            awsnoop &lt;= (m_vic_st_c == CL_M &#124;&#124; m_vic_st_c == CL_O) ? AWSNOOP_WRITE_BACK : AWSNOOP_EVICT;</code> | Victim dirty (`M`/`O`) -> `WriteBack`; sạch (`E`/`S`) -> `Evict` tường minh. |
| 599 | <code>                            m_state &lt;= M_AW_WAIT;</code> | Sang `M_AW_WAIT`. |
| 600 | <code>                        end else begin</code> | Nếu way nạn nhân đang trống (`CL_I`): |
| 601 | <code>                            arvalid &lt;= 1'b1;</code> | Bật `arvalid = 1` ngay. |
| 602 | <code>                            araddr  &lt;= {p_tag, p_set, {OFFSET_BITS{1'b0}}};</code> | Địa chỉ line cần nạp. |
| 603 | <code>                            arsnoop &lt;= (p_op == 3'd0) ? ARSNOOP_READ_SHARED : ARSNOOP_READ_UNIQUE;</code> | Đọc (`op=0`) gửi `ReadShared`; `ReadUnique`/`Write32` gửi `ReadUnique`. |
| 604 | <code>                            m_state &lt;= M_AR_WAIT;</code> | Sang `M_AR_WAIT`. |
| 605 | <code>                        end</code> | Kết thúc nhánh victim. |
| 606 | <code>                    end</code> | Kết thúc nhánh MISS. |
| 607 | <code>                end</code> | Kết thúc `M_CHK`. |
| 609 | <code>                M_HIT_RD0: begin</code> | Nhánh **`M_HIT_RD0`**: |
| 610 | <code>                    m_state &lt;= M_HIT_RD;</code> | Chờ 1 chu kỳ BRAM xuất dữ liệu ra `ram_q0..3` rồi sang `M_HIT_RD`. |
| 611 | <code>                end</code> | Kết thúc `M_HIT_RD0`. |
| 613 | <code>                M_HIT_RD: begin</code> | Nhánh **`M_HIT_RD`**: |
| 614 | <code>                    cmd_rdata &lt;= ram_word_c;</code> | Chốt `cmd_rdata = ram_word_c`. |
| 615 | <code>                    cmd_done  &lt;= 1'b1;</code> | Bật `cmd_done = 1`. |
| 616 | <code>                    m_state   &lt;= M_IDLE;</code> | Về `M_IDLE`. |
| 617 | <code>                end</code> | Kết thúc `M_HIT_RD`. |
| 619 | <code>                M_HIT_WR: begin</code> | Nhánh **`M_HIT_WR`**: |
| 620 | <code>                    cmd_rdata &lt;= p_wdata;</code> | Trả `cmd_rdata = p_wdata`. |
| 621 | <code>                    cmd_done  &lt;= 1'b1;</code> | Bật `cmd_done = 1`. |
| 622 | <code>                    m_state   &lt;= M_IDLE;</code> | Về `M_IDLE`. |
| 623 | <code>                end</code> | Kết thúc `M_HIT_WR`. |
| 625 | <code>                M_AR_WAIT: begin</code> | Nhánh **`M_AR_WAIT`**: |
| 626 | <code>                    if (arready) begin</code> | Khi controller nhận `AR` (`arready=1`): |
| 627 | <code>                        arvalid &lt;= 1'b0;</code> | Hạ `arvalid = 0`. |
| 628 | <code>                        rready  &lt;= 1'b1;</code> | Bật `rready = 1`. |
| 629 | <code>                        m_beat  &lt;= 2'd0;</code> | Reset `m_beat = 0`. |
| 630 | <code>                        m_state &lt;= M_R_WAIT;</code> | Sang `M_R_WAIT`. |
| 631 | <code>                    end</code> | Kết thúc `if`. |
| 632 | <code>                end</code> | Kết thúc `M_AR_WAIT`. |
| 634 | <code>                M_R_WAIT: begin</code> | Nhánh **`M_R_WAIT`**: |
| 635 | <code>                    if (rvalid) begin</code> | Khi có beat đọc hợp lệ (`rvalid=1`): |
| 636 | <code>                        if (m_beat == 2'd0) begin</code> | Tại beat `0`: |
| 637 | <code>                            p_hit_kept &lt;= (arsnoop == ARSNOOP_CLEAN_UNIQUE) &amp;&amp; p_hit_kept &amp;&amp; p_still_valid_c;</code> | Chốt `p_hit_kept` chỉ còn `1` nếu là `CleanUnique` và dòng local vẫn còn sống (`p_still_valid_c`). |
| 638 | <code>                            p_rdirty   &lt;= rresp[2];</code> | Chốt `p_rdirty = rresp[2]` (`PassDirty`). |
| 639 | <code>                        end</code> | Kết thúc `if (m_beat == 0)`. |
| 640 | <code>                        if (rresp[1:0] != 2'b00)</code> | Nếu `rresp[1:0] != OKAY`: |
| 641 | <code>                            p_rerr &lt;= 1'b1;</code> | Đánh dấu `p_rerr = 1`. |
| 643 | <code>                        if (p_op == 3'd2) begin</code> | Nếu lệnh là `Write32` (`op=2`): |
| 644 | <code>                            cmd_rdata &lt;= p_wdata;</code> | Echo `cmd_rdata = p_wdata`. |
| 645 | <code>                        end else if (m_beat == p_beat) begin</code> | Ngược lại nếu đang ở đúng beat cần đọc (`m_beat == p_beat`): |
| 646 | <code>                            if (cu_keep_data_c)</code> | Nếu đang giữ data local (`cu_keep_data_c=1`): |
| 647 | <code>                                p_fetch_rdata &lt;= 1'b1;</code> | Hẹn đọc lại từ BRAM ở `M_RACK` (`p_fetch_rdata = 1`). |
| 648 | <code>                            else</code> | Ngược lại (đã refill data mới từ bus): |
| 649 | <code>                                cmd_rdata &lt;= rdata_word_c;</code> | Lấy thẳng `cmd_rdata = rdata_word_c`. |
| 650 | <code>                        end</code> | Kết thúc `if/else`. |
| 652 | <code>                        if (rlast) begin</code> | Khi gặp `rlast=1`: |
| 653 | <code>                            rready  &lt;= 1'b0;</code> | Hạ `rready = 0`. |
| 654 | <code>                            rack    &lt;= 1'b1;</code> | Bật xung `rack = 1`. |
| 655 | <code>                            m_state &lt;= M_RACK;</code> | Sang `M_RACK`. |
| 656 | <code>                        end else begin</code> | Các beat `0..2`: |
| 657 | <code>                            m_beat &lt;= m_beat + 2'd1;</code> | Tăng `m_beat`. |
| 658 | <code>                        end</code> | Kết thúc `if/else (rlast)`. |
| 659 | <code>                    end</code> | Kết thúc `if (rvalid)`. |
| 660 | <code>                end</code> | Kết thúc `M_R_WAIT`. |
| 662 | <code>                M_RACK: begin</code> | Nhánh **`M_RACK`**: |
| 663 | <code>                    if (p_fetch_rdata)</code> | Nếu có hẹn đọc BRAM (`p_fetch_rdata=1`): |
| 664 | <code>                        cmd_rdata &lt;= ram_word_c;</code> | Chốt `cmd_rdata = ram_word_c`. |
| 665 | <code>                    cmd_err  &lt;= p_rerr;</code> | Chốt `cmd_err = p_rerr`. |
| 666 | <code>                    cmd_done &lt;= 1'b1;</code> | Bật `cmd_done = 1`. |
| 667 | <code>                    m_state  &lt;= M_IDLE;</code> | Về `M_IDLE`. |
| 668 | <code>                end</code> | Kết thúc `M_RACK`. |
| 670 | <code>                M_AW_WAIT: begin</code> | Nhánh **`M_AW_WAIT`**: |
| 671 | <code>                    if (awready) begin</code> | Khi controller nhận `AW` (`awready=1`): |
| 672 | <code>                        awvalid &lt;= 1'b0;</code> | Hạ `awvalid = 0`. |
| 673 | <code>                        m_beat  &lt;= 2'd0;</code> | Reset `m_beat = 0`. |
| 674 | <code>                        if (awsnoop == AWSNOOP_WRITE_BACK) begin</code> | Nếu là `WriteBack`: |
| 675 | <code>                            m_state &lt;= M_WB_RD;</code> | Sang `M_WB_RD` để đẩy 4 beat từ BRAM (beat 0 đã bắt đầu đọc ở dòng 388). |
| 676 | <code>                        end else begin</code> | Nếu là `Evict` (không có kênh W): |
| 677 | <code>                            bready  &lt;= 1'b1;</code> | Bật `bready = 1`. |
| 678 | <code>                            m_state &lt;= M_B_WAIT;</code> | Sang thẳng `M_B_WAIT`. |
| 679 | <code>                        end</code> | Kết thúc `if/else`. |
| 680 | <code>                    end</code> | Kết thúc `if (awready)`. |
| 681 | <code>                end</code> | Kết thúc `M_AW_WAIT`. |
| 683 | <code>                M_WB_RD: begin</code> | Nhánh **`M_WB_RD`**: |
| 684 | <code>                    wdata   &lt;= {ram_q3, ram_q2, ram_q1, ram_q0};</code> | Ghép 4 word 32-bit từ `ram_q3..q0` thành beat 128-bit `wdata`. |
| 685 | <code>                    wlast   &lt;= (m_beat == 2'd3);</code> | Bật `wlast` khi `m_beat == 3`. |
| 686 | <code>                    wvalid  &lt;= 1'b1;</code> | Bật `wvalid = 1`. |
| 687 | <code>                    m_state &lt;= M_W_WAIT;</code> | Sang `M_W_WAIT`. |
| 688 | <code>                end</code> | Kết thúc `M_WB_RD`. |
| 690 | <code>                M_W_WAIT: begin</code> | Nhánh **`M_W_WAIT`**: |
| 691 | <code>                    if (wready) begin</code> | Khi controller nhận beat ghi (`wready=1`): |
| 692 | <code>                        wvalid &lt;= 1'b0;</code> | Hạ `wvalid = 0`. |
| 693 | <code>                        if (m_beat == 2'd3) begin</code> | Nếu vừa gửi xong beat `3`: |
| 694 | <code>                            bready  &lt;= 1'b1;</code> | Bật `bready = 1`. |
| 695 | <code>                            m_state &lt;= M_B_WAIT;</code> | Sang `M_B_WAIT`. |
| 696 | <code>                        end else begin</code> | Chưa hết 4 beat: |
| 697 | <code>                            m_beat  &lt;= m_beat + 2'd1;</code> | Tăng `m_beat` (địa chỉ `m_beat+1` đã đưa vào BRAM ở dòng 390). |
| 698 | <code>                            m_state &lt;= M_WB_RD;</code> | Quay về `M_WB_RD`. |
| 699 | <code>                        end</code> | Kết thúc `if/else`. |
| 700 | <code>                    end</code> | Kết thúc `if (wready)`. |
| 701 | <code>                end</code> | Kết thúc `M_W_WAIT`. |
| 703 | <code>                M_B_WAIT: begin</code> | Nhánh **`M_B_WAIT`**: |
| 704 | <code>                    if (bvalid) begin</code> | Khi nhận phản hồi `bvalid=1`: |
| 705 | <code>                        bready &lt;= 1'b0;</code> | Hạ `bready = 0`. |
| 706 | <code>                        wack   &lt;= 1'b1;</code> | Bật xung `wack = 1`. |
| 707 | <code>                        if (bresp != 2'b00)</code> | Nếu `bresp != OKAY`: |
| 708 | <code>                            cmd_err &lt;= 1'b1;</code> | Đặt `cmd_err = 1`. |
| 709 | <code>                        m_state &lt;= M_WACK;</code> | Sang `M_WACK`. |
| 710 | <code>                    end</code> | Kết thúc `if (bvalid)`. |
| 711 | <code>                end</code> | Kết thúc `M_B_WAIT`. |
| 713 | <code>                M_WACK: begin</code> | Nhánh **`M_WACK`**: |
| 714 | <code>                    if (p_need_refill &amp;&amp; !cmd_err) begin</code> | Nếu đuổi victim xong và cần refill dòng mới (`p_need_refill && !cmd_err`): |
| 715 | <code>                        p_need_refill &lt;= 1'b0;</code> | Xóa `p_need_refill = 0`. |
| 716 | <code>                        arvalid &lt;= 1'b1;</code> | Bật `arvalid = 1`. |
| 717 | <code>                        araddr  &lt;= {p_tag, p_set, {OFFSET_BITS{1'b0}}};</code> | Địa chỉ dòng miss mới `{p_tag, p_set, 6'b0}`. |
| 718 | <code>                        arsnoop &lt;= (p_op == 3'd0) ? ARSNOOP_READ_SHARED : ARSNOOP_READ_UNIQUE;</code> | `ReadShared` nếu `op=0`, `ReadUnique` nếu `op=1` hoặc `2`. |
| 719 | <code>                        m_state &lt;= M_AR_WAIT;</code> | Sang `M_AR_WAIT`. |
| 720 | <code>                    end else begin</code> | Ngược lại (lệnh `Evict` độc lập hoặc có lỗi): |
| 721 | <code>                        cmd_done &lt;= 1'b1;</code> | Bật `cmd_done = 1`. |
| 722 | <code>                        m_state  &lt;= M_IDLE;</code> | Về `M_IDLE`. |
| 723 | <code>                    end</code> | Kết thúc `if/else`. |
| 724 | <code>                end</code> | Kết thúc `M_WACK`. |
| 726 | <code>                default: m_state &lt;= M_IDLE;</code> | Nhánh mặc định an toàn về `M_IDLE`. |
| 727 | <code>            endcase</code> | Kết thúc `case (m_state)`. |
| 728 | <code>        end</code> | Kết thúc `else`. |
| 729 | <code>    end</code> | Kết thúc `always` Master FSM. |
| 731 | <code>    // ---- Snoop Sequential FSM ---------------------------------------------</code> | Khối tuần tự Snoop FSM (5 trạng thái): |
| 732 | <code>    always @(posedge clk or negedge rst_n) begin</code> | Cạnh lên `clk` hoặc reset tích cực thấp: |
| 733 | <code>        if (!rst_n) begin</code> | Khi reset: |
| 734 | <code>            sn_state   &lt;= SN_IDLE;</code> | Về `SN_IDLE`. |
| 735 | <code>            sn_way     &lt;= 2'd0;</code> | Xóa `sn_way`. |
| 736 | <code>            sn_set_reg &lt;= {INDEX_BITS{1'b0}};</code> | Xóa `sn_set_reg`. |
| 737 | <code>            sn_beat    &lt;= 2'd0;</code> | Xóa `sn_beat`. |
| 738 | <code>            crvalid    &lt;= 1'b0;</code> | Xóa `crvalid`. |
| 739 | <code>            crresp     &lt;= 5'd0;</code> | Xóa `crresp`. |
| 740 | <code>            cdvalid    &lt;= 1'b0;</code> | Xóa `cdvalid`. |
| 741 | <code>            cddata     &lt;= {DATA_WIDTH{1'b0}};</code> | Xóa `cddata`. |
| 742 | <code>            cdlast     &lt;= 1'b0;</code> | Xóa `cdlast`. |
| 743 | <code>        end else begin</code> | Khi chạy bình thường: |
| 744 | <code>            if (crvalid &amp;&amp; crready)</code> | Cho phép hạ `crvalid` bất cứ lúc nào khi `crready=1` (có thể bắt tay `CR` song song khi đang đọc `CD`!). |
| 745 | <code>                crvalid &lt;= 1'b0;</code> | Hạ `crvalid = 0`. |
| 747 | <code>            case (sn_state)</code> | Rẽ nhánh theo `sn_state`: |
| 748 | <code>                SN_IDLE: begin</code> | Nhánh **`SN_IDLE`**: |
| 749 | <code>                    cdvalid &lt;= 1'b0;</code> | Giữ `cdvalid = 0`. |
| 750 | <code>                    if (sn_accept_c) begin</code> | Khi nhận snoop (`sn_accept_c = acvalid && acready`): |
| 751 | <code>                        crvalid    &lt;= 1'b1;</code> | Bật `crvalid = 1`. |
| 752 | <code>                        crresp     &lt;= s_crresp_c;</code> | Chốt `crresp = s_crresp_c`. |
| 753 | <code>                        sn_way     &lt;= s_hit_way_c;</code> | Chốt `sn_way = s_hit_way_c`. |
| 754 | <code>                        sn_set_reg &lt;= sn_set;</code> | Chốt `sn_set_reg = sn_set`. |
| 755 | <code>                        sn_beat    &lt;= 2'd0;</code> | Reset `sn_beat = 0`. |
| 756 | <code>                        sn_state   &lt;= s_send_cd_c ? SN_RD0 : SN_CR;</code> | Nếu cần gửi `CD` (`s_send_cd_c=1`) thì sang `SN_RD0`, không thì sang `SN_CR`. |
| 757 | <code>                    end</code> | Kết thúc `if (sn_accept_c)`. |
| 758 | <code>                end</code> | Kết thúc `SN_IDLE`. |
| 760 | <code>                SN_CR: begin</code> | Nhánh **`SN_CR`**: |
| 761 | <code>                    if (!crvalid &#124;&#124; crready)</code> | Khi `CR` đã bắt tay xong (`!crvalid \|\| crready`): |
| 762 | <code>                        sn_state &lt;= SN_IDLE;</code> | Quay về `SN_IDLE`. |
| 763 | <code>                end</code> | Kết thúc `SN_CR`. |
| 765 | <code>                SN_RD0: begin</code> | Nhánh **`SN_RD0`**: |
| 766 | <code>                    sn_state &lt;= SN_RD;</code> | Chờ 1 chu kỳ BRAM đọc xong beat 0 của line cần snoop rồi sang `SN_RD`. |
| 767 | <code>                end</code> | Kết thúc `SN_RD0`. |
| 769 | <code>                SN_RD: begin</code> | Nhánh **`SN_RD`**: |
| 770 | <code>                    cddata   &lt;= {ram_q3, ram_q2, ram_q1, ram_q0};</code> | Ghép `{ram_q3, ram_q2, ram_q1, ram_q0}` vào `cddata`. |
| 771 | <code>                    cdlast   &lt;= (sn_beat == 2'd3);</code> | Bật `cdlast` nếu `sn_beat == 3`. |
| 772 | <code>                    cdvalid  &lt;= 1'b1;</code> | Bật `cdvalid = 1`. |
| 773 | <code>                    sn_state &lt;= SN_CD;</code> | Sang `SN_CD`. |
| 774 | <code>                end</code> | Kết thúc `SN_RD`. |
| 776 | <code>                SN_CD: begin</code> | Nhánh **`SN_CD`**: |
| 777 | <code>                    if (cdready) begin</code> | Khi controller nhận beat `CD` (`cdready=1`): |
| 778 | <code>                        cdvalid &lt;= 1'b0;</code> | Hạ `cdvalid = 0`. |
| 779 | <code>                        if (sn_beat == 2'd3)</code> | Nếu đã gửi beat `3`: |
| 780 | <code>                            sn_state &lt;= (!crvalid &#124;&#124; crready) ? SN_IDLE : SN_CR;</code> | Về `SN_IDLE` nếu `CR` đã xong, không thì chờ nốt ở `SN_CR`. |
| 781 | <code>                        else begin</code> | Chưa hết 4 beat: |
| 782 | <code>                            sn_beat  &lt;= sn_beat + 2'd1;</code> | Tăng `sn_beat` (địa chỉ `sn_beat+1` đã nạp vào BRAM ở dòng 352). |
| 783 | <code>                            sn_state &lt;= SN_RD;</code> | Quay lại `SN_RD`. |
| 784 | <code>                        end</code> | Kết thúc `if/else`. |
| 785 | <code>                    end</code> | Kết thúc `if (cdready)`. |
| 786 | <code>                end</code> | Kết thúc `SN_CD`. |
| 788 | <code>                default: sn_state &lt;= SN_IDLE;</code> | Nhánh mặc định an toàn về `SN_IDLE`. |
| 789 | <code>            endcase</code> | Kết thúc `case (sn_state)`. |
| 790 | <code>        end</code> | Kết thúc `else`. |
| 791 | <code>    end</code> | Kết thúc `always` Snoop FSM. |
| 793 | <code>endmodule</code> | Kết thúc module `ace_l1d_agent`. |

---

## 7. ace_directory_controller.v — Bộ điều khiển Sparse Directory AMBA 4 ACE (821 dòng)

**Đường dẫn:** `rtl/ace/ace_directory_controller.v` (821 dòng)

**Tóm tắt:** Trái tim của hệ thống: thực thi 8 kênh AMBA 4 ACE (`AR/R/AW/W/B/AC/CR/CD` + `RACK/WACK`), 1 giao dịch toàn cục tại một thời điểm, line `64B` chia thành `4 beat × 128 bit`, `Outer Shareable (2'b10)`, `AxCACHE=4'b1111`, `INCR`, `AxLEN=3`, `AxSIZE=4`, `ID=0`. Chỉ dùng **1 `line_buf[0:3]` (4×128 bit)** và **1 mạng OR dữ liệu `sel_beat_data_c`** dùng chung cho `W` và `CD` để tiết kiệm FF/MUX. Có blocking replacement back-invalidation (`evict_is_recall`) và cờ lỗi sticky `protocol_fault_o`.

### Thầy hay hỏi gì ở file này?

- **Tại sao không cần mảng `state`/`dirty` riêng?** 4 trạng thái directory suy ra từ `{valid, sharers, owner_valid, owner}`: `uncached` (`valid=0`), `shared_no_owner` (`valid=1, owner_valid=0`), `shared_owned` (`valid=1, owner_valid=1, >1 sharer`), `unique_owned` (`owner_valid=1, 1 sharer`). Phân biệt `E` hay `M` nằm ở từng L1D.
- **Ưu tiên AW hay AR khi 1 lõi bật cả hai?** Dòng 259 & 365-366 ưu tiên `AW` (`awvalid_i[m]`) trước `AR` để giải phóng writeback/evict trước.
- **Tại sao `S_DIR_CMP` có mặt dù comment dòng 132 ghi `13 states`?** Comment dòng 132 bị cũ; thực tế có **15 trạng thái** (`0..14`) vì sau này đã tách thêm `S_DIR_CMP (14)` để làm tầng pipeline so sánh tag đạt 83.31 MHz.
- **Tại sao `tx_fault` lại vẫn trả đủ `req_len_reg + 1` beat 0 (với AR) hoặc hút hết W (với AW)?** Để bus ACE không bị deadlock/treo handshake giữa master và slave khi phát hiện giao dịch lỗi, đồng thời trả `SLVERR` (`2'b10`) và tuyệt đối không ghi sửa directory.
- **Khác biệt MOESI vs MESI ở đâu?** Ở `S_SNOOP_CR` dòng 688-696: khi xử lý `ReadShared` gặp Owner, nếu `PassDirty=0` (chuẩn MOESI) thì controller **không ghi memory** (`need_mem_wr` vẫn bằng `0`) và giữ `owner_id` cũ (đang ở `O`). Nếu `PassDirty=1` (kiểu MESI) thì mới phải flush xuống memory và xóa Owner.

### Giải thích từng dòng

| Dòng | Code | Giải thích |
| :---: | :--- | :--- |
| 1 | <code>`timescale 1ns/1ps</code> | Đơn vị thời gian mô phỏng `1ns/1ps`. |
| 3 | <code>// AMBA ACE Sparse Directory Controller (Control.txt frozen spec):</code> | Ghi chú đặc tả `Control.txt` đã chốt: |
| 4 | <code>// - 4 cores (elaborates up to 16), 64B cache lines, 128-bit 4-beat ACE transfers</code> | 4 lõi (elaborate được lên 16), line 64B, ACE 128-bit × 4 beat. |
| 5 | <code>// - AR/R/AW/W/B/AC/CR/CD + RACK/WACK; Outer Shareable, INCR, AxLEN=3, AxSIZE=4, ID=0</code> | Đủ 8 kênh ACE + `RACK/WACK`; các thuộc tính cố định (`Outer Shareable`, `INCR`, `AxLEN=3`, `AxSIZE=4`, `ID=0`). |
| 6 | <code>// - Master ops: ReadShared, ReadUnique, CleanUnique, WriteBack, Evict</code> | 5 lệnh master hỗ trợ: `ReadShared`, `ReadUnique`, `CleanUnique`, `WriteBack`, `Evict`. |
| 7 | <code>// - Snoop ops : ReadShared, ReadUnique, CleanInvalid, MakeInvalid</code> | 4 lệnh snoop hỗ trợ: `ReadShared`, `ReadUnique`, `CleanInvalid`, `MakeInvalid`. |
| 8 | <code>// - Sticky protocol_fault_o without directory mutation on unsupported/invalid encodings</code> | Bật sticky `protocol_fault_o` và không sửa directory khi nhận mã lệnh lạ/sai ràng buộc. |
| 9 | <code>// - Single shared 4x128-bit line buffer to minimize flip-flops &amp; mux area</code> | Dùng chung 1 bộ đệm 4×128-bit để giảm FF và MUX. |
| 10 | <code>module ace_directory_controller #(</code> | Khai báo module `ace_directory_controller`. |
| 11 | <code>    parameter NUM_CORES   = 4,</code> | `NUM_CORES = 4` lõi mặc định. |
| 12 | <code>    parameter ADDR_WIDTH  = 32,</code> | `ADDR_WIDTH = 32` bit địa chỉ vật lý. |
| 13 | <code>    parameter DATA_WIDTH  = 128,</code> | `DATA_WIDTH = 128` bit/beat (`16 byte/beat`, 4 beat = 64B). |
| 14 | <code>    parameter STRB_WIDTH  = 16,</code> | `STRB_WIDTH = 16` bit (`128 / 8 = 16` byte). |
| 15 | <code>    parameter ID_W        = 1,</code> | `ID_W = 1` bit (luôn bằng `0` vì chỉ có 1 giao dịch toàn cục đang bay). |
| 16 | <code>    parameter OFFSET_BITS = 6,</code> | `OFFSET_BITS = 6` vì `2^6 = 64 byte` / cache line. |
| 17 | <code>    parameter ENTRIES     = 64 * NUM_CORES,</code> | `ENTRIES = 64 * NUM_CORES` (4 lõi = `256` mục; 8 lõi = `512` mục). |
| 18 | <code>    parameter SETS        = ENTRIES / 4,</code> | `SETS = ENTRIES / 4` vì directory 4-way (4 lõi = `64` set; 8 lõi = `128` set). |
| 19 | <code>    parameter INDEX_BITS  = ((SETS &gt; 1   ? 1 : 0) + (SETS &gt; 2   ? 1 : 0) + (SETS &gt; 4   ? 1 : 0) +</code> | Tính `INDEX_BITS = ceil(log2(SETS))` nội tuyến bằng tổng bit điều kiện (bắt đầu): |
| 20 | <code>                             (SETS &gt; 8   ? 1 : 0) + (SETS &gt; 16  ? 1 : 0) + (SETS &gt; 32  ? 1 : 0) +</code> | Phần giữa chuỗi điều kiện (tới `> 32` cho 64 set -> `6` bit): |
| 21 | <code>                             (SETS &gt; 64  ? 1 : 0) + (SETS &gt; 128 ? 1 : 0) + (SETS &gt; 256 ? 1 : 0)),</code> | Phần cuối chuỗi điều kiện (4 lõi -> `6` bit, 8 lõi -> `7` bit, tối đa 512 set -> `9` bit). |
| 22 | <code>    parameter TAG_W       = ADDR_WIDTH - OFFSET_BITS - INDEX_BITS,</code> | `TAG_W = 32 - 6 - INDEX_BITS` (4 lõi: `20` bit; 8 lõi: `19` bit). |
| 23 | <code>    parameter OWNER_W     = ((NUM_CORES &gt; 1 ? 1 : 0) + (NUM_CORES &gt; 2 ? 1 : 0) +</code> | Tính `OWNER_W = ceil(log2(NUM_CORES))` nội tuyến (bắt đầu): |
| 24 | <code>                             (NUM_CORES &gt; 4 ? 1 : 0) + (NUM_CORES &gt; 8 ? 1 : 0) +</code> | 4 lõi -> `2` bit, 8 lõi -> `3` bit: |
| 25 | <code>                             (NUM_CORES &gt; 16 ? 1 : 0))</code> | Hỗ trợ tới 32 lõi (`5` bit). |
| 26 | <code>)(</code> | Đóng tham số, mở cổng. |
| 27 | <code>    input  wire                              clk,</code> | Xung clock hệ thống. |
| 28 | <code>    input  wire                              rst_n,</code> | Reset bất đồng bộ tích cực thấp. |
| 30 | <code>    // ---- AR Channel -------------------------------------------------------</code> | Kênh AR (Read / Upgrade Address), ghép phẳng theo `NUM_CORES`: |
| 31 | <code>    input  wire [NUM_CORES-1:0]              arvalid_i,</code> | `arvalid_i`: từng lõi báo có yêu cầu AR hợp lệ. |
| 32 | <code>    output wire [NUM_CORES-1:0]              arready_o,</code> | `arready_o`: controller báo nhận AR (one-hot cho đúng lõi thắng). |
| 33 | <code>    input  wire [NUM_CORES*ID_W-1:0]         arid_i,</code> | `arid_i`: ID giao dịch đọc (`1` bit/lõi, bắt buộc `0`). |
| 34 | <code>    input  wire [NUM_CORES*ADDR_WIDTH-1:0]   araddr_i,</code> | `araddr_i`: địa chỉ byte đầu line (`32` bit/lõi, bắt buộc 6 bit thấp = `0`). |
| 35 | <code>    input  wire [NUM_CORES*8-1:0]            arlen_i,</code> | `arlen_i`: số beat trừ 1 (`8` bit/lõi; bắt buộc `3` => `3+1 = 4` beat). |
| 36 | <code>    input  wire [NUM_CORES*3-1:0]            arsize_i,</code> | `arsize_i`: kích thước beat (`3` bit/lõi; bắt buộc `4` => `2^4 = 16` byte = `128` bit). |
| 37 | <code>    input  wire [NUM_CORES*2-1:0]            arburst_i,</code> | `arburst_i`: kiểu burst (`2` bit/lõi; bắt buộc `2'b01` = `INCR`). |
| 38 | <code>    input  wire [NUM_CORES-1:0]              arlock_i,</code> | `arlock_i`: truy cập exclusive AXI (`1` bit/lõi; bắt buộc `0`). |
| 39 | <code>    input  wire [NUM_CORES*4-1:0]            arcache_i,</code> | `arcache_i`: thuộc tính bộ nhớ (`4` bit/lõi; bắt buộc `4'b1111` = WB/RWA/Modifiable). |
| 40 | <code>    input  wire [NUM_CORES*3-1:0]            arprot_i,</code> | `arprot_i`: quyền bảo mật (`3` bit/lõi; được chuyển tiếp sang `acprot_o`). |
| 41 | <code>    input  wire [NUM_CORES*4-1:0]            arsnoop_i,</code> | `arsnoop_i`: mã lệnh coherent đọc (`4` bit/lõi: `0001`/`0111`/`1011`). |
| 42 | <code>    input  wire [NUM_CORES*2-1:0]            ardomain_i,</code> | `ardomain_i`: miền chia sẻ (`2` bit/lõi; bắt buộc `2'b10` = Outer Shareable). |
| 44 | <code>    // ---- R Channel + RACK -------------------------------------------------</code> | Kênh R (Read Data & Response) + `RACK`: |
| 45 | <code>    output wire [NUM_CORES-1:0]              rvalid_o,</code> | `rvalid_o`: báo có beat đọc hợp lệ (one-hot). |
| 46 | <code>    input  wire [NUM_CORES-1:0]              rready_i,</code> | `rready_i`: lõi yêu cầu báo sẵn sàng nhận beat đọc. |
| 47 | <code>    output wire [NUM_CORES*ID_W-1:0]         rid_o,</code> | `rid_o`: ID phản hồi đọc (luôn bằng `0`). |
| 48 | <code>    output wire [NUM_CORES*DATA_WIDTH-1:0]   rdata_o,</code> | `rdata_o`: 128-bit dữ liệu đọc/beat (broadcast từ `rdata_beat_c`). |
| 49 | <code>    output wire [NUM_CORES*4-1:0]            rresp_o,</code> | `rresp_o`: 4 bit/lõi = `{IsShared, PassDirty, Resp[1:0]}`. |
| 50 | <code>    output wire [NUM_CORES-1:0]              rlast_o,</code> | `rlast_o`: bằng `1` ở beat cuối (`beat 3` nếu hợp lệ). |
| 51 | <code>    input  wire [NUM_CORES-1:0]              rack_i,</code> | `rack_i`: tín hiệu ACE xác nhận master đã nhận xong giao dịch đọc (chống race với snoop mới). |
| 53 | <code>    // ---- AW Channel -------------------------------------------------------</code> | Kênh AW (WriteBack / Evict Address): |
| 54 | <code>    input  wire [NUM_CORES-1:0]              awvalid_i,</code> | `awvalid_i`: từng lõi báo có yêu cầu AW. |
| 55 | <code>    output wire [NUM_CORES-1:0]              awready_o,</code> | `awready_o`: controller báo nhận AW (one-hot, ưu tiên hơn AR cùng lõi). |
| 56 | <code>    input  wire [NUM_CORES*ID_W-1:0]         awid_i,</code> | `awid_i`: ID ghi (`1` bit/lõi, bắt buộc `0`). |
| 57 | <code>    input  wire [NUM_CORES*ADDR_WIDTH-1:0]   awaddr_i,</code> | `awaddr_i`: địa chỉ line 64B (`32` bit/lõi). |
| 58 | <code>    input  wire [NUM_CORES*8-1:0]            awlen_i,</code> | `awlen_i`: độ dài burst (`8` bit/lõi, bắt buộc `3` = 4 beat). |
| 59 | <code>    input  wire [NUM_CORES*3-1:0]            awsize_i,</code> | `awsize_i`: kích thước beat (`3` bit/lõi, bắt buộc `4` = 16 byte). |
| 60 | <code>    input  wire [NUM_CORES*2-1:0]            awburst_i,</code> | `awburst_i`: kiểu burst (`2` bit/lõi, bắt buộc `2'b01` = `INCR`). |
| 61 | <code>    input  wire [NUM_CORES-1:0]              awlock_i,</code> | `awlock_i`: lock (`1` bit/lõi, bắt buộc `0`). |
| 62 | <code>    input  wire [NUM_CORES*4-1:0]            awcache_i,</code> | `awcache_i`: thuộc tính cache (`4` bit/lõi, bắt buộc `4'b1111`). |
| 63 | <code>    input  wire [NUM_CORES*3-1:0]            awprot_i,</code> | `awprot_i`: quyền bảo mật (`3` bit/lõi). |
| 64 | <code>    input  wire [NUM_CORES*3-1:0]            awsnoop_i,</code> | `awsnoop_i`: mã lệnh coherent ghi (`3` bit/lõi: `011`=WriteBack, `100`=Evict). |
| 65 | <code>    input  wire [NUM_CORES*2-1:0]            awdomain_i,</code> | `awdomain_i`: miền chia sẻ (`2` bit/lõi, bắt buộc `2'b10` = Outer Shareable). |
| 67 | <code>    // ---- W Channel --------------------------------------------------------</code> | Kênh W (Write Data): |
| 68 | <code>    input  wire [NUM_CORES-1:0]              wvalid_i,</code> | `wvalid_i`: từng lõi báo có beat ghi hợp lệ. |
| 69 | <code>    output wire [NUM_CORES-1:0]              wready_o,</code> | `wready_o`: controller sẵn sàng nhận beat ghi (chỉ bật ở `S_W_WAIT` cho lõi đang chọn). |
| 70 | <code>    input  wire [NUM_CORES*DATA_WIDTH-1:0]   wdata_i,</code> | `wdata_i`: dữ liệu ghi `128` bit/lõi. |
| 71 | <code>    input  wire [NUM_CORES*STRB_WIDTH-1:0]   wstrb_i,</code> | `wstrb_i`: mặt nạ 16 byte ghi/lõi. |
| 72 | <code>    input  wire [NUM_CORES-1:0]              wlast_i,</code> | `wlast_i`: báo beat ghi cuối (`1` ở beat 3). |
| 74 | <code>    // ---- B Channel + WACK -------------------------------------------------</code> | Kênh B (Write Response) + `WACK`: |
| 75 | <code>    output wire [NUM_CORES-1:0]              bvalid_o,</code> | `bvalid_o`: báo phản hồi ghi hợp lệ (one-hot). |
| 76 | <code>    input  wire [NUM_CORES-1:0]              bready_i,</code> | `bready_i`: lõi báo sẵn sàng nhận phản hồi B. |
| 77 | <code>    output wire [NUM_CORES*ID_W-1:0]         bid_o,</code> | `bid_o`: ID phản hồi ghi (luôn `0`). |
| 78 | <code>    output wire [NUM_CORES*2-1:0]            bresp_o,</code> | `bresp_o`: mã phản hồi 2 bit/lõi (`2'b00`=OKAY, `2'b10`=SLVERR). |
| 79 | <code>    input  wire [NUM_CORES-1:0]              wack_i,</code> | `wack_i`: xác nhận ACE master đã xong giao dịch ghi. |
| 81 | <code>    // ---- AC Channel -------------------------------------------------------</code> | Kênh AC (Snoop Address, từ controller -> L1D): |
| 82 | <code>    output wire [NUM_CORES-1:0]              acvalid_o,</code> | `acvalid_o`: one-hot chọn lõi nhận snoop. |
| 83 | <code>    input  wire [NUM_CORES-1:0]              acready_i,</code> | `acready_i`: lõi mục tiêu sẵn sàng nhận snoop. |
| 84 | <code>    output wire [ADDR_WIDTH-1:0]             acaddr_o,</code> | `acaddr_o`: địa chỉ 64B line cần snoop (broadcast chung). |
| 85 | <code>    output wire [3:0]                        acsnoop_o,</code> | `acsnoop_o`: mã lệnh snoop 4-bit (broadcast chung). |
| 86 | <code>    output wire [2:0]                        acprot_o,</code> | `acprot_o`: thuộc tính bảo mật chuyển tiếp từ `req_prot_reg`. |
| 88 | <code>    // ---- CR Channel -------------------------------------------------------</code> | Kênh CR (Snoop Response, từ L1D -> controller): |
| 89 | <code>    input  wire [NUM_CORES-1:0]              crvalid_i,</code> | `crvalid_i`: lõi báo có phản hồi CR. |
| 90 | <code>    output wire [NUM_CORES-1:0]              crready_o,</code> | `crready_o`: controller sẵn sàng nhận CR (one-hot). |
| 91 | <code>    input  wire [NUM_CORES*5-1:0]            crresp_i,</code> | `crresp_i`: 5 bit/lõi: `[4]=WasUnique, [3]=IsShared, [2]=PassDirty, [1]=Error, [0]=DataTransfer`. |
| 93 | <code>    // ---- CD Channel -------------------------------------------------------</code> | Kênh CD (Snoop Data, từ L1D -> controller): |
| 94 | <code>    input  wire [NUM_CORES-1:0]              cdvalid_i,</code> | `cdvalid_i`: lõi báo có beat dữ liệu snoop. |
| 95 | <code>    output wire [NUM_CORES-1:0]              cdready_o,</code> | `cdready_o`: controller sẵn sàng nhận beat CD (one-hot). |
| 96 | <code>    input  wire [NUM_CORES*DATA_WIDTH-1:0]   cddata_i,</code> | `cddata_i`: 128-bit dữ liệu snoop/lõi. |
| 97 | <code>    input  wire [NUM_CORES-1:0]              cdlast_i,</code> | `cdlast_i`: báo beat CD cuối (`1` ở beat 3). |
| 99 | <code>    // ---- Downstream 64B Line Interface (to L2 / Backing AXI4 Memory) ------</code> | Giao diện xuống bộ nhớ chính / L2 (64B = 4 × 128-bit): |
| 100 | <code>    output wire                              mem_req_valid_o,</code> | `mem_req_valid_o`: gửi lệnh đọc/ghi xuống memory. |
| 101 | <code>    input  wire                              mem_req_ready_i,</code> | `mem_req_ready_i`: memory sẵn sàng nhận lệnh. |
| 102 | <code>    output wire                              mem_req_we_o,</code> | `mem_req_we_o`: `1` = ghi, `0` = đọc. |
| 103 | <code>    output wire [ADDR_WIDTH-1:0]             mem_req_addr_o,</code> | `mem_req_addr_o`: địa chỉ byte đầu line 64B. |
| 104 | <code>    output wire                              mem_wvalid_o,</code> | `mem_wvalid_o`: dữ liệu ghi memory hợp lệ. |
| 105 | <code>    input  wire                              mem_wready_i,</code> | `mem_wready_i`: memory sẵn sàng nhận beat ghi. |
| 106 | <code>    output wire [DATA_WIDTH-1:0]             mem_wdata_o,</code> | `mem_wdata_o`: 128-bit dữ liệu ghi xuống memory. |
| 107 | <code>    output wire [STRB_WIDTH-1:0]             mem_wstrb_o,</code> | `mem_wstrb_o`: 16-bit byte-strobe xuống memory. |
| 108 | <code>    output wire                              mem_wlast_o,</code> | `mem_wlast_o`: báo beat ghi cuối xuống memory. |
| 109 | <code>    input  wire                              mem_rvalid_i,</code> | `mem_rvalid_i`: memory trả beat đọc hợp lệ. |
| 110 | <code>    output wire                              mem_rready_o,</code> | `mem_rready_o`: controller sẵn sàng nhận beat đọc memory. |
| 111 | <code>    input  wire [DATA_WIDTH-1:0]             mem_rdata_i,</code> | `mem_rdata_i`: 128-bit dữ liệu đọc từ memory. |
| 112 | <code>    input  wire                              mem_rlast_i,</code> | `mem_rlast_i`: memory báo beat đọc cuối. |
| 114 | <code>    output reg                               protocol_fault_o</code> | Cờ báo lỗi giao thức dạng sticky (giữ `1` tới khi reset). |
| 115 | <code>);</code> | Đóng danh sách cổng. |
| 117 | <code>    // ---- AMBA ACE Encodings -----------------------------------------------</code> | Định nghĩa hằng số mã hóa chuẩn AMBA 4 ACE: |
| 118 | <code>    localparam [3:0] ARSNOOP_READ_SHARED   = 4'b0001;</code> | `ARSNOOP_READ_SHARED = 4'b0001` (đọc chia sẻ chuẩn ARM ACE). |
| 119 | <code>    localparam [3:0] ARSNOOP_READ_UNIQUE   = 4'b0111;</code> | `ARSNOOP_READ_UNIQUE = 4'b0111` (đọc độc quyền để ghi toàn/miss). |
| 120 | <code>    localparam [3:0] ARSNOOP_CLEAN_UNIQUE  = 4'b1011;</code> | `ARSNOOP_CLEAN_UNIQUE = 4'b1011` (nâng quyền từ `S`/`O` lên độc quyền khi đã có bản sao). |
| 121 | <code>    localparam [2:0] AWSNOOP_WRITE_BACK    = 3'b011;</code> | `AWSNOOP_WRITE_BACK = 3'b011` (ghi trả line dirty `M`/`O` về memory). |
| 122 | <code>    localparam [2:0] AWSNOOP_EVICT         = 3'b100;</code> | `AWSNOOP_EVICT = 3'b100` (báo loại bỏ line sạch `S`/`E` để giữ bao hàm hai chiều). |
| 123 | <code>    localparam [3:0] ACSNOOP_READ_SHARED   = 4'b0001;</code> | `ACSNOOP_READ_SHARED = 4'b0001` (snoop ép `E->S` hoặc `M->O` kèm `CD`). |
| 124 | <code>    localparam [3:0] ACSNOOP_READ_UNIQUE   = 4'b0111;</code> | `ACSNOOP_READ_UNIQUE = 4'b0111` (snoop lấy dữ liệu dirty và invalidate Owner). |
| 125 | <code>    localparam [3:0] ACSNOOP_CLEAN_INVALID = 4'b1001;</code> | `ACSNOOP_CLEAN_INVALID = 4'b1001` (snoop lấy dữ liệu dirty và xóa — dùng cho `CleanUnique` & recall victim). |
| 126 | <code>    localparam [3:0] ACSNOOP_MAKE_INVALID  = 4'b1101;</code> | `ACSNOOP_MAKE_INVALID = 4'b1101` (snoop xóa thẳng không cần trả dữ liệu — dùng cho sharer `S`). |
| 127 | <code>    localparam [1:0] DOMAIN_OUTER_SH       = 2'b10;</code> | `DOMAIN_OUTER_SH = 2'b10` (miền Outer Shareable theo bảng ACE). |
| 128 | <code>    localparam [3:0] CACHE_WB_RWA          = 4'b1111;</code> | `CACHE_WB_RWA = 4'b1111` (`[3]=WA, [2]=RA, [1]=Modifiable, [0]=Bufferable` -> Write-Back Read/Write-Allocate). |
| 129 | <code>    localparam [1:0] AXI_RESP_OKAY         = 2'b00;</code> | `AXI_RESP_OKAY = 2'b00` (giao dịch thành công). |
| 130 | <code>    localparam [1:0] AXI_RESP_SLVERR       = 2'b10;</code> | `AXI_RESP_SLVERR = 2'b10` (lỗi slave / giao dịch không hỗ trợ). |
| 132 | <code>    // ---- FSM States (13 states, 4-bit) -------------------------------------</code> | Hằng số trạng thái FSM 4-bit (comment ghi `13`, thực tế có `15` trạng thái `0..14` sau khi thêm `S_DIR_CMP`): |
| 133 | <code>    localparam [3:0] S_IDLE      = 4'd0;</code> | `S_IDLE (0)`: chờ giao dịch mới từ arbiter. |
| 134 | <code>    localparam [3:0] S_W_WAIT    = 4'd1;</code> | `S_W_WAIT (1)`: thu thập 4 beat kênh W vào `line_buf`. |
| 135 | <code>    localparam [3:0] S_LOOKUP    = 4'd2;</code> | `S_LOOKUP (2)`: phân tích kết quả directory và điều hướng FSM. |
| 136 | <code>    localparam [3:0] S_SNOOP_REQ = 4'd3;</code> | `S_SNOOP_REQ (3)`: phát `AC` lần lượt cho Owner rồi từng sharer. |
| 137 | <code>    localparam [3:0] S_SNOOP_CR  = 4'd4;</code> | `S_SNOOP_CR (4)`: chờ phản hồi 5-bit `CRRESP`. |
| 138 | <code>    localparam [3:0] S_SNOOP_CD  = 4'd5;</code> | `S_SNOOP_CD (5)`: nhận 4 beat `CD` vào `line_buf`. |
| 139 | <code>    localparam [3:0] S_MEM_REQ   = 4'd6;</code> | `S_MEM_REQ (6)`: phát yêu cầu đọc/ghi tới backing memory. |
| 140 | <code>    localparam [3:0] S_MEM_W     = 4'd7;</code> | `S_MEM_W (7)`: đẩy 4 beat từ `line_buf` xuống memory. |
| 141 | <code>    localparam [3:0] S_MEM_R     = 4'd8;</code> | `S_MEM_R (8)`: đọc 4 beat từ memory nạp vào `line_buf`. |
| 142 | <code>    localparam [3:0] S_DIR_UPD   = 4'd9;</code> | `S_DIR_UPD (9)`: bật `upd_en` ghi entry mới + Tree-PLRU vào `u_dir`. |
| 143 | <code>    localparam [3:0] S_R_RESP    = 4'd10;</code> | `S_R_RESP (10)`: xuất 4 beat đọc lên kênh R. |
| 144 | <code>    localparam [3:0] S_RACK_WAIT = 4'd11;</code> | `S_RACK_WAIT (11)`: chờ lõi bật `RACK`. |
| 145 | <code>    localparam [3:0] S_B_RESP    = 4'd12;</code> | `S_B_RESP (12)`: xuất phản hồi lên kênh B. |
| 146 | <code>    localparam [3:0] S_WACK_WAIT = 4'd13;</code> | `S_WACK_WAIT (13)`: chờ lõi bật `WACK`. |
| 147 | <code>    localparam [3:0] S_DIR_CMP   = 4'd14;</code> | `S_DIR_CMP (14)`: nhịp pipeline 1 chu kỳ cho tầng so sánh tag trong `u_dir`. |
| 149 | <code>    reg [3:0] state;</code> | Thanh ghi trạng thái FSM 4-bit. |
| 151 | <code>    // ---- Transaction Context ----------------------------------------------</code> | Thanh ghi chốt ngữ cảnh của giao dịch toàn cục duy nhất: |
| 152 | <code>    reg [NUM_CORES-1:0]  req_core_oh;</code> | One-hot của lõi yêu cầu. |
| 153 | <code>    reg [OWNER_W-1:0]    req_core_idx;</code> | Chỉ số nhị phân của lõi yêu cầu (`0..NUM_CORES-1`). |
| 154 | <code>    reg [ADDR_WIDTH-1:0] req_addr_reg;</code> | Địa chỉ giao dịch đã chốt. |
| 155 | <code>    reg [3:0]            req_arsnoop_reg;</code> | Mã `ARSNOOP` đã chốt. |
| 156 | <code>    reg [2:0]            req_awsnoop_reg;</code> | Mã `AWSNOOP` đã chốt. |
| 157 | <code>    reg [2:0]            req_prot_reg;</code> | Thuộc tính `AxPROT` đã chốt. |
| 158 | <code>    reg [7:0]            req_len_reg;</code> | Độ dài `AxLEN` đã chốt (dùng để trả đủ beat lỗi khi `tx_fault=1`). |
| 159 | <code>    reg                  req_is_aw;</code> | `1` nếu là giao dịch ghi (`AW`), `0` nếu là đọc/upgrade (`AR`). |
| 160 | <code>    reg                  tx_fault;</code> | `1` nếu giao dịch hiện tại bị lỗi giao thức. |
| 161 | <code>    reg                  tx_is_shared;</code> | Giá trị `IsShared` sẽ đặt vào `RRESP[3]`. |
| 162 | <code>    reg                  tx_pass_dirty;</code> | Giá trị `PassDirty` sẽ đặt vào `RRESP[2]`. |
| 163 | <code>    reg                  skip_dir_upd;</code> | `1` để bỏ qua ghi directory (stale WB/Evict hoặc lỗi CR/CD). |
| 165 | <code>    // Single shared 64B line buffer (reused across W, CD, MEM, and R)</code> | Bộ đệm 64B dùng chung cho W, CD, MEM và R: |
| 166 | <code>    reg [DATA_WIDTH-1:0] line_buf  [0:3];</code> | `line_buf[0:3]`: 4 thanh ghi × 128 bit = `512 bit` = `64 byte`. |
| 167 | <code>    reg [STRB_WIDTH-1:0] line_strb [0:3];</code> | `line_strb[0:3]`: 4 thanh ghi × 16 bit lưu `wstrb` của 4 beat W. |
| 168 | <code>    reg [7:0]            beat_cnt;</code> | `beat_cnt`: bộ đếm 8-bit (rộng 8-bit để khớp độ rộng `AxLEN` khi drain burst lỗi dài). |
| 170 | <code>    // Pending directory entry update &amp; conflict recall context</code> | Ngữ cảnh cập nhật directory và xử lý recall victim: |
| 171 | <code>    reg [1:0]            tx_way;</code> | `tx_way`: way 2-bit sẽ ghi khi tới `S_DIR_UPD`. |
| 172 | <code>    reg                  n_valid;</code> | `n_valid`: bit `valid` mới. |
| 173 | <code>    reg [NUM_CORES-1:0]  n_sharers;</code> | `n_sharers`: bitmap `sharers` mới. |
| 174 | <code>    reg                  n_owner_valid;</code> | `n_owner_valid`: bit `owner_valid` mới. |
| 175 | <code>    reg [OWNER_W-1:0]    n_owner_id;</code> | `n_owner_id`: ID `owner_id` mới. |
| 176 | <code>    reg [TAG_W-1:0]      evict_tag_reg;</code> | `evict_tag_reg`: tag của victim cần thu hồi. |
| 177 | <code>    reg                  evict_is_recall;</code> | `evict_is_recall`: `1` khi đang ở pha blocking back-invalidation. |
| 178 | <code>    reg                  evict_wb_needed;</code> | `evict_wb_needed`: `1` nếu victim bị recall trả dữ liệu về cần ghi memory. |
| 179 | <code>    reg                  recall_done;</code> | `recall_done`: `1` đánh dấu đã recall xong để lần vào `S_LOOKUP` thứ hai không recall lại. |
| 181 | <code>    // Snoop control</code> | Ngữ cảnh điều khiển snoop: |
| 182 | <code>    reg                  snoop_owner_pend;</code> | `snoop_owner_pend`: `1` nếu vẫn còn Owner chưa snoop. |
| 183 | <code>    reg [OWNER_W-1:0]    snoop_owner_id;</code> | `snoop_owner_id`: ID của Owner cần snoop. |
| 184 | <code>    reg [3:0]            snoop_owner_op;</code> | `snoop_owner_op`: mã `ACSNOOP` gửi tới Owner. |
| 185 | <code>    reg [NUM_CORES-1:0]  snoop_inv_mask;</code> | `snoop_inv_mask`: bitmap các sharer còn lại cần invalidate. |
| 186 | <code>    reg [3:0]            snoop_inv_op;</code> | `snoop_inv_op`: mã `ACSNOOP` gửi cho nhóm sharer (`MakeInvalid`). |
| 187 | <code>    reg                  data_from_snoop;</code> | `data_from_snoop`: `1` nếu đã thu đủ dữ liệu qua `CD` (không cần đọc memory). |
| 188 | <code>    reg                  need_mem_rd;</code> | `need_mem_rd`: `1` nếu cần đọc memory. |
| 189 | <code>    reg                  need_mem_wr;</code> | `need_mem_wr`: `1` nếu cần ghi memory. |
| 191 | <code>    wire [INDEX_BITS-1:0] req_set = req_addr_reg[OFFSET_BITS +: INDEX_BITS];</code> | Trích `req_set` từ `req_addr_reg` bắt đầu tại bit `6` (`OFFSET_BITS`). |
| 192 | <code>    wire [TAG_W-1:0]      req_tag = req_addr_reg[ADDR_WIDTH-1 : OFFSET_BITS + INDEX_BITS];</code> | Trích `req_tag` từ các bit cao còn lại. |
| 193 | <code>    wire [NUM_CORES-1:0]  one_core = {{(NUM_CORES-1){1'b0}}, 1'b1};</code> | Hằng số one-hot `1` (`NUM_CORES` bit). |
| 194 | <code>    integer m;</code> | Biến lặp `integer m` dùng trong `always @*`. |
| 196 | <code>    // ---- Arbiter ----------------------------------------------------------</code> | Kết nối bộ phân xử `request_arbiter`: |
| 197 | <code>    wire [NUM_CORES-1:0] arb_req = awvalid_i &#124; arvalid_i;</code> | Gom yêu cầu AR hoặc AW của mỗi lõi thành 1 bit `arb_req`. |
| 198 | <code>    wire [NUM_CORES-1:0] arb_grant;</code> | Ngõ ra one-hot lõi thắng. |
| 199 | <code>    wire                 arb_grant_valid;</code> | Báo hiệu có ít nhất 1 lõi đang yêu cầu. |
| 200 | <code>    wire                 arb_ack = (state == S_IDLE) &amp;&amp; arb_grant_valid;</code> | Chỉ cấp `ack` (xoay ưu tiên) khi FSM rảnh (`S_IDLE`) và nhận giao dịch. |
| 202 | <code>    request_arbiter #(</code> | Khởi tạo `request_arbiter`: |
| 203 | <code>        .NUM_CORES (NUM_CORES),</code> | Gán `NUM_CORES`. |
| 204 | <code>        .PTR_W     (OWNER_W)</code> | Gán `PTR_W = OWNER_W`. |
| 205 | <code>    ) u_arb (</code> | Tên instance `u_arb`. |
| 206 | <code>        .clk         (clk),</code> | Nối `clk`. |
| 207 | <code>        .rst_n       (rst_n),</code> | Nối `rst_n`. |
| 208 | <code>        .ack         (arb_ack),</code> | Nối `ack`. |
| 209 | <code>        .req         (arb_req),</code> | Nối `req`. |
| 210 | <code>        .grant       (arb_grant),</code> | Nối `grant`. |
| 211 | <code>        .grant_valid (arb_grant_valid)</code> | Nối `grant_valid`. |
| 212 | <code>    );</code> | Kết thúc `u_arb`. |
| 214 | <code>    // ---- Flat One-Hot Input Extraction &amp; Validation -----------------------</code> | Các biến tổ hợp dùng để trích phẳng tín hiệu từ lõi thắng: |
| 215 | <code>    reg [OWNER_W-1:0]    arb_core_idx_c;</code> | Chỉ số nhị phân của lõi thắng. |
| 216 | <code>    reg                  arb_is_aw_c;</code> | Cờ báo lõi thắng chạy kênh AW hay AR. |
| 217 | <code>    reg [ID_W-1:0]       arb_id_c;</code> | ID trích ra. |
| 218 | <code>    reg [ADDR_WIDTH-1:0] arb_addr_c;</code> | Địa chỉ trích ra. |
| 219 | <code>    reg [7:0]            arb_len_c;</code> | `AxLEN` trích ra. |
| 220 | <code>    reg [2:0]            arb_size_c;</code> | `AxSIZE` trích ra. |
| 221 | <code>    reg [1:0]            arb_burst_c;</code> | `AxBURST` trích ra. |
| 222 | <code>    reg                  arb_lock_c;</code> | `AxLOCK` trích ra. |
| 223 | <code>    reg [3:0]            arb_cache_c;</code> | `AxCACHE` trích ra. |
| 224 | <code>    reg [2:0]            arb_prot_c;</code> | `AxPROT` trích ra. |
| 225 | <code>    reg [3:0]            arb_arsnoop_c;</code> | `ARSNOOP` trích ra. |
| 226 | <code>    reg [2:0]            arb_awsnoop_c;</code> | `AWSNOOP` trích ra. |
| 227 | <code>    reg [1:0]            arb_domain_c;</code> | `AxDOMAIN` trích ra. |
| 229 | <code>    reg [NUM_CORES-1:0]  sn_target_oh;</code> | One-hot chọn lõi mục tiêu snoop hiện tại. |
| 230 | <code>    reg [4:0]            sel_crresp_c;</code> | `CRRESP` của lõi đang snoop. |
| 231 | <code>    reg [DATA_WIDTH-1:0] sel_beat_data_c;</code> | Ngõ ra dữ liệu 128-bit từ mạng OR dùng chung cho cả `W` và `CD`. |
| 232 | <code>    reg                  sel_cdlast_c;</code> | `cdlast` của lõi đang snoop. |
| 233 | <code>    reg [STRB_WIDTH-1:0] sel_wstrb_c;</code> | `wstrb` của lõi đang ghi. |
| 234 | <code>    reg                  sel_wlast_c;</code> | `wlast` của lõi đang ghi. |
| 236 | <code>    wire [NUM_CORES-1:0] owner_oh_c = one_core &lt;&lt; snoop_owner_id;</code> | Chuyển `snoop_owner_id` thành one-hot bằng cách dịch `one_core`. |
| 237 | <code>    wire [NUM_CORES-1:0] inv_low_oh = snoop_inv_mask &amp; (~snoop_inv_mask + one_core);</code> | Chọn bit `1` thấp nhất trong `snoop_inv_mask` (`x & (~x + 1)`) để invalidate lần lượt. |
| 238 | <code>    wire                 cd_active  = (state == S_SNOOP_CD);</code> | `1` khi đang ở trạng thái nhận `CD` (`S_SNOOP_CD`). |
| 239 | <code>    wire [NUM_CORES-1:0] dat_sel_oh = cd_active ? sn_target_oh : req_core_oh;</code> | Chọn one-hot điều khiển mạng OR dữ liệu: đang `CD` thì lấy `sn_target_oh`, không thì (`W`) lấy `req_core_oh`. |
| 241 | <code>    always @* begin</code> | Khối tổ hợp giải phẳng bằng mạng OR one-hot (tránh cây MUX tầng sâu): |
| 242 | <code>        arb_core_idx_c = {OWNER_W{1'b0}};</code> | Khởi tạo `arb_core_idx_c = 0`. |
| 243 | <code>        arb_is_aw_c    = 1'b0;</code> | Khởi tạo `arb_is_aw_c = 0`. |
| 244 | <code>        arb_id_c       = {ID_W{1'b0}};</code> | Khởi tạo `arb_id_c = 0`. |
| 245 | <code>        arb_addr_c     = {ADDR_WIDTH{1'b0}};</code> | Khởi tạo `arb_addr_c = 0`. |
| 246 | <code>        arb_len_c      = 8'd0;</code> | Khởi tạo `arb_len_c = 0`. |
| 247 | <code>        arb_size_c     = 3'd0;</code> | Khởi tạo `arb_size_c = 0`. |
| 248 | <code>        arb_burst_c    = 2'd0;</code> | Khởi tạo `arb_burst_c = 0`. |
| 249 | <code>        arb_lock_c     = 1'b0;</code> | Khởi tạo `arb_lock_c = 0`. |
| 250 | <code>        arb_cache_c    = 4'd0;</code> | Khởi tạo `arb_cache_c = 0`. |
| 251 | <code>        arb_prot_c     = 3'd0;</code> | Khởi tạo `arb_prot_c = 0`. |
| 252 | <code>        arb_arsnoop_c  = 4'd0;</code> | Khởi tạo `arb_arsnoop_c = 0`. |
| 253 | <code>        arb_awsnoop_c  = 3'd0;</code> | Khởi tạo `arb_awsnoop_c = 0`. |
| 254 | <code>        arb_domain_c   = 2'd0;</code> | Khởi tạo `arb_domain_c = 0`. |
| 256 | <code>        for (m = 0; m &lt; NUM_CORES; m = m + 1) begin</code> | Duyệt qua từng lõi `m = 0..NUM_CORES-1`: |
| 257 | <code>            if (arb_grant[m]) begin</code> | Chỉ OR dữ liệu từ lõi có `arb_grant[m] = 1` (chỉ 1 lõi duy nhất): |
| 258 | <code>                arb_core_idx_c = arb_core_idx_c &#124; m[OWNER_W-1:0];</code> | Lấy chỉ số nhị phân `m`. |
| 259 | <code>                arb_is_aw_c    = arb_is_aw_c    &#124; awvalid_i[m];</code> | Ưu tiên AW nếu lõi `m` bật `awvalid_i[m]`. |
| 260 | <code>                arb_id_c       = arb_id_c       &#124; (awvalid_i[m] ? awid_i[m*ID_W +: ID_W]     : arid_i[m*ID_W +: ID_W]);</code> | Lấy `awid` (nếu AW) hoặc `arid` (nếu AR). |
| 261 | <code>                arb_addr_c     = arb_addr_c     &#124; (awvalid_i[m] ? awaddr_i[m*ADDR_WIDTH +: ADDR_WIDTH] : araddr_i[m*ADDR_WIDTH +: ADDR_WIDTH]);</code> | Lấy `awaddr` hoặc `araddr`. |
| 262 | <code>                arb_len_c      = arb_len_c      &#124; (awvalid_i[m] ? awlen_i[m*8 +: 8]           : arlen_i[m*8 +: 8]);</code> | Lấy `awlen` hoặc `arlen`. |
| 263 | <code>                arb_size_c     = arb_size_c     &#124; (awvalid_i[m] ? awsize_i[m*3 +: 3]          : arsize_i[m*3 +: 3]);</code> | Lấy `awsize` hoặc `arsize`. |
| 264 | <code>                arb_burst_c    = arb_burst_c    &#124; (awvalid_i[m] ? awburst_i[m*2 +: 2]         : arburst_i[m*2 +: 2]);</code> | Lấy `awburst` hoặc `arburst`. |
| 265 | <code>                arb_lock_c     = arb_lock_c     &#124; (awvalid_i[m] ? awlock_i[m]                 : arlock_i[m]);</code> | Lấy `awlock` hoặc `arlock`. |
| 266 | <code>                arb_cache_c    = arb_cache_c    &#124; (awvalid_i[m] ? awcache_i[m*4 +: 4]         : arcache_i[m*4 +: 4]);</code> | Lấy `awcache` hoặc `arcache`. |
| 267 | <code>                arb_prot_c     = arb_prot_c     &#124; (awvalid_i[m] ? awprot_i[m*3 +: 3]          : arprot_i[m*3 +: 3]);</code> | Lấy `awprot` hoặc `arprot`. |
| 268 | <code>                arb_domain_c   = arb_domain_c   &#124; (awvalid_i[m] ? awdomain_i[m*2 +: 2]        : ardomain_i[m*2 +: 2]);</code> | Lấy `awdomain` hoặc `ardomain`. |
| 269 | <code>                arb_arsnoop_c  = arb_arsnoop_c  &#124; arsnoop_i[m*4 +: 4];</code> | Lấy `arsnoop` của lõi `m`. |
| 270 | <code>                arb_awsnoop_c  = arb_awsnoop_c  &#124; awsnoop_i[m*3 +: 3];</code> | Lấy `awsnoop` của lõi `m`. |
| 271 | <code>            end</code> | Kết thúc `if (arb_grant[m])`. |
| 272 | <code>        end</code> | Kết thúc vòng `for` trích AR/AW. |
| 274 | <code>        sn_target_oh = snoop_owner_pend ? owner_oh_c : inv_low_oh;</code> | Chọn lõi đích snoop: xử lý Owner trước (`snoop_owner_pend`), hết Owner mới lấy `inv_low_oh`. |
| 275 | <code>        sel_crresp_c = 5'd0;</code> | Khởi tạo `sel_crresp_c = 0`. |
| 276 | <code>        sel_cdlast_c = 1'b0;</code> | Khởi tạo `sel_cdlast_c = 0`. |
| 277 | <code>        for (m = 0; m &lt; NUM_CORES; m = m + 1) begin</code> | Duyệt các lõi lấy `CR`/`CD` của `sn_target_oh`: |
| 278 | <code>            if (sn_target_oh[m]) begin</code> | Nếu lõi `m` đang được chọn snoop: |
| 279 | <code>                sel_crresp_c = sel_crresp_c &#124; crresp_i[m*5 +: 5];</code> | OR lấy `crresp` 5-bit. |
| 280 | <code>                sel_cdlast_c = sel_cdlast_c &#124; cdlast_i[m];</code> | OR lấy `cdlast`. |
| 281 | <code>            end</code> | Kết thúc `if`. |
| 282 | <code>        end</code> | Kết thúc vòng `for` CR/CD. |
| 284 | <code>        // Shared W/CD one-hot data OR network avoids duplicating two 128b N-to-1 muxes</code> | Ghi chú: gộp chung 1 mạng OR 128-bit cho cả `W` và `CD` giúp tránh nhân đôi 2 bộ MUX rộng. |
| 285 | <code>        sel_beat_data_c = {DATA_WIDTH{1'b0}};</code> | Khởi tạo `sel_beat_data_c = 0`. |
| 286 | <code>        sel_wstrb_c     = {STRB_WIDTH{1'b0}};</code> | Khởi tạo `sel_wstrb_c = 0`. |
| 287 | <code>        sel_wlast_c     = 1'b0;</code> | Khởi tạo `sel_wlast_c = 0`. |
| 288 | <code>        for (m = 0; m &lt; NUM_CORES; m = m + 1) begin</code> | Duyệt qua từng lõi: |
| 289 | <code>            if (dat_sel_oh[m])</code> | Nếu lõi `m` được chọn bởi `dat_sel_oh`: |
| 290 | <code>                sel_beat_data_c = sel_beat_data_c &#124; (cd_active ? cddata_i[m*DATA_WIDTH +: DATA_WIDTH]</code> | Khi `cd_active=1` thì lấy `cddata`, |
| 291 | <code>                                                               : wdata_i[m*DATA_WIDTH +: DATA_WIDTH]);</code> | khi `cd_active=0` thì lấy `wdata`. |
| 292 | <code>            if (req_core_oh[m]) begin</code> | Nếu lõi `m` là lõi yêu cầu `req_core_oh`: |
| 293 | <code>                sel_wstrb_c = sel_wstrb_c &#124; wstrb_i[m*STRB_WIDTH +: STRB_WIDTH];</code> | Lấy `wstrb` 16-bit. |
| 294 | <code>                sel_wlast_c = sel_wlast_c &#124; wlast_i[m];</code> | Lấy `wlast`. |
| 295 | <code>            end</code> | Kết thúc `if (req_core_oh[m])`. |
| 296 | <code>        end</code> | Kết thúc vòng `for` dữ liệu. |
| 297 | <code>    end</code> | Kết thúc `always @*`. |
| 299 | <code>    wire fixed_ok_c = (arb_id_c == {ID_W{1'b0}}) &amp;&amp;</code> | Kiểm tra tham số cố định theo `Control.txt`: `ID == 0`, |
| 300 | <code>                      (arb_len_c == 8'd3) &amp;&amp; (arb_size_c == 3'd4) &amp;&amp;</code> | `LEN == 3` (`4` beat) và `SIZE == 4` (`2^4 = 16` byte/beat = `128` bit), |
| 301 | <code>                      (arb_burst_c == 2'b01) &amp;&amp; !arb_lock_c &amp;&amp;</code> | `BURST == 2'b01` (`INCR`) và `LOCK == 0`, |
| 302 | <code>                      (arb_cache_c == CACHE_WB_RWA) &amp;&amp;</code> | `CACHE == 4'b1111` (WB/RWA/Modifiable), |
| 303 | <code>                      (arb_domain_c == DOMAIN_OUTER_SH) &amp;&amp;</code> | `DOMAIN == 2'b10` (Outer Shareable), |
| 304 | <code>                      (arb_addr_c[OFFSET_BITS-1:0] == {OFFSET_BITS{1'b0}});</code> | và 6 bit thấp địa chỉ = `0` (căn lề đúng biên cache line `64B`). |
| 306 | <code>    wire ar_op_ok_c = (arb_arsnoop_c == ARSNOOP_READ_SHARED) &#124;&#124;</code> | `ar_op_ok_c`: cho phép `ReadShared`, |
| 307 | <code>                      (arb_arsnoop_c == ARSNOOP_READ_UNIQUE) &#124;&#124;</code> | `ReadUnique`, |
| 308 | <code>                      (arb_arsnoop_c == ARSNOOP_CLEAN_UNIQUE);</code> | `CleanUnique`. |
| 309 | <code>    wire aw_op_ok_c = (arb_awsnoop_c == AWSNOOP_WRITE_BACK) &#124;&#124;</code> | `aw_op_ok_c`: cho phép `WriteBack`, |
| 310 | <code>                      (arb_awsnoop_c == AWSNOOP_EVICT);</code> | `Evict`. |
| 311 | <code>    wire req_ok_c   = fixed_ok_c &amp;&amp; (arb_is_aw_c ? aw_op_ok_c : ar_op_ok_c);</code> | `req_ok_c = 1` khi thỏa cả `fixed_ok_c` VÀ opcode nằm trong tập hỗ trợ. |
| 313 | <code>    // ---- 4-Way Sparse Directory Instance ----------------------------------</code> | Dây nối với `directory_table`: |
| 314 | <code>    wire                  dir_hit;</code> | `dir_hit`: kết quả hit. |
| 315 | <code>    wire [1:0]            dir_sel_way;</code> | `dir_sel_way`: way được chọn (hit / trống / PLRU victim). |
| 316 | <code>    wire                  dir_sel_valid;</code> | `dir_sel_valid`: cờ valid cũ của way được chọn. |
| 317 | <code>    wire [TAG_W-1:0]      dir_sel_tag;</code> | `dir_sel_tag`: tag cũ của way được chọn. |
| 318 | <code>    wire [NUM_CORES-1:0]  dir_sel_sharers;</code> | `dir_sel_sharers`: bitmap sharers cũ. |
| 319 | <code>    wire                  dir_sel_owner_valid;</code> | `dir_sel_owner_valid`: cờ có Owner cũ. |
| 320 | <code>    wire [OWNER_W-1:0]    dir_sel_owner_id;</code> | `dir_sel_owner_id`: ID Owner cũ. |
| 322 | <code>    wire w_done_set = (state == S_W_WAIT) &amp;&amp; (&#124;(req_core_oh &amp; wvalid_i)) &amp;&amp;</code> | `w_done_set`: bật ở đúng chu kỳ nhận beat cuối hợp lệ (beat 3, `wlast=1`, không `tx_fault`) của `WriteBack`, |
| 323 | <code>                      (beat_cnt == 8'd3) &amp;&amp; sel_wlast_c &amp;&amp; !tx_fault;</code> | nhằm kích hoạt `lookup_en` cho `WriteBack` ngay trước khi sang `S_DIR_CMP`. |
| 324 | <code>    wire idle_ar_lk = (state == S_IDLE) &amp;&amp; arb_grant_valid &amp;&amp; req_ok_c &amp;&amp;</code> | `idle_ar_lk`: bật `lookup_en` ngay từ `S_IDLE` cho lệnh `AR` và `Evict` hợp lệ, |
| 325 | <code>                      !(arb_is_aw_c &amp;&amp; arb_awsnoop_c == AWSNOOP_WRITE_BACK);</code> | riêng `WriteBack` không tra cứu ở `S_IDLE` mà đợi thu đủ 4 beat W trước. |
| 326 | <code>    wire idle_aw_lk = w_done_set;</code> | `idle_aw_lk` là tên alias của `w_done_set`. |
| 328 | <code>    directory_table #(</code> | Khởi tạo `directory_table`: |
| 329 | <code>        .NUM_CORES   (NUM_CORES),</code> | Gán `NUM_CORES`. |
| 330 | <code>        .ADDR_WIDTH  (ADDR_WIDTH),</code> | Gán `ADDR_WIDTH`. |
| 331 | <code>        .OFFSET_BITS (OFFSET_BITS)</code> | Gán `OFFSET_BITS`. |
| 332 | <code>    ) u_dir (</code> | Đặt tên instance `u_dir`. |
| 333 | <code>        .clk             (clk),</code> | Nối `clk`. |
| 334 | <code>        .rst_n           (rst_n),</code> | Nối `rst_n`. |
| 335 | <code>        .lookup_en       (idle_ar_lk &#124;&#124; idle_aw_lk),</code> | Bật `lookup_en` khi có `idle_ar_lk` hoặc `idle_aw_lk`. |
| 336 | <code>        .lookup_tag      (idle_aw_lk ? req_tag : arb_addr_c[ADDR_WIDTH-1 : OFFSET_BITS + INDEX_BITS]),</code> | Chọn `lookup_tag`: `req_tag` đã chốt (WriteBack) hoặc cắt trực tiếp từ `arb_addr_c` (AR/Evict). |
| 337 | <code>        .lookup_set      (idle_aw_lk ? req_set : arb_addr_c[OFFSET_BITS +: INDEX_BITS]),</code> | Chọn `lookup_set` tương ứng. |
| 338 | <code>        .hit             (dir_hit),</code> | Nối ngõ ra `dir_hit`. |
| 339 | <code>        .sel_way         (dir_sel_way),</code> | Nối ngõ ra `dir_sel_way`. |
| 340 | <code>        .sel_valid       (dir_sel_valid),</code> | Nối ngõ ra `dir_sel_valid`. |
| 341 | <code>        .sel_tag         (dir_sel_tag),</code> | Nối ngõ ra `dir_sel_tag`. |
| 342 | <code>        .sel_sharers     (dir_sel_sharers),</code> | Nối ngõ ra `dir_sel_sharers`. |
| 343 | <code>        .sel_owner_valid (dir_sel_owner_valid),</code> | Nối ngõ ra `dir_sel_owner_valid`. |
| 344 | <code>        .sel_owner_id    (dir_sel_owner_id),</code> | Nối ngõ ra `dir_sel_owner_id`. |
| 345 | <code>        .upd_en          ((state == S_DIR_UPD) &amp;&amp; !skip_dir_upd),</code> | Chỉ ghi directory ở `S_DIR_UPD` và không có `skip_dir_upd`. |
| 346 | <code>        .upd_way         (tx_way),</code> | Way cần ghi (`tx_way`). |
| 347 | <code>        .upd_set         (req_set),</code> | Set cần ghi (`req_set`). |
| 348 | <code>        .upd_valid       (n_valid),</code> | Giá trị `valid` mới. |
| 349 | <code>        .upd_tag         (req_tag),</code> | Tag mới (`req_tag`). |
| 350 | <code>        .upd_sharers     (n_sharers),</code> | Bitmap `sharers` mới. |
| 351 | <code>        .upd_owner_valid (n_owner_valid),</code> | Bit `owner_valid` mới. |
| 352 | <code>        .upd_owner_id    (n_owner_id)</code> | ID `owner_id` mới. |
| 353 | <code>    );</code> | Kết thúc `u_dir`. |
| 355 | <code>    // ---- Handshakes -------------------------------------------------------</code> | Rút gọn các tín hiệu handshake của lõi yêu cầu và lõi snoop hiện tại: |
| 356 | <code>    wire req_w_valid = &#124;(req_core_oh &amp; wvalid_i);</code> | `wvalid` của lõi đang ghi. |
| 357 | <code>    wire req_r_ready = &#124;(req_core_oh &amp; rready_i);</code> | `rready` của lõi đang đọc. |
| 358 | <code>    wire req_rack    = &#124;(req_core_oh &amp; rack_i);</code> | `rack` của lõi đang đọc. |
| 359 | <code>    wire req_b_ready = &#124;(req_core_oh &amp; bready_i);</code> | `bready` của lõi đang ghi/evict. |
| 360 | <code>    wire req_wack    = &#124;(req_core_oh &amp; wack_i);</code> | `wack` của lõi đang ghi/evict. |
| 361 | <code>    wire sn_ac_ready = &#124;(sn_target_oh &amp; acready_i);</code> | `acready` của lõi đích snoop. |
| 362 | <code>    wire sn_cr_valid = &#124;(sn_target_oh &amp; crvalid_i);</code> | `crvalid` của lõi đích snoop. |
| 363 | <code>    wire sn_cd_valid = &#124;(sn_target_oh &amp; cdvalid_i);</code> | `cdvalid` của lõi đích snoop. |
| 365 | <code>    assign awready_o = (state == S_IDLE &amp;&amp; arb_grant_valid) ? (arb_grant &amp; awvalid_i) : {NUM_CORES{1'b0}};</code> | Trả `awready_o` cho lõi thắng nếu `S_IDLE` và lõi đó có `awvalid`. |
| 366 | <code>    assign arready_o = (state == S_IDLE &amp;&amp; arb_grant_valid &amp;&amp; !(arb_grant &amp; awvalid_i)) ? (arb_grant &amp; arvalid_i) : {NUM_CORES{1'b0}};</code> | Trả `arready_o` cho lõi thắng nếu `S_IDLE` và lõi đó không có `awvalid` (AW ưu tiên hơn AR). |
| 367 | <code>    assign wready_o  = (state == S_W_WAIT) ? req_core_oh : {NUM_CORES{1'b0}};</code> | Trả `wready_o` cho đúng lõi đang ghi ở `S_W_WAIT`. |
| 369 | <code>    wire rlast_beat_c = (beat_cnt == (tx_fault ? req_len_reg : 8'd3));</code> | Beat cuối trên kênh R: bình thường là beat `3`; nếu `tx_fault` thì trả đủ `req_len_reg + 1` beat theo lệnh lỗi. |
| 370 | <code>    assign rvalid_o = (state == S_R_RESP) ? req_core_oh : {NUM_CORES{1'b0}};</code> | Phát `rvalid_o` one-hot khi ở `S_R_RESP`. |
| 371 | <code>    assign rlast_o  = (state == S_R_RESP &amp;&amp; rlast_beat_c) ? req_core_oh : {NUM_CORES{1'b0}};</code> | Phát `rlast_o` one-hot ở beat cuối của kênh R. |
| 372 | <code>    assign bvalid_o = (state == S_B_RESP) ? req_core_oh : {NUM_CORES{1'b0}};</code> | Phát `bvalid_o` one-hot khi ở `S_B_RESP`. |
| 374 | <code>    wire [3:0] rresp_val_c = tx_fault ? {2'b00, AXI_RESP_SLVERR}</code> | `rresp_val_c`: nếu lỗi trả `{2'b00, SLVERR}` (`4'b0010`), |
| 375 | <code>                                      : {tx_is_shared, tx_pass_dirty, AXI_RESP_OKAY};</code> | nếu bình thường trả `{IsShared, PassDirty, OKAY}` (`{tx_is_shared, tx_pass_dirty, 2'b00}`). |
| 376 | <code>    wire [1:0] bresp_val_c = tx_fault ? AXI_RESP_SLVERR : AXI_RESP_OKAY;</code> | `bresp_val_c`: lỗi trả `SLVERR` (`2'b10`), bình thường trả `OKAY` (`2'b00`). |
| 377 | <code>    wire [DATA_WIDTH-1:0] rdata_beat_c = tx_fault ? {DATA_WIDTH{1'b0}} : line_buf[beat_cnt[1:0]];</code> | `rdata_beat_c`: lỗi trả `0`, bình thường xuất `line_buf[beat_cnt[1:0]]`. |
| 379 | <code>    genvar g;</code> | Biến sinh `generate` `g`. |
| 380 | <code>    generate</code> | Broadcast kênh phản hồi R/B tới mọi lõi (chỉ lõi có `rvalid`/`bvalid=1` mới chốt, giảm diện tích MUX): |
| 381 | <code>        for (g = 0; g &lt; NUM_CORES; g = g + 1) begin : G_RESP</code> | Lặp `g = 0..NUM_CORES-1`: |
| 382 | <code>            assign rid_o[g*ID_W +: ID_W]             = {ID_W{1'b0}};</code> | `rid_o` luôn cố định `0`. |
| 383 | <code>            assign bid_o[g*ID_W +: ID_W]             = {ID_W{1'b0}};</code> | `bid_o` luôn cố định `0`. |
| 384 | <code>            assign rdata_o[g*DATA_WIDTH +: DATA_WIDTH] = rdata_beat_c;</code> | Nối `rdata_beat_c` vào `rdata_o` của lõi `g`. |
| 385 | <code>            assign rresp_o[g*4 +: 4]                 = rresp_val_c;</code> | Nối `rresp_val_c` vào `rresp_o` của lõi `g`. |
| 386 | <code>            assign bresp_o[g*2 +: 2]                 = bresp_val_c;</code> | Nối `bresp_val_c` vào `bresp_o` của lõi `g`. |
| 387 | <code>        end</code> | Kết thúc `for (g)`. |
| 388 | <code>    endgenerate</code> | Kết thúc `generate`. |
| 390 | <code>    assign acvalid_o = (state == S_SNOOP_REQ) ? sn_target_oh : {NUM_CORES{1'b0}};</code> | Phát `acvalid_o` one-hot cho `sn_target_oh` ở `S_SNOOP_REQ`. |
| 391 | <code>    assign acaddr_o  = evict_is_recall ? {evict_tag_reg, req_set, {OFFSET_BITS{1'b0}}} : req_addr_reg;</code> | Địa chỉ snoop: đang recall victim thì dựng `{evict_tag_reg, req_set, 6'b0}`, còn lại là `req_addr_reg`. |
| 392 | <code>    assign acsnoop_o = snoop_owner_pend ? snoop_owner_op : snoop_inv_op;</code> | Opcode snoop: đang hỏi Owner dùng `snoop_owner_op`, đang invalidate peer dùng `snoop_inv_op` (`MakeInvalid`). |
| 393 | <code>    assign acprot_o  = req_prot_reg;</code> | Truyền nguyên `req_prot_reg` sang `acprot_o`. |
| 394 | <code>    assign crready_o = (state == S_SNOOP_CR) ? sn_target_oh : {NUM_CORES{1'b0}};</code> | Nhận `CR` one-hot từ `sn_target_oh` ở `S_SNOOP_CR`. |
| 395 | <code>    assign cdready_o = (state == S_SNOOP_CD) ? sn_target_oh : {NUM_CORES{1'b0}};</code> | Nhận `CD` one-hot từ `sn_target_oh` ở `S_SNOOP_CD`. |
| 397 | <code>    assign mem_req_valid_o = (state == S_MEM_REQ);</code> | Bật `mem_req_valid_o` khi ở `S_MEM_REQ`. |
| 398 | <code>    assign mem_req_we_o    = need_mem_wr;</code> | `mem_req_we_o = need_mem_wr` (`1`=ghi, `0`=đọc). |
| 399 | <code>    assign mem_req_addr_o  = evict_is_recall ? {evict_tag_reg, req_set, {OFFSET_BITS{1'b0}}} : req_addr_reg;</code> | Địa chỉ gửi xuống memory: recall dùng địa chỉ victim, còn lại dùng `req_addr_reg`. |
| 400 | <code>    assign mem_wvalid_o    = (state == S_MEM_W);</code> | Bật `mem_wvalid_o` khi ở `S_MEM_W`. |
| 401 | <code>    assign mem_wdata_o     = line_buf[beat_cnt[1:0]];</code> | Xuất dữ liệu ghi trực tiếp từ `line_buf[beat_cnt[1:0]]`. |
| 402 | <code>    assign mem_wstrb_o     = (req_is_aw &amp;&amp; !evict_is_recall) ? line_strb[beat_cnt[1:0]] : {STRB_WIDTH{1'b1}};</code> | `mem_wstrb_o`: nếu là `WriteBack` từ core thì giữ nguyên `line_strb` gốc (cho phép ghi theo từng byte); còn recall hay flush thì bật đủ 16 byte (`16'hFFFF`). |
| 403 | <code>    assign mem_wlast_o     = (beat_cnt[1:0] == 2'd3);</code> | `mem_wlast_o = 1` ở beat 3. |
| 404 | <code>    assign mem_rready_o    = (state == S_MEM_R);</code> | Bật `mem_rready_o` khi ở `S_MEM_R`. |
| 406 | <code>    wire [NUM_CORES-1:0] dir_other_sharers = dir_sel_sharers &amp; ~req_core_oh;</code> | Helper: bitmap các sharer khác trừ chính lõi yêu cầu. |
| 407 | <code>    wire [NUM_CORES-1:0] dir_dir_owner_oh  = one_core &lt;&lt; dir_sel_owner_id;</code> | Helper: one-hot của Owner hiện tại trong directory. |
| 409 | <code>    // ---- Main FSM ---------------------------------------------------------</code> | FSM chính 15 trạng thái: |
| 410 | <code>    always @(posedge clk or negedge rst_n) begin</code> | Cạnh lên `clk` hoặc reset bất đồng bộ tích cực thấp: |
| 411 | <code>        if (!rst_n) begin</code> | Khi reset: |
| 412 | <code>            state            &lt;= S_IDLE;</code> | Reset `state` về `S_IDLE`. |
| 413 | <code>            req_core_oh      &lt;= {NUM_CORES{1'b0}};</code> | Reset `req_core_oh` về `0`. |
| 414 | <code>            req_core_idx     &lt;= {OWNER_W{1'b0}};</code> | Reset `req_core_idx` về `0`. |
| 415 | <code>            req_addr_reg     &lt;= {ADDR_WIDTH{1'b0}};</code> | Reset `req_addr_reg` về `0`. |
| 416 | <code>            req_arsnoop_reg  &lt;= 4'd0;</code> | Reset `req_arsnoop_reg` về `0`. |
| 417 | <code>            req_awsnoop_reg  &lt;= 3'd0;</code> | Reset `req_awsnoop_reg` về `0`. |
| 418 | <code>            req_prot_reg     &lt;= 3'd0;</code> | Reset `req_prot_reg` về `0`. |
| 419 | <code>            req_len_reg      &lt;= 8'd0;</code> | Reset `req_len_reg` về `0`. |
| 420 | <code>            req_is_aw        &lt;= 1'b0;</code> | Reset `req_is_aw` về `0`. |
| 421 | <code>            tx_fault         &lt;= 1'b0;</code> | Reset `tx_fault` về `0`. |
| 422 | <code>            tx_is_shared     &lt;= 1'b0;</code> | Reset `tx_is_shared` về `0`. |
| 423 | <code>            tx_pass_dirty    &lt;= 1'b0;</code> | Reset `tx_pass_dirty` về `0`. |
| 424 | <code>            skip_dir_upd     &lt;= 1'b0;</code> | Reset `skip_dir_upd` về `0`. |
| 425 | <code>            beat_cnt         &lt;= 8'd0;</code> | Reset `beat_cnt` về `0`. |
| 426 | <code>            tx_way           &lt;= 2'd0;</code> | Reset `tx_way` về `0`. |
| 427 | <code>            n_valid          &lt;= 1'b0;</code> | Reset `n_valid` về `0`. |
| 428 | <code>            n_sharers        &lt;= {NUM_CORES{1'b0}};</code> | Reset `n_sharers` về `0`. |
| 429 | <code>            n_owner_valid    &lt;= 1'b0;</code> | Reset `n_owner_valid` về `0`. |
| 430 | <code>            n_owner_id       &lt;= {OWNER_W{1'b0}};</code> | Reset `n_owner_id` về `0`. |
| 431 | <code>            evict_tag_reg    &lt;= {TAG_W{1'b0}};</code> | Reset `evict_tag_reg` về `0`. |
| 432 | <code>            evict_is_recall  &lt;= 1'b0;</code> | Reset `evict_is_recall` về `0`. |
| 433 | <code>            evict_wb_needed  &lt;= 1'b0;</code> | Reset `evict_wb_needed` về `0`. |
| 434 | <code>            recall_done      &lt;= 1'b0;</code> | Reset `recall_done` về `0`. |
| 435 | <code>            snoop_owner_pend &lt;= 1'b0;</code> | Reset `snoop_owner_pend` về `0`. |
| 436 | <code>            snoop_owner_id   &lt;= {OWNER_W{1'b0}};</code> | Reset `snoop_owner_id` về `0`. |
| 437 | <code>            snoop_owner_op   &lt;= 4'd0;</code> | Reset `snoop_owner_op` về `0`. |
| 438 | <code>            snoop_inv_mask   &lt;= {NUM_CORES{1'b0}};</code> | Reset `snoop_inv_mask` về `0`. |
| 439 | <code>            snoop_inv_op     &lt;= 4'd0;</code> | Reset `snoop_inv_op` về `0`. |
| 440 | <code>            data_from_snoop  &lt;= 1'b0;</code> | Reset `data_from_snoop` về `0`. |
| 441 | <code>            need_mem_rd      &lt;= 1'b0;</code> | Reset `need_mem_rd` về `0`. |
| 442 | <code>            need_mem_wr      &lt;= 1'b0;</code> | Reset `need_mem_wr` về `0`. |
| 443 | <code>            protocol_fault_o &lt;= 1'b0;</code> | Reset cờ lỗi sticky `protocol_fault_o` về `0` (nơi duy nhất xóa cờ này). |
| 444 | <code>        end else begin</code> | Khi hoạt động bình thường: |
| 445 | <code>            case (state)</code> | Rẽ nhánh theo `state`: |
| 446 | <code>                S_IDLE: begin</code> | Nhánh **`S_IDLE`**: |
| 447 | <code>                    beat_cnt        &lt;= 8'd0;</code> | Xóa `beat_cnt = 0`. |
| 448 | <code>                    skip_dir_upd    &lt;= 1'b0;</code> | Xóa `skip_dir_upd = 0`. |
| 449 | <code>                    tx_is_shared    &lt;= 1'b0;</code> | Xóa `tx_is_shared = 0`. |
| 450 | <code>                    tx_pass_dirty   &lt;= 1'b0;</code> | Xóa `tx_pass_dirty = 0`. |
| 451 | <code>                    evict_is_recall &lt;= 1'b0;</code> | Xóa `evict_is_recall = 0`. |
| 452 | <code>                    evict_wb_needed &lt;= 1'b0;</code> | Xóa `evict_wb_needed = 0`. |
| 453 | <code>                    recall_done     &lt;= 1'b0;</code> | Xóa `recall_done = 0`. |
| 454 | <code>                    data_from_snoop &lt;= 1'b0;</code> | Xóa `data_from_snoop = 0`. |
| 455 | <code>                    need_mem_rd     &lt;= 1'b0;</code> | Xóa `need_mem_rd = 0`. |
| 456 | <code>                    need_mem_wr     &lt;= 1'b0;</code> | Xóa `need_mem_wr = 0`. |
| 457 | <code>                    snoop_owner_pend&lt;= 1'b0;</code> | Xóa `snoop_owner_pend = 0`. |
| 458 | <code>                    snoop_inv_mask  &lt;= {NUM_CORES{1'b0}};</code> | Xóa `snoop_inv_mask = 0`. |
| 460 | <code>                    if (arb_grant_valid) begin</code> | Khi có lõi thắng phân xử (`arb_grant_valid=1`): |
| 461 | <code>                        req_core_oh     &lt;= arb_grant;</code> | Chốt one-hot lõi yêu cầu. |
| 462 | <code>                        req_core_idx    &lt;= arb_core_idx_c;</code> | Chốt chỉ số nhị phân lõi yêu cầu. |
| 463 | <code>                        req_addr_reg    &lt;= arb_addr_c;</code> | Chốt địa chỉ. |
| 464 | <code>                        req_arsnoop_reg &lt;= arb_arsnoop_c;</code> | Chốt `ARSNOOP`. |
| 465 | <code>                        req_awsnoop_reg &lt;= arb_awsnoop_c;</code> | Chốt `AWSNOOP`. |
| 466 | <code>                        req_prot_reg    &lt;= arb_prot_c;</code> | Chốt `AxPROT`. |
| 467 | <code>                        req_len_reg     &lt;= arb_len_c;</code> | Chốt `AxLEN`. |
| 468 | <code>                        req_is_aw       &lt;= arb_is_aw_c;</code> | Chốt cờ `req_is_aw`. |
| 470 | <code>                        if (!req_ok_c) begin</code> | Nếu vi phạm giao thức (`!req_ok_c`): |
| 471 | <code>                            protocol_fault_o &lt;= 1'b1;</code> | Bật sticky `protocol_fault_o <= 1'b1`. |
| 472 | <code>                            tx_fault         &lt;= 1'b1;</code> | Bật `tx_fault <= 1'b1` (sẽ trả `SLVERR`, 0 sửa directory). |
| 473 | <code>                            if (arb_is_aw_c)</code> | Nếu là yêu cầu AW lỗi: |
| 474 | <code>                                state &lt;= (arb_awsnoop_c == AWSNOOP_EVICT) ? S_B_RESP : S_W_WAIT;</code> | `Evict` không có dữ liệu W nên đi thẳng `S_B_RESP`; các lệnh AW khác qua `S_W_WAIT` nhận bỏ cho xong burst W. |
| 475 | <code>                            else</code> | Nếu là yêu cầu AR lỗi: |
| 476 | <code>                                state &lt;= S_R_RESP;</code> | Sang `S_R_RESP` trả đủ beat 0 kèm `SLVERR`. |
| 477 | <code>                        end else begin</code> | Ngược lại giao dịch hợp lệ: |
| 478 | <code>                            tx_fault &lt;= 1'b0;</code> | Xóa `tx_fault <= 1'b0`. |
| 479 | <code>                            if (arb_is_aw_c)</code> | Nếu là giao dịch AW: |
| 480 | <code>                                state &lt;= (arb_awsnoop_c == AWSNOOP_WRITE_BACK) ? S_W_WAIT : S_DIR_CMP;</code> | `WriteBack` sang `S_W_WAIT` nhận 4 beat W; `Evict` sang thẳng `S_DIR_CMP` (lookup đã bắn ở nhịp này). |
| 481 | <code>                            else</code> | Nếu là giao dịch AR: |
| 482 | <code>                                state &lt;= S_DIR_CMP;</code> | Sang `S_DIR_CMP` (lookup đã bắn ở nhịp này). |
| 483 | <code>                        end</code> | Kết thúc `if/else (!req_ok_c)`. |
| 484 | <code>                    end</code> | Kết thúc `if (arb_grant_valid)`. |
| 485 | <code>                end</code> | Kết thúc `S_IDLE`. |
| 487 | <code>                S_W_WAIT: begin</code> | Nhánh **`S_W_WAIT`** (nhận 4 beat kênh W): |
| 488 | <code>                    if (req_w_valid) begin</code> | Khi lõi ghi bật `wvalid=1`: |
| 489 | <code>                        if (beat_cnt &lt; 8'd4) begin</code> | Chỉ lưu 4 beat đầu (`beat_cnt < 4`) tránh tràn `line_buf` nếu burst lỗi dài hơn 4 beat: |
| 490 | <code>                            line_buf[beat_cnt[1:0]]  &lt;= sel_beat_data_c;</code> | Ghi 128-bit qua mạng OR chung `sel_beat_data_c` vào `line_buf[beat_cnt[1:0]]`. |
| 491 | <code>                            line_strb[beat_cnt[1:0]] &lt;= sel_wstrb_c;</code> | Ghi 16-bit `wstrb` vào `line_strb[beat_cnt[1:0]]`. |
| 492 | <code>                        end</code> | Kết thúc `if (beat_cnt < 4)`. |
| 493 | <code>                        if (tx_fault) begin</code> | Nếu giao dịch vốn đã lỗi `tx_fault`: |
| 494 | <code>                            if (sel_wlast_c &#124;&#124; (beat_cnt == req_len_reg)) begin</code> | Khi gặp `wlast` hoặc đủ `req_len_reg`: |
| 495 | <code>                                beat_cnt &lt;= 8'd0;</code> | Reset `beat_cnt`. |
| 496 | <code>                                state    &lt;= S_B_RESP;</code> | Sang `S_B_RESP` trả `SLVERR`. |
| 497 | <code>                            end else begin</code> | Ngược lại: |
| 498 | <code>                                beat_cnt &lt;= beat_cnt + 8'd1;</code> | Tăng `beat_cnt` để hút tiếp. |
| 499 | <code>                            end</code> | Kết thúc `if/else` nhánh lỗi. |
| 500 | <code>                        end else if (sel_wlast_c != (beat_cnt == 8'd3)) begin</code> | Phát hiện lỗi runtime: `wlast` không khớp đúng beat `3`: |
| 501 | <code>                            protocol_fault_o &lt;= 1'b1;</code> | Bật sticky `protocol_fault_o`. |
| 502 | <code>                            tx_fault         &lt;= 1'b1;</code> | Bật `tx_fault = 1`. |
| 503 | <code>                            if (sel_wlast_c) begin</code> | Nếu `wlast=1` (đến sớm): |
| 504 | <code>                                beat_cnt &lt;= 8'd0;</code> | Reset `beat_cnt`. |
| 505 | <code>                                state    &lt;= S_B_RESP;</code> | Sang `S_B_RESP` trả `SLVERR`. |
| 506 | <code>                            end else begin</code> | Nếu chưa thấy `wlast` (đến trễ): |
| 507 | <code>                                beat_cnt &lt;= beat_cnt + 8'd1;</code> | Tăng `beat_cnt` tiếp tục chờ `wlast`. |
| 508 | <code>                            end</code> | Kết thúc kiểm tra `wlast`. |
| 509 | <code>                        end else if (beat_cnt == 8'd3) begin</code> | Nếu đã nhận đúng beat cuối (beat `3`, `w_done_set` vừa bắn lookup vào `u_dir`): |
| 510 | <code>                            beat_cnt &lt;= 8'd0;</code> | Reset `beat_cnt`. |
| 511 | <code>                            state    &lt;= S_DIR_CMP;</code> | Sang `S_DIR_CMP`. |
| 512 | <code>                        end else begin</code> | Các beat `0, 1, 2` bình thường: |
| 513 | <code>                            beat_cnt &lt;= beat_cnt + 8'd1;</code> | Tăng `beat_cnt`. |
| 514 | <code>                        end</code> | Kết thúc chuỗi `if/else`. |
| 515 | <code>                    end</code> | Kết thúc `if (req_w_valid)`. |
| 516 | <code>                end</code> | Kết thúc `S_W_WAIT`. |
| 518 | <code>                S_DIR_CMP: begin</code> | Nhánh **`S_DIR_CMP`**: |
| 519 | <code>                    // 1-cycle registered tag-compare &amp; PLRU-select pipeline stage (for &gt;= 80 MHz Fmax)</code> | Ghi chú: chờ đúng 1 nhịp cho `directory_table` chốt `hit/sel_*` (đạt >= 80 MHz). |
| 520 | <code>                    state &lt;= S_LOOKUP;</code> | Sang `S_LOOKUP`. |
| 521 | <code>                end</code> | Kết thúc `S_DIR_CMP`. |
| 523 | <code>                S_LOOKUP: begin</code> | Nhánh **`S_LOOKUP`** (quyết định hành động coherence): |
| 524 | <code>                    tx_way &lt;= dir_sel_way;</code> | Chốt `tx_way <= dir_sel_way`. |
| 525 | <code>                    if (req_is_aw) begin</code> | Nếu giao dịch là `AW` (`WriteBack` hoặc `Evict`): |
| 526 | <code>                        if (req_awsnoop_reg == AWSNOOP_WRITE_BACK) begin</code> | Trường hợp `AWSNOOP_WRITE_BACK`: |
| 527 | <code>                            if (dir_hit &amp;&amp; dir_sel_owner_valid &amp;&amp; (dir_sel_owner_id == req_core_idx)) begin</code> | Chỉ hợp lệ khi HIT, có Owner, và đúng `owner_id == req_core_idx` (loại stale WB): |
| 528 | <code>                                need_mem_wr   &lt;= 1'b1;</code> | Bật `need_mem_wr = 1` để ghi `line_buf` xuống memory. |
| 529 | <code>                                n_sharers     &lt;= dir_other_sharers;</code> | Xóa bit lõi vừa WB khỏi `n_sharers`. |
| 530 | <code>                                n_valid       &lt;= (dir_other_sharers != {NUM_CORES{1'b0}});</code> | Nếu không còn ai giữ thì xóa `n_valid = 0`. |
| 531 | <code>                                n_owner_valid &lt;= 1'b0;</code> | Xóa `n_owner_valid = 0` (memory đã có bản mới nhất). |
| 532 | <code>                                n_owner_id    &lt;= {OWNER_W{1'b0}};</code> | Xóa `n_owner_id = 0`. |
| 533 | <code>                                state         &lt;= S_MEM_REQ;</code> | Sang `S_MEM_REQ`. |
| 534 | <code>                            end else begin</code> | Nếu stale WB (không hit hoặc mất quyền Owner rồi): |
| 535 | <code>                                skip_dir_upd &lt;= 1'b1;</code> | Bật `skip_dir_upd = 1` (không sửa directory, không ghi đè memory). |
| 536 | <code>                                state        &lt;= S_B_RESP;</code> | Sang thẳng `S_B_RESP` trả `OKAY`. |
| 537 | <code>                            end</code> | Kết thúc `if/else` WB. |
| 538 | <code>                        end else begin // AWSNOOP_EVICT</code> | Trường hợp `AWSNOOP_EVICT` (loại bỏ line sạch): |
| 539 | <code>                            if (dir_hit &amp;&amp; (&#124;(dir_sel_sharers &amp; req_core_oh))) begin</code> | Nếu HIT và lõi yêu cầu còn nằm trong `sharers`: |
| 540 | <code>                                n_sharers &lt;= dir_other_sharers;</code> | Xóa bit lõi đó khỏi `n_sharers`. |
| 541 | <code>                                n_valid   &lt;= (dir_other_sharers != {NUM_CORES{1'b0}});</code> | Nếu hết sharer thì xóa `n_valid = 0`. |
| 542 | <code>                                if (dir_sel_owner_valid &amp;&amp; (dir_sel_owner_id == req_core_idx)) begin</code> | Nếu lõi vừa Evict chính là Owner (ví dụ `E->I`): |
| 543 | <code>                                    n_owner_valid &lt;= 1'b0;</code> | Xóa `n_owner_valid = 0`. |
| 544 | <code>                                    n_owner_id    &lt;= {OWNER_W{1'b0}};</code> | Xóa `n_owner_id = 0`. |
| 545 | <code>                                end else begin</code> | Ngược lại (sharer `S` bình thường rời đi): |
| 546 | <code>                                    n_owner_valid &lt;= dir_sel_owner_valid;</code> | Giữ nguyên `owner_valid`. |
| 547 | <code>                                    n_owner_id    &lt;= dir_sel_owner_id;</code> | Giữ nguyên `owner_id`. |
| 548 | <code>                                end</code> | Kết thúc `if/else` Owner. |
| 549 | <code>                                state &lt;= S_DIR_UPD;</code> | Sang `S_DIR_UPD`. |
| 550 | <code>                            end else begin</code> | Nếu stale Evict: |
| 551 | <code>                                skip_dir_upd &lt;= 1'b1;</code> | Bật `skip_dir_upd = 1`. |
| 552 | <code>                                state        &lt;= S_B_RESP;</code> | Sang thẳng `S_B_RESP`. |
| 553 | <code>                            end</code> | Kết thúc `if/else` Evict. |
| 554 | <code>                        end</code> | Kết thúc nhánh `req_is_aw`. |
| 555 | <code>                    end else if (!dir_hit &amp;&amp; dir_sel_valid &amp;&amp; (dir_sel_sharers != {NUM_CORES{1'b0}}) &amp;&amp; !recall_done) begin</code> | **Blocking Replacement Back-Invalidation**: AR miss, way nạn nhân đang hợp lệ có sharers, và chưa recall: |
| 556 | <code>                        // Blocking directory replacement back-invalidation before reusing victim way</code> | Ghi chú: phải thu hồi hết bản sao của victim trước khi tái sử dụng way. |
| 557 | <code>                        evict_tag_reg    &lt;= dir_sel_tag;</code> | Lưu `evict_tag_reg <= dir_sel_tag`. |
| 558 | <code>                        evict_is_recall  &lt;= 1'b1;</code> | Bật `evict_is_recall <= 1'b1`. |
| 559 | <code>                        evict_wb_needed  &lt;= 1'b0;</code> | Đặt `evict_wb_needed <= 1'b0`. |
| 560 | <code>                        recall_done      &lt;= 1'b1;</code> | Đặt `recall_done <= 1'b1` (lần quay lại `S_LOOKUP` sau không lặp recall). |
| 561 | <code>                        snoop_owner_pend &lt;= dir_sel_owner_valid;</code> | Nếu victim có Owner -> đặt `snoop_owner_pend = 1`. |
| 562 | <code>                        snoop_owner_id   &lt;= dir_sel_owner_id;</code> | Chọn `snoop_owner_id = dir_sel_owner_id`. |
| 563 | <code>                        snoop_owner_op   &lt;= ACSNOOP_CLEAN_INVALID;</code> | Gửi `ACSNOOP_CLEAN_INVALID` cho Owner (ép trả data nếu dirty và xóa khỏi L1D). |
| 564 | <code>                        snoop_inv_mask   &lt;= dir_sel_owner_valid ? (dir_sel_sharers &amp; ~dir_dir_owner_oh) : dir_sel_sharers;</code> | Gửi `MakeInvalid` cho mọi sharer còn lại (trừ Owner đã snoop riêng). |
| 565 | <code>                        snoop_inv_op     &lt;= ACSNOOP_MAKE_INVALID;</code> | Đặt `snoop_inv_op = ACSNOOP_MAKE_INVALID`. |
| 566 | <code>                        state            &lt;= S_SNOOP_REQ;</code> | Sang `S_SNOOP_REQ` bắt đầu recall. |
| 567 | <code>                    end else begin</code> | Các trường hợp AR bình thường (HIT hoặc vừa recall xong victim): |
| 568 | <code>                        case (req_arsnoop_reg)</code> | Rẽ nhánh theo `req_arsnoop_reg`: |
| 569 | <code>                            ARSNOOP_READ_SHARED: begin</code> | Trường hợp **`ARSNOOP_READ_SHARED`**: |
| 570 | <code>                                if (!dir_hit &#124;&#124; recall_done) begin</code> | Nếu MISS (hoặc vừa recall xong victim): |
| 571 | <code>                                    tx_is_shared    &lt;= 1'b0;</code> | Không ai khác giữ -> `IsShared = 0` (L1D vào trạng thái `E`). |
| 572 | <code>                                    tx_pass_dirty   &lt;= 1'b0;</code> | `PassDirty = 0`. |
| 573 | <code>                                    n_valid         &lt;= 1'b1;</code> | Đặt `n_valid = 1`. |
| 574 | <code>                                    n_sharers       &lt;= req_core_oh;</code> | Đặt `n_sharers = req_core_oh`. |
| 575 | <code>                                    n_owner_valid   &lt;= 1'b1;</code> | Đặt `n_owner_valid = 1` (lõi này giữ `E`, được phép tự nâng `E->M` im lặng). |
| 576 | <code>                                    n_owner_id      &lt;= req_core_idx;</code> | Đặt `n_owner_id = req_core_idx`. |
| 577 | <code>                                    need_mem_rd     &lt;= 1'b1;</code> | Bật `need_mem_rd = 1`. |
| 578 | <code>                                    state           &lt;= S_MEM_REQ;</code> | Sang `S_MEM_REQ`. |
| 579 | <code>                                end else if (dir_sel_owner_valid &amp;&amp; (dir_sel_owner_id != req_core_idx)) begin</code> | Nếu HIT và có một lõi KHÁC làm Owner (`E`, `O`, hoặc `M`): |
| 580 | <code>                                    tx_is_shared     &lt;= 1'b1;</code> | `IsShared = 1` (lõi mới vào `S`). |
| 581 | <code>                                    tx_pass_dirty    &lt;= 1'b0;</code> | `PassDirty = 0` (MOESI để Owner cũ tiếp tục chịu trách nhiệm dirty ở `O`). |
| 582 | <code>                                    snoop_owner_pend &lt;= 1'b1;</code> | Đặt `snoop_owner_pend = 1`. |
| 583 | <code>                                    snoop_owner_id   &lt;= dir_sel_owner_id;</code> | Chọn ID của Owner. |
| 584 | <code>                                    snoop_owner_op   &lt;= ACSNOOP_READ_SHARED;</code> | Gửi `ACSNOOP_READ_SHARED`. |
| 585 | <code>                                    snoop_inv_mask   &lt;= {NUM_CORES{1'b0}};</code> | Không cần invalidate sharer khác. |
| 586 | <code>                                    need_mem_rd      &lt;= 1'b1;</code> | Tạm bật `need_mem_rd = 1` (nếu Owner trả `CD`, `S_SNOOP_CR` sẽ tắt cờ này đi; nếu Owner sạch `E->S` không trả `CD` thì đọc memory). |
| 587 | <code>                                    n_valid          &lt;= 1'b1;</code> | Đặt `n_valid = 1`. |
| 588 | <code>                                    n_sharers        &lt;= dir_sel_sharers &#124; req_core_oh;</code> | Gộp thêm lõi yêu cầu vào `n_sharers`. |
| 589 | <code>                                    n_owner_valid    &lt;= 1'b1;</code> | Tạm giữ `n_owner_valid = 1` (nếu `E->S` sạch không `CD`, `S_SNOOP_CR` sẽ xóa về 0). |
| 590 | <code>                                    n_owner_id       &lt;= dir_sel_owner_id;</code> | Tạm giữ `n_owner_id = dir_sel_owner_id`. |
| 591 | <code>                                    state            &lt;= S_SNOOP_REQ;</code> | Sang `S_SNOOP_REQ`. |
| 592 | <code>                                end else begin</code> | Ngược lại (HIT không có Owner khác): |
| 593 | <code>                                    tx_is_shared  &lt;= (dir_other_sharers != {NUM_CORES{1'b0}});</code> | `IsShared = 1` nếu có sharer khác ngoài bản thân. |
| 594 | <code>                                    tx_pass_dirty &lt;= 1'b0;</code> | `PassDirty = 0`. |
| 595 | <code>                                    n_valid       &lt;= 1'b1;</code> | Đặt `n_valid = 1`. |
| 596 | <code>                                    n_sharers     &lt;= dir_sel_sharers &#124; req_core_oh;</code> | Gộp thêm lõi yêu cầu vào `n_sharers`. |
| 597 | <code>                                    if (dir_other_sharers == {NUM_CORES{1'b0}}) begin</code> | Nếu không còn sharer nào khác: |
| 598 | <code>                                        n_owner_valid &lt;= 1'b1;</code> | Cấp `n_owner_valid = 1` cho bản thân. |
| 599 | <code>                                        n_owner_id    &lt;= req_core_idx;</code> | Đặt `n_owner_id = req_core_idx`. |
| 600 | <code>                                    end else begin</code> | Nếu có sharer khác: |
| 601 | <code>                                        n_owner_valid &lt;= dir_sel_owner_valid;</code> | Giữ nguyên `owner_valid` cũ. |
| 602 | <code>                                        n_owner_id    &lt;= dir_sel_owner_id;</code> | Giữ nguyên `owner_id` cũ. |
| 603 | <code>                                    end</code> | Kết thúc `if/else`. |
| 604 | <code>                                    need_mem_rd   &lt;= 1'b1;</code> | Bật `need_mem_rd = 1`. |
| 605 | <code>                                    state         &lt;= S_MEM_REQ;</code> | Sang `S_MEM_REQ`. |
| 606 | <code>                                end</code> | Kết thúc `if/else` của `READ_SHARED`. |
| 607 | <code>                            end</code> | Kết thúc case `ARSNOOP_READ_SHARED`. |
| 609 | <code>                            ARSNOOP_READ_UNIQUE,</code> | Trường hợp **`ARSNOOP_READ_UNIQUE`** |
| 610 | <code>                            ARSNOOP_CLEAN_UNIQUE: begin</code> | hoặc **`ARSNOOP_CLEAN_UNIQUE`**: |
| 611 | <code>                                tx_is_shared  &lt;= 1'b0;</code> | Độc quyền -> `IsShared = 0`. |
| 612 | <code>                                tx_pass_dirty &lt;= 1'b0;</code> | Mặc định `PassDirty = 0` (sẽ bật nếu Owner cũ trả `CRRESP[2]=1`). |
| 613 | <code>                                n_valid       &lt;= 1'b1;</code> | Đặt `n_valid = 1`. |
| 614 | <code>                                n_sharers     &lt;= req_core_oh;</code> | Chỉ còn duy nhất `req_core_oh` giữ dòng này. |
| 615 | <code>                                n_owner_valid &lt;= 1'b1;</code> | Đặt `n_owner_valid = 1`. |
| 616 | <code>                                n_owner_id    &lt;= req_core_idx;</code> | Đặt `n_owner_id = req_core_idx`. |
| 618 | <code>                                if (!dir_hit &#124;&#124; recall_done) begin</code> | Nếu MISS (hoặc vừa recall xong): |
| 619 | <code>                                    need_mem_rd     &lt;= 1'b1;</code> | Phải đọc dữ liệu từ memory. |
| 620 | <code>                                    state           &lt;= S_MEM_REQ;</code> | Sang `S_MEM_REQ`. |
| 621 | <code>                                end else begin</code> | Nếu HIT trong directory: |
| 622 | <code>                                    need_mem_rd &lt;= (req_arsnoop_reg == ARSNOOP_READ_UNIQUE) &#124;&#124;</code> | Cần đọc memory nếu là `ReadUnique`, HOẶC là `CleanUnique` nhưng lõi yêu cầu hiện đã không còn trong `dir_sel_sharers` |
| 623 | <code>                                                   !( &#124;(dir_sel_sharers &amp; req_core_oh) );</code> | (phòng trường hợp vừa bị invalidate trước đó). |
| 624 | <code>                                    if (dir_sel_owner_valid &amp;&amp; (dir_sel_owner_id != req_core_idx)) begin</code> | Nếu có Owner KHÁC: |
| 625 | <code>                                        snoop_owner_pend &lt;= 1'b1;</code> | Đặt `snoop_owner_pend = 1`. |
| 626 | <code>                                        snoop_owner_id   &lt;= dir_sel_owner_id;</code> | Chọn ID Owner. |
| 627 | <code>                                        snoop_owner_op   &lt;= (req_arsnoop_reg == ARSNOOP_READ_UNIQUE) ? ACSNOOP_READ_UNIQUE : ACSNOOP_CLEAN_INVALID;</code> | `ReadUnique` gửi `ACSNOOP_READ_UNIQUE`; `CleanUnique` gửi `ACSNOOP_CLEAN_INVALID`. |
| 628 | <code>                                        snoop_inv_mask   &lt;= dir_other_sharers &amp; ~dir_dir_owner_oh;</code> | Các sharer khác (ngoài mình và ngoài Owner) đưa vào `snoop_inv_mask`. |
| 629 | <code>                                        snoop_inv_op     &lt;= ACSNOOP_MAKE_INVALID;</code> | Gửi `MakeInvalid` cho các sharer khác. |
| 630 | <code>                                        state            &lt;= S_SNOOP_REQ;</code> | Sang `S_SNOOP_REQ`. |
| 631 | <code>                                    end else if (dir_other_sharers != {NUM_CORES{1'b0}}) begin</code> | Nếu không có Owner khác nhưng còn sharer khác: |
| 632 | <code>                                        snoop_owner_pend &lt;= 1'b0;</code> | Không snoop Owner. |
| 633 | <code>                                        snoop_inv_mask   &lt;= dir_other_sharers;</code> | Đưa `dir_other_sharers` vào `snoop_inv_mask`. |
| 634 | <code>                                        snoop_inv_op     &lt;= ACSNOOP_MAKE_INVALID;</code> | Gửi `MakeInvalid`. |
| 635 | <code>                                        state            &lt;= S_SNOOP_REQ;</code> | Sang `S_SNOOP_REQ`. |
| 636 | <code>                                    end else if ((req_arsnoop_reg == ARSNOOP_READ_UNIQUE) &#124;&#124; !( &#124;(dir_sel_sharers &amp; req_core_oh) )) begin</code> | Nếu không còn lõi khác giữ nhưng vẫn cần đọc memory: |
| 637 | <code>                                        state &lt;= S_MEM_REQ;</code> | Sang `S_MEM_REQ`. |
| 638 | <code>                                    end else begin</code> | Còn lại (`CleanUnique` chỉ có mình mình giữ): |
| 639 | <code>                                        state &lt;= S_DIR_UPD;</code> | Sang thẳng `S_DIR_UPD` (không snoop, không đọc memory). |
| 640 | <code>                                    end</code> | Kết thúc nhánh con. |
| 641 | <code>                                end</code> | Kết thúc nhánh HIT. |
| 642 | <code>                            end</code> | Kết thúc case `READ_UNIQUE`/`CLEAN_UNIQUE`. |
| 644 | <code>                            default: state &lt;= S_IDLE;</code> | Nhánh mặc định an toàn về `S_IDLE`. |
| 645 | <code>                        endcase</code> | Kết thúc `case (req_arsnoop_reg)`. |
| 646 | <code>                    end</code> | Kết thúc nhánh AR. |
| 647 | <code>                end</code> | Kết thúc `S_LOOKUP`. |
| 649 | <code>                S_SNOOP_REQ: begin</code> | Nhánh **`S_SNOOP_REQ`** (phát `AC` lần lượt từng lõi): |
| 650 | <code>                    if (!snoop_owner_pend &amp;&amp; (snoop_inv_mask == {NUM_CORES{1'b0}})) begin</code> | Khi đã snoop xong cả Owner và mọi sharer trong mask: |
| 651 | <code>                        if (evict_is_recall) begin</code> | Nếu đang ở pha recall victim: |
| 652 | <code>                            if (evict_wb_needed) begin</code> | Nếu victim có trả dữ liệu về (`evict_wb_needed=1`): |
| 653 | <code>                                need_mem_wr &lt;= 1'b1;</code> | Bật `need_mem_wr = 1`. |
| 654 | <code>                                need_mem_rd &lt;= 1'b0;</code> | Tắt `need_mem_rd = 0`. |
| 655 | <code>                                state       &lt;= S_MEM_REQ;</code> | Sang `S_MEM_REQ` để ghi victim xuống memory. |
| 656 | <code>                            end else begin</code> | Nếu victim sạch (không cần ghi memory): |
| 657 | <code>                                evict_is_recall &lt;= 1'b0;</code> | Xóa `evict_is_recall = 0`. |
| 658 | <code>                                state           &lt;= S_LOOKUP; // Re-enter S_LOOKUP to launch AR miss cleanly</code> | Quay về `S_LOOKUP` (giữ `recall_done=1`) để xử lý tiếp lệnh AR miss gốc. |
| 659 | <code>                            end</code> | Kết thúc nhánh recall. |
| 660 | <code>                        end else if (need_mem_wr) begin</code> | Nếu cần ghi memory (trường hợp Owner trả `PassDirty=1` khi `ReadShared`): |
| 661 | <code>                            state &lt;= S_MEM_REQ;</code> | Sang `S_MEM_REQ`. |
| 662 | <code>                        end else if (need_mem_rd &amp;&amp; !data_from_snoop) begin</code> | Nếu vẫn cần đọc memory (chưa nhận dữ liệu từ snoop): |
| 663 | <code>                            state &lt;= S_MEM_REQ;</code> | Sang `S_MEM_REQ`. |
| 664 | <code>                        end else begin</code> | Còn lại (đã có data C2C hoặc `CleanUnique` giữ local data): |
| 665 | <code>                            state &lt;= S_DIR_UPD;</code> | Sang `S_DIR_UPD`. |
| 666 | <code>                        end</code> | Kết thúc nhánh xong snoop. |
| 667 | <code>                    end else if (sn_ac_ready) begin</code> | Nếu còn lõi cần snoop và lõi đó sẵn sàng (`acready=1`): |
| 668 | <code>                        beat_cnt &lt;= 8'd0;</code> | Reset `beat_cnt`. |
| 669 | <code>                        state    &lt;= S_SNOOP_CR;</code> | Sang `S_SNOOP_CR`. |
| 670 | <code>                    end</code> | Kết thúc `if (sn_ac_ready)`. |
| 671 | <code>                end</code> | Kết thúc `S_SNOOP_REQ`. |
| 673 | <code>                S_SNOOP_CR: begin</code> | Nhánh **`S_SNOOP_CR`** (nhận 5-bit `CRRESP`): |
| 674 | <code>                    if (sn_cr_valid) begin</code> | Khi lõi snoop bật `crvalid=1`: |
| 675 | <code>                        if (sel_crresp_c[1]) begin</code> | Nếu bit Error `CRRESP[1] == 1`: |
| 676 | <code>                            protocol_fault_o &lt;= 1'b1;</code> | Bật sticky `protocol_fault_o`. |
| 677 | <code>                            tx_fault         &lt;= 1'b1;</code> | Bật `tx_fault = 1`. |
| 678 | <code>                            skip_dir_upd     &lt;= 1'b1;</code> | Bật `skip_dir_upd = 1` (0 sửa directory). |
| 679 | <code>                        end</code> | Kết thúc kiểm tra lỗi CR. |
| 681 | <code>                        if (evict_is_recall) begin</code> | Nếu đang ở pha recall victim: |
| 682 | <code>                            if (sel_crresp_c[0])</code> | Nếu `DataTransfer` (`CRRESP[0]`) = `1`: |
| 683 | <code>                                evict_wb_needed &lt;= 1'b1;</code> | Bật `evict_wb_needed = 1` (lưu ý: ghi memory bất cứ khi nào victim trả data `CD`). |
| 684 | <code>                        end else if (req_arsnoop_reg == ARSNOOP_READ_SHARED) begin</code> | Ngược lại nếu là `ARSNOOP_READ_SHARED`: |
| 685 | <code>                            if (sel_crresp_c[0]) begin</code> | Nếu Owner gửi dữ liệu C2C (`CRRESP[0] == 1`): |
| 686 | <code>                                data_from_snoop &lt;= 1'b1;</code> | Bật `data_from_snoop = 1`. |
| 687 | <code>                                need_mem_rd     &lt;= 1'b0;</code> | Tắt `need_mem_rd = 0` (tiết kiệm 1 lần đọc DRAM!). |
| 688 | <code>                                if (sel_crresp_c[2]) begin</code> | Nếu Owner trả `PassDirty` (`CRRESP[2] == 1`, kiểu MESI): |
| 689 | <code>                                    // Owner relinquished dirty (e.g., MESI mode) -&gt; flush to backing store</code> | Ghi chú: phải flush dữ liệu dirty xuống backing store. |
| 690 | <code>                                    need_mem_wr   &lt;= 1'b1;</code> | Bật `need_mem_wr = 1`. |
| 691 | <code>                                    n_owner_valid &lt;= 1'b0;</code> | Xóa `n_owner_valid = 0`. |
| 692 | <code>                                    n_owner_id    &lt;= {OWNER_W{1'b0}};</code> | Xóa `n_owner_id = 0`. |
| 693 | <code>                                end else begin</code> | Nếu `PassDirty == 0` (chuẩn MOESI `M->O` / `O->O`): |
| 694 | <code>                                    n_owner_valid &lt;= 1'b1;</code> | Giữ `n_owner_valid = 1`. |
| 695 | <code>                                    n_owner_id    &lt;= snoop_owner_id;</code> | Giữ `n_owner_id = snoop_owner_id`. |
| 696 | <code>                                end</code> | Kết thúc `if/else PassDirty`. |
| 697 | <code>                            end else begin</code> | Nếu `DataTransfer == 0` (Owner sạch hạ `E->S`): |
| 698 | <code>                                // Clean E-&gt;S downgrade: drop stale owner pointer</code> | Ghi chú: bỏ con trỏ Owner cũ để tránh stale owner. |
| 699 | <code>                                n_owner_valid &lt;= 1'b0;</code> | Xóa `n_owner_valid = 0`. |
| 700 | <code>                                n_owner_id    &lt;= {OWNER_W{1'b0}};</code> | Xóa `n_owner_id = 0`. |
| 701 | <code>                            end</code> | Kết thúc `if/else DataTransfer`. |
| 702 | <code>                        end else begin // ReadUnique / CleanUnique</code> | Ngược lại (`ReadUnique` / `CleanUnique`): |
| 703 | <code>                            if (sel_crresp_c[0]) begin</code> | Nếu có `DataTransfer` (`CRRESP[0] == 1`): |
| 704 | <code>                                data_from_snoop &lt;= 1'b1;</code> | Bật `data_from_snoop = 1`. |
| 705 | <code>                                need_mem_rd     &lt;= 1'b0;</code> | Tắt `need_mem_rd = 0`. |
| 706 | <code>                            end</code> | Kết thúc `if (DataTransfer)`. |
| 707 | <code>                            if (sel_crresp_c[2])</code> | Nếu có `PassDirty` (`CRRESP[2] == 1`): |
| 708 | <code>                                tx_pass_dirty &lt;= 1'b1;</code> | Chuyển tiếp `tx_pass_dirty = 1` lên `RRESP[2]` cho lõi yêu cầu. |
| 709 | <code>                        end</code> | Kết thúc nhánh `ReadUnique`/`CleanUnique`. |
| 711 | <code>                        if (sel_crresp_c[0]) begin</code> | Nếu `DataTransfer == 1`: |
| 712 | <code>                            beat_cnt &lt;= 8'd0;</code> | Reset `beat_cnt = 0`. |
| 713 | <code>                            state    &lt;= S_SNOOP_CD;</code> | Sang `S_SNOOP_CD` nhận 4 beat dữ liệu. |
| 714 | <code>                        end else begin</code> | Nếu `DataTransfer == 0`: |
| 715 | <code>                            if (snoop_owner_pend)</code> | Nếu vừa snoop Owner: |
| 716 | <code>                                snoop_owner_pend &lt;= 1'b0;</code> | Hạ `snoop_owner_pend = 0`. |
| 717 | <code>                            else</code> | Ngược lại (vừa invalidate 1 sharer): |
| 718 | <code>                                snoop_inv_mask &lt;= snoop_inv_mask &amp; ~sn_target_oh;</code> | Xóa bit lõi đó khỏi `snoop_inv_mask`. |
| 719 | <code>                            state &lt;= S_SNOOP_REQ;</code> | Quay lại `S_SNOOP_REQ`. |
| 720 | <code>                        end</code> | Kết thúc `if/else DataTransfer`. |
| 721 | <code>                    end</code> | Kết thúc `if (sn_cr_valid)`. |
| 722 | <code>                end</code> | Kết thúc `S_SNOOP_CR`. |
| 724 | <code>                S_SNOOP_CD: begin</code> | Nhánh **`S_SNOOP_CD`** (thu 4 beat dữ liệu snoop): |
| 725 | <code>                    if (sn_cd_valid) begin</code> | Khi `cdvalid=1`: |
| 726 | <code>                        line_buf[beat_cnt[1:0]] &lt;= sel_beat_data_c;</code> | Ghi 128-bit từ mạng OR chung `sel_beat_data_c` vào `line_buf[beat_cnt[1:0]]`. |
| 727 | <code>                        if (sel_cdlast_c != (beat_cnt == 8'd3)) begin</code> | Kiểm tra `cdlast` phải bằng `1` đúng tại beat `3`: |
| 728 | <code>                            protocol_fault_o &lt;= 1'b1;</code> | Nếu sai -> bật sticky `protocol_fault_o`. |
| 729 | <code>                            tx_fault         &lt;= 1'b1;</code> | Bật `tx_fault = 1`. |
| 730 | <code>                            skip_dir_upd     &lt;= 1'b1;</code> | Bật `skip_dir_upd = 1` (0 sửa directory). |
| 731 | <code>                        end</code> | Kết thúc kiểm tra `cdlast`. |
| 732 | <code>                        if (sel_cdlast_c &#124;&#124; (beat_cnt == 8'd3)) begin</code> | Khi nhận `cdlast` hoặc đạt beat `3`: |
| 733 | <code>                            beat_cnt &lt;= 8'd0;</code> | Reset `beat_cnt`. |
| 734 | <code>                            if (snoop_owner_pend)</code> | Nếu vừa nhận từ Owner: |
| 735 | <code>                                snoop_owner_pend &lt;= 1'b0;</code> | Hạ `snoop_owner_pend = 0`. |
| 736 | <code>                            else</code> | Ngược lại: |
| 737 | <code>                                snoop_inv_mask &lt;= snoop_inv_mask &amp; ~sn_target_oh;</code> | Xóa bit lõi đó khỏi `snoop_inv_mask`. |
| 738 | <code>                            state &lt;= S_SNOOP_REQ;</code> | Quay lại `S_SNOOP_REQ`. |
| 739 | <code>                        end else begin</code> | Các beat `0..2`: |
| 740 | <code>                            beat_cnt &lt;= beat_cnt + 8'd1;</code> | Tăng `beat_cnt`. |
| 741 | <code>                        end</code> | Kết thúc `if/else`. |
| 742 | <code>                    end</code> | Kết thúc `if (sn_cd_valid)`. |
| 743 | <code>                end</code> | Kết thúc `S_SNOOP_CD`. |
| 745 | <code>                S_MEM_REQ: begin</code> | Nhánh **`S_MEM_REQ`**: |
| 746 | <code>                    if (mem_req_ready_i) begin</code> | Khi memory sẵn sàng nhận lệnh (`mem_req_ready_i=1`): |
| 747 | <code>                        beat_cnt &lt;= 8'd0;</code> | Reset `beat_cnt = 0`. |
| 748 | <code>                        state    &lt;= need_mem_wr ? S_MEM_W : S_MEM_R;</code> | Ghi thì sang `S_MEM_W`, đọc thì sang `S_MEM_R`. |
| 749 | <code>                    end</code> | Kết thúc `if`. |
| 750 | <code>                end</code> | Kết thúc `S_MEM_REQ`. |
| 752 | <code>                S_MEM_W: begin</code> | Nhánh **`S_MEM_W`**: |
| 753 | <code>                    if (mem_wready_i) begin</code> | Khi memory sẵn sàng nhận beat (`mem_wready_i=1`): |
| 754 | <code>                        if (beat_cnt == 8'd3) begin</code> | Khi xong beat `3`: |
| 755 | <code>                            beat_cnt    &lt;= 8'd0;</code> | Reset `beat_cnt = 0`. |
| 756 | <code>                            need_mem_wr &lt;= 1'b0;</code> | Xóa `need_mem_wr = 0`. |
| 757 | <code>                            if (evict_is_recall) begin</code> | Nếu đây là ghi victim khi recall: |
| 758 | <code>                                evict_is_recall &lt;= 1'b0;</code> | Tắt `evict_is_recall = 0`. |
| 759 | <code>                                evict_wb_needed &lt;= 1'b0;</code> | Tắt `evict_wb_needed = 0`. |
| 760 | <code>                                state           &lt;= S_LOOKUP;</code> | Quay về `S_LOOKUP` xử lý tiếp lệnh AR miss gốc. |
| 761 | <code>                            end else if (req_is_aw) begin</code> | Ngược lại nếu là giao dịch `WriteBack`: |
| 762 | <code>                                state &lt;= skip_dir_upd ? S_B_RESP : S_DIR_UPD;</code> | Sang `S_DIR_UPD` (hoặc thẳng `S_B_RESP` nếu `skip_dir_upd`). |
| 763 | <code>                            end else begin</code> | Ngược lại (flush dirty do `ReadShared` `PassDirty=1`): |
| 764 | <code>                                state &lt;= S_DIR_UPD;</code> | Sang `S_DIR_UPD`. |
| 765 | <code>                            end</code> | Kết thúc nhánh hoàn tất ghi. |
| 766 | <code>                        end else begin</code> | Các beat `0..2`: |
| 767 | <code>                            beat_cnt &lt;= beat_cnt + 8'd1;</code> | Tăng `beat_cnt`. |
| 768 | <code>                        end</code> | Kết thúc `if/else`. |
| 769 | <code>                    end</code> | Kết thúc `if (mem_wready_i)`. |
| 770 | <code>                end</code> | Kết thúc `S_MEM_W`. |
| 772 | <code>                S_MEM_R: begin</code> | Nhánh **`S_MEM_R`**: |
| 773 | <code>                    if (mem_rvalid_i) begin</code> | Khi memory trả beat hợp lệ (`mem_rvalid_i=1`): |
| 774 | <code>                        line_buf[beat_cnt[1:0]] &lt;= mem_rdata_i;</code> | Lưu `mem_rdata_i` vào `line_buf[beat_cnt[1:0]]`. |
| 775 | <code>                        if (mem_rlast_i &#124;&#124; (beat_cnt == 8'd3)) begin</code> | Khi gặp `mem_rlast_i` hoặc beat `3`: |
| 776 | <code>                            beat_cnt    &lt;= 8'd0;</code> | Reset `beat_cnt = 0`. |
| 777 | <code>                            need_mem_rd &lt;= 1'b0;</code> | Xóa `need_mem_rd = 0`. |
| 778 | <code>                            state       &lt;= S_DIR_UPD;</code> | Sang `S_DIR_UPD`. |
| 779 | <code>                        end else begin</code> | Các beat `0..2`: |
| 780 | <code>                            beat_cnt &lt;= beat_cnt + 8'd1;</code> | Tăng `beat_cnt`. |
| 781 | <code>                        end</code> | Kết thúc `if/else`. |
| 782 | <code>                    end</code> | Kết thúc `if (mem_rvalid_i)`. |
| 783 | <code>                end</code> | Kết thúc `S_MEM_R`. |
| 785 | <code>                S_DIR_UPD: begin</code> | Nhánh **`S_DIR_UPD`** (tín hiệu `upd_en` đã bật ở dòng 345 đúng 1 nhịp này): |
| 786 | <code>                    beat_cnt &lt;= 8'd0;</code> | Reset `beat_cnt = 0`. |
| 787 | <code>                    state    &lt;= req_is_aw ? S_B_RESP : S_R_RESP;</code> | AW sang `S_B_RESP`, AR sang `S_R_RESP`. |
| 788 | <code>                end</code> | Kết thúc `S_DIR_UPD`. |
| 790 | <code>                S_R_RESP: begin</code> | Nhánh **`S_R_RESP`**: |
| 791 | <code>                    if (req_r_ready) begin</code> | Khi lõi yêu cầu bật `rready=1`: |
| 792 | <code>                        if (rlast_beat_c) begin</code> | Nếu đang là beat cuối (`rlast_beat_c`): |
| 793 | <code>                            beat_cnt &lt;= 8'd0;</code> | Reset `beat_cnt = 0`. |
| 794 | <code>                            state    &lt;= S_RACK_WAIT;</code> | Sang `S_RACK_WAIT`. |
| 795 | <code>                        end else begin</code> | Các beat trước: |
| 796 | <code>                            beat_cnt &lt;= beat_cnt + 8'd1;</code> | Tăng `beat_cnt`. |
| 797 | <code>                        end</code> | Kết thúc `if/else`. |
| 798 | <code>                    end</code> | Kết thúc `if (req_r_ready)`. |
| 799 | <code>                end</code> | Kết thúc `S_R_RESP`. |
| 801 | <code>                S_RACK_WAIT: begin</code> | Nhánh **`S_RACK_WAIT`** (chờ bắt tay kết thúc giao dịch đọc chuẩn ACE): |
| 802 | <code>                    if (req_rack)</code> | Khi `req_rack=1`: |
| 803 | <code>                        state &lt;= S_IDLE;</code> | Về `S_IDLE`. |
| 804 | <code>                end</code> | Kết thúc `S_RACK_WAIT`. |
| 806 | <code>                S_B_RESP: begin</code> | Nhánh **`S_B_RESP`**: |
| 807 | <code>                    if (req_b_ready)</code> | Khi `req_b_ready=1`: |
| 808 | <code>                        state &lt;= S_WACK_WAIT;</code> | Sang `S_WACK_WAIT`. |
| 809 | <code>                end</code> | Kết thúc `S_B_RESP`. |
| 811 | <code>                S_WACK_WAIT: begin</code> | Nhánh **`S_WACK_WAIT`** (chờ bắt tay kết thúc giao dịch ghi chuẩn ACE): |
| 812 | <code>                    if (req_wack)</code> | Khi `req_wack=1`: |
| 813 | <code>                        state &lt;= S_IDLE;</code> | Về `S_IDLE`. |
| 814 | <code>                end</code> | Kết thúc `S_WACK_WAIT`. |
| 816 | <code>                default: state &lt;= S_IDLE;</code> | Nhánh mặc định an toàn về `S_IDLE`. |
| 817 | <code>            endcase</code> | Kết thúc `case (state)`. |
| 818 | <code>        end</code> | Kết thúc `else`. |
| 819 | <code>    end</code> | Kết thúc `always` FSM chính. |
| 821 | <code>endmodule</code> | Kết thúc module `ace_directory_controller`. |

---

## 8. tb_ace_directory_controller.v — Unit Testbench cho N=4 & N=8 (607 dòng)

**Đường dẫn:** `tb/ace/tb_ace_directory_controller.v` (607 dòng)

**Tóm tắt:** Kiểm thử độc lập `ace_directory_controller` (giả lập memory 64B và các lõi snooper bằng hành vi Verilog) ở cả **`NUM_CORES=4` (256 mục)** và **`NUM_CORES=8` (512 mục)**. Bao phủ 7 kịch bản (`CHECKS=24 | ERRORS=0 | SNOOPS=9`): (1) Cold ReadShared `I->E`, (2) `E->S` snoop, (3) `CleanUnique` + `M->O` C2C, (4) Backpressure + `ReadUnique`, (5) `WriteBack` theo `WSTRB` + `Evict`, (6) 5 địa chỉ cùng Set 2 ép recall 4-way PLRU, (7) Sticky `protocol_fault_o` (`MakeUnique`, `Inner Shareable`).

### Thầy hay hỏi gì ở file này?

- **Coi chừng nhầm mã hóa trạng thái!** Trong TB này (dòng 201), `0=I, 1=E, 2=M, 3=S, 4=O`. Trong `ace_l1d_agent.v` lại là `0=I, 1=S, 2=E, 3=O, 4=M`. Hai file độc lập nên không ảnh hưởng mạch, nhưng đừng đọc nhầm khi thầy hỏi!
- **Tại sao `SET2_STRIDE = 1 << (6 + INDEX_BITS_TB)`?** `4` lõi có `64` set (`INDEX_BITS=6`) -> `stride = 2^12 = 0x1000`. `8` lõi có `128` set (`INDEX_BITS=7`) -> `stride = 2^13 = 0x2000`. Nhờ tính động nên cùng 1 TB test đúng 5 địa chỉ xung đột vào Set 2 cho cả `N=4` và `N=8`.
- **Lưu ý comment dòng 132:** Comment ghi `512 blocks` nhưng thực tế `m_blk = mem_req_addr[15:6]` (10 bit -> `1024` block × `4` beat = `4096` ô `main_mem`).
- **Tại sao `tb` test `16'h000F` ở bước 5a?** Vì `16'h000F` chỉ bật `4` bit thấp (`byte 0..3`, tức word 32-bit đầu tiên). Kiểm chứng 4 byte thấp đổi thành `0`, còn 12 byte cao `[127:32]` vẫn giữ nguyên `prev_hi`.

### Giải thích từng dòng

| Dòng | Code | Giải thích |
| :---: | :--- | :--- |
| 1 | <code>`timescale 1ns/1ps</code> | Đơn vị thời gian mô phỏng `1ns/1ps`. |
| 3 | <code>// Focused self-checking testbench for 4-way Sparse Directory + 128b 4-beat ACE Controller</code> | Ghi chú: unit testbench tự kiểm cho sparse directory 4-way + ACE 128-bit 4-beat. |
| 4 | <code>// Tests N=4 (256 entries) &amp; N=8 (512 entries): ReadShared (E-&gt;S, M-&gt;O, IsShared/PassDirty),</code> | Test `N=4` (256 mục) và `N=8` (512 mục): `ReadShared`, |
| 5 | <code>// ReadUnique, CleanUnique, Evict, WriteBack (+WSTRB), 4-way Tree-PLRU back-invalidation,</code> | `ReadUnique`, `CleanUnique`, `Evict`, `WriteBack` + `WSTRB`, recall 4-way Tree-PLRU, |
| 6 | <code>// VALID/READY backpressure, and sticky protocol_fault_o without directory state mutation.</code> | backpressure `VALID/READY`, và lỗi sticky `protocol_fault_o` không làm hỏng directory. |
| 7 | <code>module tb_ace_directory_controller;</code> | Khai báo module TB. |
| 9 | <code>    parameter NUM_CORES   = 4;</code> | `NUM_CORES = 4` (ModelSim override thành `8` qua `-gNUM_CORES=8`). |
| 10 | <code>    parameter ADDR_WIDTH  = 32;</code> | `ADDR_WIDTH = 32`. |
| 11 | <code>    parameter DATA_WIDTH  = 128;</code> | `DATA_WIDTH = 128`. |
| 12 | <code>    parameter STRB_WIDTH  = 16;</code> | `STRB_WIDTH = 16`. |
| 13 | <code>    parameter ID_W        = 1;</code> | `ID_W = 1`. |
| 14 | <code>    parameter OFFSET_BITS = 6;</code> | `OFFSET_BITS = 6` (line 64B). |
| 16 | <code>    localparam [3:0] ARS_RS = 4'b0001;</code> | Mã `ARSNOOP_READ_SHARED = 4'b0001`. |
| 17 | <code>    localparam [3:0] ARS_RU = 4'b0111;</code> | `ARSNOOP_READ_UNIQUE = 4'b0111`. |
| 18 | <code>    localparam [3:0] ARS_CU = 4'b1011;</code> | `ARSNOOP_CLEAN_UNIQUE = 4'b1011`. |
| 19 | <code>    localparam [3:0] ARS_MU = 4'b1100; // Unsupported legal op -&gt; sticky fault</code> | `ARSNOOP_MAKE_UNIQUE = 4'b1100` (opcode hợp lệ chuẩn ACE nhưng thiết kế cố tình không hỗ trợ -> dùng test sticky fault). |
| 20 | <code>    localparam [2:0] AWS_WB = 3'b011;</code> | `AWSNOOP_WRITE_BACK = 3'b011`. |
| 21 | <code>    localparam [2:0] AWS_EV = 3'b100;</code> | `AWSNOOP_EVICT = 3'b100`. |
| 22 | <code>    localparam [3:0] ACS_RS = 4'b0001;</code> | `ACSNOOP_READ_SHARED = 4'b0001`. |
| 23 | <code>    localparam [3:0] ACS_RU = 4'b0111;</code> | `ACSNOOP_READ_UNIQUE = 4'b0111`. |
| 24 | <code>    localparam [3:0] ACS_CI = 4'b1001;</code> | `ACSNOOP_CLEAN_INVALID = 4'b1001`. |
| 25 | <code>    localparam [3:0] ACS_MI = 4'b1101;</code> | `ACSNOOP_MAKE_INVALID = 4'b1101`. |
| 26 | <code>    localparam [1:0] DOM_OSH = 2'b10;</code> | `DOM_OSH = 2'b10` (Outer Shareable — hợp lệ). |
| 27 | <code>    localparam [1:0] DOM_ISH = 2'b01;</code> | `DOM_ISH = 2'b01` (Inner Shareable — dùng test lỗi domain). |
| 28 | <code>    localparam integer INDEX_BITS_TB = (NUM_CORES == 8) ? 7 : 6;</code> | `INDEX_BITS_TB`: `7` nếu `N=8` (128 set), `6` nếu `N=4` (64 set). |
| 29 | <code>    localparam [31:0]  SET2_STRIDE   = 32'd1 &lt;&lt; (OFFSET_BITS + INDEX_BITS_TB);</code> | `SET2_STRIDE`: bước nhảy địa chỉ để ánh xạ vào cùng 1 set (`0x1000` ở `N=4`, `0x2000` ở `N=8`). |
| 31 | <code>    reg clk, rst_n;</code> | Khai báo `clk`, `rst_n`. |
| 32 | <code>    initial clk = 1'b0;</code> | Khởi tạo `clk = 0`. |
| 33 | <code>    always #5 clk = ~clk;</code> | Đảo `clk` mỗi `5 ns` -> chu kỳ `10 ns` (`100 MHz` cho unit TB). |
| 35 | <code>    // Master ACE buses</code> | Khai báo toàn bộ dây nối 8 kênh AMBA ACE tới DUT: |
| 36 | <code>    reg  [NUM_CORES-1:0]            arvalid;</code> | `arvalid`. |
| 37 | <code>    wire [NUM_CORES-1:0]            arready;</code> | `arready`. |
| 38 | <code>    reg  [NUM_CORES*ID_W-1:0]       arid;</code> | `arid`. |
| 39 | <code>    reg  [NUM_CORES*ADDR_WIDTH-1:0] araddr;</code> | `araddr`. |
| 40 | <code>    reg  [NUM_CORES*8-1:0]          arlen;</code> | `arlen`. |
| 41 | <code>    reg  [NUM_CORES*3-1:0]          arsize;</code> | `arsize`. |
| 42 | <code>    reg  [NUM_CORES*2-1:0]          arburst;</code> | `arburst`. |
| 43 | <code>    reg  [NUM_CORES-1:0]            arlock;</code> | `arlock`. |
| 44 | <code>    reg  [NUM_CORES*4-1:0]          arcache;</code> | `arcache`. |
| 45 | <code>    reg  [NUM_CORES*3-1:0]          arprot;</code> | `arprot`. |
| 46 | <code>    reg  [NUM_CORES*4-1:0]          arsnoop;</code> | `arsnoop`. |
| 47 | <code>    reg  [NUM_CORES*2-1:0]          ardomain;</code> | `ardomain`. |
| 49 | <code>    wire [NUM_CORES-1:0]            rvalid;</code> | `rvalid`. |
| 50 | <code>    reg  [NUM_CORES-1:0]            rready;</code> | `rready`. |
| 51 | <code>    wire [NUM_CORES*ID_W-1:0]       rid;</code> | `rid`. |
| 52 | <code>    wire [NUM_CORES*DATA_WIDTH-1:0] rdata;</code> | `rdata`. |
| 53 | <code>    wire [NUM_CORES*4-1:0]          rresp;</code> | `rresp`. |
| 54 | <code>    wire [NUM_CORES-1:0]            rlast;</code> | `rlast`. |
| 55 | <code>    reg  [NUM_CORES-1:0]            rack;</code> | `rack`. |
| 57 | <code>    reg  [NUM_CORES-1:0]            awvalid;</code> | `awvalid`. |
| 58 | <code>    wire [NUM_CORES-1:0]            awready;</code> | `awready`. |
| 59 | <code>    reg  [NUM_CORES*ID_W-1:0]       awid;</code> | `awid`. |
| 60 | <code>    reg  [NUM_CORES*ADDR_WIDTH-1:0] awaddr;</code> | `awaddr`. |
| 61 | <code>    reg  [NUM_CORES*8-1:0]          awlen;</code> | `awlen`. |
| 62 | <code>    reg  [NUM_CORES*3-1:0]          awsize;</code> | `awsize`. |
| 63 | <code>    reg  [NUM_CORES*2-1:0]          awburst;</code> | `awburst`. |
| 64 | <code>    reg  [NUM_CORES-1:0]            awlock;</code> | `awlock`. |
| 65 | <code>    reg  [NUM_CORES*4-1:0]          awcache;</code> | `awcache`. |
| 66 | <code>    reg  [NUM_CORES*3-1:0]          awprot;</code> | `awprot`. |
| 67 | <code>    reg  [NUM_CORES*3-1:0]          awsnoop;</code> | `awsnoop`. |
| 68 | <code>    reg  [NUM_CORES*2-1:0]          awdomain;</code> | `awdomain`. |
| 70 | <code>    reg  [NUM_CORES-1:0]            wvalid;</code> | `wvalid`. |
| 71 | <code>    wire [NUM_CORES-1:0]            wready;</code> | `wready`. |
| 72 | <code>    reg  [NUM_CORES*DATA_WIDTH-1:0] wdata;</code> | `wdata`. |
| 73 | <code>    reg  [NUM_CORES*STRB_WIDTH-1:0] wstrb;</code> | `wstrb`. |
| 74 | <code>    reg  [NUM_CORES-1:0]            wlast;</code> | `wlast`. |
| 76 | <code>    wire [NUM_CORES-1:0]            bvalid;</code> | `bvalid`. |
| 77 | <code>    reg  [NUM_CORES-1:0]            bready;</code> | `bready`. |
| 78 | <code>    wire [NUM_CORES*ID_W-1:0]       bid;</code> | `bid`. |
| 79 | <code>    wire [NUM_CORES*2-1:0]          bresp;</code> | `bresp`. |
| 80 | <code>    reg  [NUM_CORES-1:0]            wack;</code> | `wack`. |
| 82 | <code>    wire [NUM_CORES-1:0]            acvalid;</code> | `acvalid`. |
| 83 | <code>    reg  [NUM_CORES-1:0]            acready;</code> | `acready`. |
| 84 | <code>    wire [ADDR_WIDTH-1:0]           acaddr;</code> | `acaddr`. |
| 85 | <code>    wire [3:0]                      acsnoop;</code> | `acsnoop`. |
| 86 | <code>    wire [2:0]                      acprot;</code> | `acprot`. |
| 88 | <code>    reg  [NUM_CORES-1:0]            crvalid;</code> | `crvalid`. |
| 89 | <code>    wire [NUM_CORES-1:0]            crready;</code> | `crready`. |
| 90 | <code>    reg  [NUM_CORES*5-1:0]          crresp;</code> | `crresp`. |
| 92 | <code>    reg  [NUM_CORES-1:0]            cdvalid;</code> | `cdvalid`. |
| 93 | <code>    wire [NUM_CORES-1:0]            cdready;</code> | `cdready`. |
| 94 | <code>    reg  [NUM_CORES*DATA_WIDTH-1:0] cddata;</code> | `cddata`. |
| 95 | <code>    reg  [NUM_CORES-1:0]            cdlast;</code> | `cdlast`. |
| 97 | <code>    // Backing 64B memory model</code> | Dây nối mô hình backing memory: |
| 98 | <code>    wire                   mem_req_valid, mem_req_we, mem_wvalid, mem_wlast, mem_rready;</code> | Các tín hiệu control 1-bit từ DUT. |
| 99 | <code>    wire [ADDR_WIDTH-1:0]  mem_req_addr;</code> | Địa chỉ memory. |
| 100 | <code>    wire [DATA_WIDTH-1:0]  mem_wdata;</code> | Dữ liệu ghi 128-bit. |
| 101 | <code>    wire [STRB_WIDTH-1:0]  mem_wstrb;</code> | Strobe 16-bit. |
| 102 | <code>    reg                    mem_req_ready, mem_wready, mem_rvalid, mem_rlast;</code> | Các tín hiệu control từ memory giả lập. |
| 103 | <code>    reg  [DATA_WIDTH-1:0]  mem_rdata;</code> | Dữ liệu đọc 128-bit từ memory. |
| 104 | <code>    wire                   protocol_fault;</code> | Cờ `protocol_fault` từ DUT. |
| 106 | <code>    ace_directory_controller #(</code> | Khởi tạo DUT `ace_directory_controller`: |
| 107 | <code>        .NUM_CORES(NUM_CORES)</code> | Truyền tham số `NUM_CORES`. |
| 108 | <code>    ) dut (</code> | Tên instance `dut`. |
| 109 | <code>        .clk(clk), .rst_n(rst_n),</code> | Nối `clk`, `rst_n`. |
| 110 | <code>        .arvalid_i(arvalid), .arready_o(arready), .arid_i(arid), .araddr_i(araddr),</code> | Nối nhóm AR phần 1 (`arvalid..araddr`). |
| 111 | <code>        .arlen_i(arlen), .arsize_i(arsize), .arburst_i(arburst), .arlock_i(arlock),</code> | Nối nhóm AR phần 2 (`arlen..arlock`). |
| 112 | <code>        .arcache_i(arcache), .arprot_i(arprot), .arsnoop_i(arsnoop), .ardomain_i(ardomain),</code> | Nối nhóm AR phần 3 (`arcache..ardomain`). |
| 113 | <code>        .rvalid_o(rvalid), .rready_i(rready), .rid_o(rid), .rdata_o(rdata),</code> | Nối nhóm R phần 1 (`rvalid..rdata`). |
| 114 | <code>        .rresp_o(rresp), .rlast_o(rlast), .rack_i(rack),</code> | Nối nhóm R phần 2 (`rresp..rack`). |
| 115 | <code>        .awvalid_i(awvalid), .awready_o(awready), .awid_i(awid), .awaddr_i(awaddr),</code> | Nối nhóm AW phần 1 (`awvalid..awaddr`). |
| 116 | <code>        .awlen_i(awlen), .awsize_i(awsize), .awburst_i(awburst), .awlock_i(awlock),</code> | Nối nhóm AW phần 2 (`awlen..awlock`). |
| 117 | <code>        .awcache_i(awcache), .awprot_i(awprot), .awsnoop_i(awsnoop), .awdomain_i(awdomain),</code> | Nối nhóm AW phần 3 (`awcache..awdomain`). |
| 118 | <code>        .wvalid_i(wvalid), .wready_o(wready), .wdata_i(wdata), .wstrb_i(wstrb), .wlast_i(wlast),</code> | Nối nhóm W. |
| 119 | <code>        .bvalid_o(bvalid), .bready_i(bready), .bid_o(bid), .bresp_o(bresp), .wack_i(wack),</code> | Nối nhóm B + `wack`. |
| 120 | <code>        .acvalid_o(acvalid), .acready_i(acready), .acaddr_o(acaddr), .acsnoop_o(acsnoop), .acprot_o(acprot),</code> | Nối nhóm AC. |
| 121 | <code>        .crvalid_i(crvalid), .crready_o(crready), .crresp_i(crresp),</code> | Nối nhóm CR. |
| 122 | <code>        .cdvalid_i(cdvalid), .cdready_o(cdready), .cddata_i(cddata), .cdlast_i(cdlast),</code> | Nối nhóm CD. |
| 123 | <code>        .mem_req_valid_o(mem_req_valid), .mem_req_ready_i(mem_req_ready),</code> | Nối `mem_req_valid/ready`. |
| 124 | <code>        .mem_req_we_o(mem_req_we), .mem_req_addr_o(mem_req_addr),</code> | Nối `mem_req_we/addr`. |
| 125 | <code>        .mem_wvalid_o(mem_wvalid), .mem_wready_i(mem_wready), .mem_wdata_o(mem_wdata),</code> | Nối `mem_wvalid/ready/data`. |
| 126 | <code>        .mem_wstrb_o(mem_wstrb), .mem_wlast_o(mem_wlast),</code> | Nối `mem_wstrb/last`. |
| 127 | <code>        .mem_rvalid_i(mem_rvalid), .mem_rready_o(mem_rready), .mem_rdata_i(mem_rdata), .mem_rlast_i(mem_rlast),</code> | Nối `mem_rvalid/ready/data/last`. |
| 128 | <code>        .protocol_fault_o(protocol_fault)</code> | Nối `protocol_fault_o`. |
| 129 | <code>    );</code> | Kết thúc khởi tạo `dut`. |
| 131 | <code>    // -----------------------------------------------------------------------</code> | Đường kẻ phân tách mục. |
| 132 | <code>    // Simple Behavioral 64B Line Memory (512 blocks of 4x128b beats)</code> | Mô hình hành vi bộ nhớ chính (comment ghi `512 blocks`, thực tế `4096` beat = `1024` block 64B = `64 KiB`). |
| 133 | <code>    // -----------------------------------------------------------------------</code> | Đường kẻ phân tách mục. |
| 134 | <code>    reg [127:0] main_mem [0:4095];</code> | Mảng `main_mem[0:4095]` mỗi phần tử 128 bit. |
| 135 | <code>    reg [1:0]   m_st;</code> | FSM memory giả lập (`0`=idle, `1`=write, `2`=read). |
| 136 | <code>    reg [1:0]   m_beat;</code> | Bộ đếm beat `0..3`. |
| 137 | <code>    reg [9:0]   m_blk;</code> | Chỉ số block 10-bit (`addr[15:6]`). |
| 138 | <code>    integer i, j;</code> | Biến lặp `i, j`. |
| 140 | <code>    always @(posedge clk or negedge rst_n) begin</code> | Logic mô hình memory ở cạnh lên `clk`: |
| 141 | <code>        if (!rst_n) begin</code> | Khi reset: |
| 142 | <code>            m_st &lt;= 2'd0; m_beat &lt;= 2'd0; m_blk &lt;= 10'd0;</code> | Xóa `m_st`, `m_beat`, `m_blk`. |
| 143 | <code>            mem_req_ready &lt;= 1'b1; mem_wready &lt;= 1'b0; mem_rvalid &lt;= 1'b0;</code> | Đặt `mem_req_ready=1`, `mem_wready=0`, `mem_rvalid=0`. |
| 144 | <code>            mem_rlast &lt;= 1'b0; mem_rdata &lt;= 128'd0;</code> | Xóa `mem_rlast`, `mem_rdata`. |
| 145 | <code>        end else begin</code> | Khi hoạt động: |
| 146 | <code>            case (m_st)</code> | Rẽ nhánh theo `m_st`: |
| 147 | <code>                2'd0: begin</code> | Trạng thái 0 (Idle): |
| 148 | <code>                    mem_req_ready &lt;= 1'b1; mem_wready &lt;= 1'b0; mem_rvalid &lt;= 1'b0; mem_rlast &lt;= 1'b0;</code> | Sẵn sàng nhận lệnh mới. |
| 149 | <code>                    if (mem_req_valid &amp;&amp; mem_req_ready) begin</code> | Khi có handshake lệnh memory: |
| 150 | <code>                        mem_req_ready &lt;= 1'b0;</code> | Hạ `mem_req_ready`. |
| 151 | <code>                        m_blk         &lt;= mem_req_addr[15:6];</code> | Chốt `m_blk = mem_req_addr[15:6]`. |
| 152 | <code>                        m_beat        &lt;= 2'd0;</code> | Reset `m_beat = 0`. |
| 153 | <code>                        if (mem_req_we) begin</code> | Nếu lệnh ghi: |
| 154 | <code>                            mem_wready &lt;= 1'b1;</code> | Bật `mem_wready = 1`. |
| 155 | <code>                            m_st       &lt;= 2'd1;</code> | Sang trạng thái ghi (1). |
| 156 | <code>                        end else begin</code> | Nếu lệnh đọc: |
| 157 | <code>                            mem_rvalid &lt;= 1'b1;</code> | Bật `mem_rvalid = 1`. |
| 158 | <code>                            mem_rdata  &lt;= main_mem[{mem_req_addr[15:6], 2'd0}];</code> | Đặt sẵn dữ liệu beat 0. |
| 159 | <code>                            mem_rlast  &lt;= 1'b0;</code> | Đặt `mem_rlast = 0`. |
| 160 | <code>                            m_st       &lt;= 2'd2;</code> | Sang trạng thái đọc (2). |
| 161 | <code>                        end</code> | Kết thúc if/else ghi/đọc. |
| 162 | <code>                    end</code> | Kết thúc if handshake. |
| 163 | <code>                end</code> | Kết thúc trạng thái 0. |
| 164 | <code>                2'd1: begin</code> | Trạng thái 1 (Write): |
| 165 | <code>                    if (mem_wvalid &amp;&amp; mem_wready) begin</code> | Khi bắt tay beat ghi: |
| 166 | <code>                        for (j = 0; j &lt; 16; j = j + 1)</code> | Duyệt 16 byte: |
| 167 | <code>                            if (mem_wstrb[j])</code> | Nếu bit strobe `mem_wstrb[j]=1`: |
| 168 | <code>                                main_mem[{m_blk, m_beat}][j*8 +: 8] &lt;= mem_wdata[j*8 +: 8];</code> | Cập nhật đúng byte thứ `j` trong `main_mem`. |
| 169 | <code>                        if (mem_wlast &#124;&#124; m_beat == 2'd3) begin</code> | Nếu `mem_wlast` hoặc beat 3: |
| 170 | <code>                            mem_wready    &lt;= 1'b0;</code> | Hạ `mem_wready`. |
| 171 | <code>                            mem_req_ready &lt;= 1'b1;</code> | Bật lại `mem_req_ready`. |
| 172 | <code>                            m_st          &lt;= 2'd0;</code> | Về trạng thái 0. |
| 173 | <code>                        end else begin</code> | Ngược lại: |
| 174 | <code>                            m_beat &lt;= m_beat + 2'd1;</code> | Tăng `m_beat`. |
| 175 | <code>                        end</code> | Kết thúc if/else. |
| 176 | <code>                    end</code> | Kết thúc if handshake. |
| 177 | <code>                end</code> | Kết thúc trạng thái 1. |
| 178 | <code>                2'd2: begin</code> | Trạng thái 2 (Read): |
| 179 | <code>                    if (mem_rvalid &amp;&amp; mem_rready) begin</code> | Khi bắt tay beat đọc: |
| 180 | <code>                        if (m_beat == 2'd3) begin</code> | Nếu xong beat 3: |
| 181 | <code>                            mem_rvalid    &lt;= 1'b0;</code> | Hạ `mem_rvalid`. |
| 182 | <code>                            mem_rlast     &lt;= 1'b0;</code> | Hạ `mem_rlast`. |
| 183 | <code>                            mem_req_ready &lt;= 1'b1;</code> | Bật lại `mem_req_ready`. |
| 184 | <code>                            m_st          &lt;= 2'd0;</code> | Về trạng thái 0. |
| 185 | <code>                        end else begin</code> | Ngược lại: |
| 186 | <code>                            m_beat    &lt;= m_beat + 2'd1;</code> | Tăng `m_beat`. |
| 187 | <code>                            mem_rdata &lt;= main_mem[{m_blk, m_beat + 2'd1}];</code> | Xuất beat kế tiếp. |
| 188 | <code>                            mem_rlast &lt;= ((m_beat + 2'd1) == 2'd3);</code> | Bật `mem_rlast` khi beat kế là beat 3. |
| 189 | <code>                        end</code> | Kết thúc if/else. |
| 190 | <code>                    end</code> | Kết thúc if handshake. |
| 191 | <code>                end</code> | Kết thúc trạng thái 2. |
| 192 | <code>            endcase</code> | Kết thúc `case (m_st)`. |
| 193 | <code>        end</code> | Kết thúc `else`. |
| 194 | <code>    end</code> | Kết thúc `always` memory. |
| 196 | <code>    // -----------------------------------------------------------------------</code> | Đường kẻ phân tách mục. |
| 197 | <code>    // Behavioral Coherent Core Snooper Responder (Tracks 512b L1D per core)</code> | Mô hình hành vi các lõi snooper (mỗi lõi giữ tối đa 32 line 512-bit): |
| 198 | <code>    // -----------------------------------------------------------------------</code> | Đường kẻ phân tách mục. |
| 199 | <code>    reg [2:0]   c_st [0:NUM_CORES-1][0:31]; // addr[11:6] subset / slot lookup by tag</code> | Trạng thái MOESI từng slot (mã hóa riêng của TB: `0=I, 1=E, 2=M, 3=S, 4=O`). |
| 200 | <code>    reg [31:0]  c_tag[0:NUM_CORES-1][0:31]; // stores aligned block addr</code> | Địa chỉ block căn lề 64B của slot. |
| 201 | <code>    reg [511:0] c_dat[0:NUM_CORES-1][0:31]; // 0=I,1=E,2=M,3=S,4=O</code> | Dữ liệu đủ 512-bit (4 beat × 128-bit) của slot. |
| 202 | <code>    reg         sn_busy [0:NUM_CORES-1];</code> | Cờ báo lõi `sc` đang bận xử lý snoop. |
| 203 | <code>    reg [1:0]   sn_ph   [0:NUM_CORES-1];</code> | Pha snoop (`0`=xong sau CR, `1`=chờ sang CD, `2`=đang bắn CD). |
| 204 | <code>    reg [1:0]   sn_bt   [0:NUM_CORES-1];</code> | Bộ đếm beat `CD` (`0..3`). |
| 205 | <code>    reg [511:0] sn_buf  [0:NUM_CORES-1];</code> | Bộ đệm 512-bit dữ liệu cần gửi trên kênh `CD`. |
| 206 | <code>    reg [3:0]   last_acsnoop [0:NUM_CORES-1];</code> | Ghi lại mã `acsnoop` gần nhất mỗi lõi nhận (để `check` khẳng định đúng loại snoop!). |
| 207 | <code>    reg [31:0]  snoop_count;</code> | Tổng số lần snoop đã nhận. |
| 209 | <code>    // Backpressure test toggle on AC/R/B when enable_bp is set</code> | Ghi chú: bật/tắt backpressure trên AC/R/B khi `enable_bp = 1`. |
| 210 | <code>    reg enable_bp;</code> | Cờ bật/tắt mô phỏng backpressure (đảo `acready`/`rready`). |
| 211 | <code>    reg [3:0] cyc_cnt;</code> | Bộ đếm chu kỳ 4-bit dùng tạo nhịp toggle backpressure. |
| 212 | <code>    always @(posedge clk or negedge rst_n) begin</code> | Tăng `cyc_cnt` mỗi chu kỳ clock: |
| 213 | <code>        if (!rst_n) cyc_cnt &lt;= 4'd0;</code> | Reset `cyc_cnt = 0`. |
| 214 | <code>        else        cyc_cnt &lt;= cyc_cnt + 4'd1;</code> | Tăng `cyc_cnt + 1`. |
| 215 | <code>    end</code> | Kết thúc `always`. |
| 217 | <code>    function integer find_slot;</code> | Hàm `find_slot`: tìm địa chỉ `addr` trong 32 slot của lõi `core`: |
| 218 | <code>        input integer core;</code> | Input `core`. |
| 219 | <code>        input [31:0] addr;</code> | Input `addr`. |
| 220 | <code>        integer k;</code> | Biến lặp `k`. |
| 221 | <code>        begin</code> | Mở khối `begin`. |
| 222 | <code>            find_slot = -1;</code> | Mặc định trả `-1` (không có). |
| 223 | <code>            for (k = 0; k &lt; 32; k = k + 1)</code> | Duyệt 32 slot: |
| 224 | <code>                if (c_st[core][k] != 3'd0 &amp;&amp; c_tag[core][k] == addr)</code> | Nếu slot hợp lệ (`!= 0`) và trùng địa chỉ: |
| 225 | <code>                    find_slot = k;</code> | Trả chỉ số `k`. |
| 226 | <code>        end</code> | Kết thúc `begin/end`. |
| 227 | <code>    endfunction</code> | Kết thúc `find_slot`. |
| 229 | <code>    function integer alloc_slot;</code> | Hàm `alloc_slot`: trả slot đang có `addr`, hoặc slot trống (`0`) thấp nhất: |
| 230 | <code>        input integer core;</code> | Input `core`. |
| 231 | <code>        input [31:0] addr;</code> | Input `addr`. |
| 232 | <code>        integer k, ex;</code> | Biến lặp `k`, kết quả tìm `ex`. |
| 233 | <code>        begin</code> | Mở khối `begin`. |
| 234 | <code>            ex = find_slot(core, addr);</code> | Tìm xem đã tồn tại chưa. |
| 235 | <code>            if (ex != -1) begin</code> | Nếu có rồi: |
| 236 | <code>                alloc_slot = ex;</code> | Tái sử dụng slot `ex`. |
| 237 | <code>            end else begin</code> | Nếu chưa có: |
| 238 | <code>                alloc_slot = 0;</code> | Mặc định slot `0`. |
| 239 | <code>                for (k = 31; k &gt;= 0; k = k - 1)</code> | Quét ngược `31 -> 0`: |
| 240 | <code>                    if (c_st[core][k] == 3'd0) alloc_slot = k;</code> | Slot trống cuối cùng ghi đè sẽ là slot trống có chỉ số nhỏ nhất. |
| 241 | <code>            end</code> | Kết thúc `if/else`. |
| 242 | <code>        end</code> | Kết thúc `begin/end`. |
| 243 | <code>    endfunction</code> | Kết thúc `alloc_slot`. |
| 245 | <code>    integer sc, sl;</code> | Biến lặp `sc` (core), `sl` (slot). |
| 246 | <code>    always @(posedge clk or negedge rst_n) begin</code> | Khối `always` đáp ứng snoop AC/CR/CD cho mọi lõi: |
| 247 | <code>        if (!rst_n) begin</code> | Khi reset: |
| 248 | <code>            snoop_count &lt;= 32'd0;</code> | Xóa `snoop_count`. |
| 249 | <code>            for (sc = 0; sc &lt; NUM_CORES; sc = sc + 1) begin</code> | Duyệt `NUM_CORES` lõi: |
| 250 | <code>                sn_busy[sc] &lt;= 1'b0; sn_ph[sc] &lt;= 2'd0; sn_bt[sc] &lt;= 2'd0;</code> | Xóa `sn_busy`, `sn_ph`, `sn_bt`. |
| 251 | <code>                acready[sc] &lt;= 1'b1; crvalid[sc] &lt;= 1'b0; crresp[sc*5 +: 5] &lt;= 5'd0;</code> | Bật `acready=1`, xóa `crvalid`, `crresp`. |
| 252 | <code>                cdvalid[sc] &lt;= 1'b0; cddata[sc*128 +: 128] &lt;= 128'd0; cdlast[sc] &lt;= 1'b0;</code> | Xóa `cdvalid`, `cddata`, `cdlast`. |
| 253 | <code>                last_acsnoop[sc] &lt;= 4'd0;</code> | Xóa `last_acsnoop`. |
| 254 | <code>                for (sl = 0; sl &lt; 32; sl = sl + 1) begin</code> | Duyệt 32 slot: |
| 255 | <code>                    c_st[sc][sl] &lt;= 3'd0; c_tag[sc][sl] &lt;= 32'd0; c_dat[sc][sl] &lt;= 512'd0;</code> | Xóa `c_st`, `c_tag`, `c_dat` về 0. |
| 256 | <code>                end</code> | Kết thúc vòng slot. |
| 257 | <code>            end</code> | Kết thúc vòng core. |
| 258 | <code>        end else begin</code> | Khi hoạt động: |
| 259 | <code>            for (sc = 0; sc &lt; NUM_CORES; sc = sc + 1) begin</code> | Duyệt từng lõi `sc`: |
| 260 | <code>                if (!sn_busy[sc]) begin</code> | Nếu lõi `sc` đang rảnh snoop: |
| 261 | <code>                    acready[sc] &lt;= enable_bp ? (cyc_cnt[0] == 1'b0) : 1'b1;</code> | Nếu bật `enable_bp` thì `acready` chỉ lên 1 ở chu kỳ chẵn (giả lập stall kênh AC). |
| 262 | <code>                    if (acvalid[sc] &amp;&amp; acready[sc]) begin</code> | Khi có handshake AC (`acvalid && acready`): |
| 263 | <code>                        acready[sc]      &lt;= 1'b0;</code> | Hạ `acready = 0`. |
| 264 | <code>                        sn_busy[sc]      &lt;= 1'b1;</code> | Bật `sn_busy = 1`. |
| 265 | <code>                        snoop_count      &lt;= snoop_count + 32'd1;</code> | Tăng `snoop_count`. |
| 266 | <code>                        last_acsnoop[sc] &lt;= acsnoop;</code> | Lưu `last_acsnoop[sc]` để kiểm tra. |
| 267 | <code>                        sl = find_slot(sc, acaddr);</code> | Tìm slot chứa `acaddr`. |
| 268 | <code>                        crvalid[sc] &lt;= 1'b1;</code> | Bật `crvalid = 1`. |
| 269 | <code>                        if (sl == -1) begin</code> | Nếu không có dòng (`sl == -1`): |
| 270 | <code>                            crresp[sc*5 +: 5] &lt;= 5'b00000;</code> | Trả `crresp = 00000`. |
| 271 | <code>                            sn_ph[sc] &lt;= 2'd0;</code> | Không cần gửi `CD`. |
| 272 | <code>                        end else begin</code> | Nếu có dòng: |
| 273 | <code>                            sn_buf[sc] &lt;= c_dat[sc][sl];</code> | Sao chép line 512-bit vào `sn_buf`. |
| 274 | <code>                            case (acsnoop)</code> | Rẽ nhánh theo `acsnoop`: |
| 275 | <code>                                ACS_RS: begin</code> | Trường hợp `ACS_RS` (`ReadShared`): |
| 276 | <code>                                    if (c_st[sc][sl] == 3'd2) begin // M -&gt; O (keeps dirty, PassDirty=0, DT=1, IsShared=1, WasUnique=1)</code> | Nếu đang `M (2)`: hạ `M->O (4)`, `CRRESP = 5'b11001` (`WasUnique=1, IsShared=1, PassDirty=0, DT=1`), |
| 277 | <code>                                        c_st[sc][sl]      &lt;= 3'd4;</code> | chuyển state sang `O (4)`. |
| 278 | <code>                                        crresp[sc*5 +: 5] &lt;= 5'b11001;</code> | Gán `crresp = 5'b11001`. |
| 279 | <code>                                        sn_ph[sc]         &lt;= 2'd1;</code> | Đặt `sn_ph = 1` (sẽ gửi `CD`). |
| 280 | <code>                                    end else if (c_st[sc][sl] == 3'd4) begin // O -&gt; O</code> | Nếu đang `O (4)`: giữ `O->O`, |
| 281 | <code>                                        crresp[sc*5 +: 5] &lt;= 5'b01001;</code> | gán `crresp = 5'b01001`. |
| 282 | <code>                                        sn_ph[sc]         &lt;= 2'd1;</code> | Đặt `sn_ph = 1` (gửi `CD`). |
| 283 | <code>                                    end else if (c_st[sc][sl] == 3'd1) begin // E -&gt; S (clean, DT=0)</code> | Nếu đang `E (1)`: hạ `E->S (3)` không gửi `CD`, |
| 284 | <code>                                        c_st[sc][sl]      &lt;= 3'd3;</code> | chuyển state sang `S (3)`. |
| 285 | <code>                                        crresp[sc*5 +: 5] &lt;= 5'b11000;</code> | Gán `crresp = 5'b11000` (`WasUnique=1, IsShared=1, DT=0`). |
| 286 | <code>                                        sn_ph[sc]         &lt;= 2'd0;</code> | Đặt `sn_ph = 0`. |
| 287 | <code>                                    end else begin // S -&gt; S</code> | Nếu đang `S (3)`: |
| 288 | <code>                                        crresp[sc*5 +: 5] &lt;= 5'b01000;</code> | Gán `crresp = 5'b01000`. |
| 289 | <code>                                        sn_ph[sc]         &lt;= 2'd0;</code> | Đặt `sn_ph = 0`. |
| 290 | <code>                                    end</code> | Kết thúc if/else `ACS_RS`. |
| 291 | <code>                                end</code> | Kết thúc case `ACS_RS`. |
| 292 | <code>                                ACS_RU, ACS_CI: begin</code> | Trường hợp `ACS_RU` hoặc `ACS_CI`: |
| 293 | <code>                                    if (c_st[sc][sl] == 3'd2 &#124;&#124; c_st[sc][sl] == 3'd4) begin</code> | Nếu đang dirty (`M` hoặc `O`): |
| 294 | <code>                                        crresp[sc*5 +: 5] &lt;= (c_st[sc][sl] == 3'd2) ? 5'b10101 : 5'b00101;</code> | Trả `PassDirty=1, DT=1` (`10101` cho `M`, `00101` cho `O`). |
| 295 | <code>                                        sn_ph[sc]         &lt;= 2'd1;</code> | Đặt `sn_ph = 1` (gửi `CD`). |
| 296 | <code>                                    end else begin</code> | Nếu sạch (`E` hoặc `S`): |
| 297 | <code>                                        crresp[sc*5 +: 5] &lt;= (c_st[sc][sl] == 3'd1) ? 5'b10000 : 5'b00000;</code> | Không gửi `CD` (`10000` cho `E`, `00000` cho `S`). |
| 298 | <code>                                        sn_ph[sc]         &lt;= 2'd0;</code> | Đặt `sn_ph = 0`. |
| 299 | <code>                                    end</code> | Kết thúc if/else. |
| 300 | <code>                                    c_st[sc][sl] &lt;= 3'd0;</code> | Invalidate dòng về `I (0)`. |
| 301 | <code>                                end</code> | Kết thúc case `ACS_RU`/`ACS_CI`. |
| 302 | <code>                                ACS_MI: begin</code> | Trường hợp `ACS_MI` (`MakeInvalid`): |
| 303 | <code>                                    crresp[sc*5 +: 5] &lt;= 5'b00000;</code> | Trả `5'b00000` (lưu ý: TB không đặt bit `WasUnique`, vẫn hợp lệ với kịch bản kiểm tra). |
| 304 | <code>                                    sn_ph[sc]         &lt;= 2'd0;</code> | Không gửi `CD`. |
| 305 | <code>                                    c_st[sc][sl]      &lt;= 3'd0;</code> | Invalidate về `I (0)`. |
| 306 | <code>                                end</code> | Kết thúc case `ACS_MI`. |
| 307 | <code>                                default: begin</code> | Opcode lạ: |
| 308 | <code>                                    crresp[sc*5 +: 5] &lt;= 5'b00010;</code> | Trả bit Error `CRRESP[1] = 1`. |
| 309 | <code>                                    sn_ph[sc]         &lt;= 2'd0;</code> | Đặt `sn_ph = 0`. |
| 310 | <code>                                end</code> | Kết thúc `default`. |
| 311 | <code>                            endcase</code> | Kết thúc `case (acsnoop)`. |
| 312 | <code>                        end</code> | Kết thúc if hit. |
| 313 | <code>                    end</code> | Kết thúc if handshake AC. |
| 314 | <code>                end else begin</code> | Ngược lại (lõi `sc` đang bận xử lý snoop): |
| 315 | <code>                    if (crvalid[sc] &amp;&amp; crready[sc]) begin</code> | Khi CR bắt tay xong: |
| 316 | <code>                        crvalid[sc] &lt;= 1'b0;</code> | Hạ `crvalid = 0`. |
| 317 | <code>                        if (sn_ph[sc] == 2'd1) begin</code> | Nếu cần gửi `CD` (`sn_ph == 1`): |
| 318 | <code>                            cdvalid[sc]             &lt;= 1'b1;</code> | Bật `cdvalid = 1`. |
| 319 | <code>                            cddata[sc*128 +: 128]   &lt;= sn_buf[sc][127:0];</code> | Xuất beat 0 (`[127:0]`). |
| 320 | <code>                            cdlast[sc]              &lt;= 1'b0;</code> | Đặt `cdlast = 0`. |
| 321 | <code>                            sn_bt[sc]               &lt;= 2'd0;</code> | Đặt `sn_bt = 0`. |
| 322 | <code>                            sn_ph[sc]               &lt;= 2'd2;</code> | Sang pha 2 (đang bắn `CD`). |
| 323 | <code>                        end else begin</code> | Nếu không cần gửi `CD`: |
| 324 | <code>                            sn_busy[sc] &lt;= 1'b0;</code> | Giải phóng `sn_busy = 0`. |
| 325 | <code>                            acready[sc] &lt;= 1'b1;</code> | Bật lại `acready = 1`. |
| 326 | <code>                        end</code> | Kết thúc if/else. |
| 327 | <code>                    end else if (sn_ph[sc] == 2'd2 &amp;&amp; cdvalid[sc] &amp;&amp; cdready[sc]) begin</code> | Trong pha 2, khi bắt tay từng beat `CD`: |
| 328 | <code>                        if (sn_bt[sc] == 2'd3) begin</code> | Nếu xong beat 3: |
| 329 | <code>                            cdvalid[sc] &lt;= 1'b0;</code> | Hạ `cdvalid = 0`. |
| 330 | <code>                            cdlast[sc]  &lt;= 1'b0;</code> | Hạ `cdlast = 0`. |
| 331 | <code>                            sn_ph[sc]   &lt;= 2'd0;</code> | Đưa `sn_ph = 0`. |
| 332 | <code>                            sn_busy[sc] &lt;= 1'b0;</code> | Giải phóng `sn_busy = 0`. |
| 333 | <code>                            acready[sc] &lt;= 1'b1;</code> | Bật lại `acready = 1`. |
| 334 | <code>                        end else begin</code> | Nếu chưa hết 4 beat: |
| 335 | <code>                            sn_bt[sc]             &lt;= sn_bt[sc] + 2'd1;</code> | Tăng `sn_bt`. |
| 336 | <code>                            cddata[sc*128 +: 128] &lt;= sn_buf[sc][(sn_bt[sc] + 2'd1)*128 +: 128];</code> | Xuất beat tiếp theo từ `sn_buf`. |
| 337 | <code>                            cdlast[sc]            &lt;= ((sn_bt[sc] + 2'd1) == 2'd3);</code> | Bật `cdlast` ở beat 3. |
| 338 | <code>                        end</code> | Kết thúc if/else. |
| 339 | <code>                    end</code> | Kết thúc pha 2. |
| 340 | <code>                end</code> | Kết thúc nhánh busy. |
| 341 | <code>            end</code> | Kết thúc vòng `for (sc)`. |
| 342 | <code>        end</code> | Kết thúc `else`. |
| 343 | <code>    end</code> | Kết thúc `always` snooper. |
| 345 | <code>    // -----------------------------------------------------------------------</code> | Đường kẻ phân tách mục. |
| 346 | <code>    // Helper Tasks for issuing ACE transactions</code> | Các task tiện ích để TB phát giao dịch ACE: |
| 347 | <code>    // -----------------------------------------------------------------------</code> | Đường kẻ phân tách mục. |
| 348 | <code>    integer checks, errs;</code> | Bộ đếm tổng số kiểm tra (`checks`) và lỗi (`errs`). |
| 349 | <code>    task check;</code> | Task `check`: tăng `checks`, in `[FAIL]` và tăng `errs` nếu điều kiện sai: |
| 350 | <code>        input cond;</code> | Input điều kiện `cond`. |
| 351 | <code>        input [8*64-1:0] msg;</code> | Input chuỗi mô tả tối đa 64 ký tự. |
| 352 | <code>        begin</code> | Mở khối `begin`. |
| 353 | <code>            checks = checks + 1;</code> | Tăng `checks`. |
| 354 | <code>            if (!cond) begin</code> | Nếu điều kiện sai: |
| 355 | <code>                errs = errs + 1;</code> | Tăng `errs`. |
| 356 | <code>                $display("[FAIL @ %0t] %0s", $time, msg);</code> | In thời gian và tên bài kiểm tra lỗi. |
| 357 | <code>            end</code> | Kết thúc if. |
| 358 | <code>        end</code> | Kết thúc `begin/end`. |
| 359 | <code>    endtask</code> | Kết thúc task `check`. |
| 361 | <code>    task do_ar;</code> | Task `do_ar`: phát 1 giao dịch `AR` đủ 4 pha (`AR -> R -> RACK`) và cập nhật mô hình cache TB: |
| 362 | <code>        input integer core;</code> | Lõi phát. |
| 363 | <code>        input [31:0]  addr;</code> | Địa chỉ. |
| 364 | <code>        input [3:0]   op;</code> | Opcode `ARSNOOP`. |
| 365 | <code>        input [1:0]   dom;</code> | Miền `AxDOMAIN`. |
| 366 | <code>        input [7:0]   len;</code> | Độ dài `AxLEN`. |
| 367 | <code>        output [511:0] out_line;</code> | Output line 512-bit nhận về. |
| 368 | <code>        output [3:0]   out_resp;</code> | Output `RRESP` 4-bit nhận về. |
| 369 | <code>        integer bt, slot;</code> | Biến lặp beat và chỉ số slot. |
| 370 | <code>        reg ar_done;</code> | Cờ báo xong kênh R. |
| 371 | <code>        begin</code> | Mở khối `begin`. |
| 372 | <code>            @(negedge clk);</code> | Lái tín hiệu AR ở cạnh xuống `clk` (tránh race setup/hold mô phỏng). |
| 373 | <code>            arvalid[core]              = 1'b1;</code> | Bật `arvalid`. |
| 374 | <code>            arid[core*ID_W +: ID_W]    = {ID_W{1'b0}};</code> | Đặt `arid = 0`. |
| 375 | <code>            araddr[core*32 +: 32]      = addr;</code> | Đặt `araddr`. |
| 376 | <code>            arlen[core*8 +: 8]         = len;</code> | Đặt `arlen`. |
| 377 | <code>            arsize[core*3 +: 3]        = 3'd4;</code> | Đặt `arsize = 4` (16 byte/beat). |
| 378 | <code>            arburst[core*2 +: 2]       = 2'b01;</code> | Đặt `arburst = 2'b01` (`INCR`). |
| 379 | <code>            arlock[core]               = 1'b0;</code> | Đặt `arlock = 0`. |
| 380 | <code>            arcache[core*4 +: 4]       = 4'b1111;</code> | Đặt `arcache = 4'b1111`. |
| 381 | <code>            arprot[core*3 +: 3]        = 3'b000;</code> | Đặt `arprot = 0`. |
| 382 | <code>            arsnoop[core*4 +: 4]       = op;</code> | Đặt `arsnoop = op`. |
| 383 | <code>            ardomain[core*2 +: 2]      = dom;</code> | Đặt `ardomain = dom`. |
| 384 | <code>            #1;</code> | Chờ `1 ns` cho logic tổ hợp `arready` ổn định. |
| 385 | <code>            while (!arready[core]) begin</code> | Vòng chờ cho tới khi `arready == 1`: |
| 386 | <code>                @(negedge clk);</code> | Đợi cạnh xuống kế tiếp. |
| 387 | <code>                #1;</code> | Chờ `1 ns`. |
| 388 | <code>            end</code> | Kết thúc `while`. |
| 389 | <code>            @(posedge clk);</code> | Đợi cạnh lên `clk` để DUT chốt AR. |
| 390 | <code>            #1;</code> | Trễ `1 ns`. |
| 391 | <code>            arvalid[core] = 1'b0;</code> | Hạ `arvalid = 0`. |
| 393 | <code>            bt = 0; out_line = 512'd0; out_resp = 4'd0; ar_done = 1'b0;</code> | Khởi tạo nhận kênh R. |
| 394 | <code>            while (!ar_done) begin</code> | Lặp tới khi nhận beat có `rlast=1`: |
| 395 | <code>                @(negedge clk);</code> | Cạnh xuống `clk`. |
| 396 | <code>                rready[core] = enable_bp ? (bt[0] == 1'b0 &#124;&#124; !rready[core]) : 1'b1;</code> | Nếu bật `enable_bp` thì chèn stall trên `rready` để test backpressure kênh R. |
| 397 | <code>                #1;</code> | Trễ `1 ns`. |
| 398 | <code>                if (rvalid[core] &amp;&amp; rready[core]) begin</code> | Nếu bắt tay beat đọc: |
| 399 | <code>                    if (bt &lt; 4) out_line[bt*128 +: 128] = rdata[core*128 +: 128];</code> | Lưu beat vào đúng lát 128-bit của `out_line`. |
| 400 | <code>                    out_resp = rresp[core*4 +: 4];</code> | Chốt `out_resp`. |
| 401 | <code>                    bt = bt + 1;</code> | Tăng `bt`. |
| 402 | <code>                    if (rlast[core]) ar_done = 1'b1;</code> | Nếu `rlast=1` đặt `ar_done = 1`. |
| 403 | <code>                end</code> | Kết thúc if. |
| 404 | <code>                @(posedge clk);</code> | Đợi cạnh lên `clk`. |
| 405 | <code>            end</code> | Kết thúc `while`. |
| 406 | <code>            #1;</code> | Trễ `1 ns`. |
| 407 | <code>            rready[core] = 1'b0;</code> | Hạ `rready = 0`. |
| 408 | <code>            if (enable_bp) @(posedge clk);</code> | Nếu bật backpressure thì cố tình trễ thêm 1 chu kỳ trước khi trả `rack`. |
| 409 | <code>            @(negedge clk);</code> | Cạnh xuống `clk`. |
| 410 | <code>            rack[core] = 1'b1;</code> | Bật `rack = 1`. |
| 411 | <code>            @(posedge clk);</code> | Cạnh lên `clk`. |
| 412 | <code>            #1;</code> | Trễ `1 ns`. |
| 413 | <code>            rack[core] = 1'b0;</code> | Hạ `rack = 0`. |
| 415 | <code>            if (out_resp[1:0] == 2'b00 &amp;&amp; op != ARS_CU) begin</code> | Nếu `OKAY` và không phải `CleanUnique`: |
| 416 | <code>                slot = alloc_slot(core, addr);</code> | Cấp phát slot cache TB. |
| 417 | <code>                c_tag[core][slot] = addr;</code> | Lưu tag địa chỉ. |
| 418 | <code>                c_dat[core][slot] = out_line;</code> | Lưu dữ liệu 512-bit. |
| 419 | <code>                c_st[core][slot]  = out_resp[3] ? 3'd3 : (out_resp[2] ? 3'd2 : 3'd1);</code> | Cập nhật state: `IsShared=1 -> S(3)`, `PassDirty=1 -> M(2)`, còn lại `E(1)`. |
| 420 | <code>            end else if (out_resp[1:0] == 2'b00 &amp;&amp; op == ARS_CU) begin</code> | Nếu `OKAY` và là `CleanUnique`: |
| 421 | <code>                slot = alloc_slot(core, addr);</code> | Lấy lại slot cũ. |
| 422 | <code>                c_tag[core][slot] = addr;</code> | Cập nhật tag. |
| 423 | <code>                if (out_resp[2]) c_dat[core][slot] = out_line;</code> | Chỉ ghi đè data nếu có `PassDirty=1`. |
| 424 | <code>                c_st[core][slot]  = 3'd2;</code> | Chuyển sang `M(2)`. |
| 425 | <code>            end</code> | Kết thúc if/else. |
| 426 | <code>        end</code> | Kết thúc `begin/end`. |
| 427 | <code>    endtask</code> | Kết thúc task `do_ar`. |
| 429 | <code>    task do_aw;</code> | Task `do_aw`: phát 1 giao dịch `AW` (`Evict` bỏ kênh W; `WriteBack` bắn 4 beat W) -> `B` -> `WACK`: |
| 430 | <code>        input integer core;</code> | Lõi phát. |
| 431 | <code>        input [31:0]  addr;</code> | Địa chỉ. |
| 432 | <code>        input [2:0]   op;</code> | Opcode `AWSNOOP`. |
| 433 | <code>        input [511:0] line_in;</code> | Line 512-bit cần ghi. |
| 434 | <code>        input [15:0]  strb_in;</code> | Byte-strobe 16-bit. |
| 435 | <code>        output [1:0]  out_bresp;</code> | Output `BRESP` 2-bit. |
| 436 | <code>        integer bt;</code> | Biến đếm beat `bt`. |
| 437 | <code>        begin</code> | Mở khối `begin`. |
| 438 | <code>            @(negedge clk);</code> | Cạnh xuống `clk` lái kênh AW: |
| 439 | <code>            awvalid[core]            = 1'b1;</code> | Bật `awvalid = 1`. |
| 440 | <code>            awid[core*ID_W +: ID_W]  = {ID_W{1'b0}};</code> | `awid = 0`. |
| 441 | <code>            awaddr[core*32 +: 32]    = addr;</code> | `awaddr = addr`. |
| 442 | <code>            awlen[core*8 +: 8]       = 8'd3;</code> | `awlen = 3` (4 beat). |
| 443 | <code>            awsize[core*3 +: 3]      = 3'd4;</code> | `awsize = 4` (16B/beat). |
| 444 | <code>            awburst[core*2 +: 2]     = 2'b01;</code> | `awburst = 2'b01` (`INCR`). |
| 445 | <code>            awlock[core]             = 1'b0;</code> | `awlock = 0`. |
| 446 | <code>            awcache[core*4 +: 4]     = 4'b1111;</code> | `awcache = 4'b1111`. |
| 447 | <code>            awprot[core*3 +: 3]      = 3'b000;</code> | `awprot = 0`. |
| 448 | <code>            awsnoop[core*3 +: 3]     = op;</code> | `awsnoop = op`. |
| 449 | <code>            awdomain[core*2 +: 2]    = DOM_OSH;</code> | `awdomain = DOM_OSH`. |
| 450 | <code>            #1;</code> | Trễ `1 ns`. |
| 451 | <code>            while (!awready[core]) begin</code> | Chờ `awready == 1`: |
| 452 | <code>                @(negedge clk);</code> | Cạnh xuống `clk`. |
| 453 | <code>                #1;</code> | Trễ `1 ns`. |
| 454 | <code>            end</code> | Kết thúc `while`. |
| 455 | <code>            @(posedge clk);</code> | Cạnh lên `clk` chốt AW. |
| 456 | <code>            #1;</code> | Trễ `1 ns`. |
| 457 | <code>            awvalid[core] = 1'b0;</code> | Hạ `awvalid = 0`. |
| 459 | <code>            if (op != AWS_EV) begin</code> | Nếu không phải `Evict` (tức `WriteBack` thì gửi 4 beat W): |
| 460 | <code>                bt = 0;</code> | Đặt `bt = 0`. |
| 461 | <code>                while (bt &lt; 4) begin</code> | Lặp 4 beat `0..3`: |
| 462 | <code>                    @(negedge clk);</code> | Cạnh xuống `clk`. |
| 463 | <code>                    wvalid[core]            = 1'b1;</code> | Bật `wvalid = 1`. |
| 464 | <code>                    wdata[core*128 +: 128]  = line_in[bt*128 +: 128];</code> | Đưa lát 128-bit thứ `bt` của `line_in`. |
| 465 | <code>                    wstrb[core*16 +: 16]    = strb_in;</code> | Đưa `wstrb = strb_in`. |
| 466 | <code>                    wlast[core]             = (bt == 3);</code> | Bật `wlast = 1` ở beat 3. |
| 467 | <code>                    #1;</code> | Trễ `1 ns`. |
| 468 | <code>                    if (wready[core]) bt = bt + 1;</code> | Tăng `bt` nếu `wready == 1`. |
| 469 | <code>                    @(posedge clk);</code> | Cạnh lên `clk`. |
| 470 | <code>                end</code> | Kết thúc `while`. |
| 471 | <code>                #1;</code> | Trễ `1 ns`. |
| 472 | <code>                wvalid[core] = 1'b0; wlast[core] = 1'b0;</code> | Hạ `wvalid = 0`, `wlast = 0`. |
| 473 | <code>            end</code> | Kết thúc nhánh kênh W. |
| 475 | <code>            @(negedge clk);</code> | Cạnh xuống `clk` nhận kênh B: |
| 476 | <code>            bready[core] = 1'b1;</code> | Bật `bready = 1`. |
| 477 | <code>            #1;</code> | Trễ `1 ns`. |
| 478 | <code>            while (!bvalid[core]) begin</code> | Chờ `bvalid == 1`: |
| 479 | <code>                @(negedge clk);</code> | Cạnh xuống `clk`. |
| 480 | <code>                #1;</code> | Trễ `1 ns`. |
| 481 | <code>            end</code> | Kết thúc `while`. |
| 482 | <code>            out_bresp = bresp[core*2 +: 2];</code> | Chốt `out_bresp`. |
| 483 | <code>            @(posedge clk);</code> | Cạnh lên `clk`. |
| 484 | <code>            #1;</code> | Trễ `1 ns`. |
| 485 | <code>            bready[core] = 1'b0;</code> | Hạ `bready = 0`. |
| 486 | <code>            @(negedge clk);</code> | Cạnh xuống `clk`. |
| 487 | <code>            wack[core]   = 1'b1;</code> | Bật `wack = 1`. |
| 488 | <code>            @(posedge clk);</code> | Cạnh lên `clk`. |
| 489 | <code>            #1;</code> | Trễ `1 ns`. |
| 490 | <code>            wack[core]   = 1'b0;</code> | Hạ `wack = 0`. |
| 491 | <code>        end</code> | Kết thúc `begin/end`. |
| 492 | <code>    endtask</code> | Kết thúc task `do_aw`. |
| 494 | <code>    // -----------------------------------------------------------------------</code> | Đường kẻ phân tách mục. |
| 495 | <code>    // Main Verification Sequence</code> | Kịch bản kiểm thử chính (7 bài test): |
| 496 | <code>    // -----------------------------------------------------------------------</code> | Đường kẻ phân tách mục. |
| 497 | <code>    reg [95:0] prev_hi;</code> | Lưu 12 byte cao cũ để kiểm chứng partial `WSTRB`. |
| 498 | <code>    reg [511:0] ln, exp_ln;</code> | Biến tạm line nhận về và line kỳ vọng. |
| 499 | <code>    reg [3:0]   rr;</code> | Biến tạm `RRESP` 4-bit. |
| 500 | <code>    reg [1:0]   br;</code> | Biến tạm `BRESP` 2-bit. |
| 501 | <code>    integer s_idx, prev_snoops;</code> | Biến lưu chỉ số slot và số snoop trước đó. |
| 503 | <code>    initial begin</code> | Watchdog chống treo mô phỏng quá `50 us`: |
| 504 | <code>        #50000;</code> | Đợi `50,000 ns`. |
| 505 | <code>        $display("[TIMEOUT @ %0t] Simulation exceeded 50us watchdog!", $time);</code> | In báo cáo timeout. |
| 506 | <code>        $finish;</code> | Dừng mô phỏng. |
| 507 | <code>    end</code> | Kết thúc watchdog. |
| 509 | <code>    initial begin</code> | Khối `initial` chạy 7 bài test: |
| 510 | <code>        checks = 0; errs = 0; enable_bp = 1'b0;</code> | Khởi tạo `checks=0`, `errs=0`, `enable_bp=0`. |
| 511 | <code>        arvalid = 0; arid = 0; araddr = 0; arlen = 0; arsize = 0; arburst = 0; arlock = 0; arcache = 0; arprot = 0; arsnoop = 0; ardomain = 0;</code> | Khởi tạo các tín hiệu kênh AR về 0. |
| 512 | <code>        rready = 0; rack = 0;</code> | Khởi tạo `rready=0`, `rack=0`. |
| 513 | <code>        awvalid = 0; awid = 0; awaddr = 0; awlen = 0; awsize = 0; awburst = 0; awlock = 0; awcache = 0; awprot = 0; awsnoop = 0; awdomain = 0;</code> | Khởi tạo các tín hiệu kênh AW về 0. |
| 514 | <code>        wvalid = 0; wdata = 0; wstrb = 0; wlast = 0; bready = 0; wack = 0;</code> | Khởi tạo các tín hiệu kênh W/B về 0. |
| 516 | <code>        for (i = 0; i &lt; 4096; i = i + 1)</code> | Nạp dữ liệu mẫu cho 4096 beat bộ nhớ giả lập: |
| 517 | <code>            main_mem[i] = {96'hACE0_64B0_BEEF_0000_0000_0000, i[31:0]};</code> | Gắn mẫu `{96'hACE0_64B0_BEEF_0000_0000_0000, i[31:0]}` (ví dụ tại `0x0040`, beat 0 có `i=4`, beat 3 có `i=7`). |
| 519 | <code>        rst_n = 1'b0;</code> | Kéo reset `rst_n = 0`. |
| 520 | <code>        repeat (4) @(posedge clk);</code> | Giữ 4 chu kỳ clock. |
| 521 | <code>        rst_n = 1'b1;</code> | Thả reset `rst_n = 1`. |
| 522 | <code>        repeat (2) @(posedge clk);</code> | Đợi 2 chu kỳ ổn định. |
| 524 | <code>        // 1. Cold ReadShared (0x0040 -&gt; set 1, tag 0): UniqueClean (E) + IsShared=0 + PassDirty=0</code> | Bài 1: C0 đọc lạnh `0x0040` (set 1, tag 0) -> phải vào `E`, `IsShared=0, PassDirty=0`: |
| 525 | <code>        do_ar(0, 32'h0000_0040, ARS_RS, DOM_OSH, 8'd3, ln, rr);</code> | Phát `ReadShared` từ C0. |
| 526 | <code>        check(rr == 4'b0000 &amp;&amp; !protocol_fault, "1: Cold ReadShared IsShared=0 OKAY");</code> | Check `rr == 0000` và chưa có `protocol_fault`. |
| 527 | <code>        check(ln[31:0] == 32'd4 &amp;&amp; ln[415:384] == 32'd7, "1: Cold 4-beat 512b line matches");</code> | Check word 0 beat 0 = `4` và word 0 beat 3 = `7` (trùng chỉ số `i` trong `main_mem`). |
| 528 | <code>        check(c_st[0][find_slot(0, 32'h0040)] == 3'd1, "1: C0 enters E");</code> | Check C0 đang ở trạng thái `E (1)`. |
| 530 | <code>        // 2. E-&gt;S Snoop requirement: C1 ReadShared on 0x0040 forces snoop to C0 (IsShared=1)</code> | Bài 2: C1 đọc `0x0040` -> ép snoop `E->S` tới C0, trả `IsShared=1`: |
| 531 | <code>        prev_snoops = snoop_count;</code> | Chụp số snoop cũ. |
| 532 | <code>        do_ar(1, 32'h0000_0040, ARS_RS, DOM_OSH, 8'd3, ln, rr);</code> | C1 phát `ReadShared`. |
| 533 | <code>        check(snoop_count == prev_snoops + 1, "2: E-&gt;S snooped C0");</code> | Check snoop tăng đúng `+1`. |
| 534 | <code>        check(last_acsnoop[0] == ACS_RS, "2: C0 got ACSNOOP_READ_SHARED");</code> | Check C0 nhận đúng `ACSNOOP_READ_SHARED`. |
| 535 | <code>        check(rr == 4'b1000, "2: C1 gets IsShared=1 PassDirty=0");</code> | Check C1 nhận `rr == 4'b1000` (`IsShared=1, PassDirty=0`). |
| 536 | <code>        check(c_st[0][find_slot(0, 32'h0040)] == 3'd3, "2: C0 downgraded E-&gt;S");</code> | Check C0 đã hạ từ `E` xuống `S (3)`. |
| 538 | <code>        // 3. C2 CleanUnique on shared 0x0040 -&gt; MakeInvalid peers, then silent M write + ReadShared C3 (M-&gt;O)</code> | Bài 3: C2 đọc rồi `CleanUnique` -> `MakeInvalid` C0/C1, ghi bẩn `M`, C3 đọc -> `M->O` C2C: |
| 539 | <code>        do_ar(2, 32'h0000_0040, ARS_RS, DOM_OSH, 8'd3, ln, rr);</code> | C2 phát `ReadShared` vào `0x0040`. |
| 540 | <code>        check(rr == 4'b1000, "3a: C2 reads Shared");</code> | Check C2 nhận `IsShared=1`. |
| 541 | <code>        prev_snoops = snoop_count;</code> | Chụp số snoop cũ. |
| 542 | <code>        do_ar(2, 32'h0000_0040, ARS_CU, DOM_OSH, 8'd3, ln, rr);</code> | C2 phát `CleanUnique`. |
| 543 | <code>        check(rr == 4'b0000 &amp;&amp; (snoop_count == prev_snoops + 2), "3b: CleanUnique invalidated 2 peers via MakeInvalid");</code> | Check `rr == 0000` và đã gửi đúng 2 snoop invalidate. |
| 544 | <code>        check(last_acsnoop[0] == ACS_MI &amp;&amp; last_acsnoop[1] == ACS_MI, "3b: AC MakeInvalid used");</code> | Check C0 và C1 đều nhận `ACSNOOP_MAKE_INVALID`. |
| 545 | <code>        // C2 writes locally in M (dirty = 0xCAFE_BEEF_...)</code> | Ghi chú: C2 ghi cục bộ ở trạng thái `M` (dữ liệu bẩn). |
| 546 | <code>        s_idx = find_slot(2, 32'h0040);</code> | Tìm slot của C2 chứa `0x0040`. |
| 547 | <code>        c_st[2][s_idx] = 3'd2;</code> | Giả lập C2 ghi cục bộ lên `M (2)`. |
| 548 | <code>        exp_ln = {128'h4444_3333_2222_1111_AAAA_BBBB_CCCC_DDDD, 384'hDEAD_BEEF_0000_0001};</code> | Gán dữ liệu bẩn mới `exp_ln`. |
| 549 | <code>        c_dat[2][s_idx] = exp_ln;</code> | Cập nhật mảng cache TB của C2. |
| 550 | <code>        // C3 ReadShared -&gt; C2 stays O (dirty retained, IsShared=1, 0 mem write)</code> | Ghi chú: C3 `ReadShared` -> C2 giữ `O` (giữ dirty, `IsShared=1`, 0 ghi memory). |
| 551 | <code>        do_ar(3, 32'h0000_0040, ARS_RS, DOM_OSH, 8'd3, ln, rr);</code> | C3 phát `ReadShared` vào `0x0040`. |
| 552 | <code>        check(rr == 4'b1000 &amp;&amp; ln == exp_ln, "3c: C3 receives dirty C2C line with IsShared=1 PassDirty=0");</code> | Check C3 nhận đúng `exp_ln` qua C2C với `IsShared=1, PassDirty=0`. |
| 553 | <code>        check(c_st[2][find_slot(2, 32'h0040)] == 3'd4, "3c: C2 stays Owner O (keeps dirty responsibility)");</code> | Check C2 hạ về `O (4)` (giữ trách nhiệm dirty). |
| 555 | <code>        // 4. Backpressure + C0 ReadUnique from M/O/S: transfers ownership &amp; PassDirty=1, IsShared=0</code> | Bài 4: Bật backpressure, C0 phát `ReadUnique` từ `O/S` -> `IsShared=0, PassDirty=1`: |
| 556 | <code>        enable_bp = 1'b1;</code> | Bật `enable_bp = 1`. |
| 557 | <code>        do_ar(0, 32'h0000_0040, ARS_RU, DOM_OSH, 8'd3, ln, rr);</code> | C0 phát `ReadUnique`. |
| 558 | <code>        check(rr == 4'b0100 &amp;&amp; ln == exp_ln, "4: ReadUnique sets IsShared=0 PassDirty=1 and forwards dirty line");</code> | Check `rr == 4'b0100` (`PassDirty=1`) và nhận đúng `exp_ln`. |
| 559 | <code>        check(last_acsnoop[2] == ACS_RU &amp;&amp; last_acsnoop[3] == ACS_MI, "4: AC ReadUnique to O + MakeInvalid to S");</code> | Check C2 nhận `ACS_RU`, C3 nhận `ACS_MI`. |
| 560 | <code>        check(find_slot(2, 32'h0040) == -1 &amp;&amp; find_slot(3, 32'h0040) == -1, "4: Other copies invalidated");</code> | Check C2 và C3 đều đã bị invalidate (`-1`). |
| 561 | <code>        enable_bp = 1'b0;</code> | Tắt `enable_bp = 0`. |
| 563 | <code>        // 5. Partial WSTRB WriteBack -&gt; verify only masked bytes update backing memory, and Explicit Evict</code> | Bài 5: Partial `WSTRB=16'h000F` WriteBack + Explicit `Evict`: |
| 564 | <code>        s_idx = find_slot(0, 32'h0040);</code> | Lấy slot của C0. |
| 565 | <code>        prev_hi = main_mem[{10'd1, 2'd0}][127:32];</code> | Chụp 12 byte cao cũ (`[127:32]`) của line `0x0040` (block `1`). |
| 566 | <code>        do_aw(0, 32'h0000_0040, AWS_WB, {512{1'b0}}, 16'h000F, br);</code> | C0 WriteBack toàn số 0 nhưng `wstrb = 16'h000F` (chỉ cho ghi 4 byte thấp!). |
| 567 | <code>        c_st[0][s_idx] = 3'd0;</code> | Đánh dấu slot C0 về `I`. |
| 568 | <code>        check(br == 2'b00 &amp;&amp; main_mem[{10'd1, 2'd0}][31:0] == 32'h0, "5a: WriteBack respected WSTRB low 4B");</code> | Check `bresp == OKAY` và 4 byte thấp `[31:0]` đổi thành `0`. |
| 569 | <code>        check(main_mem[{10'd1, 2'd0}][127:32] == prev_hi, "5a: WSTRB partial preserved upper 12B");</code> | Check 12 byte cao `[127:32]` vẫn giữ nguyên `prev_hi`! |
| 570 | <code>        do_ar(1, 32'h0000_0080, ARS_RS, DOM_OSH, 8'd3, ln, rr);</code> | C1 đọc `0x0080`. |
| 571 | <code>        do_aw(1, 32'h0000_0080, AWS_EV, 512'd0, 16'hFFFF, br);</code> | C1 gửi `AWSNOOP_EVICT` tường minh cho `0x0080`. |
| 572 | <code>        c_st[1][find_slot(1, 32'h0080)] = 3'd0;</code> | Đánh dấu slot C1 về `I`. |
| 573 | <code>        check(br == 2'b00, "5b: Explicit Evict succeeds");</code> | Check `bresp == OKAY`. |
| 575 | <code>        // 6. 4-Way Sparse Directory &amp; Blocking Back-Invalidation (5 addresses in Set 2)</code> | Bài 6: Xung đột 4-way Set 2 (5 địa chỉ cách nhau `SET2_STRIDE`): |
| 576 | <code>        for (i = 0; i &lt; 4; i = i + 1) begin</code> | Nạp 4 địa chỉ đầu vào 4 way của Set 2: |
| 577 | <code>            do_ar(i % NUM_CORES, 32'h0000_0080 + (i * SET2_STRIDE), ARS_RS, DOM_OSH, 8'd3, ln, rr);</code> | Mỗi địa chỉ nạp bởi `i % NUM_CORES`. |
| 578 | <code>            if (i == 0) begin</code> | Với địa chỉ đầu tiên (`0x0080`): |
| 579 | <code>                s_idx = find_slot(0, 32'h0080);</code> | Tìm slot của C0. |
| 580 | <code>                c_st[0][s_idx]  = 3'd2;</code> | Giả lập C0 sửa thành dirty `M`. |
| 581 | <code>                c_dat[0][s_idx] = {16{32'hCAFE_BABE}};</code> | Điền mẫu `0xCAFE_BABE` khắp cả 16 word (512 bit). |
| 582 | <code>            end</code> | Kết thúc `if (i == 0)`. |
| 583 | <code>        end</code> | Kết thúc vòng nạp 4 way. |
| 584 | <code>        // 5th address to Set 2 forces 4-way Tree-PLRU eviction + blocking back-invalidation of 0x0080 (dirty -&gt; writes mem)</code> | Ghi chú: địa chỉ thứ 5 vào Set 2 ép PLRU thay thế và recall dòng bẩn `0x0080`. |
| 585 | <code>        do_ar(0, 32'h0000_0080 + (4 * SET2_STRIDE), ARS_RS, DOM_OSH, 8'd3, ln, rr);</code> | Nạp địa chỉ thứ 5 cùng Set 2 -> ép PLRU thay thế way 0 (`0x0080`) và blocking back-invalidate: |
| 586 | <code>        check(find_slot(0, 32'h0080) == -1, "6: Victim 0x0080 back-invalidated on 5th set-2 miss");</code> | Check `0x0080` đã bị xóa khỏi C0. |
| 587 | <code>        // Reading 0x0080 again must recover 0xCAFE_BABE from backing memory!</code> | Ghi chú: đọc lại `0x0080` phải lấy đúng `0xCAFE_BABE` từ backing memory. |
| 588 | <code>        do_ar(1, 32'h0000_0080, ARS_RS, DOM_OSH, 8'd3, ln, rr);</code> | C1 đọc lại `0x0080` từ bộ nhớ chính: |
| 589 | <code>        check(ln == {16{32'hCAFE_BABE}}, "6: Dirty victim data preserved via blocking back-invalidation writeback");</code> | Check dữ liệu `0xCAFE_BABE` vẫn được bảo toàn nguyên vẹn (chứng minh back-invalidation đã ghi memory trước khi tái sử dụng way!). |
| 591 | <code>        // 7. Sticky Protocol Fault Test (MakeUnique or Inner Shareable raises fault, returns SLVERR, mutates ZERO state)</code> | Bài 7: Kiểm tra lỗi giao thức sticky `protocol_fault_o`: |
| 592 | <code>        check(!protocol_fault, "7a: protocol_fault still 0 before invalid request");</code> | Check `protocol_fault == 0` trước khi gửi lệnh lỗi. |
| 593 | <code>        do_ar(2, 32'h0000_0080, ARS_MU, DOM_OSH, 8'd3, ln, rr);</code> | C2 gửi lệnh không hỗ trợ `MakeUnique` (`ARS_MU = 4'b1100`). |
| 594 | <code>        check(protocol_fault &amp;&amp; rr == 4'b0010, "7b: MakeUnique raises sticky protocol_fault + SLVERR");</code> | Check `protocol_fault == 1` và `RRESP == 4'b0010` (`SLVERR`). |
| 595 | <code>        do_ar(3, 32'h0000_0080, ARS_RS, DOM_ISH, 8'd3, ln, rr);</code> | C3 gửi `ReadShared` nhưng sai domain `Inner Shareable` (`DOM_ISH = 2'b01`). |
| 596 | <code>        check(protocol_fault &amp;&amp; rr == 4'b0010, "7c: Wrong domain raises SLVERR &amp; fault stays sticky");</code> | Check `protocol_fault` vẫn sticky `1` và trả `SLVERR`. |
| 597 | <code>        // Existing clean entry at 0x0080 must still be readable (0 corruption)!</code> | Ghi chú: entry sạch ở `0x0080` vẫn phải đọc được nguyên vẹn (0 hỏng dữ liệu). |
| 598 | <code>        do_ar(2, 32'h0000_0080, ARS_RS, DOM_OSH, 8'd3, ln, rr);</code> | C2 đọc lại hợp lệ `0x0080`: |
| 599 | <code>        check(rr == 4'b1000 &amp;&amp; ln == {16{32'hCAFE_BABE}} &amp;&amp; protocol_fault, "7d: Directory intact + fault sticky");</code> | Check dữ liệu `0xCAFE_BABE` không hề bị hỏng (0 corruption) và `protocol_fault` vẫn giữ `1`. |
| 601 | <code>        $display("================================================================");</code> | In khung tổng kết: |
| 602 | <code>        $display("SPARSE DIR ACE TB (N=%0d): CHECKS=%0d &#124; ERRORS=%0d &#124; SNOOPS=%0d", NUM_CORES, checks, errs, snoop_count);</code> | In `SPARSE DIR ACE TB (N=...): CHECKS=24 \| ERRORS=0 \| SNOOPS=9`. |
| 603 | <code>        $display("================================================================");</code> | In dòng kẻ cuối. |
| 604 | <code>        $finish;</code> | Kết thúc mô phỏng (`$finish`). |
| 605 | <code>    end</code> | Kết thúc `initial`. |
| 607 | <code>endmodule</code> | Kết thúc module `tb_ace_directory_controller`. |

---

## 9. tb_ace_moesi_system.v — System Testbench 4 lõi tích hợp (476 dòng)

**Đường dẫn:** `tb/coherence/tb_ace_moesi_system.v` (476 dòng)

**Tóm tắt:** Kiểm chứng toàn hệ thống với RTL thật ở cả 2 phía: **Phase A** kiểm tra `ace_moesi_system_top` (BIST 16 bước); **Phase B** dựng riêng 4 `ace_l1d_agent` + `ace_directory_controller` + `backing_line_mem` để bắn trực tiếp kịch bản: silent `E->M` (0 giao dịch `AR`), C2C `M->O` (0 lần đọc DRAM), `CleanUnique` + false sharing trong 64B, xung đột 4-way Directory recall across 4 core, và 16 vòng cả 4 lõi bắn lệnh đồng thời.

### Thầy hay hỏi gì ở file này?

- **Tại sao chu kỳ clock ở đây là `#6.25`?** `6.25 ns` nửa chu kỳ -> chu kỳ đầy đủ `12.5 ns` -> đúng **`80.0 MHz`** (khớp `.sdc`).
- **Lưu ý kiểm chứng trung thực ở vòng Race Storm (dòng 440-448):** Nếu trong cùng 1 vòng có cả lệnh đọc và lệnh ghi từ 2 lõi khác nhau nhắm vào cùng 1 địa chỉ, thứ tự thắng phụ thuộc arbiter nên TB bỏ qua so khớp cứng với `gold_mem` tại dòng 442-443, rồi sau 16 vòng sẽ đọc lại cả 4 word nóng `0x0300..0x030C` từ cả 4 lõi để kiểm tra hội tụ nhất quán toàn cục.
- **Tại sao dòng 388-392 ép Directory recall mà không ép L1D recall?** Vì 4 địa chỉ đầu (`0x0040, 0x1040, 0x2040, 0x3040`) giao cho 4 lõi KHÁC nhau (mỗi L1D chỉ giữ 1 line!), nhưng cả 4 đều có `addr[11:6] == 1` (Set 1 của Directory) -> lấp đầy 4 way Directory, nên địa chỉ thứ 5 (`0x4040`) chắc chắn kích hoạt Directory back-invalidation!

### Giải thích từng dòng

| Dòng | Code | Giải thích |
| :---: | :--- | :--- |
| 1 | <code>`timescale 1ns/1ps</code> | Đơn vị thời gian mô phỏng `1ns/1ps`. |
| 3 | <code>// Comprehensive 4-Core AMBA 4 ACE MOESI Coherence System Testbench:</code> | Ghi chú: system TB 4 lõi AMBA 4 ACE MOESI: |
| 4 | <code>// - Phase A: Verifies ace_moesi_system_top integrated hardware BIST.</code> | Phase A kiểm chứng `ace_moesi_system_top` (BIST tích hợp); |
| 5 | <code>// - Phase B: Verifies 4x ace_l1d_agent + ace_directory_controller + backing_line_mem</code> | Phase B kiểm chứng trực tiếp 4 L1D + controller + memory |
| 6 | <code>//            under E-&gt;M silent writes, M-&gt;O C2C, S-&gt;M CleanUnique, 64B false sharing,</code> | dưới `E->M`, `M->O` C2C, `CleanUnique`, false sharing 64B, |
| 7 | <code>//            4-way Directory back-invalidation recall, and 4-core simultaneous races.</code> | recall 4-way Directory và race đồng thời 4 lõi. |
| 8 | <code>module tb_ace_moesi_system;</code> | Khai báo module `tb_ace_moesi_system`. |
| 10 | <code>    localparam NUM_CORES  = 4;</code> | `NUM_CORES = 4`. |
| 11 | <code>    localparam ADDR_WIDTH = 32;</code> | `ADDR_WIDTH = 32`. |
| 12 | <code>    localparam DATA_WIDTH = 128;</code> | `DATA_WIDTH = 128`. |
| 13 | <code>    localparam STRB_WIDTH = 16;</code> | `STRB_WIDTH = 16`. |
| 14 | <code>    localparam CPU_DATA_W = 32;</code> | `CPU_DATA_W = 32`. |
| 15 | <code>    localparam ID_W       = 1;</code> | `ID_W = 1`. |
| 17 | <code>    reg clk = 1'b0;</code> | Khởi tạo `clk = 0`. |
| 18 | <code>    reg rst_n = 1'b0;</code> | Khởi tạo `rst_n = 0`. |
| 19 | <code>    initial forever #6.25 clk = ~clk; // 80 MHz clock (12.5 ns)</code> | Đảo `clk` mỗi `6.25 ns` -> chu kỳ `12.5 ns` = **`80 MHz`**. |
| 21 | <code>    // ---- DUT A: Integrated BIST System Top --------------------------------</code> | DUT A: Hệ thống tích hợp có BIST sẵn bên trong: |
| 22 | <code>    reg  bist_start;</code> | Ngõ vào kích `bist_start`. |
| 23 | <code>    wire bist_done, bist_pass, bist_err, top_fault, top_hb;</code> | Các cờ ngõ ra của `u_top`. |
| 25 | <code>    ace_moesi_system_top u_top (</code> | Khởi tạo `ace_moesi_system_top` (`u_top`): |
| 26 | <code>        .clk              (clk),</code> | Nối `clk`. |
| 27 | <code>        .rst_n            (rst_n),</code> | Nối `rst_n`. |
| 28 | <code>        .start_i          (bist_start),</code> | Nối `start_i`. |
| 29 | <code>        .bist_done_o      (bist_done),</code> | Nối `bist_done_o`. |
| 30 | <code>        .bist_pass_o      (bist_pass),</code> | Nối `bist_pass_o`. |
| 31 | <code>        .bist_err_o       (bist_err),</code> | Nối `bist_err_o`. |
| 32 | <code>        .protocol_fault_o (top_fault),</code> | Nối `protocol_fault_o`. |
| 33 | <code>        .hb_led_o         (top_hb)</code> | Nối `hb_led_o`. |
| 34 | <code>    );</code> | Kết thúc `u_top`. |
| 36 | <code>    // ---- DUT B: Direct Multi-Core Coherent Subsystem ----------------------</code> | DUT B: Subsystem 4 lõi điều khiển trực tiếp từ TB: |
| 37 | <code>    reg  [NUM_CORES-1:0]            c_valid;</code> | `c_valid`: TB phát lệnh tới 4 L1D. |
| 38 | <code>    wire [NUM_CORES-1:0]            c_ready;</code> | `c_ready`: L1D sẵn sàng nhận lệnh. |
| 39 | <code>    reg  [NUM_CORES*3-1:0]          c_op;</code> | `c_op`: mã lệnh 3-bit/lõi. |
| 40 | <code>    reg  [NUM_CORES*ADDR_WIDTH-1:0] c_addr;</code> | `c_addr`: địa chỉ 32-bit/lõi. |
| 41 | <code>    reg  [NUM_CORES*CPU_DATA_W-1:0] c_wdata;</code> | `c_wdata`: dữ liệu ghi 32-bit/lõi. |
| 42 | <code>    wire [NUM_CORES-1:0]            c_done;</code> | `c_done`: báo xong lệnh. |
| 43 | <code>    wire [NUM_CORES*CPU_DATA_W-1:0] c_rdata;</code> | `c_rdata`: dữ liệu đọc trả về. |
| 44 | <code>    wire [NUM_CORES-1:0]            c_err;</code> | `c_err`: báo lỗi. |
| 46 | <code>    wire [NUM_CORES-1:0]            arvalid, arready, arlock;</code> | Dây nối kênh AR (`valid, ready, lock`). |
| 47 | <code>    wire [NUM_CORES*ID_W-1:0]       arid;</code> | AR: `arid`. |
| 48 | <code>    wire [NUM_CORES*ADDR_WIDTH-1:0] araddr;</code> | AR: `araddr`. |
| 49 | <code>    wire [NUM_CORES*8-1:0]          arlen;</code> | AR: `arlen`. |
| 50 | <code>    wire [NUM_CORES*3-1:0]          arsize, arprot;</code> | AR: `arsize, arprot`. |
| 51 | <code>    wire [NUM_CORES*2-1:0]          arburst, ardomain;</code> | AR: `arburst, ardomain`. |
| 52 | <code>    wire [NUM_CORES*4-1:0]          arcache, arsnoop;</code> | AR: `arcache, arsnoop`. |
| 53 | <code>    wire [NUM_CORES-1:0]            rvalid, rready, rlast, rack;</code> | R: `rvalid, rready, rlast, rack`. |
| 54 | <code>    wire [NUM_CORES*ID_W-1:0]       rid;</code> | R: `rid`. |
| 55 | <code>    wire [NUM_CORES*DATA_WIDTH-1:0] rdata;</code> | R: `rdata`. |
| 56 | <code>    wire [NUM_CORES*4-1:0]          rresp;</code> | R: `rresp`. |
| 57 | <code>    wire [NUM_CORES-1:0]            awvalid, awready, awlock;</code> | AW: `awvalid, awready, awlock`. |
| 58 | <code>    wire [NUM_CORES*ID_W-1:0]       awid;</code> | AW: `awid`. |
| 59 | <code>    wire [NUM_CORES*ADDR_WIDTH-1:0] awaddr;</code> | AW: `awaddr`. |
| 60 | <code>    wire [NUM_CORES*8-1:0]          awlen;</code> | AW: `awlen`. |
| 61 | <code>    wire [NUM_CORES*3-1:0]          awsize, awprot, awsnoop;</code> | AW: `awsize, awprot, awsnoop`. |
| 62 | <code>    wire [NUM_CORES*2-1:0]          awburst, awdomain;</code> | AW: `awburst, awdomain`. |
| 63 | <code>    wire [NUM_CORES*4-1:0]          awcache;</code> | AW: `awcache`. |
| 64 | <code>    wire [NUM_CORES-1:0]            wvalid, wready, wlast;</code> | W: `wvalid, wready, wlast`. |
| 65 | <code>    wire [NUM_CORES*DATA_WIDTH-1:0] wdata;</code> | W: `wdata`. |
| 66 | <code>    wire [NUM_CORES*STRB_WIDTH-1:0] wstrb;</code> | W: `wstrb`. |
| 67 | <code>    wire [NUM_CORES-1:0]            bvalid, bready, wack;</code> | B: `bvalid, bready, wack`. |
| 68 | <code>    wire [NUM_CORES*ID_W-1:0]       bid;</code> | B: `bid`. |
| 69 | <code>    wire [NUM_CORES*2-1:0]          bresp;</code> | B: `bresp`. |
| 70 | <code>    wire [NUM_CORES-1:0]            acvalid, acready;</code> | AC: `acvalid, acready`. |
| 71 | <code>    wire [ADDR_WIDTH-1:0]           acaddr;</code> | AC: `acaddr`. |
| 72 | <code>    wire [3:0]                      acsnoop;</code> | AC: `acsnoop`. |
| 73 | <code>    wire [2:0]                      acprot;</code> | AC: `acprot`. |
| 74 | <code>    wire [NUM_CORES-1:0]            crvalid, crready;</code> | CR: `crvalid, crready`. |
| 75 | <code>    wire [NUM_CORES*5-1:0]          crresp;</code> | CR: `crresp`. |
| 76 | <code>    wire [NUM_CORES-1:0]            cdvalid, cdready, cdlast;</code> | CD: `cdvalid, cdready, cdlast`. |
| 77 | <code>    wire [NUM_CORES*DATA_WIDTH-1:0] cddata;</code> | CD: `cddata`. |
| 79 | <code>    wire                  mem_req_valid, mem_req_ready, mem_req_we;</code> | Dây nối memory: `req_valid/ready/we`. |
| 80 | <code>    wire [ADDR_WIDTH-1:0] mem_req_addr;</code> | `mem_req_addr`. |
| 81 | <code>    wire                  mem_wvalid, mem_wready, mem_wlast;</code> | `mem_wvalid/ready/last`. |
| 82 | <code>    wire [DATA_WIDTH-1:0] mem_wdata, mem_rdata;</code> | `mem_wdata/rdata`. |
| 83 | <code>    wire [STRB_WIDTH-1:0] mem_wstrb;</code> | `mem_wstrb`. |
| 84 | <code>    wire                  mem_rvalid, mem_rready, mem_rlast;</code> | `mem_rvalid/ready/last`. |
| 85 | <code>    wire                  sys_fault;</code> | Cờ `sys_fault` của DUT B. |
| 87 | <code>    genvar gi;</code> | Biến sinh `gi`. |
| 88 | <code>    generate</code> | Mở khối `generate`: |
| 89 | <code>        for (gi = 0; gi &lt; NUM_CORES; gi = gi + 1) begin : G_SYS_L1D</code> | Tạo 4 instance `ace_l1d_agent` (`G_SYS_L1D[0..3].u_l1d`): |
| 90 | <code>            ace_l1d_agent u_l1d (</code> | Khởi tạo `u_l1d`: |
| 91 | <code>                .clk       (clk),</code> | Nối `clk`. |
| 92 | <code>                .rst_n     (rst_n),</code> | Nối `rst_n`. |
| 93 | <code>                .cmd_valid (c_valid[gi]),</code> | Nối `cmd_valid`. |
| 94 | <code>                .cmd_ready (c_ready[gi]),</code> | Nối `cmd_ready`. |
| 95 | <code>                .cmd_op    (c_op[gi*3 +: 3]),</code> | Nối `cmd_op`. |
| 96 | <code>                .cmd_addr  (c_addr[gi*ADDR_WIDTH +: ADDR_WIDTH]),</code> | Nối `cmd_addr`. |
| 97 | <code>                .cmd_wdata (c_wdata[gi*CPU_DATA_W +: CPU_DATA_W]),</code> | Nối `cmd_wdata`. |
| 98 | <code>                .cmd_done  (c_done[gi]),</code> | Nối `cmd_done`. |
| 99 | <code>                .cmd_rdata (c_rdata[gi*CPU_DATA_W +: CPU_DATA_W]),</code> | Nối `cmd_rdata`. |
| 100 | <code>                .cmd_err   (c_err[gi]),</code> | Nối `cmd_err`. |
| 101 | <code>                .arvalid   (arvalid[gi]),</code> | Nối `arvalid`. |
| 102 | <code>                .arready   (arready[gi]),</code> | Nối `arready`. |
| 103 | <code>                .arid      (arid[gi*ID_W +: ID_W]),</code> | Nối `arid`. |
| 104 | <code>                .araddr    (araddr[gi*ADDR_WIDTH +: ADDR_WIDTH]),</code> | Nối `araddr`. |
| 105 | <code>                .arlen     (arlen[gi*8 +: 8]),</code> | Nối `arlen`. |
| 106 | <code>                .arsize    (arsize[gi*3 +: 3]),</code> | Nối `arsize`. |
| 107 | <code>                .arburst   (arburst[gi*2 +: 2]),</code> | Nối `arburst`. |
| 108 | <code>                .arlock    (arlock[gi]),</code> | Nối `arlock`. |
| 109 | <code>                .arcache   (arcache[gi*4 +: 4]),</code> | Nối `arcache`. |
| 110 | <code>                .arprot    (arprot[gi*3 +: 3]),</code> | Nối `arprot`. |
| 111 | <code>                .arsnoop   (arsnoop[gi*4 +: 4]),</code> | Nối `arsnoop`. |
| 112 | <code>                .ardomain  (ardomain[gi*2 +: 2]),</code> | Nối `ardomain`. |
| 113 | <code>                .rvalid    (rvalid[gi]),</code> | Nối `rvalid`. |
| 114 | <code>                .rready    (rready[gi]),</code> | Nối `rready`. |
| 115 | <code>                .rid       (rid[gi*ID_W +: ID_W]),</code> | Nối `rid`. |
| 116 | <code>                .rdata     (rdata[gi*DATA_WIDTH +: DATA_WIDTH]),</code> | Nối `rdata`. |
| 117 | <code>                .rresp     (rresp[gi*4 +: 4]),</code> | Nối `rresp`. |
| 118 | <code>                .rlast     (rlast[gi]),</code> | Nối `rlast`. |
| 119 | <code>                .rack      (rack[gi]),</code> | Nối `rack`. |
| 120 | <code>                .awvalid   (awvalid[gi]),</code> | Nối `awvalid`. |
| 121 | <code>                .awready   (awready[gi]),</code> | Nối `awready`. |
| 122 | <code>                .awid      (awid[gi*ID_W +: ID_W]),</code> | Nối `awid`. |
| 123 | <code>                .awaddr    (awaddr[gi*ADDR_WIDTH +: ADDR_WIDTH]),</code> | Nối `awaddr`. |
| 124 | <code>                .awlen     (awlen[gi*8 +: 8]),</code> | Nối `awlen`. |
| 125 | <code>                .awsize    (awsize[gi*3 +: 3]),</code> | Nối `awsize`. |
| 126 | <code>                .awburst   (awburst[gi*2 +: 2]),</code> | Nối `awburst`. |
| 127 | <code>                .awlock    (awlock[gi]),</code> | Nối `awlock`. |
| 128 | <code>                .awcache   (awcache[gi*4 +: 4]),</code> | Nối `awcache`. |
| 129 | <code>                .awprot    (awprot[gi*3 +: 3]),</code> | Nối `awprot`. |
| 130 | <code>                .awsnoop   (awsnoop[gi*3 +: 3]),</code> | Nối `awsnoop`. |
| 131 | <code>                .awdomain  (awdomain[gi*2 +: 2]),</code> | Nối `awdomain`. |
| 132 | <code>                .wvalid    (wvalid[gi]),</code> | Nối `wvalid`. |
| 133 | <code>                .wready    (wready[gi]),</code> | Nối `wready`. |
| 134 | <code>                .wdata     (wdata[gi*DATA_WIDTH +: DATA_WIDTH]),</code> | Nối `wdata`. |
| 135 | <code>                .wstrb     (wstrb[gi*STRB_WIDTH +: STRB_WIDTH]),</code> | Nối `wstrb`. |
| 136 | <code>                .wlast     (wlast[gi]),</code> | Nối `wlast`. |
| 137 | <code>                .bvalid    (bvalid[gi]),</code> | Nối `bvalid`. |
| 138 | <code>                .bready    (bready[gi]),</code> | Nối `bready`. |
| 139 | <code>                .bid       (bid[gi*ID_W +: ID_W]),</code> | Nối `bid`. |
| 140 | <code>                .bresp     (bresp[gi*2 +: 2]),</code> | Nối `bresp`. |
| 141 | <code>                .wack      (wack[gi]),</code> | Nối `wack`. |
| 142 | <code>                .acvalid   (acvalid[gi]),</code> | Nối `acvalid`. |
| 143 | <code>                .acready   (acready[gi]),</code> | Nối `acready`. |
| 144 | <code>                .acaddr    (acaddr),</code> | Nối `acaddr`. |
| 145 | <code>                .acsnoop   (acsnoop),</code> | Nối `acsnoop`. |
| 146 | <code>                .acprot    (acprot),</code> | Nối `acprot`. |
| 147 | <code>                .crvalid   (crvalid[gi]),</code> | Nối `crvalid`. |
| 148 | <code>                .crready   (crready[gi]),</code> | Nối `crready`. |
| 149 | <code>                .crresp    (crresp[gi*5 +: 5]),</code> | Nối `crresp`. |
| 150 | <code>                .cdvalid   (cdvalid[gi]),</code> | Nối `cdvalid`. |
| 151 | <code>                .cdready   (cdready[gi]),</code> | Nối `cdready`. |
| 152 | <code>                .cddata    (cddata[gi*DATA_WIDTH +: DATA_WIDTH]),</code> | Nối `cddata`. |
| 153 | <code>                .cdlast    (cdlast[gi])</code> | Nối `cdlast`. |
| 154 | <code>            );</code> | Kết thúc khởi tạo `u_l1d`. |
| 155 | <code>        end</code> | Kết thúc `for (gi)`. |
| 156 | <code>    endgenerate</code> | Kết thúc `generate`. |
| 158 | <code>    ace_directory_controller #(.NUM_CORES(NUM_CORES)) u_ctrl (</code> | Khởi tạo `ace_directory_controller` (`u_ctrl`) với `NUM_CORES=4`: |
| 159 | <code>        .clk              (clk),</code> | Nối `clk`. |
| 160 | <code>        .rst_n            (rst_n),</code> | Nối `rst_n`. |
| 161 | <code>        .arvalid_i        (arvalid),</code> | Nối `arvalid_i`. |
| 162 | <code>        .arready_o        (arready),</code> | Nối `arready_o`. |
| 163 | <code>        .arid_i           (arid),</code> | Nối `arid_i`. |
| 164 | <code>        .araddr_i         (araddr),</code> | Nối `araddr_i`. |
| 165 | <code>        .arlen_i          (arlen),</code> | Nối `arlen_i`. |
| 166 | <code>        .arsize_i         (arsize),</code> | Nối `arsize_i`. |
| 167 | <code>        .arburst_i        (arburst),</code> | Nối `arburst_i`. |
| 168 | <code>        .arlock_i         (arlock),</code> | Nối `arlock_i`. |
| 169 | <code>        .arcache_i        (arcache),</code> | Nối `arcache_i`. |
| 170 | <code>        .arprot_i         (arprot),</code> | Nối `arprot_i`. |
| 171 | <code>        .arsnoop_i        (arsnoop),</code> | Nối `arsnoop_i`. |
| 172 | <code>        .ardomain_i       (ardomain),</code> | Nối `ardomain_i`. |
| 173 | <code>        .rvalid_o         (rvalid),</code> | Nối `rvalid_o`. |
| 174 | <code>        .rready_i         (rready),</code> | Nối `rready_i`. |
| 175 | <code>        .rid_o            (rid),</code> | Nối `rid_o`. |
| 176 | <code>        .rdata_o          (rdata),</code> | Nối `rdata_o`. |
| 177 | <code>        .rresp_o          (rresp),</code> | Nối `rresp_o`. |
| 178 | <code>        .rlast_o          (rlast),</code> | Nối `rlast_o`. |
| 179 | <code>        .rack_i           (rack),</code> | Nối `rack_i`. |
| 180 | <code>        .awvalid_i        (awvalid),</code> | Nối `awvalid_i`. |
| 181 | <code>        .awready_o        (awready),</code> | Nối `awready_o`. |
| 182 | <code>        .awid_i           (awid),</code> | Nối `awid_i`. |
| 183 | <code>        .awaddr_i         (awaddr),</code> | Nối `awaddr_i`. |
| 184 | <code>        .awlen_i          (awlen),</code> | Nối `awlen_i`. |
| 185 | <code>        .awsize_i         (awsize),</code> | Nối `awsize_i`. |
| 186 | <code>        .awburst_i        (awburst),</code> | Nối `awburst_i`. |
| 187 | <code>        .awlock_i         (awlock),</code> | Nối `awlock_i`. |
| 188 | <code>        .awcache_i        (awcache),</code> | Nối `awcache_i`. |
| 189 | <code>        .awprot_i         (awprot),</code> | Nối `awprot_i`. |
| 190 | <code>        .awsnoop_i        (awsnoop),</code> | Nối `awsnoop_i`. |
| 191 | <code>        .awdomain_i       (awdomain),</code> | Nối `awdomain_i`. |
| 192 | <code>        .wvalid_i         (wvalid),</code> | Nối `wvalid_i`. |
| 193 | <code>        .wready_o         (wready),</code> | Nối `wready_o`. |
| 194 | <code>        .wdata_i          (wdata),</code> | Nối `wdata_i`. |
| 195 | <code>        .wstrb_i          (wstrb),</code> | Nối `wstrb_i`. |
| 196 | <code>        .wlast_i          (wlast),</code> | Nối `wlast_i`. |
| 197 | <code>        .bvalid_o         (bvalid),</code> | Nối `bvalid_o`. |
| 198 | <code>        .bready_i         (bready),</code> | Nối `bready_i`. |
| 199 | <code>        .bid_o            (bid),</code> | Nối `bid_o`. |
| 200 | <code>        .bresp_o          (bresp),</code> | Nối `bresp_o`. |
| 201 | <code>        .wack_i           (wack),</code> | Nối `wack_i`. |
| 202 | <code>        .acvalid_o        (acvalid),</code> | Nối `acvalid_o`. |
| 203 | <code>        .acready_i        (acready),</code> | Nối `acready_i`. |
| 204 | <code>        .acaddr_o         (acaddr),</code> | Nối `acaddr_o`. |
| 205 | <code>        .acsnoop_o        (acsnoop),</code> | Nối `acsnoop_o`. |
| 206 | <code>        .acprot_o         (acprot),</code> | Nối `acprot_o`. |
| 207 | <code>        .crvalid_i        (crvalid),</code> | Nối `crvalid_i`. |
| 208 | <code>        .crready_o        (crready),</code> | Nối `crready_o`. |
| 209 | <code>        .crresp_i         (crresp),</code> | Nối `crresp_i`. |
| 210 | <code>        .cdvalid_i        (cdvalid),</code> | Nối `cdvalid_i`. |
| 211 | <code>        .cdready_o        (cdready),</code> | Nối `cdready_o`. |
| 212 | <code>        .cddata_i         (cddata),</code> | Nối `cddata_i`. |
| 213 | <code>        .cdlast_i         (cdlast),</code> | Nối `cdlast_i`. |
| 214 | <code>        .mem_req_valid_o  (mem_req_valid),</code> | Nối `mem_req_valid_o`. |
| 215 | <code>        .mem_req_ready_i  (mem_req_ready),</code> | Nối `mem_req_ready_i`. |
| 216 | <code>        .mem_req_we_o     (mem_req_we),</code> | Nối `mem_req_we_o`. |
| 217 | <code>        .mem_req_addr_o   (mem_req_addr),</code> | Nối `mem_req_addr_o`. |
| 218 | <code>        .mem_wvalid_o     (mem_wvalid),</code> | Nối `mem_wvalid_o`. |
| 219 | <code>        .mem_wready_i     (mem_wready),</code> | Nối `mem_wready_i`. |
| 220 | <code>        .mem_wdata_o      (mem_wdata),</code> | Nối `mem_wdata_o`. |
| 221 | <code>        .mem_wstrb_o      (mem_wstrb),</code> | Nối `mem_wstrb_o`. |
| 222 | <code>        .mem_wlast_o      (mem_wlast),</code> | Nối `mem_wlast_o`. |
| 223 | <code>        .mem_rvalid_i     (mem_rvalid),</code> | Nối `mem_rvalid_i`. |
| 224 | <code>        .mem_rready_o     (mem_rready),</code> | Nối `mem_rready_o`. |
| 225 | <code>        .mem_rdata_i      (mem_rdata),</code> | Nối `mem_rdata_i`. |
| 226 | <code>        .mem_rlast_i      (mem_rlast),</code> | Nối `mem_rlast_i`. |
| 227 | <code>        .protocol_fault_o (sys_fault)</code> | Nối `protocol_fault_o` ra `sys_fault`. |
| 228 | <code>    );</code> | Kết thúc `u_ctrl`. |
| 230 | <code>    backing_line_mem u_mem (</code> | Khởi tạo `backing_line_mem` (`u_mem`): |
| 231 | <code>        .clk       (clk),</code> | Nối `clk`. |
| 232 | <code>        .rst_n     (rst_n),</code> | Nối `rst_n`. |
| 233 | <code>        .req_valid (mem_req_valid),</code> | Nối `req_valid`. |
| 234 | <code>        .req_ready (mem_req_ready),</code> | Nối `req_ready`. |
| 235 | <code>        .req_we    (mem_req_we),</code> | Nối `req_we`. |
| 236 | <code>        .req_addr  (mem_req_addr),</code> | Nối `req_addr`. |
| 237 | <code>        .wvalid    (mem_wvalid),</code> | Nối `wvalid`. |
| 238 | <code>        .wready    (mem_wready),</code> | Nối `wready`. |
| 239 | <code>        .wdata     (mem_wdata),</code> | Nối `wdata`. |
| 240 | <code>        .wstrb     (mem_wstrb),</code> | Nối `wstrb`. |
| 241 | <code>        .wlast     (mem_wlast),</code> | Nối `wlast`. |
| 242 | <code>        .rvalid    (mem_rvalid),</code> | Nối `rvalid`. |
| 243 | <code>        .rready    (mem_rready),</code> | Nối `rready`. |
| 244 | <code>        .rdata     (mem_rdata),</code> | Nối `rdata`. |
| 245 | <code>        .rlast     (mem_rlast)</code> | Nối `rlast`. |
| 246 | <code>    );</code> | Kết thúc `u_mem`. |
| 248 | <code>    // ---- Monitors &amp; Golden Reference Word Memory -------------------------</code> | Bộ đếm quan sát bus và mảng `gold_mem` tham chiếu: |
| 249 | <code>    reg [31:0] gold_mem [0:8191]; // 32 KiB backing image (word-addressed by addr[14:2])</code> | `gold_mem[0:8191]`: `8192` word × 4B = `32 KiB` khớp chính xác `backing_line_mem` (`512` line × 64B). |
| 250 | <code>    integer checks, errors, bus_ar_cnt, bus_mem_rd_cnt, snoop_cnt;</code> | Bộ đếm kiểm tra, lỗi, số giao dịch `AR`, số lần đọc memory, số snoop `AC`. |
| 251 | <code>    integer idx_i, rnd, wd, c;</code> | Các biến lặp nguyên. |
| 253 | <code>    always @(posedge clk) begin</code> | Monitor đếm sự kiện bus ở mỗi cạnh lên `clk`: |
| 254 | <code>        if (rst_n) begin</code> | Chỉ đếm khi đã thoát reset: |
| 255 | <code>            if (&#124;(arvalid &amp; arready)) bus_ar_cnt &lt;= bus_ar_cnt + 1;</code> | Đếm số giao dịch `AR` bắt tay thành công (để kiểm chứng `E->M` tốn `0 AR`). |
| 256 | <code>            if (mem_req_valid &amp;&amp; mem_req_ready &amp;&amp; !mem_req_we) bus_mem_rd_cnt &lt;= bus_mem_rd_cnt + 1;</code> | Đếm số lần đọc backing memory (để kiểm chứng C2C `M->O` tốn `0` đọc DRAM). |
| 257 | <code>            if (&#124;(acvalid &amp; acready)) snoop_cnt &lt;= snoop_cnt + 1;</code> | Đếm tổng số snoop `AC` bắt tay thành công. |
| 258 | <code>        end</code> | Kết thúc `if (rst_n)`. |
| 259 | <code>    end</code> | Kết thúc `always` monitor. |
| 261 | <code>    task init_gold;</code> | Task `init_gold`: khởi tạo `gold_mem` trùng hệt công thức `backing_line_mem`: |
| 262 | <code>        integer ln, bt, wl, byte_k;</code> | Biến lặp line, beat, word lane, chỉ số byte. |
| 263 | <code>        reg [7:0] b0, b1, b2, b3;</code> | 4 byte của 1 word 32-bit. |
| 264 | <code>        begin</code> | Mở khối `begin`. |
| 265 | <code>            for (ln = 0; ln &lt; 512; ln = ln + 1) begin</code> | Duyệt 512 line. |
| 266 | <code>                for (bt = 0; bt &lt; 4; bt = bt + 1) begin</code> | Duyệt 4 beat/line. |
| 267 | <code>                    byte_k = ln * 4 + bt;</code> | Tính `byte_k = ln*4 + bt`. |
| 268 | <code>                    for (wl = 0; wl &lt; 4; wl = wl + 1) begin</code> | Duyệt 4 word/beat. |
| 269 | <code>                        b0 = byte_k[7:0] ^ ((wl*4 + 0) * 8'h11);</code> | Byte 0 của word (`^ (byte_idx * 0x11)` tương đương `^ {b[3:0], b[3:0]}`). |
| 270 | <code>                        b1 = byte_k[7:0] ^ ((wl*4 + 1) * 8'h11);</code> | Byte 1. |
| 271 | <code>                        b2 = byte_k[7:0] ^ ((wl*4 + 2) * 8'h11);</code> | Byte 2. |
| 272 | <code>                        b3 = byte_k[7:0] ^ ((wl*4 + 3) * 8'h11);</code> | Byte 3. |
| 273 | <code>                        gold_mem[ln * 16 + bt * 4 + wl] = {b3, b2, b1, b0};</code> | Ghép little-endian vào `gold_mem`. |
| 274 | <code>                    end</code> | Kết thúc vòng word. |
| 275 | <code>                end</code> | Kết thúc vòng beat. |
| 276 | <code>            end</code> | Kết thúc vòng line. |
| 277 | <code>        end</code> | Kết thúc `begin/end`. |
| 278 | <code>    endtask</code> | Kết thúc task `init_gold`. |
| 280 | <code>    task chk;</code> | Task `chk`: tăng `checks`, in `[FAIL]` nếu `cond` sai: |
| 281 | <code>        input cond;</code> | Input điều kiện. |
| 282 | <code>        input [255:0] name;</code> | Input tên bài test (tối đa 32 ký tự). |
| 283 | <code>        begin</code> | Mở khối `begin`. |
| 284 | <code>            checks = checks + 1;</code> | Tăng `checks`. |
| 285 | <code>            if (!cond) begin</code> | Nếu sai: |
| 286 | <code>                errors = errors + 1;</code> | Tăng `errors`. |
| 287 | <code>                $display("[FAIL @ %0t] %0s", $time, name);</code> | In thời gian và tên lỗi. |
| 288 | <code>            end</code> | Kết thúc if. |
| 289 | <code>        end</code> | Kết thúc `begin/end`. |
| 290 | <code>    endtask</code> | Kết thúc task `chk`. |
| 292 | <code>    task run_cmd;</code> | Task `run_cmd`: gửi 1 lệnh đơn tới `u_l1d[core]`, đợi `c_done` (watchdog 2000 chu kỳ): |
| 293 | <code>        input  [1:0]  core;</code> | Lõi thực hiện (`0..3`). |
| 294 | <code>        input  [2:0]  op;</code> | Opcode (`0=Read, 1=RU, 2=Write32, 3=Evict`). |
| 295 | <code>        input  [31:0] addr;</code> | Địa chỉ 32-bit. |
| 296 | <code>        input  [31:0] wdata_in;</code> | Dữ liệu ghi 32-bit. |
| 297 | <code>        output [31:0] rdata_out;</code> | Output dữ liệu đọc trả về. |
| 298 | <code>        integer wd_lim;</code> | Biến đếm watchdog. |
| 299 | <code>        begin</code> | Mở khối `begin`. |
| 300 | <code>            wd_lim = 0;</code> | Reset watchdog. |
| 301 | <code>            while (!c_ready[core] &amp;&amp; wd_lim &lt; 2000) begin</code> | Chờ lõi rảnh (`c_ready[core]==1`): |
| 302 | <code>                @(posedge clk);</code> | Đợi 1 cạnh lên `clk`. |
| 303 | <code>                wd_lim = wd_lim + 1;</code> | Tăng `wd_lim`. |
| 304 | <code>            end</code> | Kết thúc `while`. |
| 305 | <code>            @(negedge clk);</code> | Cạnh xuống `clk` lái lệnh. |
| 306 | <code>            c_valid[core]               = 1'b1;</code> | Bật `c_valid[core] = 1`. |
| 307 | <code>            c_op[core*3 +: 3]           = op;</code> | Đặt `c_op`. |
| 308 | <code>            c_addr[core*32 +: 32]       = addr;</code> | Đặt `c_addr`. |
| 309 | <code>            c_wdata[core*32 +: 32]      = wdata_in;</code> | Đặt `c_wdata`. |
| 310 | <code>            @(posedge clk);</code> | Cạnh lên `clk` để L1D chốt lệnh. |
| 311 | <code>            @(negedge clk);</code> | Cạnh xuống `clk`. |
| 312 | <code>            c_valid[core]               = 1'b0;</code> | Hạ `c_valid[core] = 0`. |
| 314 | <code>            wd_lim = 0;</code> | Reset watchdog chờ hoàn tất. |
| 315 | <code>            while (!c_done[core] &amp;&amp; wd_lim &lt; 2000) begin</code> | Đợi `c_done[core] == 1`: |
| 316 | <code>                @(posedge clk);</code> | Đợi cạnh lên `clk`. |
| 317 | <code>                wd_lim = wd_lim + 1;</code> | Tăng `wd_lim`. |
| 318 | <code>            end</code> | Kết thúc `while`. |
| 319 | <code>            if (wd_lim &gt;= 2000) begin</code> | Nếu quá 2000 chu kỳ: |
| 320 | <code>                errors = errors + 1;</code> | Tăng `errors`. |
| 321 | <code>                $display("[TIMEOUT @ %0t] core=%0d op=%0d addr=0x%08x", $time, core, op, addr);</code> | In cảnh báo timeout. |
| 322 | <code>            end</code> | Kết thúc if. |
| 323 | <code>            rdata_out = c_rdata[core*32 +: 32];</code> | Lấy `rdata_out`. |
| 324 | <code>            if (!c_err[core] &amp;&amp; op == 3'd2)</code> | Nếu lệnh ghi không lỗi: |
| 325 | <code>                gold_mem[addr[14:2]] = wdata_in;</code> | Cập nhật `gold_mem` tại word `addr[14:2]`. |
| 326 | <code>        end</code> | Kết thúc `begin/end`. |
| 327 | <code>    endtask</code> | Kết thúc task `run_cmd`. |
| 329 | <code>    reg [31:0] rtmp;</code> | Biến tạm đọc dữ liệu. |
| 330 | <code>    reg [31:0] r0, r1, r2, r3;</code> | 4 biến đọc kết quả `r0..r3`. |
| 331 | <code>    reg [31:0] t_a [0:3];</code> | Mảng địa chỉ 4 lõi dùng cho Race Storm. |
| 332 | <code>    reg [31:0] t_d [0:3];</code> | Mảng dữ liệu ghi 4 lõi. |
| 333 | <code>    reg [2:0]  t_o [0:3];</code> | Mảng opcode 4 lõi. |
| 334 | <code>    reg [3:0]  d_seen;</code> | Mặt nạ theo dõi lõi nào đã xong (`d_seen == 4'b1111`). |
| 335 | <code>    integer    ar_snap, mem_snap, c_i, wait_cy;</code> | Biến snapshot và bộ đếm vòng chờ. |
| 336 | <code>    reg        race_wr;</code> | Cờ đảm bảo tối đa 1 lõi ghi vào hot line `0x0300` mỗi vòng race. |
| 338 | <code>    initial begin</code> | Khối `initial` kịch bản kiểm chứng chính: |
| 339 | <code>        rst_n = 1'b0; bist_start = 1'b0;</code> | Khởi tạo `rst_n=0`, `bist_start=0`. |
| 340 | <code>        c_valid = 4'b0; c_op = 0; c_addr = 0; c_wdata = 0;</code> | Xóa tín hiệu điều khiển DUT B. |
| 341 | <code>        checks = 0; errors = 0; bus_ar_cnt = 0; bus_mem_rd_cnt = 0; snoop_cnt = 0;</code> | Reset toàn bộ bộ đếm thống kê. |
| 342 | <code>        init_gold();</code> | Nạp dữ liệu chuẩn cho `gold_mem`. |
| 344 | <code>        repeat (5) @(posedge clk);</code> | Giữ reset 5 chu kỳ clock. |
| 345 | <code>        rst_n = 1'b1;</code> | Thả reset `rst_n = 1`. |
| 347 | <code>        // ---- PHASE A: Hardware BIST on Integrated Top ---------------------</code> | Phase A — Chạy BIST 16 bước trên `u_top`: |
| 348 | <code>        @(posedge clk);</code> | Cạnh lên `clk`. |
| 349 | <code>        bist_start = 1'b1;</code> | Kích xung `bist_start = 1`. |
| 350 | <code>        @(posedge clk);</code> | Cạnh lên `clk`. |
| 351 | <code>        bist_start = 1'b0;</code> | Hạ `bist_start = 0`. |
| 353 | <code>        wait_cy = 0;</code> | Reset `wait_cy`. |
| 354 | <code>        while (!bist_done &amp;&amp; wait_cy &lt; 4000) begin</code> | Chờ `bist_done == 1` (tối đa 4000 chu kỳ): |
| 355 | <code>            @(posedge clk);</code> | Đợi cạnh lên `clk`. |
| 356 | <code>            wait_cy = wait_cy + 1;</code> | Tăng `wait_cy`. |
| 357 | <code>        end</code> | Kết thúc `while`. |
| 358 | <code>        chk(bist_done &amp;&amp; bist_pass &amp;&amp; !bist_err &amp;&amp; !top_fault, "Top Hardware BIST PASS");</code> | Check `bist_done && bist_pass && !bist_err && !top_fault`. |
| 360 | <code>        // ---- PHASE B: Direct 4-Core Coherent Subsystem Stress -------------</code> | Phase B — Kiểm thử chuyên sâu trực tiếp trên 4 L1D + controller + memory: |
| 361 | <code>        // 1. Cold miss I-&gt;E then silent hit E-&gt;M (zero ACE AR/AW traffic!)</code> | Bài 1: đọc lạnh `I->E`, sau đó ghi im lặng `E->M` (0 giao dịch `AR`!): |
| 362 | <code>        run_cmd(2'd0, 3'd0, 32'h00000200, 32'd0, rtmp);</code> | C0 đọc `0x0200`. |
| 363 | <code>        chk(rtmp == gold_mem[32'h0200 &gt;&gt; 2], "Cold I-&gt;E read match");</code> | Check dữ liệu khớp `gold_mem`. |
| 364 | <code>        ar_snap = bus_ar_cnt;</code> | Chụp `bus_ar_cnt`. |
| 365 | <code>        run_cmd(2'd0, 3'd2, 32'h00000208, 32'h5A5A1111, rtmp);</code> | C0 ghi `0x5A5A1111` vào `0x0208` (khác word nhưng cùng line 64B `0x0200..0x023F`). |
| 366 | <code>        chk(bus_ar_cnt == ar_snap, "Silent E-&gt;M hit uses 0 AR bus transactions");</code> | Check `bus_ar_cnt` không tăng (chứng minh silent `E->M`!). |
| 368 | <code>        // 2. M-&gt;O C2C ReadShared (0 mem reads!) + intra-line offset check</code> | Bài 2: C1 đọc `0x0208` -> C2C `M->O` (0 đọc memory!): |
| 369 | <code>        mem_snap = bus_mem_rd_cnt;</code> | Chụp `bus_mem_rd_cnt`. |
| 370 | <code>        run_cmd(2'd1, 3'd0, 32'h00000208, 32'd0, rtmp);</code> | C1 đọc `0x0208`. |
| 371 | <code>        chk(rtmp == 32'h5A5A1111, "C2C M-&gt;O ReadShared data");</code> | Check nhận đúng `0x5A5A1111`. |
| 372 | <code>        chk(bus_mem_rd_cnt == mem_snap, "C2C ReadShared skipped DRAM read");</code> | Check `bus_mem_rd_cnt` không tăng (chứng minh C2C không đụng DRAM!). |
| 374 | <code>        // 3. CleanUnique S-&gt;M upgrade preserving dirty words across 64B line</code> | Bài 3: `CleanUnique` `S->M` + false sharing 3 word khác nhau trong cùng line 64B: |
| 375 | <code>        run_cmd(2'd2, 3'd2, 32'h0000023C, 32'hCAFE9999, rtmp); // write beat3 word3 via ReadUnique</code> | C2 ghi `0xCAFE9999` vào `+0x3C` (beat 3 lane 3) qua `ReadUnique`. |
| 376 | <code>        run_cmd(2'd1, 3'd0, 32'h00000208, 32'd0, rtmp);</code> | C1 đọc lại `+0x08`. |
| 377 | <code>        chk(rtmp == 32'h5A5A1111, "Multi-word line preserved +0x08 after C2 write +0x3C");</code> | Check word `+0x08` vẫn giữ `0x5A5A1111`. |
| 378 | <code>        run_cmd(2'd1, 3'd2, 32'h00000214, 32'h77778888, rtmp); // C1 upgrades S-&gt;M via CleanUnique (from C2 O)</code> | C1 ghi `0x77778888` vào `+0x14` (nâng `S->M` qua `CleanUnique` từ C2 đang giữ `O`). |
| 379 | <code>        run_cmd(2'd3, 3'd0, 32'h00000208, 32'd0, r0);</code> | C3 đọc `+0x08`. |
| 380 | <code>        run_cmd(2'd3, 3'd0, 32'h00000214, 32'd0, r1);</code> | C3 đọc `+0x14`. |
| 381 | <code>        run_cmd(2'd3, 3'd0, 32'h0000023C, 32'd0, r2);</code> | C3 đọc `+0x3C`. |
| 382 | <code>        chk((r0 == 32'h5A5A1111) &amp;&amp; (r1 == 32'h77778888) &amp;&amp; (r2 == 32'hCAFE9999),</code> | Check cả 3 word độc lập trong cùng 1 line 64B đều chính xác (`0x5A5A1111`, `0x77778888`, `0xCAFE9999`) |
| 383 | <code>            "CleanUnique PassDirty + false-sharing 3 words intact");</code> | -> chứng minh `CleanUnique` giữ `PassDirty` và merge đúng word. |
| 385 | <code>        // 4. Directory 4-way set-conflict back-invalidation across 4 distinct cores</code> | Bài 4: Ép xung đột 4-way ở Set 1 của Directory trên 4 lõi khác nhau: |
| 386 | <code>        // Set 1 (addr[11:6] == 6'd1 -&gt; 0x0040) across tags +0x0000, +0x1000, +0x2000, +0x3000, +0x4000</code> | Cả 5 địa chỉ `0x0040, 0x1040, 0x2040, 0x3040, 0x4040` có `addr[11:6] = 1` (Set 1 của Directory). |
| 387 | <code>        // Each core holds only 1 line in L1D, while Directory set 1 fills all 4 ways -&gt; 5th triggers recall!</code> | Mỗi L1D chỉ chứa 1 line nên L1D không tự evict; chỉ Directory đầy 4 way và buộc recall! |
| 388 | <code>        run_cmd(2'd0, 3'd2, 32'h00000040, 32'hD000_0001, rtmp);</code> | C0 ghi `0xD000_0001` vào `0x0040`. |
| 389 | <code>        run_cmd(2'd1, 3'd2, 32'h00001040, 32'hD000_0002, rtmp);</code> | C1 ghi `0xD000_0002` vào `0x1040`. |
| 390 | <code>        run_cmd(2'd2, 3'd2, 32'h00002040, 32'hD000_0003, rtmp);</code> | C2 ghi `0xD000_0003` vào `0x2040`. |
| 391 | <code>        run_cmd(2'd3, 3'd2, 32'h00003040, 32'hD000_0004, rtmp);</code> | C3 ghi `0xD000_0004` vào `0x3040`. |
| 392 | <code>        run_cmd(2'd0, 3'd2, 32'h00004040, 32'hD000_0005, rtmp); // recalls 0x0040 (Core 0 PLRU victim) or 1 of 4</code> | C0 ghi `0xD000_0005` vào `0x4040` -> ép Directory recall 1 trong 4 dòng dirty (PLRU victim `0x0040`). |
| 393 | <code>        run_cmd(2'd1, 3'd0, 32'h00000040, 32'd0, r0);</code> | C1 đọc `0x0040`. |
| 394 | <code>        run_cmd(2'd2, 3'd0, 32'h00001040, 32'd0, r1);</code> | C2 đọc `0x1040`. |
| 395 | <code>        run_cmd(2'd3, 3'd0, 32'h00002040, 32'd0, r2);</code> | C3 đọc `0x2040`. |
| 396 | <code>        run_cmd(2'd0, 3'd0, 32'h00003040, 32'd0, r3);</code> | C0 đọc `0x3040`. |
| 397 | <code>        chk((r0 == 32'hD000_0001) &amp;&amp; (r1 == 32'hD000_0002) &amp;&amp;</code> | Check cả 4 giá trị dirty ban đầu đều sống sót nguyên vẹn (`0xD000_0001..0004`)! |
| 398 | <code>            (r2 == 32'hD000_0003) &amp;&amp; (r3 == 32'hD000_0004),</code> | Điều kiện kiểm tra `r2, r3`. |
| 399 | <code>            "4-way Directory conflict recall preserved all dirty lines");</code> | Nhãn bài kiểm tra recall 4-way. |
| 401 | <code>        // 5. Concurrent 4-Core Race Storm (all 4 cores launch in same cycle)</code> | Bài 5: Race Storm — cả 4 lõi phóng lệnh đồng thời trong CÙNG 1 chu kỳ qua 16 vòng: |
| 402 | <code>        for (rnd = 0; rnd &lt; 16; rnd = rnd + 1) begin</code> | Lặp `rnd = 0..15`: |
| 403 | <code>            race_wr = 1'b0;</code> | Reset cờ `race_wr = 0`. |
| 404 | <code>            for (c_i = 0; c_i &lt; 4; c_i = c_i + 1) begin</code> | Sinh lệnh cho từng lõi `c_i = 0..3`: |
| 405 | <code>                // Mix shared hot line (0x0300) + conflict lines (0x0400*k + set 0x80)</code> | Trộn dòng nóng dùng chung `0x0300` với các dòng xung đột set `0x80` (cách nhau `0x400`). |
| 406 | <code>                t_a[c_i] = ((rnd + c_i) % 3 == 0)</code> | Nếu `(rnd + c_i) % 3 == 0` thì chọn dòng nóng `0x0300 + (0..3)*4`, |
| 407 | <code>                           ? (32'h00000300 + (((rnd + c_i) &amp; 3) * 4))</code> | công thức địa chỉ dòng nóng. |
| 408 | <code>                           : (32'h00000880 + (((rnd + c_i) % 5) * 32'h00000400) + (c_i * 4));</code> | ngược lại chọn 1 trong 5 dòng xung đột cùng set L1D (`0x0880 + k*0x400`). |
| 409 | <code>                t_o[c_i] = (((rnd + c_i) &amp; 3) == 0) ? 3'd2 : 3'd0;</code> | Cứ 4 trường hợp cho 1 lệnh ghi (`op=2`), 3 lệnh đọc (`op=0`). |
| 410 | <code>                t_d[c_i] = 32'hF0000000 &#124; (rnd &lt;&lt; 8) &#124; c_i;</code> | Sinh dữ liệu ghi duy nhất `0xF0000000 \| (rnd << 8) \| c_i`. |
| 411 | <code>                if (t_o[c_i] == 3'd2 &amp;&amp; t_a[c_i][31:6] == 26'h000000C) begin</code> | Nếu có ghi vào hot line `0x0300` (`addr[31:6] == 0x0C`): |
| 412 | <code>                    // Only 1 writer per shared line per concurrent round for deterministic expected check</code> | Chỉ cho phép 1 lõi ghi mỗi vòng trên dòng nóng để kết quả tất định. |
| 413 | <code>                    if (race_wr) t_o[c_i] = 3'd0;</code> | Nếu đã có writer rồi thì đổi thành lệnh đọc. |
| 414 | <code>                    else         race_wr = 1'b1;</code> | Ngược lại đánh dấu `race_wr = 1`. |
| 415 | <code>                end</code> | Kết thúc if. |
| 416 | <code>            end</code> | Kết thúc vòng sinh lệnh. |
| 418 | <code>            // Wait all ready then launch simultaneously</code> | Chờ cả 4 lõi cùng rảnh (`c_ready == 4'b1111`) rồi bắn đồng loạt: |
| 419 | <code>            wait_cy = 0;</code> | Reset `wait_cy`. |
| 420 | <code>            while ((c_ready != 4'b1111) &amp;&amp; wait_cy &lt; 500) begin @(posedge clk); wait_cy = wait_cy + 1; end</code> | Vòng chờ cả 4 `c_ready` tối đa 500 chu kỳ. |
| 421 | <code>            @(negedge clk);</code> | Cạnh xuống `clk`. |
| 422 | <code>            for (c_i = 0; c_i &lt; 4; c_i = c_i + 1) begin</code> | Nạp `c_valid`, `c_op`, `c_addr`, `c_wdata` đồng thời cho cả 4 lõi: |
| 423 | <code>                c_valid[c_i]            = 1'b1;</code> | Bật `c_valid[c_i] = 1`. |
| 424 | <code>                c_op[c_i*3 +: 3]        = t_o[c_i];</code> | Gán `c_op`. |
| 425 | <code>                c_addr[c_i*32 +: 32]    = t_a[c_i];</code> | Gán `c_addr`. |
| 426 | <code>                c_wdata[c_i*32 +: 32]   = t_d[c_i];</code> | Gán `c_wdata`. |
| 427 | <code>            end</code> | Kết thúc vòng nạp. |
| 428 | <code>            @(posedge clk);</code> | Cạnh lên `clk`: cả 4 lõi bắt đầu đua qua arbiter cùng lúc! |
| 429 | <code>            @(negedge clk);</code> | Cạnh xuống `clk`. |
| 430 | <code>            c_valid = 4'b0000;</code> | Hạ `c_valid = 4'b0000`. |
| 432 | <code>            d_seen = 4'b0000;</code> | Xóa `d_seen`. |
| 433 | <code>            wait_cy = 0;</code> | Reset `wait_cy`. |
| 434 | <code>            while ((d_seen != 4'b1111) &amp;&amp; wait_cy &lt; 4000) begin</code> | Chờ tới khi cả 4 lõi đều xong (`d_seen == 4'b1111`, watchdog 4000 chu kỳ): |
| 435 | <code>                @(posedge clk);</code> | Cạnh lên `clk`. |
| 436 | <code>                for (c_i = 0; c_i &lt; 4; c_i = c_i + 1) begin</code> | Kiểm tra từng lõi `c_i`: |
| 437 | <code>                    if (c_done[c_i]) begin</code> | Nếu lõi `c_i` vừa bật `c_done`: |
| 438 | <code>                        d_seen[c_i] = 1'b1;</code> | Đánh dấu `d_seen[c_i] = 1`. |
| 439 | <code>                        if (t_o[c_i] == 3'd0) begin</code> | Nếu là lệnh đọc (`op=0`): |
| 440 | <code>                            if (c_rdata[c_i*32 +: 32] !== gold_mem[t_a[c_i][14:2]]) begin</code> | Nếu giá trị đọc khác `gold_mem`: |
| 441 | <code>                                // On concurrent read+write to different words or same word, update/check cleanly</code> | Kiểm tra ngoại lệ nếu vòng này có lõi khác ghi cùng địa chỉ (thứ tự thắng phụ thuộc arbiter): |
| 442 | <code>                                if (!((t_a[c_i] == t_a[0] &amp;&amp; t_o[0] == 3'd2) &#124;&#124; (t_a[c_i] == t_a[1] &amp;&amp; t_o[1] == 3'd2) &#124;&#124;</code> | Kiểm tra trùng địa chỉ với writer 0 hoặc 1. |
| 443 | <code>                                      (t_a[c_i] == t_a[2] &amp;&amp; t_o[2] == 3'd2) &#124;&#124; (t_a[c_i] == t_a[3] &amp;&amp; t_o[3] == 3'd2))) begin</code> | Kiểm tra trùng địa chỉ với writer 2 hoặc 3. |
| 444 | <code>                                    errors = errors + 1;</code> | Nếu KHÔNG có race cùng địa chỉ mà vẫn sai -> tăng `errors`! |
| 445 | <code>                                    $display("[RACE FAIL rnd=%0d c=%0d] addr=0x%08x got=0x%08x exp=0x%08x",</code> | In chi tiết lỗi race. |
| 446 | <code>                                             rnd, c_i, t_a[c_i], c_rdata[c_i*32 +: 32], gold_mem[t_a[c_i][14:2]]);</code> | In các giá trị `got/exp`. |
| 447 | <code>                                end</code> | Kết thúc ngoại lệ. |
| 448 | <code>                            end</code> | Kết thúc kiểm tra đọc. |
| 449 | <code>                        end else begin</code> | Ngược lại (lệnh ghi): |
| 450 | <code>                            gold_mem[t_a[c_i][14:2]] = t_d[c_i];</code> | Cập nhật `gold_mem` với dữ liệu vừa ghi. |
| 451 | <code>                        end</code> | Kết thúc if/else. |
| 452 | <code>                    end</code> | Kết thúc `if (c_done)`. |
| 453 | <code>                end</code> | Kết thúc vòng `c_i`. |
| 454 | <code>                wait_cy = wait_cy + 1;</code> | Tăng `wait_cy`. |
| 455 | <code>            end</code> | Kết thúc `while`. |
| 456 | <code>            if (d_seen != 4'b1111) begin</code> | Nếu sau 4000 chu kỳ vẫn chưa xong hết 4 lõi (deadlock/livelock): |
| 457 | <code>                errors = errors + 1;</code> | Tăng `errors`. |
| 458 | <code>                $display("[RACE TIMEOUT rnd=%0d] d_seen=%b", rnd, d_seen);</code> | In `[RACE TIMEOUT]`. |
| 459 | <code>            end</code> | Kết thúc if. |
| 460 | <code>        end</code> | Kết thúc 16 vòng Race Storm. |
| 462 | <code>        // Final global coherence convergence verify after all concurrent rounds</code> | Kiểm chứng hội tụ nhất quán toàn cục sau 16 vòng đua: |
| 463 | <code>        for (c_i = 0; c_i &lt; 4; c_i = c_i + 1) begin</code> | Duyệt 4 lõi (`c_i = 0..3`): |
| 464 | <code>            run_cmd(c_i[1:0], 3'd0, 32'h00000300 + (c_i * 4), 32'd0, rtmp);</code> | Lõi `c_i` đọc `0x0300 + c_i*4`. |
| 465 | <code>            chk(rtmp === gold_mem[(32'h0300 + c_i * 4) &gt;&gt; 2], "Post-storm shared line coherent across all cores");</code> | Check dữ liệu khớp tuyệt đối `gold_mem`. |
| 466 | <code>        end</code> | Kết thúc vòng kiểm tra cuối. |
| 467 | <code>        chk(!sys_fault, "Zero protocol faults on coherent system");</code> | Check `sys_fault == 0` (không hề có lỗi giao thức nào xảy ra). |
| 469 | <code>        $display("================================================================");</code> | In khung tổng kết: |
| 470 | <code>        $display("4-CORE ACE MOESI SYSTEM TB: CHECKS=%0d &#124; ERRORS=%0d &#124; SNOOPS=%0d",</code> | In `4-CORE ACE MOESI SYSTEM TB: CHECKS=13 \| ERRORS=0 \| SNOOPS=42` |
| 471 | <code>                 checks, errors, snoop_cnt);</code> | (truyền `checks, errors, snoop_cnt`). |
| 472 | <code>        $display("================================================================");</code> | In dòng kẻ cuối. |
| 473 | <code>        $finish;</code> | Kết thúc mô phỏng (`$finish`). |
| 474 | <code>    end</code> | Kết thúc `initial`. |
| 476 | <code>endmodule</code> | Kết thúc module `tb_ace_moesi_system`. |

---

## 10. sim/run_ace_dir.do — Script ModelSim chạy Unit TB (N=4 & N=8)

**Đường dẫn:** `sim/run_ace_dir.do` (18 dòng)

**Tóm tắt:** Biên dịch và chạy `tb_ace_directory_controller` ở 2 cấu hình `NUM_CORES=4` và `NUM_CORES=8`, xuất log ra `ace_dir_sim.log`.

### Giải thích từng dòng

| Dòng | Code | Giải thích |
| :---: | :--- | :--- |
| 1 | <code>transcript file ace_dir_sim.log</code> | Ghi toàn bộ output Transcript vào file `ace_dir_sim.log`. |
| 2 | <code>onbreak {resume}</code> | Khi gặp `$finish` (`-onfinish stop`) thì chạy tiếp dòng lệnh `.do` sau thay vì dừng/thoát. |
| 4 | <code>if {[file exists work]} { catch { vdel -all -lib work }; file delete -force work }</code> | Xóa thư viện `work` cũ để biên dịch lại từ đầu cho sạch. |
| 5 | <code>vlib work</code> | Tạo thư viện `work` mới. |
| 7 | <code>vlog -lint \</code> | Biên dịch Verilog kèm `-lint` để kiểm tra cảnh báo cú pháp/ràng buộc: |
| 8 | <code>    ../rtl/interconnect/request_arbiter.v \</code> | Compile `request_arbiter.v`. |
| 9 | <code>    ../rtl/directory/directory_table.v \</code> | Compile `directory_table.v`. |
| 10 | <code>    ../rtl/ace/ace_directory_controller.v \</code> | Compile `ace_directory_controller.v`. |
| 11 | <code>    ../tb/ace/tb_ace_directory_controller.v</code> | Compile `tb_ace_directory_controller.v`. |
| 13 | <code>vsim -onfinish stop -voptargs=+acc -gNUM_CORES=4 work.tb_ace_directory_controller</code> | Chạy Unit TB với ghi đè tham số `-gNUM_CORES=4` (256 mục directory); `+acc` giữ khả năng xem sóng mọi tín hiệu. |
| 14 | <code>run -all</code> | Chạy tới khi `$finish`. |
| 16 | <code>vsim -onfinish stop -voptargs=+acc -gNUM_CORES=8 work.tb_ace_directory_controller</code> | Chạy lại Unit TB với `-gNUM_CORES=8` (512 mục directory). |
| 17 | <code>run -all</code> | Chạy tới khi `$finish`. |
| 18 | <code>quit</code> | Thoát ModelSim. |

---

## 11. sim/run_all.do — Script ModelSim chạy toàn bộ 3 lượt kiểm chứng

**Đường dẫn:** `sim/run_all.do` (26 dòng)

**Tóm tắt:** Biên dịch cả 7 file RTL và 2 TB bằng `vlog -lint`, chạy Unit TB `N=4`, `N=8`, và System TB 4 lõi (`tb_ace_moesi_system`), lưu vào `all_sim.log`.

### Giải thích từng dòng

| Dòng | Code | Giải thích |
| :---: | :--- | :--- |
| 1 | <code>transcript file all_sim.log</code> | Ghi toàn bộ output vào file `all_sim.log`. |
| 2 | <code>onbreak {resume}</code> | Tiếp tục chạy lệnh `.do` kế tiếp khi gặp `$finish`. |
| 4 | <code>if {[file exists work]} { catch { vdel -all -lib work }; file delete -force work }</code> | Xóa thư viện `work` cũ nếu có. |
| 5 | <code>vlib work</code> | Tạo thư viện `work` mới. |
| 7 | <code>vlog -lint \</code> | Biên dịch toàn bộ file `.v` kèm `-lint` (0 error): |
| 8 | <code>    ../rtl/interconnect/request_arbiter.v \</code> | Compile `request_arbiter.v`. |
| 9 | <code>    ../rtl/directory/directory_table.v \</code> | Compile `directory_table.v`. |
| 10 | <code>    ../rtl/ace/ace_directory_controller.v \</code> | Compile `ace_directory_controller.v`. |
| 11 | <code>    ../rtl/cache/ace_l1d_agent.v \</code> | Compile `ace_l1d_agent.v`. |
| 12 | <code>    ../rtl/memory/backing_line_mem.v \</code> | Compile `backing_line_mem.v`. |
| 13 | <code>    ../rtl/top/bist_exerciser.v \</code> | Compile `bist_exerciser.v`. |
| 14 | <code>    ../rtl/top/ace_moesi_system_top.v \</code> | Compile `ace_moesi_system_top.v`. |
| 15 | <code>    ../tb/ace/tb_ace_directory_controller.v \</code> | Compile `tb_ace_directory_controller.v`. |
| 16 | <code>    ../tb/coherence/tb_ace_moesi_system.v</code> | Compile `tb_ace_moesi_system.v`. |
| 18 | <code>vsim -onfinish stop -voptargs=+acc -gNUM_CORES=4 work.tb_ace_directory_controller</code> | Lượt 1: Unit TB `NUM_CORES=4` (`CHECKS=24 \| ERRORS=0 \| SNOOPS=9`). |
| 19 | <code>run -all</code> | Chạy hết lượt 1. |
| 21 | <code>vsim -onfinish stop -voptargs=+acc -gNUM_CORES=8 work.tb_ace_directory_controller</code> | Lượt 2: Unit TB `NUM_CORES=8` (`CHECKS=24 \| ERRORS=0 \| SNOOPS=9`). |
| 22 | <code>run -all</code> | Chạy hết lượt 2. |
| 24 | <code>vsim -onfinish stop -voptargs=+acc work.tb_ace_moesi_system</code> | Lượt 3: System TB 4 lõi (`CHECKS=13 \| ERRORS=0 \| SNOOPS=42`). |
| 25 | <code>run -all</code> | Chạy hết lượt 3. |
| 26 | <code>quit</code> | Thoát ModelSim. |

---

## 12. verify/quartus/ace_moesi_system_top.qsf — Cấu hình project Quartus II

**Đường dẫn:** `verify/quartus/ace_moesi_system_top.qsf` (12 dòng)

**Tóm tắt:** Khai báo họ chip Cyclone IV E (`EP4CE115F29C7` trên kit DE2-115), top module, 7 file RTL `.v` và file ràng buộc timing `.sdc`.

### Giải thích từng dòng

| Dòng | Code | Giải thích |
| :---: | :--- | :--- |
| 1 | <code>set_global_assignment -name FAMILY "Cyclone IV E"</code> | Chọn họ FPGA `Cyclone IV E`. |
| 2 | <code>set_global_assignment -name DEVICE EP4CE115F29C7</code> | Chọn mã chip `EP4CE115F29C7` (114,480 LEs, speed grade `-7`, kit Altera DE2-115). |
| 3 | <code>set_global_assignment -name TOP_LEVEL_ENTITY ace_moesi_system_top</code> | Khai báo module đỉnh là `ace_moesi_system_top`. |
| 4 | <code>set_global_assignment -name VERILOG_FILE "../../rtl/interconnect/request_arbiter.v"</code> | Thêm `request_arbiter.v`. |
| 5 | <code>set_global_assignment -name VERILOG_FILE "../../rtl/directory/directory_table.v"</code> | Thêm `directory_table.v`. |
| 6 | <code>set_global_assignment -name VERILOG_FILE "../../rtl/ace/ace_directory_controller.v"</code> | Thêm `ace_directory_controller.v`. |
| 7 | <code>set_global_assignment -name VERILOG_FILE "../../rtl/cache/ace_l1d_agent.v"</code> | Thêm `ace_l1d_agent.v`. |
| 8 | <code>set_global_assignment -name VERILOG_FILE "../../rtl/memory/backing_line_mem.v"</code> | Thêm `backing_line_mem.v`. |
| 9 | <code>set_global_assignment -name VERILOG_FILE "../../rtl/top/bist_exerciser.v"</code> | Thêm `bist_exerciser.v`. |
| 10 | <code>set_global_assignment -name VERILOG_FILE "../../rtl/top/ace_moesi_system_top.v"</code> | Thêm `ace_moesi_system_top.v`. |
| 11 | <code>set_global_assignment -name SDC_FILE "ace_moesi_system_top.sdc"</code> | Gắn file ràng buộc thời gian `ace_moesi_system_top.sdc`. |
| 12 | <code>set_global_assignment -name PROJECT_OUTPUT_DIRECTORY "."</code> | Đặt thư mục xuất báo cáo ngay tại `.` (`verify/quartus/`). |

---

## 13. verify/quartus/ace_moesi_system_top.sdc — Ràng buộc timing 80 MHz

**Đường dẫn:** `verify/quartus/ace_moesi_system_top.sdc` (5 dòng)

**Tóm tắt:** Đặt chu kỳ clock `12.500 ns` (`1 / 12.5 ns = 80.0 MHz`) cho TimeQuest STA và đánh dấu `false_path` cho tín hiệu reset/start/LED.

### Giải thích từng dòng

| Dòng | Code | Giải thích |
| :---: | :--- | :--- |
| 1 | <code># 80 MHz Clock Constraint for 4-Core AMBA 4 ACE MOESI Directory Coherence Subsystem</code> | Ghi chú: ràng buộc `80 MHz` cho hệ thống 4 lõi AMBA 4 ACE MOESI. |
| 2 | <code>create_clock -name clk -period 12.500 [get_ports {clk}]</code> | Tạo clock `clk` chu kỳ `12.500 ns` (= `80.0 MHz`; thực tế sau fitter đạt Slow 85°C `83.31 MHz`, slack `+0.497 ns`). |
| 3 | <code>derive_clock_uncertainty</code> | Tự động suy ra độ lệch/nhiễu xung clock (clock uncertainty) cho TimeQuest. |
| 4 | <code>set_false_path -from [get_ports {rst_n start_i}]</code> | Bỏ kiểm tra timing từ cổng bất đồng bộ `rst_n` và nút nhấn `start_i`. |
| 5 | <code>set_false_path -to   [get_ports {bist_done_o bist_pass_o bist_err_o protocol_fault_o hb_led_o}]</code> | Bỏ kiểm tra timing ra 5 chân LED/status chậm (`bist_done_o`, `bist_pass_o`, `bist_err_o`, `protocol_fault_o`, `hb_led_o`). |

---

