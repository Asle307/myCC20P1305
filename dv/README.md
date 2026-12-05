# Kiểm chứng AEAD DMA

Thư mục này chứa testbench của module `rtl/aead_dma.v`, tức lõi ChaCha20-Poly1305 128-bit với cổng AXI4-Lite cho cấu hình và hai cổng AXI4-Stream cho dữ liệu. Một bộ 103 test case chạy trên cả bốn biến thể `USE_DSP`/`USE_BRAM`, tổng cộng 412 lần chạy, bằng `iverilog` và `vvp`. Script điều phối là `script/run_sim_4variants.py` (xem [script/README.md](../script/README.md)).

## Thành phần

| File | Vai trò |
|---|---|
| `dv/tb_aead_dma.v` | Testbench `tb_aead_dma`, tham số `USE_DSP` và `USE_BRAM`, tạo DUT `aead_dma` ở tên `u_dut` |
| `dv/common/xilinx_sim_prims.v` | Mô hình hành vi của hai primitive Xilinx `LUT6_2` và `RAM32M` dùng cho `rtl/p1305_nodsp_*.v` của các biến thể không DSP |
| `dv/vectors/dma_suite/dma_cases.txt` | Manifest do `script/run_sim_4variants.py` sinh ra, được tạo lại ở mỗi lần chạy |
| `dv/vectors/dma_suite/build/` | Ảnh `vvp` đã biên dịch (`v1.vvp` đến `v4.vvp`) |

Testbench lái cổng AXI4-Lite bằng các task `axi_write` và `axi_read` (địa chỉ 6 bit): nạp khóa, nonce, `AAD_LEN` và `PL_LEN`, rồi ghi CTRL với START và bit chế độ. Luồng vào và luồng ra là AXI4-Stream 128 bit có `tkeep` 16 bit và `tlast`. Bố cục thanh ghi CTRL, STAT, KEY và NONCE nằm trong [docs/architecture/kv260_dma.md](../docs/architecture/kv260_dma.md).

Bốn biến thể:

| Biến thể | `USE_DSP` | `USE_BRAM` | Top RTL tương ứng |
|---|---:|---:|---|
| `v1` | 1 | 1 | `aead_top_v1_dsp_bram` |
| `v2` | 1 | 0 | `aead_top_v2_dsp_nobram` |
| `v3` | 0 | 1 | `aead_top_v3_nodsp_bram` |
| `v4` | 0 | 0 | `aead_top_v4_nodsp_nobram` |

Testbench tạo DUT trực tiếp từ `aead_dma` với hai tham số trên, nên các file `aead_top_v*.v` không nằm trong danh sách biên dịch.

## Chạy mô phỏng

Từ thư mục gốc của repository, với `iverilog` và `vvp` có trong `PATH`:

```sh
.venv/bin/python3 script/run_sim_4variants.py                 # sinh manifest, chạy v1 đến v4
.venv/bin/python3 script/run_sim_4variants.py --variant v2    # chỉ một biến thể
.venv/bin/python3 script/run_sim_4variants.py --gen-only      # chỉ sinh manifest
```

Mỗi lần chạy sinh lại `dma_cases.txt` rồi biên dịch từng biến thể và chạy `vvp`. Cả bốn biến thể mất khoảng 1 phút 4 giây trên máy phát triển. Script in toàn bộ đầu ra của `vvp` cho từng biến thể, sau đó in bảng tổng kết:

```text
Variant summary
variant  USE_DSP  USE_BRAM  result
v1       1        1         PASS
v2       1        0         PASS
v3       0        1         PASS
v4       0        0         PASS
Cases: 103
```

Một biến thể đạt khi `vvp` thoát với mã 0 và đầu ra có chuỗi `ALL_TESTS_PASS`; testbench in dòng `ALL_TESTS_PASS: 103 cases, USE_DSP=<d> USE_BRAM=<b>`. Nếu có lỗi, testbench in `TESTS_FAILED: <n> errors across <m> cases` cùng các dòng `FAIL ...` mô tả beat hoặc kiểm tra bị hỏng. Script trả mã thoát 0 chỉ khi cả bốn biến thể đạt.

Để chạy tay một biến thể (ví dụ `v2`, `USE_DSP=1`, `USE_BRAM=0`):

```sh
iverilog -g2001 -Wall -s tb_aead_dma \
    -Ptb_aead_dma.USE_DSP=1 -Ptb_aead_dma.USE_BRAM=0 \
    -o dv/vectors/dma_suite/build/v2.vvp \
    rtl/cc20_qr.v rtl/cc20_round.v rtl/aead_ks_fifo.v rtl/cc20_d4.v \
    rtl/p1305_dsp_mac.v rtl/aead_engine_dsp.v rtl/cc20_2qr.v \
    rtl/p1305_nodsp_heaps.v rtl/p1305_nodsp_tables.v rtl/p1305_nodsp.v \
    rtl/aead_engine_nodsp.v rtl/aead_dma.v \
    dv/common/xilinx_sim_prims.v dv/tb_aead_dma.v
vvp dv/vectors/dma_suite/build/v2.vvp +CASE_FILE=dv/vectors/dma_suite/dma_cases.txt
```

Plusarg `+CASE_FILE` chọn manifest. Khi bỏ qua, testbench dùng `dv/vectors/dma_suite/dma_cases.txt` theo thư mục làm việc hiện tại, nên cần chạy từ thư mục gốc.

## Định dạng manifest

Mỗi case chiếm một khối trong `dma_cases.txt`:

1. Một dòng tiêu đề: `<tên> <mode> <aad_len> <pl_len> <exp_auth_ok> <exp_err_frame> <bp_mode> <do_soft_rst> <số beat vào> <số beat ra>`. `mode` là 1 cho mã hóa và 0 cho giải mã.
2. Một dòng 8 từ khóa 32 bit dạng hex (little endian theo từng từ).
3. Một dòng 3 từ nonce 32 bit dạng hex.
4. Các beat vào, rồi các beat ra mong đợi, mỗi beat một dòng `<tdata 128 bit hex> <tkeep 16 bit hex> <tlast>`. Byte đầu của luồng nằm ở lane thấp nhất của `tdata`.

Giá trị mong đợi (ciphertext, thẻ, plaintext) do thư viện `cryptography` (`ChaCha20Poly1305`) tính độc lập với RTL. Hai vector RFC được kiểm bằng `assert` trên thẻ ngay trong script: thẻ `1ae10b594f09e26a7e902ecbd0600691` cho §2.8.2 và `eead9d67890cbb22392336fea1851f38` cho Phụ lục A.5. Mỗi case nằm trong giới hạn 2048 beat của bộ nhớ testbench (`LP_MAX_BEATS`).

Khung luồng vào là AAD, payload (hoặc ciphertext khi giải mã), rồi thẻ 16 byte khi giải mã. AAD và payload được độn lên bội số của 16 byte. Luồng ra khi mã hóa là ciphertext (độn bằng 0) rồi thẻ, khi giải mã là plaintext (độn bằng 0). `tlast` chỉ bật ở beat cuối của mỗi luồng.

`bp_mode` điều khiển áp lực ngược và kiểu `tkeep`:

| `bp_mode` | Hành vi |
|---|---|
| 0 | Không áp lực ngược, `m_axis_tready` luôn 1 |
| 1 | Ngẫu nhiên (LFSR 32 bit): nguồn bỏ qua khoảng 1 trên 4 cơ hội phát beat, đích hạ `tready` khoảng 1 trên 8 chu kỳ |
| 2 | Nặng: `m_axis_tready` chỉ lên 1 một chu kỳ trong 13 |
| 3 | Không áp lực ngược, nhưng beat cuối của AAD và của payload (hoặc ciphertext) mang `tkeep` đúng số byte thật thay vì `0xFFFF` |

## Danh mục 103 test case

Mỗi case có hậu tố `_enc`, `_dec` hoặc `_bad_<aad|ct|tag>`. Case `_bad_*` giải mã dữ liệu bị đảo bit 0 của byte đầu tiên ở AAD, ciphertext hoặc thẻ, và mong đợi AUTH_OK = 0 trong khi vẫn so khớp plaintext tạm thời ở luồng ra.

| Nhóm | Số case | Nội dung |
|---|---:|---|
| `rfc_8439_2_8_2` | 5 | RFC 8439 §2.8.2: mã hóa, giải mã, sai AAD, sai ciphertext, sai thẻ |
| `rfc_8439_a5` | 3 | RFC 8439 Phụ lục A.5: mã hóa, giải mã, sai thẻ |
| `empty_a<A>_p<P>` | 11 | (AAD, payload) = (0,0), (0,1), (1,0), (16,0), (17,0), mỗi cặp một case mã hóa và một case giải mã, cộng `empty_a0_p0_bad_tag` |
| `boundary_p<P>_a<A>` | 40 | 20 độ dài payload 1, 2, 7, 15, 16, 17, 31, 32, 33, 63, 64, 65, 127, 128, 129, 191, 192, 255, 256, 257 B, mỗi độ dài mã hóa và giải mã. Độ dài AAD lặp theo chu kỳ 0, 1, 12, 13, 15, 16, 17, 31, 32, 33 B. Các cặp ở vị trí chẵn của danh sách độ dài dùng phần độn bẩn (byte `(0xA5 + 17*i) & 0xFF`) thay vì số 0 |
| `exact_keep_a<A>_p<P>` | 6 | `bp_mode` 3, (AAD, payload) = (1,17), (17,33), (15,129), mã hóa và giải mã, `tkeep` đúng từng byte ở beat cuối mỗi phần |
| `random_bp_p<P>` | 12 | `bp_mode` 1, payload 7, 129, 257, 4096 B với AAD 13 B: mã hóa, giải mã và sai thẻ cho mỗi độ dài |
| `heavy_bp_p<P>` | 8 | `bp_mode` 2, payload 15, 129, 257, 4096 B với AAD 17 B, mã hóa và giải mã |
| `throughput_p<P>` | 8 | Payload 4096 và 16384 B với AAD 16 B: mã hóa, giải mã, sai ciphertext và sai thẻ |
| `session_<i>` | 10 | 5 phiên liên tiếp (payload 0, 1, 16, 129, 257 B, AAD `i + 1` B), mỗi phiên đổi khóa và nonce, mã hóa và giải mã. `SOFT_RST` được ghi trước phiên 1 đến 4 (8 case), phiên 0 không reset |

Tổng cộng 103 case: 45 case mã hóa (AUTH_OK mong đợi 0), 45 case giải mã hợp lệ (AUTH_OK = 1) và 13 case `_bad_*` (AUTH_OK = 0). Mỗi biến thể chạy đủ 103 case nên cả bộ có 412 lần chạy.

## Các kiểm tra trong testbench

Ngoài việc so từng beat ra (`tdata`, `tkeep`, `tlast`) với giá trị mong đợi, mỗi case kiểm tra:

- Phản hồi AXI4-Lite: `BRESP` và `RRESP` phải là `2'b00`, mỗi giao dịch có timeout 100 chu kỳ. Testbench ghi W trước AW khi bit 2 của địa chỉ bằng 1, và AW trước W trong trường hợp còn lại, nên cả hai thứ tự đều được dùng.
- Trước START, STAT.BUSY phải bằng 0. Sau START, BUSY phải lên 1 và các cờ DONE, AUTH_OK, ERR_FRAME phải đã bị xóa.
- Khi `m_axis_tvalid` bật mà `m_axis_tready` thấp, `tvalid`, `tdata`, `tkeep` và `tlast` phải giữ nguyên ở chu kỳ sau.
- Không có beat ra thừa trong lúc truyền và 8 chu kỳ sau beat cuối.
- Khi xong, STAT phải đúng: BUSY = 0, DONE = 1, AUTH_OK và ERR_FRAME bằng giá trị mong đợi trong manifest (ERR_FRAME mong đợi luôn bằng 0 ở bộ này).
- Watchdog 200,000 chu kỳ cho luồng của mỗi case, polling STAT tối đa 2000 lần, và watchdog toàn cục 50,000,000 chu kỳ.

Với case có `do_soft_rst`, testbench ghi `0x4` (SOFT_RST) vào CTRL và đợi 3 chu kỳ trước khi cấu hình phiên mới.

## Số chu kỳ

Testbench in một dòng cho mỗi case:

```text
CASE <tên> total_cycles=<n> stream_cycles=<n> cyc_per_16b=<x> auth_ok=<0|1> err_frame=<0|1> errors=<n>
```

`stream_cycles` đếm từ beat đầu tiên được chấp nhận (vào hoặc ra) đến beat ra cuối cùng, tính cả hai đầu. `total_cycles` đếm từ lúc STAT.BUSY lên 1 đến khi đọc được STAT.DONE, gồm 8 chu kỳ kiểm tra beat thừa và thời gian polling. `cyc_per_16b` bằng `total_cycles` chia số khối 16 byte của payload, nên bao cả độ trễ khởi động và cao hơn ở message ngắn.

Tốc độ ở trạng thái ổn định lấy từ hiệu `stream_cycles` giữa hai case `throughput_p16384` và `throughput_p4096` (cùng AAD 16 B, chênh nhau 768 khối 16 byte):

| Biến thể | Mã hóa, 4096 B | Mã hóa, 16384 B | Hiệu chia 768 | Giải mã, 4096 B | Giải mã, 16384 B | Hiệu chia 768 |
|---|---:|---:|---:|---:|---:|---:|
| `v1`, `v2` | 359 | 1319 | 1.25 | 322 | 1282 | 1.25 |
| `v3`, `v4` | 2588 | 10268 | 10.0 | 2562 | 10242 | 10.0 |

Các số trong bảng là `stream_cycles`. Vậy `v1` và `v2` đạt 1.25 chu kỳ cho mỗi 16 byte, còn `v3` và `v4` đạt 10.0 chu kỳ cho mỗi 16 byte, trùng với con số dùng trong [docs/benchmarks/README.md](../docs/benchmarks/README.md). Giá trị `cyc_per_16b` của case mã hóa 16384 B, gồm cả độ trễ khởi động, là 1.459 (`v1`, `v2`), 10.356 (`v3`) và 10.137 (`v4`).

## Testbench lõi gốc

`dv/tb_aead.v` kiểm tra mô-đun `aead_cc20_p1305` (xung nhịp 5 ns) với các thư mục case dưới `dv/vectors/suite/` (liệt kê trong `suite_cases.txt`), in `PASS (...)` hoặc `FAIL ...` cho từng case. Testbench dùng các thành phần trong `dv/common/` và preset sóng `dv/waves/tb_aead.wcfg` do `dv/waves/gui.tcl` chọn; `script/aead.py` ghi case mẫu `cli_case_enc` hoặc `cli_case_dec` vào `dv/vectors/suite/` để chạy trong dự án Vivado GUI `vivado/core/core.xpr`.
