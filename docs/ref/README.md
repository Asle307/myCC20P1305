# Tài liệu tham khảo CE433

[Báo cáo](../report/main.pdf) · [Danh mục trích dẫn](../report/ref.bib)

## Thuật toán và test vector

[TLS 1.3](https://www.rfc-editor.org/rfc/rfc8446) · [QUIC (RFC 9001)](RFC9001-QUIC-TLS.pdf) · [HPKE (RFC 9180)](RFC9180-HPKE.pdf).

[WireGuard: Next Generation Kernel Network Tunnel](Donenfeld-WireGuard.pdf) là bài viết bổ sung của Jason A. Donenfeld. Báo cáo trích [trang mô tả giao thức](https://www.wireguard.com/protocol/).

[RFC 8439](RFC8439-ChaCha20-Poly1305.pdf) mô tả ChaCha20-Poly1305 ở mục 2.3–2.8. Gói 114 byte dùng để đối chiếu waveform nằm ở mục 2.8.2.

`make sim` chạy cả hai chiều trên [2 vector RFC 8439](../../dv/vectors/rfc8439.json) và [48 vector RFC 9180](../../dv/vectors/rfc9180.json). Với RFC 9180, testbench dùng trực tiếp khóa và nonce trong [Phụ lục A.2](https://www.rfc-editor.org/rfc/rfc9180#appendix-A.2) và [A.5](https://www.rfc-editor.org/rfc/rfc9180#appendix-A.5), chỉ kiểm tra AEAD, không kiểm tra trao đổi khóa HPKE.

## Kiến trúc phần cứng

- [Pfau và cộng sự](Pfau-ChaCha-Hardware-2019.pdf): các cách tổ chức phần cứng cho họ mã dòng ChaCha.
- [Wirthlin (2004)](Wirthlin-KCM-2004.pdf), mục 2.5, tr. 10–11: thay hệ số nhân KCM bằng cách nạp lại bảng tích riêng.
- [Kornerup (1993)](Kornerup-High-Radix-1993.pdf), mục 3: nhân cơ số lớn kết hợp rút gọn modulo. Riêng với Poly1305, phép gấp phần tràn dựa trên $2^{130} \equiv 5 \pmod{2^{130}-5}$.

## So sánh lõi AEAD trên Virtex-7

| Công trình | Nguồn số liệu |
|---|---|
| [Kanda và Ryoo (2019)](Kanda-Ryoo-ChaCha20-Poly1305-2019.pdf) | Bảng I, tr. 7: 4,921 LUT và 3,383 FF. Mức 337.5 chu kỳ/16 byte do Rubio-Barbero và cộng sự tổng hợp ở Bảng 5. |
| [Serrano và cộng sự (2022)](Serrano-ChaCha20-Poly1305-TLS-2022.pdf) | Tr. 9–10: lõi độc lập cần 1.4 chu kỳ/byte, tương đương 22.4 chu kỳ/16 byte. |
| [Rubio-Barbero và cộng sự (2026)](Rubio-Barbero-Scalable-ChaCha20-Poly1305-2026.pdf) · [Springer](https://doi.org/10.1007/978-3-032-36885-0_11) | Bảng 5, tr. 16: bản Virtex-7 *unprotected* `(n, k) = (4, 2)` dùng 4 DSP và cần 34.75 chu kỳ/16 byte. |

Báo cáo dùng số liệu gốc của Serrano vì dòng [30] trong Bảng 5 của Rubio-Barbero ghi 89.6 chu kỳ/16 byte và lấy số LUT, FF của thiết kế khác.

## AXI và Linux trên KV260

[DMA của đồ án](../../soc/kv260/rtl/aead_axi_dma.v) đọc và ghi DDR qua AXI4. CPU truy cập thanh ghi qua AXI4-Lite. Có thể đối chiếu [kết nối SoC](../../soc/kv260/build_soc.tcl) và [mã điều khiển trên Linux](../../soc/kv260/sw/kv260.c) với các tài liệu sau:

- [UG1037](UG1037-Vivado-AXI-Reference-Guide-2017.pdf), tr. 7: các kênh đọc và ghi của AXI4 và AXI4-Lite.
- [UG1085](https://docs.amd.com/r/en-US/ug1085-zynq-ultrascale-trm/PS-PL-AXI-Interfaces): cổng HPM và HP giữa PS và PL. Cổng HP không tự đồng bộ với cache của CPU.
- [Linux UIO HOWTO](https://docs.kernel.org/driver-api/uio-howto.html): tìm thiết bị qua sysfs và ánh xạ vùng nhớ bằng `mmap()`.

Hai tài liệu còn lại dùng để tham khảo: [PG085](PG085-AXI4-Stream-Infrastructure-2022.pdf) (Bảng 2-5, tr. 22) mô tả `TVALID`, `TREADY`, `TKEEP` và `TLAST` của AXI4-Stream; [PG021](PG021-AXI-DMA-v7.1-2022.pdf) mô tả IP AXI DMA của AMD. Đồ án dùng DMA tự thiết kế.

## DE10-Standard

- [Cyclone V Hard Processor System Technical Reference Manual](Cyclone-V-HPS-TRM.pdf): cầu nối HPS–FPGA. [Bản lưu tại Cornell](https://people.ece.cornell.edu/land/courses/ece5760/DE1_SOC/cv_5_HPS_tech_ref.pdf).
- [Avalon Interface Specifications, v1.2](Avalon-Interface-Specifications-v1.2.pdf), chương 3: giao diện Avalon-MM. [Bản lưu tại Đại học Ulm](https://www.uni-ulm.de/fileadmin/website_uni_ulm/iui.inst.050/vorlesungen/sose09/lrob/mnl_avalon_spec.pdf).
