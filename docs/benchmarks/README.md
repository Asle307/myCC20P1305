# Benchmark Vivado OOC place and route

Bốn biến thể `aead_top_v1_dsp_bram`, `aead_top_v2_dsp_nobram`, `aead_top_v3_nodsp_bram` và `aead_top_v4_nodsp_nobram` được triển khai Out-of-Context (OOC) trên ba FPGA, kèm phép đo trên board Kria KV260. Dữ liệu thô của 12 lần chạy OOC nằm trong [results.csv](results.csv).

## Phương pháp

Mỗi lần chạy dùng Vivado 2025.2 ở chế độ non-project: `synth_design -mode out_of_context`, rồi `opt_design`, `place_design`, `phys_opt_design` và `route_design`, do [script/vivado_ooc_impl.tcl](../../script/vivado_ooc_impl.tcl) thực hiện. [script/run_vivado_12runs.py](../../script/run_vivado_12runs.py) điều phối 12 lần chạy (3 FPGA x 4 biến thể), mỗi lần tối đa 3 lượt, và điều chỉnh chu kỳ xung nhịp giữa các lượt dựa trên WNS của lượt trước. Chu kỳ bắt đầu là 4.000 ns cho XC7V2000T và XC7VX485T, 3.333 ns cho XCK26.

Một lần chạy được coi là đã đóng khi thỏa đồng thời:

- WNS ≥ +0.050 ns và WHS ≥ 0.000 ns sau route.
- Ràng buộc tài nguyên đúng như yêu cầu của biến thể: `-max_dsp 0` cho `v3` và `v4`, `-max_bram 0` cho `v2` và `v4`, `-max_uram 0` cho cả bốn.

Xung nhịp đạt được (cột Target MHz) là xung nhịp của lượt đã đóng, và thông lượng tính từ xung nhịp này:

`Gbps = 128 bit x Target MHz / (Chu kỳ / 16 B) / 1000`

Giá trị Fmax ước lượng `1000 / (chu kỳ - WNS)` chỉ lưu trong `summary.json` của từng lần chạy để tham khảo khi phân tích, còn cột `Gbps` ở bảng dưới tính trực tiếp từ `Target MHz`. Với 7-series, đơn vị diện tích là Slice. Với Kria XCK26 (UltraScale+), đơn vị là CLB, kèm theo số LUT, FF, DSP và BRAM.

## Kết quả post-route của 12 lần chạy

| FPGA | Biến thể | Slice / CLB | LUT | LUTRAM | FF | RAMB36 | RAMB18 | DSP | URAM | Target MHz | WNS ns | WHS ns | Chu kỳ / 16 B | Gbps | Mbps / đơn vị | Báo cáo |
|---|---|---:|---:|---:|---:|---:|---:|---:|---:|---:|---:|---:|---:|---:|---:|---|
| xc7v2000tflg1925-2 | v1_dsp_bram | 4241 | 11897 | 86 | 15127 | 2 | 0 | 64 | 0 | 231.803 | 0.137 | 0.089 | 1.25 | 23.736671 | 5.596951 | [utilization](../../build/vivado_ooc/xc7v2000tflg1925-2/v1_dsp_bram/attempt_03_T4.314ns/utilization.rpt), [utilization_hier](../../build/vivado_ooc/xc7v2000tflg1925-2/v1_dsp_bram/attempt_03_T4.314ns/utilization_hier.rpt), [timing_summary](../../build/vivado_ooc/xc7v2000tflg1925-2/v1_dsp_bram/attempt_03_T4.314ns/timing_summary.rpt), [timing_paths](../../build/vivado_ooc/xc7v2000tflg1925-2/v1_dsp_bram/attempt_03_T4.314ns/timing_paths.rpt), [metrics](../../build/vivado_ooc/xc7v2000tflg1925-2/v1_dsp_bram/attempt_03_T4.314ns/metrics.txt) |
| xc7v2000tflg1925-2 | v2_dsp_nobram | 4272 | 12077 | 258 | 15231 | 0 | 0 | 64 | 0 | 233.209 | 0.114 | 0.090 | 1.25 | 23.880597 | 5.590027 | [utilization](../../build/vivado_ooc/xc7v2000tflg1925-2/v2_dsp_nobram/attempt_03_T4.288ns/utilization.rpt), [utilization_hier](../../build/vivado_ooc/xc7v2000tflg1925-2/v2_dsp_nobram/attempt_03_T4.288ns/utilization_hier.rpt), [timing_summary](../../build/vivado_ooc/xc7v2000tflg1925-2/v2_dsp_nobram/attempt_03_T4.288ns/timing_summary.rpt), [timing_paths](../../build/vivado_ooc/xc7v2000tflg1925-2/v2_dsp_nobram/attempt_03_T4.288ns/timing_paths.rpt), [metrics](../../build/vivado_ooc/xc7v2000tflg1925-2/v2_dsp_nobram/attempt_03_T4.288ns/metrics.txt) |
| xc7v2000tflg1925-2 | v3_nodsp_bram | 2590 | 6118 | 0 | 6772 | 6 | 0 | 0 | 0 | 200.763 | 0.210 | 0.094 | 10.00 | 2.569765 | 0.992187 | [utilization](../../build/vivado_ooc/xc7v2000tflg1925-2/v3_nodsp_bram/attempt_03_T4.981ns/utilization.rpt), [utilization_hier](../../build/vivado_ooc/xc7v2000tflg1925-2/v3_nodsp_bram/attempt_03_T4.981ns/utilization_hier.rpt), [timing_summary](../../build/vivado_ooc/xc7v2000tflg1925-2/v3_nodsp_bram/attempt_03_T4.981ns/timing_summary.rpt), [timing_paths](../../build/vivado_ooc/xc7v2000tflg1925-2/v3_nodsp_bram/attempt_03_T4.981ns/timing_paths.rpt), [metrics](../../build/vivado_ooc/xc7v2000tflg1925-2/v3_nodsp_bram/attempt_03_T4.981ns/metrics.txt) |
| xc7v2000tflg1925-2 | v4_nodsp_nobram | 2463 | 6433 | 260 | 6641 | 0 | 0 | 0 | 0 | 203.625 | 0.088 | 0.084 | 10.00 | 2.606394 | 1.058219 | [utilization](../../build/vivado_ooc/xc7v2000tflg1925-2/v4_nodsp_nobram/attempt_02_T4.911ns/utilization.rpt), [utilization_hier](../../build/vivado_ooc/xc7v2000tflg1925-2/v4_nodsp_nobram/attempt_02_T4.911ns/utilization_hier.rpt), [timing_summary](../../build/vivado_ooc/xc7v2000tflg1925-2/v4_nodsp_nobram/attempt_02_T4.911ns/timing_summary.rpt), [timing_paths](../../build/vivado_ooc/xc7v2000tflg1925-2/v4_nodsp_nobram/attempt_02_T4.911ns/timing_paths.rpt), [metrics](../../build/vivado_ooc/xc7v2000tflg1925-2/v4_nodsp_nobram/attempt_02_T4.911ns/metrics.txt) |
| xc7vx485tffg1761-2 | v1_dsp_bram | 3885 | 11890 | 86 | 14871 | 2 | 0 | 64 | 0 | 208.899 | 0.193 | 0.091 | 1.25 | 21.391268 | 5.506118 | [utilization](../../build/vivado_ooc/xc7vx485tffg1761-2/v1_dsp_bram/attempt_02_T4.787ns/utilization.rpt), [utilization_hier](../../build/vivado_ooc/xc7vx485tffg1761-2/v1_dsp_bram/attempt_02_T4.787ns/utilization_hier.rpt), [timing_summary](../../build/vivado_ooc/xc7vx485tffg1761-2/v1_dsp_bram/attempt_02_T4.787ns/timing_summary.rpt), [timing_paths](../../build/vivado_ooc/xc7vx485tffg1761-2/v1_dsp_bram/attempt_02_T4.787ns/timing_paths.rpt), [metrics](../../build/vivado_ooc/xc7vx485tffg1761-2/v1_dsp_bram/attempt_02_T4.787ns/metrics.txt) |
| xc7vx485tffg1761-2 | v2_dsp_nobram | 4119 | 12049 | 258 | 14830 | 0 | 0 | 64 | 0 | 214.362 | 0.228 | 0.089 | 1.25 | 21.950697 | 5.329132 | [utilization](../../build/vivado_ooc/xc7vx485tffg1761-2/v2_dsp_nobram/attempt_02_T4.665ns/utilization.rpt), [utilization_hier](../../build/vivado_ooc/xc7vx485tffg1761-2/v2_dsp_nobram/attempt_02_T4.665ns/utilization_hier.rpt), [timing_summary](../../build/vivado_ooc/xc7vx485tffg1761-2/v2_dsp_nobram/attempt_02_T4.665ns/timing_summary.rpt), [timing_paths](../../build/vivado_ooc/xc7vx485tffg1761-2/v2_dsp_nobram/attempt_02_T4.665ns/timing_paths.rpt), [metrics](../../build/vivado_ooc/xc7vx485tffg1761-2/v2_dsp_nobram/attempt_02_T4.665ns/metrics.txt) |
| xc7vx485tffg1761-2 | v3_nodsp_bram | 2497 | 6099 | 0 | 6772 | 6 | 0 | 0 | 0 | 185.908 | 0.149 | 0.103 | 10.00 | 2.379624 | 0.952993 | [utilization](../../build/vivado_ooc/xc7vx485tffg1761-2/v3_nodsp_bram/attempt_03_T5.379ns/utilization.rpt), [utilization_hier](../../build/vivado_ooc/xc7vx485tffg1761-2/v3_nodsp_bram/attempt_03_T5.379ns/utilization_hier.rpt), [timing_summary](../../build/vivado_ooc/xc7vx485tffg1761-2/v3_nodsp_bram/attempt_03_T5.379ns/timing_summary.rpt), [timing_paths](../../build/vivado_ooc/xc7vx485tffg1761-2/v3_nodsp_bram/attempt_03_T5.379ns/timing_paths.rpt), [metrics](../../build/vivado_ooc/xc7vx485tffg1761-2/v3_nodsp_bram/attempt_03_T5.379ns/metrics.txt) |
| xc7vx485tffg1761-2 | v4_nodsp_nobram | 2550 | 6442 | 260 | 6641 | 0 | 0 | 0 | 0 | 196.078 | 0.131 | 0.083 | 10.00 | 2.509804 | 0.984237 | [utilization](../../build/vivado_ooc/xc7vx485tffg1761-2/v4_nodsp_nobram/attempt_01_T5.100ns/utilization.rpt), [utilization_hier](../../build/vivado_ooc/xc7vx485tffg1761-2/v4_nodsp_nobram/attempt_01_T5.100ns/utilization_hier.rpt), [timing_summary](../../build/vivado_ooc/xc7vx485tffg1761-2/v4_nodsp_nobram/attempt_01_T5.100ns/timing_summary.rpt), [timing_paths](../../build/vivado_ooc/xc7vx485tffg1761-2/v4_nodsp_nobram/attempt_01_T5.100ns/timing_paths.rpt), [metrics](../../build/vivado_ooc/xc7vx485tffg1761-2/v4_nodsp_nobram/attempt_01_T5.100ns/metrics.txt) |
| xck26-sfvc784-2LV-c | v1_dsp_bram | 2163 | 12143 | 86 | 15187 | 2 | 0 | 64 | 0 | 273.973 | 0.158 | 0.042 | 1.25 | 28.054795 | 12.970316 | [utilization](../../build/vivado_ooc/xck26-sfvc784-2LV-c/v1_dsp_bram/attempt_01_T3.650ns/utilization.rpt), [utilization_hier](../../build/vivado_ooc/xck26-sfvc784-2LV-c/v1_dsp_bram/attempt_01_T3.650ns/utilization_hier.rpt), [timing_summary](../../build/vivado_ooc/xck26-sfvc784-2LV-c/v1_dsp_bram/attempt_01_T3.650ns/timing_summary.rpt), [timing_paths](../../build/vivado_ooc/xck26-sfvc784-2LV-c/v1_dsp_bram/attempt_01_T3.650ns/timing_paths.rpt), [metrics](../../build/vivado_ooc/xck26-sfvc784-2LV-c/v1_dsp_bram/attempt_01_T3.650ns/metrics.txt) |
| xck26-sfvc784-2LV-c | v2_dsp_nobram | 2260 | 12286 | 234 | 15304 | 0 | 0 | 64 | 0 | 286.451 | 0.145 | 0.067 | 1.25 | 29.332569 | 12.979013 | [utilization](../../build/vivado_ooc/xck26-sfvc784-2LV-c/v2_dsp_nobram/attempt_02_T3.491ns/utilization.rpt), [utilization_hier](../../build/vivado_ooc/xck26-sfvc784-2LV-c/v2_dsp_nobram/attempt_02_T3.491ns/utilization_hier.rpt), [timing_summary](../../build/vivado_ooc/xck26-sfvc784-2LV-c/v2_dsp_nobram/attempt_02_T3.491ns/timing_summary.rpt), [timing_paths](../../build/vivado_ooc/xck26-sfvc784-2LV-c/v2_dsp_nobram/attempt_02_T3.491ns/timing_paths.rpt), [metrics](../../build/vivado_ooc/xck26-sfvc784-2LV-c/v2_dsp_nobram/attempt_02_T3.491ns/metrics.txt) |
| xck26-sfvc784-2LV-c | v3_nodsp_bram | 1346 | 6097 | 0 | 6771 | 6 | 0 | 0 | 0 | 247.341 | 0.071 | 0.055 | 10.00 | 3.165966 | 2.352129 | [utilization](../../build/vivado_ooc/xck26-sfvc784-2LV-c/v3_nodsp_bram/attempt_03_T4.043ns/utilization.rpt), [utilization_hier](../../build/vivado_ooc/xck26-sfvc784-2LV-c/v3_nodsp_bram/attempt_03_T4.043ns/utilization_hier.rpt), [timing_summary](../../build/vivado_ooc/xck26-sfvc784-2LV-c/v3_nodsp_bram/attempt_03_T4.043ns/timing_summary.rpt), [timing_paths](../../build/vivado_ooc/xck26-sfvc784-2LV-c/v3_nodsp_bram/attempt_03_T4.043ns/timing_paths.rpt), [metrics](../../build/vivado_ooc/xck26-sfvc784-2LV-c/v3_nodsp_bram/attempt_03_T4.043ns/metrics.txt) |
| xck26-sfvc784-2LV-c | v4_nodsp_nobram | 1405 | 6434 | 260 | 6634 | 0 | 0 | 0 | 0 | 281.690 | 0.093 | 0.055 | 10.00 | 3.605634 | 2.566287 | [utilization](../../build/vivado_ooc/xck26-sfvc784-2LV-c/v4_nodsp_nobram/attempt_02_T3.550ns/utilization.rpt), [utilization_hier](../../build/vivado_ooc/xck26-sfvc784-2LV-c/v4_nodsp_nobram/attempt_02_T3.550ns/utilization_hier.rpt), [timing_summary](../../build/vivado_ooc/xck26-sfvc784-2LV-c/v4_nodsp_nobram/attempt_02_T3.550ns/timing_summary.rpt), [timing_paths](../../build/vivado_ooc/xck26-sfvc784-2LV-c/v4_nodsp_nobram/attempt_02_T3.550ns/timing_paths.rpt), [metrics](../../build/vivado_ooc/xck26-sfvc784-2LV-c/v4_nodsp_nobram/attempt_02_T3.550ns/metrics.txt) |

## So sánh với Serrano et al. (2022) trên XC7VX485T

Tham chiếu: 948 Mbps, 3,034 Slice, 166 MHz, 0.3125 Mbps/Slice ([bài báo](../references.md)). Tỷ lệ thông lượng là thông lượng đo được chia cho 948 Mbps. Hệ số hiệu suất là Mbps/Slice đo được chia cho 0.3125.

| Biến thể | Thông lượng (Mbps) | Tỷ lệ so với tham chiếu | Mbps/Slice | Hệ số hiệu suất |
|---|---:|---:|---:|---:|
| v1_dsp_bram | 21391.268 | 22.5646× | 5.506118 | 17.6196× |
| v2_dsp_nobram | 21950.697 | 23.1547× | 5.329132 | 17.0532× |
| v3_nodsp_bram | 2379.624 | 2.5102× | 0.952993 | 3.0496× |
| v4_nodsp_nobram | 2509.804 | 2.6475× | 0.984237 | 3.1496× |

## Đo thật trên Kria KV260

Phép đo ngày 2026-12-05 trên board Kria KV260 (`xck26-sfvc784-2LV-c`), Linux 5.15.36-xilinx-v2022.2 aarch64 (Debian 11). Xung nhịp PL (`fclk0`) đặt ở 199,999,998 Hz, xấp xỉ 200 MHz. Bitstream là `vivado/kv260_dma/kv260_dma.runs/impl_1/SOC_top_wrapper.bit`, được tạo bằng [vivado/kv260_dma_bd.tcl](../../vivado/kv260_dma_bd.tcl).

Block design dùng lõi `aead_top_v2_dsp_nobram` (16 QR, 64 DSP48E2, 8 stripe r^8, không BRAM trong lõi), AXI DMA 128-bit ở Simple Mode với hai cổng HP độc lập: MM2S vào `S_AXI_HP0_FPD`, S2MM vào `S_AXI_HP1_FPD`, burst 256, `c_sg_length_width` = 23. Host chạy bằng [software/aead_dma.c](../../software/aead_dma.c).

### Timing và tài nguyên toàn SoC

| Chỉ tiêu | Giá trị |
|---|---|
| Xung nhịp | 200 MHz |
| WNS post-route | +0.932 ns |
| WHS post-route | +0.010 ns |
| CLB | 2,809 (19.19%) |
| LUT | 15,484 (13.22%) |
| FF | 18,130 (7.74%) |
| DSP48E2 | 64 (5.13%) |
| BRAM Tile | 17 (11.81%) |
| URAM | 0 |

### Kiểm tra chức năng

`sudo ./aead_dma` cho kết quả `RFC8439 Enc=PASS | Dec=PASS (AUTH=1) | Tamper=PASS`.

### Thông lượng theo kích thước payload

Lệnh đo là `sudo ./aead_dma <pl_len> <iters>`, mã hóa với AAD 16 B. Cột thời gian là tổng thời gian của toàn bộ số vòng lặp. Trần lý thuyết của lõi ở 200 MHz là 128 bit x 200 MHz / 1.25 = 20.480 Gbps (2,560.00 MB/s).

| Payload (B) | Số vòng lặp | Thời gian (ms) | MB/s | Gbps |
|---:|---:|---:|---:|---:|
| 64 | 2000 | 6.251 | 20.48 | 0.164 |
| 256 | 2000 | 6.246 | 81.97 | 0.656 |
| 1024 | 2000 | 7.690 | 266.33 | 2.131 |
| 4096 | 2000 | 12.453 | 657.82 | 5.263 |
| 16384 | 1000 | 11.342 | 1444.51 | 11.556 |
| 65536 | 500 | 14.974 | 2188.38 | 17.507 |
| 262144 | 200 | 21.325 | 2458.60 | 19.669 |
| 1000000 | 100 | 39.544 | 2528.84 | 20.231 |

Với payload 1,000,000 B, thông lượng đạt 20.231 Gbps (2,528.84 MB/s), bằng 98.8% trần 20.480 Gbps.

## Đường găng post-route

Điểm đầu và điểm cuối lấy từ `get_timing_paths` sau lượt route và tối ưu vật lý cuối cùng. Báo cáo `timing_paths` được liên kết ở cột cuối có chi tiết đầy đủ của đường đã route.

| FPGA | Biến thể | WNS ns | Điểm đầu | Điểm cuối | Trễ đường dữ liệu (ns) | Báo cáo đường găng |
|---|---|---:|---|---|---:|---|
| xc7v2000tflg1925-2 | v1_dsp_bram | +0.137 | `u_dma/g_dsp.u_engine/r_power_reg[3][64]/C` | `u_dma/g_dsp.u_engine/u_mac/g_col[5].g_row[3].u_lane/o_product_reg_i_1__10_psdsp_5/D` | 4.096 | [timing_paths](../../build/vivado_ooc/xc7v2000tflg1925-2/v1_dsp_bram/attempt_03_T4.314ns/timing_paths.rpt) |
| xc7v2000tflg1925-2 | v2_dsp_nobram | +0.114 | `u_dma/g_dsp.u_engine/r_power_idx_reg[1]/C` | `u_dma/g_dsp.u_engine/u_mac/g_col[5].g_row[3].u_lane/o_product_reg_i_1__10_psdsp_1/D` | 4.081 | [timing_paths](../../build/vivado_ooc/xc7v2000tflg1925-2/v2_dsp_nobram/attempt_03_T4.288ns/timing_paths.rpt) |
| xc7v2000tflg1925-2 | v3_nodsp_bram | +0.210 | `u_dma/g_nodsp.u_engine/u_mac/g_bram.u_table/pair_mem_reg_0/CLKARDCLK` | `u_dma/g_nodsp.u_engine/u_mac/r_row0_reg[20]/D` | 4.742 | [timing_paths](../../build/vivado_ooc/xc7v2000tflg1925-2/v3_nodsp_bram/attempt_03_T4.981ns/timing_paths.rpt) |
| xc7v2000tflg1925-2 | v4_nodsp_nobram | +0.088 | `u_dma/g_nodsp.u_engine/r_remaining_reg[25]/C` | `u_dma/g_nodsp.u_engine/u_mac/u_boundary/ar_reg[20]/D` | 4.795 | [timing_paths](../../build/vivado_ooc/xc7v2000tflg1925-2/v4_nodsp_nobram/attempt_02_T4.911ns/timing_paths.rpt) |
| xc7vx485tffg1761-2 | v1_dsp_bram | +0.193 | `u_dma/g_dsp.u_engine/u_chacha/r_valid_reg[7]/C` | `u_dma/g_dsp.u_engine/u_chacha/g_round[0].g_first.u_round/g_qr[2].u_qr/r_b_reg[11]/D` | 4.566 | [timing_paths](../../build/vivado_ooc/xc7vx485tffg1761-2/v1_dsp_bram/attempt_02_T4.787ns/timing_paths.rpt) |
| xc7vx485tffg1761-2 | v2_dsp_nobram | +0.228 | `u_dma/g_dsp.u_engine/r_state_reg[3]_rep__4/C` | `u_dma/g_dsp.u_engine/r_fives_reg[0][28]/D` | 4.408 | [timing_paths](../../build/vivado_ooc/xc7vx485tffg1761-2/v2_dsp_nobram/attempt_02_T4.665ns/timing_paths.rpt) |
| xc7vx485tffg1761-2 | v3_nodsp_bram | +0.149 | `u_dma/g_nodsp.u_engine/u_mac/g_bram.u_table/pair_mem_reg_0/CLKARDCLK` | `u_dma/g_nodsp.u_engine/u_mac/r_row0_reg[24]/D` | 5.233 | [timing_paths](../../build/vivado_ooc/xc7vx485tffg1761-2/v3_nodsp_bram/attempt_03_T5.379ns/timing_paths.rpt) |
| xc7vx485tffg1761-2 | v4_nodsp_nobram | +0.131 | `u_dma/g_nodsp.u_engine/r_remaining_reg[18]/C` | `u_dma/g_nodsp.u_engine/u_mac/u_boundary/ar_reg[71]/D` | 4.973 | [timing_paths](../../build/vivado_ooc/xc7vx485tffg1761-2/v4_nodsp_nobram/attempt_01_T5.100ns/timing_paths.rpt) |
| xck26-sfvc784-2LV-c | v1_dsp_bram | +0.158 | `u_dma/g_dsp.u_engine/r_power_reg[5][82]/C` | `u_dma/g_dsp.u_engine/u_mac/g_col[3].g_row[5].u_lane/o_product_reg/DSP_A_B_DATA_INST/B[14]` | 2.961 | [timing_paths](../../build/vivado_ooc/xck26-sfvc784-2LV-c/v1_dsp_bram/attempt_01_T3.650ns/timing_paths.rpt) |
| xck26-sfvc784-2LV-c | v2_dsp_nobram | +0.145 | `u_dma/g_dsp.u_engine/u_chacha/r_pass_reg[6][2]_srl6_srlopt/C` | `u_dma/g_dsp.u_engine/u_chacha/g_round[0].g_first.u_round/g_qr[2].u_qr/r_b_reg[10]/D` | 3.341 | [timing_paths](../../build/vivado_ooc/xck26-sfvc784-2LV-c/v2_dsp_nobram/attempt_02_T3.491ns/timing_paths.rpt) |
| xck26-sfvc784-2LV-c | v3_nodsp_bram | +0.071 | `u_dma/g_nodsp.u_engine/u_mac/r_multiple_reg[0]/C` | `u_dma/g_nodsp.u_engine/u_mac/r_multiple_reg[0]/D` | 3.968 | [timing_paths](../../build/vivado_ooc/xck26-sfvc784-2LV-c/v3_nodsp_bram/attempt_03_T4.043ns/timing_paths.rpt) |
| xck26-sfvc784-2LV-c | v4_nodsp_nobram | +0.093 | `u_dma/g_nodsp.u_engine/u_mac/FSM_onehot_r_state_reg[2]/C` | `u_dma/g_nodsp.u_engine/u_mac/r_row0_reg[7]/D` | 3.453 | [timing_paths](../../build/vivado_ooc/xck26-sfvc784-2LV-c/v4_nodsp_nobram/attempt_02_T3.550ns/timing_paths.rpt) |
