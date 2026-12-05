# Mục lục tài liệu

Thư mục `docs/` chứa đặc tả kiến trúc, kết quả benchmark và tài liệu tham khảo của `myCC20P1305`. Phần giới thiệu chung và các lệnh chạy nằm trong [README gốc](../README.md).

## Kiến trúc

| Tài liệu | Nội dung |
|---|---|
| [core_specification.md](architecture/core_specification.md) | Chức năng, cổng, thời gian, reset và yêu cầu kiểm tra của lõi |
| [chacha20.md](architecture/chacha20.md) | Quarter-round, round và lõi ChaCha20 |
| [poly1305.md](architecture/poly1305.md) | Bộ nhân, bộ rút gọn và lõi Poly1305 |
| [kv260_dma.md](architecture/kv260_dma.md) | Thiết kế KV260 với AXI DMA và host Linux UIO |

## Benchmark

| Tài liệu | Nội dung |
|---|---|
| [benchmarks/README.md](benchmarks/README.md) | Phương pháp đo, 12 kết quả post-route, so sánh với Serrano et al. (2022), đo thật trên KV260, đường găng |
| [benchmarks/results.csv](benchmarks/results.csv) | Dữ liệu thô của 12 lần chạy Vivado OOC |

## Tham khảo

[references.md](references.md) liệt kê năm tài liệu tham khảo (bài báo và RFC) lưu trong `references/`.

## Kiểm tra và công cụ

| Tài liệu | Nội dung |
|---|---|
| [dv/README.md](../dv/README.md) | Testbench, vector kiểm tra và cách chạy mô phỏng |
| [script/README.md](../script/README.md) | Script mô phỏng 4 biến thể, chạy Vivado OOC và sinh vector |
