# Benchmark trên Kria KV260 (`xck26-sfvc784-2LV-c`)

Tài liệu này tổng hợp kết quả triển khai Out-of-Context (OOC) của hai biến thể 0-BRAM (`aead_top_dsp` và `aead_top_nodsp`), kết quả toàn SoC ở 250 MHz và 300 MHz, cùng phép đo trên board Kria KV260 thật. Dữ liệu thô của hai lần chạy OOC nằm trong [results.csv](results.csv).

## Phương pháp đo OOC

Mỗi biến thể được triển khai bằng Vivado 2025.2 ở chế độ non-project qua [script/vivado_ooc_impl.tcl](../../script/vivado_ooc_impl.tcl): `synth_design -mode out_of_context`, tiếp theo là `opt_design`, `place_design`, `phys_opt_design` và `route_design`. Script [script/run_vivado_kv260.py](../../script/run_vivado_kv260.py) điều phối quá trình chạy trên `xck26-sfvc784-2LV-c` với chu kỳ khởi đầu 3.333 ns (300.030 MHz) và kiểm tra đồng thời điều kiện đóng timing lẫn ràng buộc tài nguyên:

- Sau route phải đạt `WNS >= +0.050 ns` và `WHS >= 0.000 ns`.
- Biến thể `dsp` phải đạt đúng `40 DSP48E2`, `0 RAMB36`, `0 RAMB18`, `0 URAM` (cờ `-max_bram 0 -max_uram 0`) và đóng ở mức từ 300 MHz trở lên.
- Biến thể `nodsp` phải đạt đúng `0 DSP`, `0 RAMB36`, `0 RAMB18`, `0 URAM` (cờ `-max_dsp 0 -max_bram 0 -max_uram 0`).

Thông lượng tính trực tiếp từ xung nhịp đã đóng (`Target_MHz`):

`Gbps = 128 bit x Target_MHz / (Chu kỳ / 16 B) / 1000`

Giá trị `Fmax_est = 1000 / (chu kỳ - WNS)` lấy từ `summary.json` của từng lần chạy chỉ dùng để tham khảo biên độ còn dư.

## Kết quả post-route OOC

| Biến thể | Top RTL | CLB | LUT | LUTRAM | FF | RAMB36 | RAMB18 | DSP48E2 | URAM | Target MHz | WNS ns | WHS ns | Fmax ước lượng (MHz) | Chu kỳ / 16 B | Thông lượng (Gbps) | Mbps / CLB | Báo cáo |
|---|---|---:|---:|---:|---:|---:|---:|---:|---:|---:|---:|---:|---:|---:|---:|---:|---|
| `dsp` | `aead_top_dsp` | 2,331 | 11,524 | 382 | 16,252 | 0 | 0 | 40 | 0 | 300.030 | +0.188 | +0.064 | 317.965 | 1.25 | 30.723 | 13.180 | [utilization](../../build/vivado_ooc/xck26-sfvc784-2LV-c/dsp/attempt_01_T3.333ns_1/utilization.rpt), [utilization_hier](../../build/vivado_ooc/xck26-sfvc784-2LV-c/dsp/attempt_01_T3.333ns_1/utilization_hier.rpt), [timing_summary](../../build/vivado_ooc/xck26-sfvc784-2LV-c/dsp/attempt_01_T3.333ns_1/timing_summary.rpt), [timing_paths](../../build/vivado_ooc/xck26-sfvc784-2LV-c/dsp/attempt_01_T3.333ns_1/timing_paths.rpt), [metrics](../../build/vivado_ooc/xck26-sfvc784-2LV-c/dsp/attempt_01_T3.333ns_1/metrics.txt) |
| `nodsp` | `aead_top_nodsp` | 1,455 | 6,382 | 260 | 6,637 | 0 | 0 | 0 | 0 | 235.960 | +0.112 | +0.043 | 242.365 | 10.00 | 3.020 | 2.076 | [utilization](../../build/vivado_ooc/xck26-sfvc784-2LV-c/nodsp/attempt_02_T4.238ns/utilization.rpt), [utilization_hier](../../build/vivado_ooc/xck26-sfvc784-2LV-c/nodsp/attempt_02_T4.238ns/utilization_hier.rpt), [timing_summary](../../build/vivado_ooc/xck26-sfvc784-2LV-c/nodsp/attempt_02_T4.238ns/timing_summary.rpt), [timing_paths](../../build/vivado_ooc/xck26-sfvc784-2LV-c/nodsp/attempt_02_T4.238ns/timing_paths.rpt), [metrics](../../build/vivado_ooc/xck26-sfvc784-2LV-c/nodsp/attempt_02_T4.238ns/metrics.txt) |

Nhờ chuyển bộ nhân Poly1305 sang mảng 5x8 radix `2^17` khai thác cổng `27s x 18s` của `DSP48E2`, `aead_top_dsp` giảm từ 64 DSP xuống 40 DSP nhưng vẫn tăng thông lượng lên 30.723 Gbps ở 300.030 MHz. Hiệu suất trên mỗi DSP đạt `30.723 / 40 = 0.768 Gbps/DSP`, cao hơn mức `0.458 Gbps/DSP` của cấu hình 64 DSP trước đây. Với `aead_top_nodsp`, toàn bộ lõi không dùng DSP hay BRAM, chiếm 1,455 CLB và đạt 3.020 Gbps ở 235.960 MHz.

So với số liệu tham chiếu trong [tài liệu tham khảo](../references.md) của Serrano et al. (2022) (948 Mbps, 3,034 Slice ở 166 MHz trên Virtex-7 XC7VX485T), cần lưu ý khác biệt họ FPGA (UltraScale+ dùng CLB 8 LUT so với Slice 4 LUT của 7-Series); trên Kria XCK26, `aead_top_dsp` đạt 30.723 Gbps và 13.180 Mbps/CLB, còn `aead_top_nodsp` đạt 3.020 Gbps và 2.076 Mbps/CLB.

## Đường găng post-route OOC

Điểm đầu, điểm cuối và trễ đường dữ liệu lấy trực tiếp từ `metrics.txt` của lượt đóng timing tốt nhất:

| Biến thể | Chu kỳ (ns) | WNS (ns) | Điểm đầu | Điểm cuối | Trễ đường dữ liệu (ns) | Báo cáo |
|---|---:|---:|---|---|---:|---|
| `dsp` | 3.333 | +0.188 | `u_dma/g_dsp.u_engine/r_state_reg[0]/C` | `u_dma/g_dsp.u_engine/u_chacha/g_round[1].g_later.u_round/g_qr[2].u_qr/g_s4.r3_c_reg[7]/CE` | 3.017 | [timing_paths](../../build/vivado_ooc/xck26-sfvc784-2LV-c/dsp/attempt_01_T3.333ns_1/timing_paths.rpt) |
| `nodsp` | 4.238 | +0.112 | `u_dma/g_nodsp.u_engine/u_cipher/r_issue_reg[2]_rep__0/C` | `u_dma/g_nodsp.u_engine/u_cipher/g_qr[1].u_qr/g_s2.r_b_reg[11]/D` | 4.123 | [timing_paths](../../build/vivado_ooc/xck26-sfvc784-2LV-c/nodsp/attempt_02_T4.238ns/timing_paths.rpt) |

## Kết quả toàn SoC trên KV260 (250 MHz và 300 MHz)

Block design [vivado/kv260_dma_bd.tcl](../../vivado/kv260_dma_bd.tcl) tích hợp `aead_top_dsp` cùng `axi_dma` 128 bit (Simple Mode, Dual-HP `S_AXI_HP0_FPD` và `S_AXI_HP1_FPD`, burst 256, `c_sg_length_width = 23`), `axi_smc_ctrl` và `zynq_ultra_ps_e` 3.5. Script ghi đè IOPLL của PS (`FBDIV = 90`, `DIV2 = 1`, tần số IOPLL = 1500 MHz) và đặt `PL0 DIVISOR0 = 6` cho 250 MHz hoặc `DIVISOR0 = 5` cho 300 MHz.

| Chỉ tiêu | Bản 250 MHz | Bản 300 MHz |
|---|---|---|
| Chu kỳ `clk_pl_0` | 4.000 ns (250.000 MHz) | 3.333 ns (300.030 MHz; BD 299.997 MHz) |
| WNS post-route | +0.137 ns | +0.036 ns |
| WHS post-route | +0.010 ns | +0.010 ns |
| CLB | 2,760 (18.85%) | 2,710 (18.51%) |
| LUT | 14,734 (12.58%) | 14,759 (12.60%) |
| FF | 20,828 (8.89%) | 20,842 (8.90%) |
| DSP48E2 | 40 (3.21%) | 40 (3.21%) |
| BRAM Tile toàn hệ thống | 17 (11.81%) | 17 (11.81%) |
| BRAM trong lõi AEAD (`aead_dma_0`) | 0 (0.00%) | 0 (0.00%) |
| URAM | 0 (0.00%) | 0 (0.00%) |
| Báo cáo | [clocks](../../build/kv260_impl_250mhz/clocks.rpt), [timing](../../build/kv260_impl_250mhz/timing_summary.rpt), [utilization](../../build/kv260_impl_250mhz/utilization.rpt) | [clocks](../../build/kv260_impl/clocks.rpt), [timing](../../build/kv260_impl/timing_summary.rpt), [utilization](../../build/kv260_impl/utilization.rpt), [aead_core](../../build/kv260_impl/aead_core_utilization.rpt) |

Toàn bộ 17 BRAM Tile (16 `RAMB36E2` và 2 `RAMB18E2`) thuộc về `axi_dma_0` và hạ tầng interconnect của hệ thống; báo cáo tổng hợp riêng cho `SOC_top_aead_dma_0_0` xác nhận 0 BRAM và đúng 40 DSP48E2.

## Đo thật trên board Kria KV260

Phép đo thực hiện trên board Kria KV260 (`SMK-K26 Rev1/B/A`) với bitstream bản 40 DSP nạp qua FPGA Manager và host [software/aead_dma.c](../../software/aead_dma.c). Trên hệ điều hành Linux đang chạy, `iopll` cố định ở 999,999,990 Hz, nên bộ chia nguyên 4 cho xung nhịp `fclk0 = 249,999,998 Hz` (250 MHz), nằm an toàn dưới giới hạn STA 300 MHz. Bộ chia 3 sẽ đẩy `fclk0` lên 333.3 MHz, vượt giới hạn STA 300 MHz nên không dùng.

### Kiểm tra chức năng và round-trip

- Lệnh `sudo ./aead_dma` cho kết quả: `RFC8439 Enc=PASS | Dec=PASS (AUTH=1) | Tamper=PASS`.
- Kiểm tra round-trip cho cả 8 kích thước (`64 B`, `256 B`, `1,024 B`, `4,096 B`, `16,384 B`, `65,536 B`, `262,144 B`, `1,000,000 B`) đều PASS ở cả ba tiêu chí: khớp plaintext, `AUTH=1` và từ chối bản tin bị sửa đổi (tamper), với 0 lỗi trong log kernel.

### Thông lượng đo thực tế ở 250 MHz

Lệnh đo là `sudo ./aead_dma <pl_len> <iters>`, mã hóa với AAD 16 B. Trần lý thuyết của lõi ở 250 MHz (1.25 chu kỳ / 16 B) là `128 bit x 250 MHz / 1.25 = 25.600 Gbps` (3,200.00 MB/s).

| Payload (B) | Số vòng lặp | Thời gian (ms) | MB/s | Gbps |
|---:|---:|---:|---:|---:|
| 64 | 2000 | 5.290 | 24.19 | 0.194 |
| 256 | 2000 | 6.108 | 83.82 | 0.671 |
| 1,024 | 1500 | 5.614 | 273.59 | 2.189 |
| 4,096 | 1000 | 5.048 | 811.35 | 6.491 |
| 16,384 | 500 | 4.478 | 1,829.19 | 14.634 |
| 65,536 | 300 | 7.304 | 2,691.76 | 21.534 |
| 262,144 | 150 | 13.587 | 2,894.13 | 23.153 |
| 1,000,000 | 100 | 31.730 | 3,151.58 | 25.213 |

Ở payload 1,000,000 B, thông lượng thực tế đạt 25.213 Gbps (3,151.58 MB/s), bằng 98.5% trần lý thuyết 25.600 Gbps của lõi ở 250 MHz.
