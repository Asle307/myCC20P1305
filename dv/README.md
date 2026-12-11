# Kiểm chứng mô phỏng

Thư mục `dv/` có các nhóm `chacha20/`, `poly1305/`, `aead/`, `top/` và `vectors/`. Bộ kiểm chứng gồm 3 unit testbench cho từng tầng kiến trúc và một bộ 375 test case DMA chạy trên cả hai biến thể 0-BRAM (`dsp` và `nodsp`, tổng 750 lần chạy DMA) bằng `iverilog` và `vvp`. Script điều phối là `script/run_sim.py` (xem [script/README.md](../script/README.md)).

## Thành phần

| File | Vai trò |
|---|---|
| `dv/chacha20/tb_chacha20.v` | Unit testbench kiểm tra `cc20_core` dùng chung theo vector RFC 8439 §2.8.2 (OTK counter 0 và khối counter 1), dự phòng stall và flush/restart, đánh dấu đạt `TB_CHACHA20_PASS` |
| `dv/poly1305/tb_poly1305.v` | Unit testbench kiểm tra `p1305_dsp_mul_fold`, `p1305_dsp_mac` (RFC A.3, N=1..25, K8) và chuỗi KCM `p1305_nodsp_fill/table32/tree26/fold`, đánh dấu đạt `TB_POLY1305_PASS` |
| `dv/aead/tb_aead_engine.v` | Unit testbench kiểm tra song song `aead_engine_dsp` và `aead_engine_nodsp` trên vector RFC 8439 §2.8.2, đánh dấu đạt `TB_AEAD_ENGINE_PASS` |
| `dv/top/tb_aead_dma.v` | Testbench cấp hệ thống `tb_aead_dma`, tham số `USE_DSP` (`1` cho `dsp`, `0` cho `nodsp`), tạo DUT `aead_dma` ở tên `u_dut`, đánh dấu đạt `ALL_TESTS_PASS` |
| `dv/vectors/dma_suite/dma_cases.txt` | Manifest 375 case do `script/run_sim.py` sinh lại ở mỗi lần chạy |
| `dv/vectors/dma_suite/build/` | Thư mục tạm cho ảnh biên dịch `.vvp` (được dọn sau khi chạy xong) |

Testbench `tb_aead_dma` lái cổng AXI4-Lite bằng các task `axi_write` và `axi_read` (địa chỉ 6 bit): nạp khóa, nonce, `AAD_LEN` và `PL_LEN`, rồi ghi CTRL với START và bit chế độ. Luồng vào và luồng ra là AXI4-Stream 128 bit có `tkeep` 16 bit và `tlast`. Bố cục thanh ghi CTRL, STAT, KEY và NONCE nằm trong [đặc tả lõi](../docs/arch/core_specification.md).

Hai biến thể kiểm chứng ở cấp `tb_aead_dma`:

| Biến thể | `USE_DSP` | Top RTL tương ứng |
|---|---:|---|
| `dsp` | 1 | `rtl/common/top/aead_top_dsp.v` |
| `nodsp` | 0 | `rtl/common/top/aead_top_nodsp.v` |

## Chạy mô phỏng

Chạy `make sim` từ thư mục gốc để chạy đủ ba unit testbench, sinh manifest và kiểm tra cả `dsp` lẫn `nodsp`. Cần `iverilog` và `vvp` trong `PATH` cùng Python có cài `cryptography`.

```sh
make sim
```

Để chạy một phần bộ kiểm thử, gọi trực tiếp script:

```sh
.venv/bin/python3 script/run_sim.py --variant dsp   # chỉ chạy DMA cho biến thể dsp
.venv/bin/python3 script/run_sim.py --skip-unit     # bỏ qua 3 unit TB, chỉ chạy DMA
.venv/bin/python3 script/run_sim.py --gen-only      # chỉ chạy unit TB và sinh manifest
```

Một biến thể DMA đạt khi `vvp` thoát với mã 0 và đầu ra có chuỗi `ALL_TESTS_PASS`. Nếu có lỗi, testbench in `TESTS_FAILED: <n> errors across <m> cases` cùng các dòng `FAIL ...` mô tả beat hoặc kiểm tra bị hỏng. Script trả mã thoát 0 chỉ khi mọi unit testbench và biến thể được chọn đều đạt.

Có thể chọn một case duy nhất để gỡ lỗi bằng `+ONLY_CASE=<tên>`; file manifest có thể chọn qua `+CASE_FILE=<đường_dẫn>`. Lệnh `make sim` là đường chạy khuyến nghị vì nó biên dịch đúng danh sách RTL và mô hình mô phỏng cần thiết.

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

## Danh mục 375 test case DMA

Mỗi case có hậu tố `_enc`, `_dec` hoặc `_bad_<aad|ct|tag>`. Case `_bad_*` giải mã dữ liệu bị đảo bit 0 của byte đầu tiên ở AAD, ciphertext hoặc thẻ, và mong đợi `AUTH_OK = 0` trong khi vẫn so khớp plaintext tạm thời ở luồng ra.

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
| `fuzz_<i>` | 220 | 100 bộ (khóa, nonce, AAD 0 đến 80 B, payload 0 đến 300 B) sinh ngẫu nhiên bằng bộ sinh riêng, `bp_mode` 0 hoặc 1, mỗi bộ một case mã hóa và một case giải mã, cộng 20 case `_bad_tag` (mỗi bộ thứ năm). Đối chiếu với thư viện `cryptography` |
| `session_<i>` | 10 | 5 phiên liên tiếp (payload 0, 1, 16, 129, 257 B, AAD `i + 1` B), mỗi phiên đổi khóa và nonce, mã hóa và giải mã. `SOFT_RST` được ghi trước phiên 1 đến 4 (8 case), phiên 0 không reset |

Tổng cộng 375 case, bao gồm 50 case boundary/cadence từ `adapt8_n1` đến `adapt8_n25` (25 cặp mã hóa/giải mã). Phân loại tổng: 170 case mã hóa (`AUTH_OK` mong đợi 0), 170 case giải mã hợp lệ (`AUTH_OK = 1`), 33 case `_bad_*` (`AUTH_OK = 0`) và 2 ca lỗi khung (`ERR_FRAME = 1`). Chạy trên cả hai biến thể `dsp` và `nodsp` cho 750 lần chạy DMA.

`script/run_sim.py` còn kiểm nhịp ổn định: độ dốc số chu kỳ giữa ca `throughput` ngắn nhất và dài nhất phải không vượt 1.00 chu kỳ cho mỗi 16 B ở cả `dsp` và `nodsp`, cho cả mã hóa và giải mã. Cách đo này không phụ thuộc độ trễ cố định ở đầu và cuối gói.

## Các kiểm tra trong `tb_aead_dma`

Ngoài việc so từng beat ra (`tdata`, `tkeep`, `tlast`) với giá trị mong đợi, mỗi case kiểm tra:

- Phản hồi AXI4-Lite: `BRESP` và `RRESP` phải là `2'b00`, mỗi giao dịch có timeout 100 chu kỳ. Testbench ghi W trước AW khi bit 2 của địa chỉ bằng 1, và AW trước W trong trường hợp còn lại, nên cả hai thứ tự đều được kiểm tra.
- Trước START, `STAT.BUSY` phải bằng 0. Sau START, `BUSY` phải lên 1 và các cờ `DONE`, `AUTH_OK`, `ERR_FRAME` phải đã bị xóa.
- Khi `m_axis_tvalid` bật mà `m_axis_tready` thấp, `tvalid`, `tdata`, `tkeep` và `tlast` phải giữ nguyên ở chu kỳ sau.
- Không có beat ra thừa trong lúc truyền và 8 chu kỳ sau beat cuối.
- Khi xong, STAT phải đúng: `BUSY = 0`, `DONE = 1`, `AUTH_OK` và `ERR_FRAME` bằng giá trị mong đợi trong manifest.
- Watchdog 200,000 chu kỳ cho luồng của mỗi case, polling STAT tối đa 2000 lần, và watchdog toàn cục 50,000,000 chu kỳ.

Trước regression đầy đủ, testbench nhận beat AAD đầu rồi ghi SOFT_RST khi BUSY và kiểm trạng thái về idle. Các ca sau kiểm tra việc khởi động lại bình thường. Hai ca `frame_early_last` và `frame_bad_keep` kiểm lỗi `TLAST` sớm và `TKEEP` sai.

Với case có `do_soft_rst`, testbench ghi `0x4` (`SOFT_RST`) vào CTRL và đợi 3 chu kỳ trước khi cấu hình phiên mới.

## Đo tốc độ chu kỳ

Testbench in một dòng cho mỗi case:

```text
CASE <tên> total_cycles=<n> stream_cycles=<n> cyc_per_16b=<x> auth_ok=<0|1> err_frame=<0|1> errors=<n>
```

`stream_cycles` đếm từ beat đầu tiên được chấp nhận (vào hoặc ra) đến beat ra cuối cùng, tính cả hai đầu. `total_cycles` đếm từ lúc `STAT.BUSY` lên 1 đến khi đọc được `STAT.DONE`, gồm 8 chu kỳ kiểm tra beat thừa và thời gian polling. `cyc_per_16b` bằng `total_cycles` chia số khối 16 byte của payload, nên bao gồm cả độ trễ khởi động và cao hơn ở message ngắn.

Hiệu `stream_cycles` giữa `throughput_p16384` và `throughput_p4096` (cùng AAD 16 B, chênh nhau 768 khối 16 byte) xác nhận tốc độ ổn định của hai biến thể: `1.00` chu kỳ / 16 B cho cả `dsp` và `nodsp`, khớp với công thức tính thông lượng trong [docs/bench/README.md](../docs/bench/README.md).

### Stall và negative handshake self-tests

`FAULT_STALL_MODE` của `tb_aead_dma` và `P_FAULT_STALL_MODE` của `tb_avalon_st_wrap` là tham số fault injection. Giá trị 0 tắt tiêm lỗi; các chế độ khác làm sai một tín hiệu đầu ra đang bị stall để xác nhận monitor phát hiện lỗi, gồm `TVALID`, `TDATA`, `TLAST` và mask (`TKEEP` hoặc SOP tùy bench). Chạy regression chuẩn `make sim` và `make -C quartus test` để tự động chạy negative handshake self-tests.

Plusarg `+ONLY_CASE=<tên>` chỉ chạy case được chọn, hữu ích khi gỡ lỗi; `+CASE_FILE=<đường_dẫn>` chọn manifest. Kết quả `ALL_TESTS_PASS` hoặc `TB_AVALON_ST_WRAP_PASS` in `stall_checks=<n>`. Regression yêu cầu `stall_checks` lớn hơn 0 để chắc rằng tình huống backpressure đã được quan sát, ngoài việc các negative self-tests phải thất bại như dự kiến.
