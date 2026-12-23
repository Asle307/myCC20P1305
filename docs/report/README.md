# CE433 · Bộ tăng tốc AEAD ChaCha20-Poly1305 trên FPGA

[Báo cáo PDF](main.pdf) · [Nguồn LaTeX](main.tex) · [Mã nguồn thiết kế](chapters/main/appendices.tex) · [Tài liệu tham khảo](ref.bib)

## Biên dịch báo cáo

Từ gốc repo, chạy `make report` với XeLaTeX và BibTeX. Các hình đã có sẵn, không cần chạy công cụ FPGA. Để chỉ kiểm tra hai bảng trong [README gốc](../../README.md) với [Chương 3](chapters/main/ch3-results.tex), chạy `make check-docs`.

## Nguồn minh họa

Hình vector dùng mực đen trên giấy trắng, phông Liberation Serif. Các khối chính, khung phân nhóm nét đứt và thanh ghi có bóng cứng lệch 2.4 pt về dưới bên phải trên khổ vẽ 900 pt. Đường dữ liệu liền, đường điều khiển đứt, chấm đặc chỉ điểm nối. Biểu đồ phân biệt bằng mảng trắng, xám hoặc sọc chéo; không đổ bóng lên bảng và giản đồ thời gian.

- [Nguồn từng hình](figures/src/) cùng tên với PDF trong [graphics/](graphics/). [Quy ước đường nét](figures/plate.typ) dùng chung với [hai bản SoC](figures/soc.typ). [Đơn vị QR](figures/src/fig-ch2-qr-pipe2.typ) dùng chung ký hiệu cộng, XOR và thanh ghi với các sơ đồ còn lại.
- Riêng [gói 160 byte](figures/src/fig-ch1-rfc-packet.typ) đọc [vector RFC 8439](../../dv/vectors/rfc8439.json) từ gốc kho hoặc gốc gói. Cần đổi đồng bộ kích thước, nhãn và các trường độ dài nếu thay ví dụ.
Nếu sửa nguồn hình, dùng Typst 0.15.2, Liberation Serif. Ví dụ biên dịch riêng một hình bằng gói Python `typst` từ **gốc** kho hoặc gốc gói:

```sh
python -c 'import typst; typst.compile("docs/report/figures/src/fig-ch2-p1305-core.typ", root=".", output="docs/report/graphics/fig-ch2-p1305-core.pdf", pdf_tags=False)'
```

## Kiểm chứng và nguồn số liệu

- `make sim-all` chạy testbench lõi, AXI4 và Avalon-MM bằng Icarus Verilog. `make vivado-project` tạo project XSim cho lõi; `make vivado-check` chạy AXI Protocol Checker. Cả hai dùng Vivado 2025.2 (`vivado-25`). Không ghi đè project kiểm tra đã có trong `build/kv260/fixed-check/project/`.
- [Chương 2](chapters/main/ch2-design.tex) tính độ trễ lõi từ lúc nhận lệnh đến lúc chuyển tag. [Chương 3](chapters/main/ch3-results.tex) tách kết quả post-route của lõi độc lập, tài nguyên toàn SoC và benchmark CPU–DMA. Thông lượng đoạn đều dùng Fmax tính từ WNS có dấu của miền clock lõi.
- [KV260](graphics/results/kv260/): System ILA qua XVC ghi đủ ciphertext và tag của gói RFC 8439 §2.8.2. [Đo riêng START–DONE](graphics/results/kv260/06-timing.png): mẫu 64 đến 246, 182 chu kỳ (728 ns). Không dùng thời điểm CPU đọc STATUS làm cạnh DONE. Benchmark 250 MHz dùng descriptor 48 byte, 1,000 lượt mỗi kích thước payload.
- [DE10-Standard](graphics/results/de10s/): SignalTap thu 64 bit thấp mỗi beat 128 bit. Bảng 6, Hình 15 và Bảng 10 dùng bản dựng thu SignalTap (6,007 ALM, 10,635 FF, 110.45 MHz). Bảng benchmark dùng một lần chạy, 1,000 lượt cho mỗi kích thước payload. Ảnh terminal không đưa vào báo cáo.

Khi đổi RTL, cấu hình FPGA, clock, DMA hoặc cách đo, kiểm tra lại phạm vi ảnh hưởng trước khi dùng số liệu cũ. Cập nhật bảng, hình, nhận xét, kết luận và README trong cùng thay đổi. Nếu chưa đo lại, ghi rõ cấu hình cũ hoặc để trống kết quả mới. `make check-docs` chỉ phát hiện chênh lệch giữa các bảng, không xác nhận kết quả phần cứng.

## Tài liệu đối chiếu cách trình bày

Các sơ đồ dựa trên RTL của đồ án. Không dùng hình hay số đo trong các bài báo tham khảo thay cho kết quả của bộ tăng tốc.

| Tài liệu | Phần tham khảo |
|---|---|
| [Duong và cộng sự, 2020](https://doi.org/10.1016/j.vlsi.2020.05.003) | Hình 10–11: quan hệ giữa pipeline và chu kỳ. |
| [Pham và cộng sự, 2020](https://doi.org/10.1109/ACCESS.2020.3012581) | Hình 7–9: phân rã toán hạng và thanh ghi. |
| [Pham và cộng sự, 2022](https://doi.org/10.1109/ACCESS.2022.3146148) | Hình 8 và 10: tầng cộng, các làn dữ liệu, thời gian. |
| [Crypto-RV, 2026](https://arxiv.org/abs/2602.04415v1) | Hình 1–4: phân vùng hệ thống, đường hồi tiếp và lịch. |
| [Berkeley Gemmini](https://github.com/ucb-bar/gemmini/blob/master/img/gemmini-system.png) | Phân ranh giới CPU, bộ nhớ và accelerator. |
| [NVIDIA NVDLA](https://nvdla.org/hw/v1/hwarch.html) | Tách giao diện điều khiển và dữ liệu ở cấp hệ thống. |
| [OpenTitan AES](https://opentitan.org/book/hw/ip/aes/doc/aes_block_diagram.svg) | Độ rộng đường dữ liệu, điểm rẽ nhánh và hồi tiếp. |
| [OpenTitan DMA](https://opentitan.org/book/hw/ip/dma/doc/block_diagram.svg) | Quan hệ giữa thanh ghi, FSM và kênh truyền. |
| [lowRISC Ibex](https://ibex-core.readthedocs.io/en/latest/_images/blockdiagram.svg) | Phân cấp khối và các giao diện ra ngoài lõi. |
| [OpenHW CV32E40P](https://docs.openhwgroup.org/projects/cv32e40p-user-manual/en/latest/pipeline.html) | Đường valid và ready ngược chiều qua các tầng. |
