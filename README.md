# myCC20P1305: ChaCha20-Poly1305 AEAD trên FPGA

`myCC20P1305` là lõi mã hóa xác thực ChaCha20-Poly1305 theo RFC 8439, viết bằng Verilog-2001. Lõi nhận và trả dữ liệu qua AXI4-Stream 128-bit, còn khóa, nonce, độ dài AAD/payload và lệnh điều khiển đi qua thanh ghi CSR AXI4-Lite. Repository gồm bốn biến thể tổng hợp được (`v1` đến `v4`), khác nhau ở việc có dùng DSP48 và block RAM hay không. Mỗi biến thể có top riêng trong `rtl/` và được ép ràng buộc tài nguyên khi tổng hợp.

Thiết kế đã được đo trên ba FPGA bằng Vivado 2025.2 (Out-of-Context, place and route) và chạy thật trên board Kria KV260 qua AXI DMA.

## Bốn biến thể

Cả bốn biến thể dùng chung module `aead_dma` (CSR AXI4-Lite cộng hai luồng AXI4-Stream 128-bit) và khác nhau ở engine bên trong. Hai biến thể DSP dùng `aead_engine_dsp`, hai biến thể không DSP dùng `aead_engine_nodsp`.

| Biến thể | Top RTL | ChaCha20 | Poly1305 | Chu kỳ / 16 B | DSP | RAMB36 |
|---|---|---|---|---:|---:|---:|
| `v1_dsp_bram` | `aead_top_v1_dsp_bram.v` | `cc20_d4`, 4 round song song (16 QR), FIFO keystream trong BRAM | `p1305_dsp_mac`, MAC nhân bằng DSP48 | 1.25 | 64 | 2 |
| `v2_dsp_nobram` | `aead_top_v2_dsp_nobram.v` | `cc20_d4`, FIFO keystream trong LUTRAM | `p1305_dsp_mac`, MAC nhân bằng DSP48 | 1.25 | 64 | 0 |
| `v3_nodsp_bram` | `aead_top_v3_nodsp_bram.v` | `cc20_2qr`, 2 QR | `p1305_nodsp`, bảng nhân trong BRAM | 10.00 | 0 | 6 |
| `v4_nodsp_nobram` | `aead_top_v4_nodsp_nobram.v` | `cc20_2qr`, 2 QR | `p1305_nodsp`, không dùng BRAM | 10.00 | 0 | 0 |

Số DSP và RAMB36 lấy từ báo cáo Vivado của bài đo ([kết quả](docs/benchmarks/README.md)). Chu kỳ trên mỗi khối 16 B là giá trị ở trạng thái ổn định.

## Kết quả chính

Thông lượng ở bảng dưới tính trực tiếp từ xung nhịp đã đóng timing (WNS ≥ +0.050 ns, WHS ≥ 0.000 ns). Bảng đầy đủ 12 lần chạy, đường găng và so sánh với tài liệu tham khảo nằm trong [docs/benchmarks/README.md](docs/benchmarks/README.md).

| FPGA | Biến thể | Xung nhịp (MHz) | Thông lượng (Gbps) | Tài nguyên |
|---|---|---:|---:|---|
| XC7VX485T | `v1_dsp_bram` | 208.899 | 21.391268 | 3885 Slice, 64 DSP, 2 RAMB36 |
| XC7VX485T | `v2_dsp_nobram` | 214.362 | 21.950697 | 4119 Slice, 64 DSP, 0 RAMB36 |
| XC7VX485T | `v3_nodsp_bram` | 185.908 | 2.379624 | 2497 Slice, 0 DSP, 6 RAMB36 |
| XC7VX485T | `v4_nodsp_nobram` | 196.078 | 2.509804 | 2550 Slice, 0 DSP, 0 RAMB36 |
| XC7V2000T | `v2_dsp_nobram` | 233.209 | 23.880597 | 4272 Slice, 64 DSP, 0 RAMB36 |
| XCK26 (OOC) | `v2_dsp_nobram` | 286.451 | 29.332569 | 2260 CLB, 64 DSP, 0 RAMB36 |
| XCK26 (OOC) | `v4_nodsp_nobram` | 281.690 | 3.605634 | 1405 CLB, 0 DSP, 0 RAMB36 |

Trên XC7VX485T, Serrano et al. (2022) báo cáo 948 Mbps, 3,034 Slice, 166 MHz (0.3125 Mbps/Slice). `v1_dsp_bram` đạt 22.5646 lần thông lượng và 17.6196 lần hiệu suất trên mỗi Slice so với con số đó. Bảng so sánh đủ bốn biến thể ở [docs/benchmarks/README.md](docs/benchmarks/README.md).

Trên Kria KV260 thật, biến thể `v2_dsp_nobram` chạy ở 200 MHz với payload 1,000,000 B đạt 20.231 Gbps (2,528.84 MB/s), bằng 98.8% trần lý thuyết của lõi (20.480 Gbps ở 1.25 chu kỳ/16 B). Các bài thử RFC 8439 (Enc, Dec, Tamper) đều PASS. Toàn SoC đóng timing ở 200 MHz với WNS = +0.932 ns, WHS = +0.010 ns, dùng 2,809 CLB (19.19%), 15,484 LUT (13.22%), 18,130 FF (7.74%), 64 DSP48E2 (5.13%), 17 BRAM Tile (11.81%) và 0 URAM. Chi tiết nằm ở [docs/benchmarks/README.md](docs/benchmarks/README.md) và [docs/architecture/kv260_dma.md](docs/architecture/kv260_dma.md).

## Chạy mô phỏng và đo

Các lệnh dưới đây chạy từ thư mục gốc của repository. Các script Python dùng môi trường `.venv` (xem [script/README.md](script/README.md)), các bước Vivado cần lệnh `vivado` có sẵn trong `PATH`.

```sh
# Mô phỏng và kiểm tra cả bốn biến thể
.venv/bin/python3 script/run_sim_4variants.py --variant all

# 12 lần chạy Vivado OOC (3 FPGA x 4 biến thể)
python3 script/run_vivado_12runs.py

# Block design KV260 và bitstream
vivado -mode batch -source vivado/kv260_dma_bd.tcl -tclargs impl

# Host Linux UIO trên KV260
gcc -O2 -Wall -Wextra -o aead_dma software/aead_dma.c
sudo ./aead_dma
```

`--variant` nhận `v1`, `v2`, `v3`, `v4` hoặc `all`. Lệnh `sudo ./aead_dma` chạy kiểm tra chức năng RFC 8439 (Enc, Dec, Tamper). Để đo thông lượng, truyền thêm độ dài payload và số vòng lặp, ví dụ `sudo ./aead_dma 1000000 100`.

## Cấu trúc thư mục

| Đường dẫn | Nội dung |
|---|---|
| `rtl/` | Nguồn Verilog-2001: `cc20_*` (ChaCha20), `p1305_*` (Poly1305), `aead_engine_*`, `aead_dma.v` và bốn top `aead_top_v*` |
| `dv/` | Testbench `tb_aead.v`, `tb_aead_dma.v`, vector và waveform ([dv/README.md](dv/README.md)) |
| `script/` | Mô phỏng 4 biến thể, chạy Vivado OOC, sinh vector ([script/README.md](script/README.md)) |
| `software/` | Host Linux UIO `aead_dma.c` cho KV260 |
| `vivado/` | Block design KV260 `kv260_dma_bd.tcl` và project sinh ra |
| `docs/` | Đặc tả kiến trúc, benchmark và tài liệu tham khảo ([docs/README.md](docs/README.md)) |

## Tài liệu

- [docs/README.md](docs/README.md): mục lục tài liệu.
- [docs/architecture/core_specification.md](docs/architecture/core_specification.md): đặc tả lõi, cổng, thời gian và yêu cầu kiểm tra.
- [docs/architecture/chacha20.md](docs/architecture/chacha20.md) và [docs/architecture/poly1305.md](docs/architecture/poly1305.md): khối ChaCha20 và Poly1305.
- [docs/architecture/kv260_dma.md](docs/architecture/kv260_dma.md): thiết kế KV260 với AXI DMA.
- [docs/benchmarks/README.md](docs/benchmarks/README.md) và [docs/benchmarks/results.csv](docs/benchmarks/results.csv): kết quả Vivado và đo trên board.
- [docs/references.md](docs/references.md): các bài báo và RFC dùng làm tham chiếu.
