# Script hỗ trợ

Thư mục `script/` gồm các công cụ chạy mô phỏng, triển khai Vivado OOC cho Kria KV260, sinh vector kiểm tra và dọn file sinh ra. Mọi lệnh bên dưới chạy từ thư mục gốc của repository.

| File | Chức năng |
|---|---|
| `run_sim.py` | Chạy 3 unit testbench, sinh manifest DMA 103 case và chạy `tb_aead_dma` cho `dsp` và `nodsp` bằng `iverilog` và `vvp` |
| `run_vivado_kv260.py` | Chạy Vivado OOC cho hai biến thể `dsp` và `nodsp` trên `xck26-sfvc784-2LV-c` và ghi kết quả vào `docs/benchmarks/results.csv` |
| `vivado_ooc_impl.tcl` | Flow Vivado non-project OOC cho một biến thể trên `xck26-sfvc784-2LV-c`, do `run_vivado_kv260.py` gọi |
| `aead.py` | CLI tương tác: mã hóa hoặc giải mã một message và xuất vector mẫu vào `dv/vectors/suite/` |
| `genvec.py` | Thư viện ghi vector dạng hex vào `dv/vectors/suite/`, do `aead.py` dùng |
| `clean.py` | Xóa file sinh ra theo danh sách cho phép, không đụng file được Git theo dõi |
| `requirements.txt` | Phụ thuộc Python: `cryptography>=42` |

## Điều kiện cần

- Python 3 trong `.venv` với `cryptography` cài từ `requirements.txt`. Tạo môi trường bằng `python3 -m venv .venv` rồi `.venv/bin/pip install -r script/requirements.txt`.
- `iverilog` và `vvp` trong `PATH` cho `run_sim.py`.
- Vivado 2025.2 trong `PATH` (lệnh `vivado`) cho `run_vivado_kv260.py`, `vivado_ooc_impl.tcl` và `vivado/kv260_dma_bd.tcl`. Cả ba chạy ở chế độ `-mode batch`. `run_vivado_kv260.py` còn gọi `nice` và `ionice`.
- `clean.py` chỉ cần thư viện chuẩn của Python và `git`.

## `run_sim.py`

```sh
.venv/bin/python3 script/run_sim.py                 # chạy 3 unit TB, sinh manifest, chạy dsp và nodsp
.venv/bin/python3 script/run_sim.py --variant dsp   # một biến thể: dsp, nodsp hoặc all
.venv/bin/python3 script/run_sim.py --skip-unit     # bỏ qua unit TB, chỉ chạy DMA
.venv/bin/python3 script/run_sim.py --gen-only      # chạy unit TB và chỉ sinh manifest DMA
```

Script nạp toàn bộ RTL từ `rtl/{chacha20,poly1305,aead,top}/*.v` cùng `dv/common/xilinx_sim_prims.v`, biên dịch với `iverilog -g2001 -Wall` và chạy `vvp`. Ba unit testbench (`tb_chacha20`, `tb_poly1305`, `tb_aead_engine`) chạy trước (trừ khi có `--skip-unit`), sau đó script sinh 103 case vào `dv/vectors/dma_suite/dma_cases.txt` bằng `cryptography` và chạy `dv/top/tb_aead_dma.v` với `-Ptb_aead_dma.USE_DSP=1` (`dsp`) và `-Ptb_aead_dma.USE_DSP=0` (`nodsp`). Ảnh `.vvp` tạm trong `dv/vectors/dma_suite/build/` được dọn ở cuối quá trình. Chi tiết testbench nằm trong [dv/README.md](../dv/README.md).

## `run_vivado_kv260.py`

```sh
.venv/bin/python3 script/run_vivado_kv260.py                              # chạy cả dsp và nodsp
.venv/bin/python3 script/run_vivado_kv260.py --variant dsp                # chỉ một biến thể: dsp hoặc nodsp
.venv/bin/python3 script/run_vivado_kv260.py --variant nodsp \
    --period 4.238 --force                                                # ép chạy lại, đặt chu kỳ đầu
```

Tham số:

| Tham số | Giá trị |
|---|---|
| `--variant` | `dsp` (`aead_top_dsp`, 1.25 chu kỳ / 16 B) hoặc `nodsp` (`aead_top_nodsp`, 10.0 chu kỳ / 16 B) |
| `--period` | Ghi đè chu kỳ xung nhịp của lượt đầu (ns, độ chính xác 1 ps) |
| `--force` | Chạy lại kể cả khi đã có kết quả `CLOSED` hợp lệ trong cache |

Cả hai biến thể đều chạy trên `xck26-sfvc784-2LV-c` với chu kỳ khởi đầu mặc định 3.333 ns (300.030 MHz). Script gọi `vivado -mode batch -source script/vivado_ooc_impl.tcl` (tối đa 2 lượt cho `dsp` và 3 lượt cho `nodsp`) và kiểm tra:

- Timing sau route: `WNS >= +0.050 ns` và `WHS >= 0.000 ns`. Riêng `dsp` yêu cầu đóng ở mức từ 300.0 MHz trở lên.
- Ràng buộc tài nguyên: `dsp` phải đạt đúng `40 DSP, 0 RAMB36, 0 RAMB18, 0 URAM`; `nodsp` phải đạt đúng `0 DSP, 0 RAMB36, 0 RAMB18, 0 URAM`. Sai tài nguyên báo `RESOURCE_FAIL`.

Lần chạy có `summary.json` ở trạng thái `CLOSED` mà file nguồn RTL và `vivado_ooc_impl.tcl` chưa thay đổi sẽ được bỏ qua (`[SKIP]`) trừ khi có `--force`. Đầu ra:

| Đường dẫn | Nội dung |
|---|---|
| `build/vivado_ooc/xck26-sfvc784-2LV-c/<variant>/attempt_<NN>_T<chu kỳ>ns/` | `vivado.log`, `console.log`, `utilization.rpt`, `utilization_hier.rpt`, `timing_summary.rpt`, `timing_paths.rpt`, `metrics.txt` |
| `build/vivado_ooc/xck26-sfvc784-2LV-c/<variant>/summary.json` | Trạng thái (`CLOSED`, `OPEN` hoặc `RESOURCE_FAIL`), chỉ số của lượt chọn, danh sách lượt và `fmax_est_mhz` |
| `docs/benchmarks/results.csv` | Bảng số liệu CSV của các biến thể đã đóng |

Script chỉ cập nhật `docs/benchmarks/results.csv` và không ghi đè `docs/benchmarks/README.md`. Console dùng các tiền tố `[START]`, `[DONE]`, `[SKIP]`, `[FAIL]`, `[BLOCKED-LICENSE]`.

## `vivado_ooc_impl.tcl`

Cú pháp, với thư mục làm việc là gốc repository vì đường dẫn RTL là tương đối:

```sh
vivado -mode batch -source script/vivado_ooc_impl.tcl \
    -tclargs <top> <part> <period_ns> <variant> <out_dir>
```

Ví dụ chạy tay cho `aead_top_dsp`:

```sh
vivado -mode batch -source script/vivado_ooc_impl.tcl -tclargs \
    aead_top_dsp xck26-sfvc784-2LV-c 3.333 dsp build/vivado_ooc/manual
```

Script chỉ chấp nhận part `xck26-sfvc784-2LV-c`, nạp 12 file RTL dùng chung từ `rtl/{chacha20,poly1305,aead,top}/` cùng `rtl/top/<top>.v`, rồi chạy `synth_design -mode out_of_context` với cờ ràng buộc theo biến thể:

| `variant` | `top` bắt buộc | Đối số `synth_design` thêm |
|---|---|---|
| `dsp` | `aead_top_dsp` | `-max_bram 0 -max_uram 0` |
| `nodsp` | `aead_top_nodsp` | `-max_dsp 0 -max_bram 0 -max_uram 0` |

Sau synthesis, script tạo clock `i_clk` với chu kỳ `period_ns`, chạy `opt_design`, `place_design`, `phys_opt_design`, `route_design`, rồi ghi `utilization.rpt`, `utilization_hier.rpt`, `timing_summary.rpt`, `timing_paths.rpt` và `metrics.txt` vào `out_dir`. Dòng cuối có dạng `OOC_RESULT top=... part=... variant=... period_ns=... wns_ns=... whs_ns=... out_dir=...`.

Block design toàn SoC trên KV260 được dựng bằng `vivado/kv260_dma_bd.tcl`, mô tả trong [docs/architecture/kv260_dma.md](../docs/architecture/kv260_dma.md).

## `aead.py` và `genvec.py`

`aead.py` là chương trình dòng lệnh tương tác (hỏi đáp trên stdin), dùng `ChaCha20Poly1305` của `cryptography`:

```sh
.venv/bin/python3 script/aead.py
```

Chương trình hỏi lần lượt: chế độ (`1` mã hóa, `2` giải mã), khóa 32 byte dạng hex, nonce 12 byte dạng hex, AAD, rồi plaintext (mã hóa) hoặc ciphertext và thẻ (giải mã). AAD và plaintext là văn bản UTF-8, hoặc `hex:<chuỗi hex>`, hoặc `-` cho dữ liệu rỗng. Nhấn Enter để lấy giá trị mặc định trong ngoặc vuông: khóa `0001020304050607080910111213141516171819202122232425262728293031`, nonce `000102030405060708091011`, AAD `0001020304050607` (16 byte) và plaintext `Hello World!`. Nhấn Enter ở mọi câu hỏi cho phép mã hóa với toàn bộ giá trị mặc định:

```sh
printf '1\n\n\n\n\n' | .venv/bin/python3 script/aead.py
```

Khi mã hóa, chương trình in ciphertext, thẻ và đường dẫn vector. Khi giải mã, chương trình in `Status    : AUTH_OK` và plaintext, hoặc `Status    : INVALID_TAG` với mã thoát 1 nếu thẻ sai. Ciphertext nhập vào có thể là `CT||Tag` liền nhau, khi đó để trống ô thẻ.

Sau mỗi lần chạy thành công, `genvec.write_case` ghi năm file hex (`rtl_config.hex`, `rtl_input.hex`, `rtl_input_control.hex`, `rtl_expected.hex`, `rtl_expected_control.hex`) vào `dv/vectors/suite/cli_case_enc/` hoặc `cli_case_dec/` và cập nhật `dv/vectors/suite/suite_cases.txt`. `genvec.py` không có giao diện dòng lệnh, chỉ dùng qua import từ `aead.py`.

## `clean.py`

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

Mức `clean` xóa thư mục `.Xil` và `__pycache__`, thư mục `*.cache` và `*.sim` nằm cạnh file `.xpr` cùng tên dưới `vivado/`, các file `*.xpr.backup*` dưới `vivado/`, và file phiên làm việc (`vivado*.log`, `vivado*.jou`, `vivado*.str`, `hs_err_pid*.log`, `xsim*.log`, `xsim*.jou`, `xelab*.log`, `xvlog*.log`, `xvhdl*.log`, `webtalk*.log`, `webtalk*.jou`, `webtalk*.xml`, `clockInfo.txt`, `*.wdb`, `*.wdb.journal`, `*.vcd`, `*.pb`). Mức `distclean` xóa thêm toàn bộ thư mục `build/` (gồm `build/vivado_ooc/`, `build/kv260_impl*/` và `build/kv260_dma_project/`), các thư mục `*.runs`, `*.gen`, `*.hw`, `*.ip_user_files` cạnh file `.xpr` dưới `vivado/`, và `utils_1` trong `*.srcs`.

> [!WARNING]
> `distclean` xóa `build/` (chứa báo cáo `build/vivado_ooc/`, `build/kv260_impl*/` mà `docs/benchmarks/README.md` liên kết tới, cùng bitstream `SOC_top_wrapper.bit`). Luôn chạy `--dry-run` trước và đóng Vivado trước khi xóa.

Script không bao giờ xóa `.git`, `.venv`, `dv/vectors`, `vectors`, `artifacts`, symlink, file được Git theo dõi, hay thư mục chứa file được Git theo dõi. Nó từ chối chạy nếu `script/clean.py` không nằm ở thư mục gốc của một checkout Git. Mã thoát: 0 khi thành công, 2 khi checkout hoặc tùy chọn không hợp lệ, 1 khi lỗi hệ thống file hoặc Git.
