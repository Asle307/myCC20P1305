# Script hỗ trợ

Thư mục `script/` gồm các công cụ chạy mô phỏng, chạy Vivado OOC hàng loạt, sinh vector thử và dọn file sinh ra. Mọi lệnh bên dưới chạy từ thư mục gốc của repository.

| File | Chức năng |
|---|---|
| `run_sim_4variants.py` | Sinh manifest DMA và chạy `tb_aead_dma` trên bốn biến thể bằng `iverilog` và `vvp` |
| `run_vivado_12runs.py` | Chạy 12 lần implementation OOC (3 FPGA x 4 biến thể) và ghi kết quả vào `docs/benchmarks/` |
| `vivado_ooc_impl.tcl` | Flow Vivado non-project cho một cặp (FPGA, biến thể), do `run_vivado_12runs.py` gọi |
| `aead.py` | CLI tương tác: mã hóa hoặc giải mã một message và xuất vector cho `dv/tb_aead.v` |
| `genvec.py` | Thư viện ghi vector cho `dv/tb_aead.v`, do `aead.py` dùng |
| `clean.py` | Xóa file sinh ra theo danh sách cho phép, không đụng file được Git theo dõi |
| `requirements.txt` | Phụ thuộc Python: `cryptography>=42` |

## Điều kiện cần

- Python 3 trong `.venv` với `cryptography` cài từ `requirements.txt`. Tạo môi trường bằng `python3 -m venv .venv` rồi `.venv/bin/pip install -r script/requirements.txt`.
- `iverilog` và `vvp` trong `PATH` cho `run_sim_4variants.py`. Script báo `iverilog/vvp not found` nếu thiếu.
- Vivado 2025.2 trong `PATH` (lệnh `vivado`) cho `run_vivado_12runs.py`, `vivado_ooc_impl.tcl` và `vivado/kv260_dma_bd.tcl`. Cả ba chạy ở chế độ `-mode batch`. `run_vivado_12runs.py` còn gọi `nice` và `ionice`.
- `clean.py` chỉ cần thư viện chuẩn của Python và `git`.

## run_sim_4variants.py

```sh
.venv/bin/python3 script/run_sim_4variants.py                 # sinh manifest rồi chạy cả 4 biến thể
.venv/bin/python3 script/run_sim_4variants.py --variant v3    # một biến thể: v1, v2, v3, v4 hoặc all
.venv/bin/python3 script/run_sim_4variants.py --gen-only      # chỉ sinh manifest
```

Script sinh 103 case vào `dv/vectors/dma_suite/dma_cases.txt` (ciphertext và thẻ lấy từ `cryptography`), biên dịch `tb_aead_dma` với `-g2001 -Wall` và hai tham số `USE_DSP`, `USE_BRAM`, rồi chạy `vvp` với `+CASE_FILE`. Ảnh biên dịch nằm ở `dv/vectors/dma_suite/build/<biến thể>.vvp`. Ánh xạ biến thể: `v1` là (DSP 1, BRAM 1), `v2` là (1, 0), `v3` là (0, 1), `v4` là (0, 0). Mã thoát là 0 khi mọi biến thể được chọn đạt. Danh mục case, định dạng manifest và số chu kỳ nằm trong [dv/README.md](../dv/README.md).

## run_vivado_12runs.py

```sh
.venv/bin/python3 script/run_vivado_12runs.py                                   # cả 12 lần chạy, tuần tự
.venv/bin/python3 script/run_vivado_12runs.py --part xck26-sfvc784-2LV-c        # một FPGA
.venv/bin/python3 script/run_vivado_12runs.py --variant v2_dsp_nobram           # một biến thể
.venv/bin/python3 script/run_vivado_12runs.py --part xck26-sfvc784-2LV-c \
    --variant v2_dsp_nobram --period 3.333 --force                              # ép chạy lại, đặt chu kỳ đầu
```

Tham số:

| Tham số | Giá trị |
|---|---|
| `--part` | `xc7v2000tflg1925-2`, `xc7vx485tffg1761-2`, `xck26-sfvc784-2LV-c` |
| `--variant` | `v1_dsp_bram`, `v2_dsp_nobram`, `v3_nodsp_bram`, `v4_nodsp_nobram` |
| `--period` | Ghi đè chu kỳ xung nhịp của lượt đầu (ns) |
| `--force` | Chạy lại kể cả khi đã có kết quả `CLOSED` trong cache |

Chu kỳ mặc định của lượt đầu là 4.000 ns cho hai FPGA 7-series và 3.333 ns cho XCK26. Biến thể ánh xạ vào top RTL `aead_top_v<N>_*` và số chu kỳ cho mỗi 16 byte: 1.25 cho `v1` và `v2`, 10.0 cho `v3` và `v4`.

Mỗi lần chạy gọi `vivado -mode batch -source script/vivado_ooc_impl.tcl` với tối đa 3 lượt. Một lượt được tính là đóng (`closed`) khi WNS ≥ +0.050 ns, WHS ≥ 0.000 ns và tài nguyên đúng với biến thể: `v1` và `v2` phải có DSP, `v3` và `v4` không có DSP, `v1` và `v3` phải có BRAM, `v2` và `v4` không có BRAM, và URAM bằng 0. Tài nguyên sai làm lần chạy báo lỗi. Chu kỳ lượt sau được chỉnh theo WNS của lượt trước:

- Lượt 1 đóng với WNS ≥ +0.350 ns: lượt 2 thử chu kỳ `max(2.000, chu kỳ - WNS + 0.080)`. Nếu lượt 2 không đóng và chưa đủ 3 lượt, lượt 3 lùi về `chu kỳ lượt 2 - WNS lượt 2 + 0.090` khi chu kỳ đó ngắn hơn kết quả tốt nhất ít nhất 0.050 ns.
- Lượt 1 không đóng: lượt kế dùng `max(1.000, chu kỳ - WNS + 0.120)`, lặp lại một lần nữa nếu cần.
- Lượt 1 đóng với WNS dưới +0.350 ns: dừng ở lượt 1.

Kết quả đóng với chu kỳ ngắn nhất được chọn. Thông lượng tính theo xung nhịp đã đóng: `Gbps = 128 x MHz / (chu kỳ / 16 B) / 1000`.

Đầu ra:

| Đường dẫn | Nội dung |
|---|---|
| `build/vivado_ooc/<part>/<biến thể>/attempt_<NN>_T<chu kỳ>ns/` | `vivado.log`, `console.log`, `utilization.rpt`, `utilization_hier.rpt`, `timing_summary.rpt`, `timing_paths.rpt`, `metrics.txt` của từng lượt |
| `build/vivado_ooc/<part>/<biến thể>/summary.json` | Trạng thái `CLOSED` hoặc `OPEN`, chỉ số của lượt được chọn, danh sách lượt và `fmax_est_mhz` (chỉ để phân tích) |
| `docs/benchmarks/results.csv` | Bảng số liệu của các lần chạy đã đóng |
| `docs/benchmarks/README.md` | Bảng kết quả do script viết lại |

> [!WARNING]
> Script ghi đè `docs/benchmarks/results.csv` và `docs/benchmarks/README.md` ở cuối mỗi lần chạy, và README do script tạo ra bằng tiếng Anh. Sao lưu hoặc xem lại bản đang dùng trước khi chạy.

Lần chạy có `summary.json` ở trạng thái `CLOSED` thỏa giới hạn timing và tài nguyên sẽ được bỏ qua (`[SKIP]`) trừ khi có `--force`. Script đặt biến môi trường `XILINXD_LICENSE_FILE` thành `/home/asle307/.Xilinx/kingofvivado.lic` (hằng `LICENSE` trong mã nguồn) và bỏ `DISPLAY`, nên cần sửa hằng này khi chạy trên máy khác. Đầu ra console dùng các tiền tố `[START]`, `[DONE]`, `[SKIP]`, `[FAIL]`; mã thoát là 1 nếu có lần chạy hỏng.

## vivado_ooc_impl.tcl

Cú pháp, với thư mục làm việc là gốc repository vì đường dẫn RTL là tương đối:

```sh
vivado -mode batch -source script/vivado_ooc_impl.tcl \
    -tclargs <top> <part> <period_ns> <variant> <out_dir>
```

Ví dụ cho lõi dùng trên KV260:

```sh
vivado -mode batch -source script/vivado_ooc_impl.tcl -tclargs \
    aead_top_v2_dsp_nobram xck26-sfvc784-2LV-c 3.333 v2_dsp_nobram build/vivado_ooc/manual
```

Script nạp 12 file RTL dùng chung cùng `rtl/<top>.v` bằng `read_verilog`, rồi chạy `synth_design -mode out_of_context` với đối số bổ sung theo biến thể:

| `variant` | Đối số `synth_design` thêm |
|---|---|
| `v1_dsp_bram` | không có |
| `v2_dsp_nobram` | `-max_bram 0` |
| `v3_nodsp_bram` | `-max_dsp 0` |
| `v4_nodsp_nobram` | `-max_dsp 0 -max_bram 0` |

Part có tên bắt đầu bằng `xck` được thêm `-max_uram 0`. Sau synthesis, script tạo clock `i_clk` với chu kỳ `period_ns`, chạy `opt_design`, `place_design`, `phys_opt_design`, `route_design`, rồi ghi báo cáo vào `out_dir`: `utilization.rpt`, `utilization_hier.rpt`, `timing_summary.rpt`, `timing_paths.rpt` và `metrics.txt` (các khóa `period_ns`, `wns_ns`, `whs_ns`, điểm đầu và điểm cuối của đường setup, `setup_datapath_delay_ns`, điểm đầu và điểm cuối của đường hold). Dòng cuối có dạng `OOC_RESULT top=... part=... variant=... period_ns=... wns_ns=... whs_ns=... out_dir=...`. Script báo lỗi nếu số đối số khác 5 hoặc `variant` không nằm trong bảng.

Block design toàn SoC trên KV260 được dựng bằng `vivado/kv260_dma_bd.tcl`, mô tả trong [docs/architecture/kv260_dma.md](../docs/architecture/kv260_dma.md).

## aead.py và genvec.py

`aead.py` là chương trình dòng lệnh tương tác (hỏi đáp trên stdin), dùng `ChaCha20Poly1305` của `cryptography`:

```sh
.venv/bin/python3 script/aead.py
```

Chương trình hỏi lần lượt: chế độ (`1` mã hóa, `2` giải mã), khóa 32 byte dạng hex, nonce 12 byte dạng hex, AAD, rồi plaintext (mã hóa) hoặc ciphertext và thẻ (giải mã). AAD và plaintext là văn bản UTF-8, hoặc `hex:<chuỗi hex>`, hoặc `-` cho dữ liệu rỗng. Nhấn Enter để lấy giá trị mặc định trong ngoặc vuông: khóa `0001020304050607080910111213141516171819202122232425262728293031`, nonce `000102030405060708091011`, AAD `0001020304050607` (16 ký tự văn bản, tức 16 byte) và plaintext `Hello World!`. Nhấn Enter ở mọi câu hỏi cho phép mã hóa với toàn bộ giá trị mặc định:

```sh
printf '1\n\n\n\n\n' | .venv/bin/python3 script/aead.py
```

Khi mã hóa, chương trình in ciphertext, thẻ và đường dẫn vector. Khi giải mã, chương trình in `Status    : AUTH_OK` và plaintext, hoặc `Status    : INVALID_TAG` với mã thoát 1 nếu thẻ sai. Ciphertext nhập vào có thể là `CT||Tag` liền nhau, khi đó để trống ô thẻ.

Sau mỗi lần chạy thành công, `genvec.write_case` ghi vector vào `dv/vectors/suite/cli_case_enc/` hoặc `cli_case_dec/` và đặt đường dẫn thư mục đó trong `dv/vectors/suite/suite_cases.txt`, là file mà `dv/tb_aead.v` đọc. Mỗi thư mục có năm file hex, dữ liệu theo từ 32 bit:

| File | Nội dung |
|---|---|
| `rtl_config.hex` | 9 dòng hex: khóa 256 bit, nonce 96 bit, thẻ 128 bit (đều đảo byte), rồi sáu dòng 32 bit cho cờ mã hóa, AUTH_OK mong đợi, độ dài AAD, độ dài payload, số beat vào, số beat ra |
| `rtl_input.hex` | Các từ 32 bit của AAD, payload và (khi giải mã) thẻ, mỗi từ đảo byte |
| `rtl_input_control.hex` | Một từ điều khiển cho mỗi từ vào: bit 9 là LAST, bit 8 đánh dấu AAD hoặc thẻ, các bit thấp là số byte hợp lệ |
| `rtl_expected.hex` | Các từ ra mong đợi: ciphertext và thẻ khi mã hóa, plaintext khi giải mã |
| `rtl_expected_control.hex` | Từ điều khiển tương ứng cho mỗi từ ra |

Phần AAD hoặc payload rỗng được ghi thành một từ `00000000` kèm LAST và số byte 0. `genvec.py` không có giao diện dòng lệnh; chỉ import từ `aead.py`.

## clean.py

`clean.py` xóa file sinh ra theo danh sách cho phép. Có hai mức:

```sh
python3 script/clean.py --mode clean --dry-run       # xem trước mức clean
python3 script/clean.py --mode clean
python3 script/clean.py --mode distclean --dry-run   # xem trước mức distclean
python3 script/clean.py --mode distclean
```

`Makefile` bọc script này, và `DRY_RUN=1` tương ứng với `--dry-run`:

```sh
make clean DRY_RUN=1
make clean
make distclean DRY_RUN=1
make distclean
```

Mức `clean` xóa thư mục `.Xil` và `__pycache__`, thư mục `*.cache` và `*.sim` nằm cạnh file `.xpr` cùng tên dưới `vivado/`, các file `*.xpr.backup*` dưới `vivado/`, và file phiên làm việc: `vivado*.log`, `vivado*.jou`, `vivado*.str`, `hs_err_pid*.log`, `xsim*.log`, `xsim*.jou`, `xelab*.log`, `xvlog*.log`, `xvhdl*.log`, `webtalk*.log`, `webtalk*.jou`, `webtalk*.xml`, `clockInfo.txt`, `*.wdb`, `*.wdb.journal`, `*.vcd`, `*.pb`. Mức `distclean` làm thêm việc xóa toàn bộ thư mục `build/`, các thư mục `*.runs`, `*.gen`, `*.hw`, `*.ip_user_files` cạnh file `.xpr` cùng tên dưới `vivado/`, và thư mục `utils_1` trong `*.srcs` của dự án đó.

> [!WARNING]
> `distclean` xóa `build/` (gồm các báo cáo `build/vivado_ooc/` mà `docs/benchmarks/README.md` liên kết tới) và `vivado/kv260_dma/kv260_dma.runs/`, nơi chứa `SOC_top_wrapper.bit`. Các tệp này dựng lại được nhưng tốn nhiều thời gian. Luôn chạy `--dry-run` trước và đóng Vivado trước khi xóa.

Script không bao giờ xóa `.git`, `.venv`, `dv/vectors`, `vectors`, `artifacts`, symlink, file được Git theo dõi, hay thư mục chứa file được Git theo dõi. Nó từ chối chạy nếu `script/clean.py` không nằm ở thư mục gốc của một checkout Git. Mã thoát: 0 khi thành công, 2 khi checkout hoặc tùy chọn không hợp lệ, 1 khi lỗi hệ thống file hoặc Git. Biến `PYTHON` của Makefile (mặc định `python3`) chọn trình thông dịch, ví dụ `make clean PYTHON=.venv/bin/python3`.
