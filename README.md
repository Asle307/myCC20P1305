# ChaCha20-Poly1305 trên FPGA

[Báo cáo PDF](docs/report/main.pdf) · [Slide thuyết trình](docs/slides/24521294_HuynhNhatPhat_AEAD-CC20-P1305.pptx) · [Tài liệu tham khảo](docs/ref/README.md)

Đồ án môn Thiết kế hệ thống SoC (CE433) tại UIT. Lõi Verilog-2001 thực hiện mã hóa và giải mã có xác thực theo [RFC 8439](https://www.rfc-editor.org/rfc/rfc8439#section-2.8). Cùng một lõi chạy trên Kria KV260 qua AXI4 và DE10-Standard qua Avalon-MM.

## Chạy mô phỏng

Cần GNU Make, Python 3.10+ và Icarus Verilog (`iverilog`, `vvp`). Có thể chạy cả ba bộ kiểm thử mà không cần bo FPGA hay phần mềm của hãng.

```sh
make sim-all
```

Để chạy riêng từng bộ, dùng các lệnh sau. Khi mô phỏng thành công, log sẽ có dòng tương ứng:

| Lệnh | Phạm vi | Kết quả mong đợi |
|---|---|---|
| `make sim` | Lõi ChaCha20-Poly1305 | `AEAD_PASS cases=100` |
| `make sim-axi` | DMA và thanh ghi điều khiển trên KV260 | `PASS tb_axi_wrapper cases=30` |
| `make sim-avalon` | DMA và thanh ghi điều khiển trên DE10-Standard | `PASS tb_avalon_wrapper cases=22` |

[Testbench của lõi](dv/tb_aead.v) chạy mỗi [vector RFC](dv/vectors/) hai lần: mã hóa rồi giải mã. Bộ thử gồm 2 vector từ RFC 8439 và 48 vector từ RFC 9180. Để xem waveform của một gói khi mã hóa, giải mã đúng tag và giải mã sai tag, chạy `python3 -B scripts/sim.py trace`. Kết quả nằm ở `build/sim/trace/aead.vcd`.

## Kiến trúc

[Lõi AEAD](rtl/aead/aead_top.v) nhận AAD trước, sau đó nhận payload qua bus 128 bit. Khi mã hóa, Poly1305 nhận ciphertext sau phép XOR. Khi giải mã, Poly1305 nhận ciphertext trước phép XOR. Bên nhận chỉ được sử dụng plaintext sau khi xác thực thành công.

[ChaCha20](rtl/chacha20/cc20_core.v) xử lý xen kẽ hai khối 64 byte trên bốn bộ Quarter-Round. [Poly1305](rtl/poly1305/p1305_core.v) có hai bộ tích lũy luân phiên sử dụng một bộ nhân KCM 4 bit. Khi dữ liệu đến liên tục và đầu ra luôn sẵn sàng, lõi xử lý 16 byte mỗi 5 chu kỳ ở đoạn đều.

| Bo | Giao tiếp phần cứng | Phần mềm Linux |
|---|---|---|
| Kria KV260 | [AXI4-Lite điều khiển, AXI4 truyền dữ liệu](soc/kv260/rtl/) | [UIO](soc/kv260/sw/) |
| DE10-Standard | [Avalon-MM](soc/de-10s/rtl/) | [`/dev/mem`](soc/de-10s/sw/) |

## Kết quả đo trên bo

Cả hai bo đều vượt qua 50/50 vector RFC. Với payload 64 KiB và AAD 5 byte, mỗi bo chạy 1,000 lượt. Thời gian đo bao gồm DMA và thời gian CPU chờ kết quả, không tính bước nạp dữ liệu vào bộ đệm trước mỗi loạt đo.

| Bo | Clock (MHz) | Thời gian trung bình (ns) | Thông lượng (Gbps) |
|---|---:|---:|---:|
| KV260 | 250 | 86,820.9 | 6.0387 |
| DE10-Standard | 100 | 226,355.1 | 2.3162 |

Với gói 114 byte trong RFC 8439 §2.8.2, khoảng cách từ START đến DONE của ngoại vi là [182 chu kỳ trên KV260](docs/report/graphics/results/kv260/06-timing.png) (728 ns) và [171 chu kỳ trên DE10-Standard](docs/report/graphics/results/de10s/) (1.71 µs).

## Kết quả post-route của lõi độc lập

Lõi không dùng DSP hay BRAM/M10K trên cả bốn FPGA. Vivado triển khai riêng lõi ở chế độ out-of-context trên K26 và Virtex-7. Quartus dùng chân ảo cho các cổng dữ liệu trên Cyclone V.

| FPGA | Logic | FF | Fmax (MHz) | Thông lượng tại Fmax (Gbps) |
|---|---:|---:|---:|---:|
| KV260 | 4,553 LUT | 3,986 | 272.55 | 6.977 |
| XC7VX485T | 4,663 LUT | 3,985 | 206.61 | 5.289 |
| XC7V2000T | 4,709 LUT | 3,981 | 211.51 | 5.415 |
| DE10-S | 4,116 ALM | 4,329 | 108.15 | 2.769 |

Cột cuối tính theo nhịp 128 bit mỗi 5 chu kỳ tại Fmax, chưa tính thời gian khởi tạo, tạo tag hay truyền DMA. [Chương 3 của báo cáo](docs/report/chapters/main/ch3-results.tex) trình bày cách tính Fmax từ timing post-route và kết quả của toàn SoC.
