# Mục lục tài liệu

Thư mục `docs/` chứa đặc tả kiến trúc, kết quả benchmark trên Kria KV260 (`xck26-sfvc784-2LV-c`) và danh mục tài liệu tham khảo của `myCC20P1305`. Phần tổng quan và lệnh chạy nhanh nằm trong [README gốc](../README.md).

## Kiến trúc

| Tài liệu | Nội dung |
|---|---|
| [core_specification.md](architecture/core_specification.md) | Hai biến thể 0-BRAM (`aead_top_dsp`, `aead_top_nodsp`), cổng, thanh ghi CSR, đóng khung AXI4-Stream và máy trạng thái |
| [chacha20.md](architecture/chacha20.md) | `cc20_qr` (`STAGES=2` và `STAGES=4`), `cc20_round`, `cc20_d4` (`L=16`), `aead_ks_fifo` 128 ô LUTRAM và `cc20_2qr` |
| [poly1305.md](architecture/poly1305.md) | Mảng 40 DSP48E2 `p1305_dsp_mac` (5x8 radix `2^17`) và lõi 0 DSP `p1305_nodsp` (65 `RAM32M` + `LUT6_2`) |
| [kv260_dma.md](architecture/kv260_dma.md) | Tích hợp toàn SoC KV260 Dual-HP ở 250 MHz và 300 MHz, driver Linux UIO và phép đo trên board |

## Benchmark

| Tài liệu | Nội dung |
|---|---|
| [benchmarks/README.md](benchmarks/README.md) | Kết quả Vivado OOC cho `aead_top_dsp` và `aead_top_nodsp`, đường găng, toàn SoC 250/300 MHz và đo thật trên KV260 |
| [benchmarks/results.csv](benchmarks/results.csv) | Dữ liệu thô từ Vivado OOC cho hai biến thể trên `xck26-sfvc784-2LV-c` |

## Tham khảo

[references.md](references.md) liệt kê năm tài liệu tham khảo (bài báo và RFC) lưu trong [docs/references/](references/). Chạy `make verify-refs` từ thư mục gốc để đối chiếu checksum của cả 5 tệp PDF với [reference-checksums.sha256](reference-checksums.sha256). Target nằm trong [Makefile](../Makefile).

## Kiểm tra và công cụ

| Tài liệu | Nội dung |
|---|---|
| [dv/README.md](../dv/README.md) | Cấu trúc 4 thư mục kiểm chứng, 3 unit testbench, bộ 103 case DMA và cách chạy mô phỏng |
| [script/README.md](../script/README.md) | Chạy mô phỏng, điều phối Vivado OOC, sinh vector và dọn đầu ra |
| [vivado/README.md](../vivado/README.md) | Dựng bitstream, chạy OOC và mở project trong Vivado GUI |
| [software/README.md](../software/README.md) | Biên dịch host, chuẩn bị Linux UIO và kiểm tra trước khi đo |
