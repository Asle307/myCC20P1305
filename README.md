# myCC20P1305: ChaCha20-Poly1305 AEAD trên Kria KV260

`myCC20P1305` là lõi mã hóa xác thực ChaCha20-Poly1305 theo RFC 8439, viết bằng Verilog-2001 và tối ưu riêng cho Kria KV260 (`xck26-sfvc784-2LV-c`). Lõi nhận và xuất dữ liệu qua AXI4-Stream 128 bit, còn khóa, nonce, độ dài AAD/payload và thanh ghi điều khiển đi qua AXI4-Lite 32 bit. Dự án tập trung vào hai biến thể 0-BRAM (`aead_top_dsp` và `aead_top_nodsp`); hỗ trợ 7-Series và các biến thể dùng BRAM đã được loại bỏ để giữ mã nguồn gọn và tối ưu trực tiếp cho kiến trúc UltraScale+.

Cả hai biến thể đã qua mô phỏng cấp khối và cấp hệ thống, rồi được triển khai Out-of-Context (OOC) bằng Vivado 2025.2. Bản `dsp` được tích hợp vào SoC AXI-DMA, đóng timing ở 250 MHz và 300 MHz, và được đo trên board KV260 ở 250 MHz.

## Hai biến thể 0-BRAM trên KV260

Hai biến thể dùng chung tầng điều khiển `aead_dma` (`rtl/top/aead_dma.v`) với tham số `USE_DSP` chọn lõi mật mã bên trong. Không có biến thể nào dùng BRAM hoặc URAM trong lõi AEAD.

| Biến thể | Top RTL | ChaCha20 | Poly1305 | Chu kỳ / 16 B | DSP48E2 | BRAM |
|---|---|---|---|---:|---:|---:|
| `dsp` | `rtl/top/aead_top_dsp.v` | `cc20_d4` (16 `cc20_qr`, `STAGES=4`, độ sâu `L=16`) + `aead_ks_fifo` 128 ô LUTRAM | `p1305_dsp_mac` (mảng 5x8 radix `2^17` trên `DSP48E2`, 8 stripe `r^8`) | 1.25 | 40 | 0 |
| `nodsp` | `rtl/top/aead_top_nodsp.v` | `cc20_2qr` (2 `cc20_qr`, `STAGES=2`, 2 ngữ cảnh) | `p1305_nodsp` (65 `RAM32M` + cây nén `LUT6_2`) | 10.00 | 0 | 0 |

## Kết quả chính

### Vivado OOC trên `xck26-sfvc784-2LV-c`

Thông lượng ở bảng dưới tính trực tiếp từ xung nhịp đã đóng timing (WNS >= +0.050 ns, WHS >= 0.000 ns). Dữ liệu đầy đủ và đường găng nằm trong [docs/benchmarks/README.md](docs/benchmarks/README.md) và [docs/benchmarks/results.csv](docs/benchmarks/results.csv).

| Biến thể | Xung nhịp (MHz) | Fmax ước lượng (MHz) | WNS (ns) | Thông lượng (Gbps) | Hiệu suất | Tài nguyên |
|---|---:|---:|---:|---:|---|---|
| `aead_top_dsp` | 300.030 | 317.965 | +0.188 | 30.723 | 0.768 Gbps/DSP, 13.180 Mbps/CLB | 2,331 CLB, 11,524 LUT, 382 LUTRAM, 16,252 FF, 40 DSP48E2, 0 BRAM |
| `aead_top_nodsp` | 235.960 | 242.365 | +0.112 | 3.020 | 2.076 Mbps/CLB | 1,455 CLB, 6,382 LUT, 260 LUTRAM, 6,637 FF, 0 DSP, 0 BRAM |

Với mảng 40 DSP48E2 mới, hiệu suất trên mỗi DSP của `aead_top_dsp` đạt 0.768 Gbps/DSP, tăng rõ rệt so với thiết kế 64 DSP trước đây (0.458 Gbps/DSP).

### Toàn SoC và đo thật trên Kria KV260

Block design [vivado/kv260_dma_bd.tcl](vivado/kv260_dma_bd.tcl) ghép trực tiếp `aead_top_dsp` với AXI DMA 128 bit qua hai cổng HP độc lập (`S_AXI_HP0_FPD` cho MM2S, `S_AXI_HP1_FPD` cho S2MM) và đóng timing ở cả hai mức xung nhịp nhờ ghi đè IOPLL của PS lên 1500 MHz:

- Mức 250 MHz (4.000 ns): WNS = +0.137 ns, WHS = +0.010 ns, 2,760 CLB, 14,734 LUT, 20,828 FF, 40 DSP48E2, 17 BRAM hệ thống (0 BRAM trong lõi AEAD).
- Mức 300 MHz (3.333 ns, BD 299.997 MHz): WNS = +0.036 ns, WHS = +0.010 ns, 2,710 CLB, 14,759 LUT, 20,842 FF, 40 DSP48E2, 17 BRAM hệ thống (0 BRAM trong lõi AEAD).

Trên board Kria KV260 thật (`SMK-K26 Rev1/B/A`), `iopll` của Linux đang chạy ở 999,999,990 Hz, nên phép đo chạy an toàn ở `fclk0 = 249,999,998 Hz` (bộ chia 4; bộ chia 3 cho 333.3 MHz sẽ vượt giới hạn STA 300 MHz). Kết quả đo bằng [software/aead_dma.c](software/aead_dma.c) đạt từ 0.194 Gbps ở payload 64 B lên tới 25.213 Gbps (3,151.58 MB/s) ở payload 1,000,000 B, đạt 98.5% trần lý thuyết 25.600 Gbps ở 250 MHz. Kiểm tra chức năng RFC 8439 và round-trip (plaintext, AUTH, từ chối tamper) cho cả 8 kích thước từ 64 B đến 1 MB đều PASS với 0 lỗi kernel. Chi tiết nằm trong [docs/benchmarks/README.md](docs/benchmarks/README.md) và [docs/architecture/kv260_dma.md](docs/architecture/kv260_dma.md).

## Chạy nhanh

Chạy từ thư mục gốc. Các lệnh nằm trong [Makefile](Makefile).

| Lệnh | Công việc |
|---|---|
| `make help` | Liệt kê các target |
| `make sim` | Chạy 3 unit testbench và 103 ca DMA cho mỗi biến thể; xem [cách cài công cụ và chạy mô phỏng](script/README.md) |
| `make ooc` | Route riêng hai biến thể bằng Vivado và ghi CSV cục bộ |
| `make bitstream` | Tạo bitstream KV260 ở 250 MHz; dùng `make bitstream MHZ=300` cho bản 300 MHz |
| `make host` | Biên dịch `build/aead_dma` không cần `sudo` |
| `make verify-refs` | Kiểm tra checksum của 5 tệp PDF tham khảo |
| `make clean` | Dọn log, cache và dữ liệu mô phỏng tạm |
| `make distclean` | Dọn thêm đầu ra có thể tạo lại trong `build/`, gồm project, bitstream và báo cáo |

Đóng Vivado trước khi dọn. Dùng `make clean DRY_RUN=1` hoặc `make distclean DRY_RUN=1` để xem trước danh sách sẽ xóa. Khi chạy trên KV260, làm theo [hướng dẫn host](software/README.md) để kiểm tra UIO, xung nhịp và vector RFC 8439 trước khi đo thông lượng.

## Cấu trúc thư mục

`rtl/` và `dv/` chia đối xứng thành 4 thư mục con theo từng tầng kiến trúc:

| Đường dẫn | Nội dung |
|---|---|
| `rtl/chacha20/` | `cc20_qr.v`, `cc20_round.v`, `cc20_d4.v`, `cc20_2qr.v` |
| `rtl/poly1305/` | `p1305_dsp_mac.v`, `p1305_nodsp.v`, `p1305_nodsp_heaps.v`, `p1305_nodsp_tables.v` |
| `rtl/aead/` | `aead_ks_fifo.v`, `aead_engine_dsp.v`, `aead_engine_nodsp.v` |
| `rtl/top/` | `aead_dma.v`, `aead_top_dsp.v`, `aead_top_nodsp.v` |
| `dv/` | `chacha20/tb_chacha20.v`, `poly1305/tb_poly1305.v`, `aead/tb_aead_engine.v`, `top/tb_aead_dma.v`, `common/xilinx_sim_prims.v` ([dv/README.md](dv/README.md)) |
| `script/` | Script mô phỏng, chạy OOC, sinh vector và dọn đầu ra ([script/README.md](script/README.md)) |
| `software/` | Chương trình host Linux UIO cho KV260 ([software/README.md](software/README.md)) |
| `vivado/` | Tcl dựng block design và triển khai OOC; project sinh ra nằm trong `build/` ([vivado/README.md](vivado/README.md)) |
| `docs/` | Đặc tả kiến trúc, benchmark và tài liệu tham khảo ([docs/README.md](docs/README.md)) |

## Tài liệu

- [docs/README.md](docs/README.md): mục lục tài liệu.
- [docs/architecture/core_specification.md](docs/architecture/core_specification.md): đặc tả lõi, cổng, thanh ghi CSR, đóng khung và máy trạng thái.
- [docs/architecture/chacha20.md](docs/architecture/chacha20.md) và [docs/architecture/poly1305.md](docs/architecture/poly1305.md): kiến trúc ChaCha20 và Poly1305 (40 DSP và 0 DSP).
- [docs/architecture/kv260_dma.md](docs/architecture/kv260_dma.md): tích hợp toàn SoC KV260 với AXI DMA và driver Linux UIO.
- [docs/benchmarks/README.md](docs/benchmarks/README.md) và [docs/benchmarks/results.csv](docs/benchmarks/results.csv): kết quả Vivado OOC, toàn SoC và đo thật trên board.
- [docs/references.md](docs/references.md): các bài báo và RFC tham chiếu.
