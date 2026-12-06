# Triển khai bằng Vivado

Cần Vivado 2025.2 trong `PATH` và giấy phép hỗ trợ `xck26-sfvc784-2LV-c`. Chạy các lệnh từ thư mục gốc. Hai target trong [Makefile](../Makefile) gọi Vivado ở chế độ batch, không cần `DISPLAY` và dùng cấu hình giấy phép mặc định.

## Bitstream KV260

[kv260_dma_bd.tcl](kv260_dma_bd.tcl) dựng block design `SOC_top` với `aead_top_dsp` và AXI DMA 128 bit. Tần số mặc định là 250 MHz. Dùng `MHZ` để chọn tần số mục tiêu, tối đa 300 MHz. Hai mức đã đóng timing toàn SoC là 250 MHz và 300 MHz.

```sh
make bitstream
make bitstream MHZ=300
```

Target này chạy synthesis và implementation rồi ghi bitstream vào `build/kv260_dma_project/kv260_dma.runs/impl_1/SOC_top_wrapper.bit`. Báo cáo `clocks.rpt`, `utilization.rpt` và `timing_summary.rpt` nằm trong `build/kv260_impl/`. Hai lệnh dùng chung đường dẫn đầu ra, nên lưu bản cần giữ trước khi chạy lại ở tần số khác. Xem [kiến trúc KV260](../docs/architecture/kv260_dma.md) để biết sơ đồ kết nối và bản đồ thanh ghi.

Cảnh báo `[PSU-1]` và `[PSU-2]` về preset DDRC của PS8 có thể xuất hiện khi dựng hoặc kiểm tra block design. Đây là các cảnh báo đã có từ trước và không ảnh hưởng đến việc nạp riêng phần PL bằng tệp `.bit` trên KV260: PS đã khởi tạo DDR4 khi khởi động. Hai segment `HP0_DDR_HIGH` và `HP1_DDR_HIGH` đều bắt đầu tại `0x8_0000_0000`, lần lượt cho MM2S đọc và S2MM ghi. Trước khi chạy trên board, kiểm tra xung nhịp thực tế theo [hướng dẫn host](../software/README.md).

## Mở block design trong GUI

Nếu chưa có project, chạy lệnh dưới đây để tạo block design và wrapper ở 250 MHz mà không chạy synthesis hay implementation:

```sh
(unset DISPLAY; vivado -mode batch -nojournal -nolog -source vivado/kv260_dma_bd.tcl)
```

Trong Vivado GUI, chọn **Open Project** và mở `build/kv260_dma_project/kv260_dma.xpr`. Đây cũng là project do `make bitstream` tạo. Muốn mở lại thì dùng tệp `.xpr` hiện có, vì chạy lại Tcl sẽ tạo lại project với `-force`. Các tệp `.xpr` và `.bd` của hai project cũ, một cho lõi và một cho hệ thống KV260 DMA, chỉ còn trong lịch sử Git. Mã nguồn để dựng project hiện nằm trong RTL và Tcl.

## Triển khai riêng hai biến thể (OOC)

```sh
make ooc
```

[run_vivado_kv260.py](../script/run_vivado_kv260.py) gọi [vivado_ooc_impl.tcl](vivado_ooc_impl.tcl) để tổng hợp, đặt và đi dây riêng `aead_top_dsp` và `aead_top_nodsp`, không dựng block design. Kết quả CSV mặc định nằm tại `build/vivado_ooc/results.csv`. Xem [hướng dẫn script](../script/README.md#run_vivado_kv260py) để biết tùy chọn và [benchmark](../docs/benchmarks/README.md) để biết điều kiện công bố số liệu. Timing OOC không thay cho timing toàn SoC.
