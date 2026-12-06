# Chương trình host cho KV260

[aead_dma.c](aead_dma.c) là chương trình chạy trong không gian người dùng trên Linux. Nó dùng UIO để ánh xạ thanh ghi AEAD và AXI DMA Simple Mode, rồi thăm dò trạng thái DMA và cờ `DONE` của lõi thay vì dùng ngắt.

## Biên dịch

Chạy từ thư mục gốc trên KV260:

```sh
make host
```

[Makefile](../Makefile) tạo `build/aead_dma` mà không cần `sudo`. Mặc định `CC=gcc` và `CFLAGS='-O2 -Wall -Wextra'`. Nếu biên dịch chéo trên máy khác, đặt `CC` thành trình biên dịch đích AArch64 Linux; có thể đặt `CFLAGS` trên cùng dòng lệnh để thay cờ mặc định.

## Chuẩn bị Linux trên board

Nạp bitstream KV260 qua FPGA Manager theo [hướng dẫn tích hợp SoC](../docs/architecture/kv260_dma.md#chạy-và-đo-trên-kv260-thật). Device tree trên board phải dành riêng vùng DDR dùng cho DMA và khai báo hai thiết bị UIO sau. Repository không kèm overlay.

| Tên UIO | Vùng ánh xạ | Nội dung |
|---|---|---|
| `MY_IP` | 128 KiB AXI4-Lite MMIO từ `0xA000_0000` | Thanh ghi `aead_dma_0` tại `0xA000_0000`, `axi_dma_0` tại `0xA001_0000` |
| `ddr_high` | 2 MiB DDR dành riêng từ `0x8_0000_0000` | Bộ đệm nguồn 1 MiB ở đầu vùng; bộ đệm đích 1 MiB tại `0x8_0010_0000` |

Host tra tên trong `/sys/class/uio/uio*/name` rồi mở `/dev/uioN` tương ứng. Tài khoản chạy chương trình cần quyền đọc và ghi trên cả hai node. Các ví dụ dưới đây dùng `sudo` khi chạy trên board nếu tài khoản chưa được cấp quyền UIO.

Đặt `fclk0` qua `/sys/bus/platform/devices/fclk0/set_rate` và kiểm tra xung thực tế trước khi thử. Với IOPLL Linux ở `999,999,990 Hz` trên board đã đo, bộ chia 4 cho `249,999,998 Hz`, tức khoảng 250 MHz. Mốc 300 MHz là mức đã đóng STA toàn SoC cho bản bitstream 300 MHz. Đây không phải mức xung có thể mặc nhiên yêu cầu ở Linux: bộ chia 3 cho khoảng 333.3 MHz, vượt mốc đó. Xung thực tế không được cao hơn mức mà bitstream đang nạp đã đóng cả setup lẫn hold. Xem [cách dựng bitstream](../vivado/README.md) để chọn cấu hình phù hợp.

## Kiểm tra trước khi đo

Chạy không đối số để kiểm tra vector [RFC 8439](../docs/references.md) mục 2.8.2:

```sh
sudo ./build/aead_dma
```

Chương trình so thẻ sau khi mã hóa, kiểm tra `AUTH_OK = 1` và so plaintext khi giải mã, rồi lật một bit của thẻ và kiểm tra `AUTH_OK = 0`. Chỉ đo thông lượng khi cả ba phép thử đều đạt và tiến trình trả mã 0:

```text
RFC8439 Enc=PASS | Dec=PASS (AUTH=1) | Tamper=PASS
```

Sau khi kiểm tra đạt, truyền số byte payload và số vòng lặp. Ví dụ:

```sh
sudo ./build/aead_dma 1000000 100
```

Nếu bỏ số vòng lặp, chương trình dùng 1000. Phép đo mã hóa với AAD 16 byte, tính cả thời gian ghi thanh ghi và thăm dò trạng thái ở mỗi vòng. Xem [số liệu đo trên KV260](../docs/benchmarks/README.md#đo-thật-trên-board-kria-kv260) để đối chiếu.
