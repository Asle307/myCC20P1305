# Tích hợp SoC KV260 với AXI-DMA 128 bit

Trên board Kria KV260 (`xck26-sfvc784-2LV-c`), block design [vivado/kv260_dma_bd.tcl](../../vivado/kv260_dma_bd.tcl) ghép lõi `aead_top_dsp` (16 `cc20_qr` với `STAGES=4`, 40 `DSP48E2`, 8 stripe $r^8$, 0 BRAM trong lõi) với AXI DMA 128 bit, điều khiển từ host qua driver Linux UIO [software/aead_dma.c](../../software/aead_dma.c).

## Block design và ghi đè xung nhịp IOPLL

Script tạo project `kv260_dma` trong `build/kv260_dma_project/` cho part `xck26-sfvc784-2LV-c`, nạp toàn bộ 14 file RTL tổng hợp được từ 4 thư mục con `rtl/{chacha20,poly1305,aead,top}/` (không gồm `dv/common/xilinx_sim_prims.v`), rồi dựng block design `SOC_top` với năm khối:

| Khối | IP hoặc module | Cấu hình chính |
|---|---|---|
| `zynq_ultra_ps_e_0` | `zynq_ultra_ps_e` 3.5 | `M_AXI_HPM0_FPD` cho điều khiển, `S_AXI_HP0_FPD` và `S_AXI_HP1_FPD` rộng 128 bit, DDR High `0x8_0000_0000`, `pl_clk0` từ IOPLL (mặc định 250 MHz, chọn trong `1..300` MHz) |
| `axi_dma_0` | `axi_dma` 7.1 | Simple Mode (`c_include_sg = 0`), MM2S và S2MM rộng 128 bit, `c_mm2s_burst_size = 256`, `c_s2mm_burst_size = 256`, `c_sg_length_width = 23`, `c_addr_width = 64` |
| `aead_dma_0` | module `aead_top_dsp` | Cổng AXI4-Lite `s_axi`, luồng vào `s_axis`, luồng ra `m_axis`, mỗi luồng 128 bit |
| `axi_smc_ctrl` | `smartconnect` 1.0 | `NUM_SI = 1`, `NUM_MI = 2`, chỉ phục vụ đường điều khiển |
| `rst_ps8_200M` | `proc_sys_reset` 5.0 | Nhận `pl_resetn0`, cấp `peripheral_aresetn` |

Với burst 256 beat x 16 byte, mỗi burst dài 4 KB, bằng giới hạn của AXI4. Thanh ghi LENGTH rộng 23 bit nên một lệnh DMA truyền tối đa 8 MB.

Để tạo chính xác xung nhịp `250 MHz` và `300 MHz` trên `zynq_ultra_ps_e` 3.5, script bật `CONFIG.PSU__OVERRIDE__BASIC_CLOCK = 1` và đặt trực tiếp bộ nhân/chia IOPLL: `IOPLL_CTRL__FBDIV = 90`, `IOPLL_CTRL__DIV2 = 1` (tạo IOPLL = 1500 MHz), kèm `PL0_REF_CTRL__DIVISOR0 = round(1500.0 / target_mhz)` (`6` cho 250 MHz, `5` cho 300 MHz) và `DIVISOR1 = 1`. Các bộ chia phụ của PS (`IOPLL_TO_FPD = 3`, `PCAP = 8`, `LPD_LSBUS = 15`, `DBG_LPD = 6`, `AMS_REF = 30`) được chỉnh tương ứng theo mốc 1500 MHz. Sau `validate_bd_design`, script kiểm tra `CONFIG.FREQ_HZ` trên chân `pl_clk0` phải khớp mục tiêu trong sai số 1 MHz.

Các kết nối dữ liệu đi thẳng, không qua SmartConnect bộ nhớ dùng chung:

| Từ | Tới |
|---|---|
| `zynq_ultra_ps_e_0/M_AXI_HPM0_FPD` | `axi_smc_ctrl/S00_AXI` |
| `axi_smc_ctrl/M00_AXI` | `axi_dma_0/S_AXI_LITE` |
| `axi_smc_ctrl/M01_AXI` | `aead_dma_0/s_axi` |
| `axi_dma_0/M_AXIS_MM2S` | `aead_dma_0/s_axis` |
| `aead_dma_0/m_axis` | `axi_dma_0/S_AXIS_S2MM` |
| `axi_dma_0/M_AXI_MM2S` | `zynq_ultra_ps_e_0/S_AXI_HP0_FPD` |
| `axi_dma_0/M_AXI_S2MM` | `zynq_ultra_ps_e_0/S_AXI_HP1_FPD` |

MM2S chỉ đọc qua HP0 và S2MM chỉ ghi qua HP1, nên hai kênh không tranh chấp cùng một cổng bộ nhớ. Luồng AXI4-Stream nối trực tiếp giữa DMA và `aead_dma_0`.

Mọi khối trong PL dùng chung `pl_clk0`: `maxihpm0_fpd_aclk`, `saxihp0_fpd_aclk`, `saxihp1_fpd_aclk`, `axi_smc_ctrl/aclk`, ba clock của `axi_dma_0` và `aead_dma_0/i_clk`. Reset của SmartConnect, DMA và `aead_dma_0/i_rst_n` đều lấy từ `rst_ps8_200M/peripheral_aresetn`.

## Bản đồ địa chỉ

| Vùng | Địa chỉ cơ sở | Kích thước | Ghi chú |
|---|---|---|---|
| AEAD CSR (`aead_dma_0/s_axi/reg0`) | `0xA000_0000` | 4 KB | Do script gán tường minh |
| AXI-DMA (`axi_dma_0/S_AXI_LITE/Reg`) | `0xA001_0000` | 64 KB | Do script gán tường minh |
| DDR High | `0x8_0000_0000` | 2 GB (`0x8000_0000`) | Cả `axi_dma_0/Data_MM2S` (qua HP0) lẫn `axi_dma_0/Data_S2MM` (qua HP1) đều thấy |

Sau hai lệnh gán tường minh, script gọi `assign_bd_address`, rồi với từng kênh MM2S và S2MM kiểm tra segment `HP0_DDR_HIGH` hoặc `HP1_DDR_HIGH`. Segment nào còn bị loại trừ thì được đưa vào lại, và segment nào chưa tồn tại thì được gán với offset `0x0000000800000000`, range `0x0000000080000000`.

Thanh ghi của lõi AEAD (offset byte từ `0xA000_0000`):

| Offset | Thanh ghi | Nội dung |
|---|---|---|
| `0x00` | CTRL | bit 0 START, bit 1 ENC (1 là mã hóa), bit 2 SOFT_RST |
| `0x04` | STAT | bit 0 BUSY, bit 1 DONE, bit 2 AUTH_OK, bit 3 ERR_FRAME |
| `0x08` | AAD_LEN | Độ dài AAD tính bằng byte |
| `0x0C` | PL_LEN | Độ dài payload tính bằng byte |
| `0x10` đến `0x2C` | KEY0 đến KEY7 | Khóa 256 bit, 8 từ 32 bit |
| `0x30` đến `0x38` | NONCE0 đến NONCE2 | Nonce 96 bit, 3 từ 32 bit |

Testbench `dv/top/tb_aead_dma.v` kiểm tra START xóa các cờ STAT dính (`DONE`, `AUTH_OK`, `ERR_FRAME`) và `BUSY` lên 1 ngay sau START.

Thanh ghi AXI-DMA Simple Mode theo PG021 (offset byte từ `0xA001_0000`, host dùng chỉ số từ 32 bit):

| Offset | Chỉ số từ | Thanh ghi |
|---|---|---|
| `0x00` | 0 | `MM2S_DMACR` |
| `0x04` | 1 | `MM2S_DMASR` |
| `0x18` | 6 | `MM2S_SA` |
| `0x1C` | 7 | `MM2S_SA_MSB` |
| `0x28` | 10 | `MM2S_LENGTH` |
| `0x30` | 12 | `S2MM_DMACR` |
| `0x34` | 13 | `S2MM_DMASR` |
| `0x48` | 18 | `S2MM_DA` |
| `0x4C` | 19 | `S2MM_DA_MSB` |
| `0x58` | 22 | `S2MM_LENGTH` |

Các mặt nạ bit mà host dùng:

| Macro | Giá trị | Ý nghĩa |
|---|---|---|
| `DMA_CR_RS` | `1 << 0` | Run/Stop, 1 là chạy |
| `DMA_CR_RESET` | `1 << 2` | Soft reset, tự xóa |
| `DMA_SR_HALTED` | `1 << 0` | Kênh đang halted |
| `DMA_SR_IDLE` | `1 << 1` | Kênh idle, tức truyền xong |
| `DMA_SR_ERR_MASK` | `0x0000_0770` | DMAIntErr, SlvErr, DecErr và các lỗi SG |
| `DMA_SR_IRQ_ALL` | `0x0000_7000` | IOC_Irq, Dly_Irq, Err_Irq (W1C) |

## Kết quả implementation toàn SoC

Cả hai cấu hình 250 MHz và 300 MHz đều đóng timing post-route trên `xck26-sfvc784-2LV-c`:

| Chỉ tiêu | 250 MHz (`4.000 ns`) | 300 MHz (`3.333 ns`, BD `299.997 MHz`) |
|---|---|---|
| WNS (setup) | +0.137 ns | +0.036 ns |
| WHS (hold) | +0.010 ns | +0.010 ns |
| CLB | 2,760 (18.85%) | 2,710 (18.51%) |
| LUT | 14,734 (12.58%) | 14,759 (12.60%) |
| FF | 20,828 (8.89%) | 20,842 (8.90%) |
| DSP48E2 | 40 (3.21%) | 40 (3.21%) |
| BRAM Tile toàn hệ thống | 17 (11.81%) | 17 (11.81%) |
| BRAM trong lõi AEAD | 0 (0.00%) | 0 (0.00%) |
| URAM | 0 (0.00%) | 0 (0.00%) |

Đây là số liệu của cả SoC (phần PL gồm DMA, SmartConnect và `aead_top_dsp`); 17 BRAM Tile (16 `RAMB36E2` và 2 `RAMB18E2`) thuộc về `axi_dma_0` và interconnect. Số liệu OOC của riêng hai lõi nằm trong [docs/benchmarks/README.md](../benchmarks/README.md).

## Dựng bitstream

Từ thư mục gốc của repository:

```sh
# Chỉ dựng block design và wrapper (mặc định 250 MHz)
vivado -mode batch -source vivado/kv260_dma_bd.tcl

# Chạy synthesis, implementation và write_bitstream ở 250 MHz hoặc 300 MHz
vivado -mode batch -source vivado/kv260_dma_bd.tcl -tclargs impl 250
vivado -mode batch -source vivado/kv260_dma_bd.tcl -tclargs impl 300
```

Cú pháp đầy đủ là `vivado -mode batch -source vivado/kv260_dma_bd.tcl [-tclargs impl ?target_mhz?]`. Khi có đối số `impl`, script chạy `synth_1` và `impl_1` đến bước `write_bitstream` với 4 job, ghi `clocks.rpt`, `utilization.rpt` và `timing_summary.rpt` vào `build/kv260_impl/`, rồi in dòng `KV260_IMPL_DONE wns_ns=... whs_ns=... bit=...`. Bitstream nằm ở `build/kv260_dma_project/kv260_dma.runs/impl_1/SOC_top_wrapper.bit`.

## Driver UIO trên Linux

`software/aead_dma.c` chạy ở user space, điều khiển trực tiếp thanh ghi qua `mmap`, không dùng ngắt (IRQ tắt, host polling).

### Ánh xạ bộ nhớ

`map_uio()` duyệt `/sys/class/uio/uio*`, đọc file `name` của từng thiết bị và chọn thiết bị có tên khớp, rồi mở `/dev/uioN` với `O_RDWR | O_SYNC` và `mmap` với `MAP_SHARED`. Hai tên được tìm:

| Tên UIO | Kích thước mmap | Nội dung |
|---|---|---|
| `MY_IP` | `0x20000` (128 KB) | AEAD CSR ở `+0x00000`, AXI-DMA ở `+0x10000` |
| `ddr_high` | `0x200000` (2 MB) | Bộ đệm nguồn ở offset 0, bộ đệm đích ở `DST_OFFSET = 0x100000` (mỗi bộ đệm 1 MB) |

`DDR_BASE_PHYS` là `0x0000000800000000`, nên địa chỉ vật lý của bộ đệm nguồn là `0x8_0000_0000` và của bộ đệm đích là `0x8_0010_0000`. Device tree trên board phải khai báo hai thiết bị UIO này; repository không chứa overlay.

### Truy cập DDR

`ddr_copy64()` chép dữ liệu theo từng từ 64 bit (`uint64_t` volatile, phía host đọc ghi qua `memcpy`), phần dư chép từng byte. Khi ghi vào DDR, hàm xóa về 0 các byte từ `n` đến biên 16 byte kế tiếp. Với vùng nhớ `O_SYNC` trên ARM64, vòng lặp theo từng byte rất chậm nên hàm dùng từ 64 bit cho phần lớn dữ liệu.

### Vòng đời thanh ghi PG021

`dma_start()` chạy khi mở thiết bị, theo thứ tự:

1. Ghi `DMA_CR_RESET` vào `MM2S_CR` và `S2MM_CR`, đợi bit RESET về 0 (tối đa 1,000,000 lần đọc).
2. Ghi `DMA_SR_IRQ_ALL` vào `MM2S_SR` và `S2MM_SR` để xóa cờ IRQ cũ (W1C), rồi ghi `DMA_CR_RS` vào hai thanh ghi CR (RS = 1, các bit cho phép ngắt giữ 0).
3. Đợi cả hai kênh thoát khỏi HALTED (tối đa 1,000,000 lần đọc).

Sau `dma_start()`, `fpga_open()` ghi `CTRL_SOFT_RST` vào CTRL của lõi AEAD.

`aead_run()` thực hiện một phiên mã hóa hoặc giải mã. Với `a` và `l` là độ dài AAD và payload làm tròn lên bội số của 16, host tính `in_b = a + l` cộng thêm 16 khi giải mã (thẻ xác thực nằm cuối luồng vào), và `out_b = l` cộng thêm 16 khi mã hóa (thẻ nằm cuối luồng ra). Nếu `in_b` hoặc `out_b` vượt 1 MB thì hàm trả lỗi trước khi chạm thanh ghi. Các bước:

1. Xóa cờ IRQ của hai kênh bằng `DMA_SR_IRQ_ALL`, ghi KEY0 đến KEY7, NONCE0 đến NONCE2, AAD_LEN và PL_LEN.
2. Nếu `out_b` khác 0, cấu hình kênh S2MM trước: `S2MM_DA` và `S2MM_DA_MSB` bằng địa chỉ bộ đệm đích, rồi `S2MM_LENGTH = out_b`. Ghi LENGTH là lệnh khởi động kênh.
3. Ghi `CTRL_START` (kèm `CTRL_ENC` khi mã hóa) vào CTRL của lõi AEAD.
4. Nếu `in_b` khác 0, cấu hình kênh MM2S: `MM2S_SA`, `MM2S_SA_MSB`, rồi `MM2S_LENGTH = in_b`.
5. Polling tối đa 10,000,000 vòng. Mỗi vòng đọc `MM2S_SR`, `S2MM_SR` và STAT. Nếu `(MM2S_SR | S2MM_SR) & DMA_SR_ERR_MASK` khác 0, hàm in `DMA ERR` và trả lỗi. Phiên xong khi STAT.DONE bằng 1 và mỗi kênh đang dùng có bit IDLE (kênh không dùng thì bỏ qua). Hết số vòng mà chưa xong thì hàm in `TIMEOUT` và trả lỗi.

`dma_stop()` chạy khi đóng thiết bị: ghi 0 vào `MM2S_CR` và `S2MM_CR` (RS = 0), rồi đợi cả hai kênh về HALTED (tối đa 1,000,000 lần đọc). Sau đó host gỡ hai vùng `mmap`.

## Chạy và đo trên KV260 thật

Các bước sau giả định board đã chạy Linux với hai thiết bị UIO `MY_IP` và `ddr_high` như trên.

1. Nạp bitstream qua FPGA Manager. Chép bitstream đã chuyển sang định dạng kernel chấp nhận vào `/lib/firmware`, rồi ghi tên file vào `/sys/class/fpga_manager/fpga0/firmware`.
2. Đặt xung nhịp `fclk0` qua `/sys/bus/platform/devices/fclk0/set_rate`. Trên Linux chạy trên board `SMK-K26 Rev1/B/A`, `iopll` chạy ở `999,999,990 Hz`, nên bộ chia 4 cho `249,999,998 Hz` (250 MHz, nằm an toàn dưới giới hạn STA 300 MHz), còn bộ chia 3 sẽ đẩy lên 333.3 MHz (vượt giới hạn STA 300 MHz).
3. Biên dịch driver:

   ```sh
   gcc -O2 -Wall -Wextra -o aead_dma software/aead_dma.c
   ```

4. Chạy kiểm tra chức năng:

   ```sh
   sudo ./aead_dma
   ```

   Chương trình chạy vector RFC 8439 §2.8.2 (key `0x80` đến `0x9f`, AAD 12 byte, thẻ mong đợi `1ae10b594f09e26a7e902ecbd0600691`) qua ba phiên: mã hóa và so khớp thẻ, giải mã và so khớp plaintext với `AUTH_OK = 1`, rồi đảo bit 0 của byte đầu tiên của thẻ và yêu cầu `AUTH_OK = 0`.

5. Chạy benchmark:

   ```sh
   sudo ./aead_dma <bytes> [iters]
   ```

   `iters` mặc định là 1000. Mỗi vòng mã hóa một message với AAD 16 byte và payload `<bytes>` byte, rồi in thời gian tổng cùng tốc độ tính bằng `pl_len * iters / (thời gian * 1e6)` MB/s (1 MB = 10^6 byte). Thời gian đo gồm cả chi phí MMIO và polling của mỗi vòng. Payload lớn nhất mà bộ đệm 1 MB cho phép là 1,048,560 byte.

### Kết quả đo trên KV260 ở 250 MHz

Board: Kria KV260 (`SMK-K26 Rev1/B/A`, `xck26-sfvc784-2LV-c`), xung nhịp thực tế `fclk0 = 249,999,998 Hz`. Kiểm tra chức năng và round-trip cho cả 8 kích thước (`64 B` đến `1,000,000 B`) đều PASS (khớp plaintext, `AUTH=1` và từ chối tamper) với 0 lỗi kernel:

```text
RFC8439 Enc=PASS | Dec=PASS (AUTH=1) | Tamper=PASS
```

Benchmark (`sudo ./aead_dma <pl_len> <iters>`, AAD 16 byte, mã hóa):

| `pl_len` (B) | `iters` | Thời gian (ms) | MB/s | Gbps |
|---:|---:|---:|---:|---:|
| 64 | 2000 | 5.290 | 24.19 | 0.194 |
| 256 | 2000 | 6.108 | 83.82 | 0.671 |
| 1,024 | 1500 | 5.614 | 273.59 | 2.189 |
| 4,096 | 1000 | 5.048 | 811.35 | 6.491 |
| 16,384 | 500 | 4.478 | 1,829.19 | 14.634 |
| 65,536 | 300 | 7.304 | 2,691.76 | 21.534 |
| 262,144 | 150 | 13.587 | 2,894.13 | 23.153 |
| 1,000,000 | 100 | 31.730 | 3,151.58 | 25.213 |

Trần lý thuyết của lõi ở 250 MHz (1.25 chu kỳ / 16 B) là `128 x 250 MHz / 1.25 = 25.600 Gbps` (3,200.00 MB/s). Điểm đo 1,000,000 byte đạt 3,151.58 MB/s (25.213 Gbps), bằng 98.5% trần này. Với message ngắn, thời gian mỗi vòng khoảng 2.6 µs đến 3.1 µs nên tốc độ bị chi phí MMIO và polling của host chi phối, rồi tiến sát trần khi payload tăng lên.
