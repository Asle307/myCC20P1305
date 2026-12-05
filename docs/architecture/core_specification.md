# Đặc tả kiến trúc lõi AEAD ChaCha20-Poly1305

Lõi AEAD ChaCha20-Poly1305 (`myCC20P1305`) thực hiện chuẩn [RFC 8439](../references.md) (mục 2.3, 2.5, 2.6 và 2.8) trên bus dữ liệu `AXI4-Stream` 128 bit và bus cấu hình `AXI4-Lite` 32 bit. Tên cổng, độ rộng bit, địa chỉ thanh ghi, trạng thái FSM và số chu kỳ dưới đây đối chiếu trực tiếp từ mã nguồn trong `rtl/`.

## Phân cấp mô-đun và bốn biến thể tổng hợp

Cả bốn biến thể đều dùng chung tầng điều khiển đỉnh `aead_dma` (`rtl/aead_dma.v`) với hai tham số `USE_DSP` và `USE_BRAM`. Tầng này quản lý giao diện cấu hình `AXI4-Lite`, khóa ghi khi lõi đang chạy, phát lệnh mềm `SOFT_RST`, và chọn một trong hai lõi mật mã nội bộ theo tham số `USE_DSP`:

- Khi `USE_DSP != 0`, `aead_dma` gọi `aead_engine_dsp` (`rtl/aead_engine_dsp.v`), gồm bộ sinh keystream 4 vòng nối tiếp `cc20_d4` (`rtl/cc20_d4.v`, 16 `cc20_qr`), bộ đệm keystream 64 ô 128 bit `aead_ks_fifo` (`rtl/aead_ks_fifo.v`), và bộ nhân tích lũy 64 DSP `p1305_dsp_mac` (`rtl/p1305_dsp_mac.v`). Tham số `USE_BRAM` chọn kiểu bộ nhớ cho `aead_ks_fifo` (block RAM hay distributed RAM).
- Khi `USE_DSP == 0`, `aead_dma` gọi `aead_engine_nodsp` (`rtl/aead_engine_nodsp.v`), gồm bộ sinh keystream 2 ngữ cảnh `cc20_2qr` (`rtl/cc20_2qr.v`, 2 `cc20_qr`) và lõi Poly1305 không dùng DSP `p1305_nodsp` (`rtl/p1305_nodsp.v`, dùng bảng tra `rtl/p1305_nodsp_tables.v` và cây nén `rtl/p1305_nodsp_heaps.v`). Tham số `USE_BRAM` chọn giữa bảng tra 6 `RAMB36` (chế độ B3) và bảng tra 65 `RAM32M` (chế độ 4x5).

Cả `aead_engine_dsp` và `aead_engine_nodsp` dùng chung cùng một giao diện cổng nội bộ với `aead_dma`: xung nhịp `i_clk`, reset `i_rst_n`, tham số gói tin (`i_key [255:0]`, `i_nonce [95:0]`, `i_aad_len [31:0]`, `i_pl_len [31:0]`, `i_mode`, `i_start`), tín hiệu trạng thái (`o_busy`, `o_done_pulse`, `o_auth_ok`, `o_err_frame`), cùng hai luồng `AXI4-Stream` 128 bit `s_axis_*` và `m_axis_*`.

Bốn mô-đun bọc cố định tham số dưới `rtl/` dùng cho tổng hợp và tích hợp Vivado, có cùng danh sách cổng với `aead_dma`:

| Mô-đun đỉnh | `USE_DSP` | `USE_BRAM` | Lõi ChaCha20 | Lõi Poly1305 | Ràng buộc tổng hợp Vivado | Tốc độ ổn định (chu kỳ / 16 B) |
|---|---:|---:|---|---|---|---:|
| `aead_top_v1_dsp_bram` | 1 | 1 | `cc20_d4` (16 QR) + FIFO 2 `RAMB36` | `p1305_dsp_mac` (64 DSP48, 8 stripe $r^8$) | `-max_uram 0` | 1.25 |
| `aead_top_v2_dsp_nobram` | 1 | 0 | `cc20_d4` (16 QR) + FIFO LUTRAM | `p1305_dsp_mac` (64 DSP48, 8 stripe $r^8$) | `-max_bram 0 -max_uram 0` | 1.25 |
| `aead_top_v3_nodsp_bram` | 0 | 1 | `cc20_2qr` (2 QR, 2 ngữ cảnh) | `p1305_nodsp` B3 (6 `RAMB36`, 589 `LUT6_2`) | `-max_dsp 0 -max_uram 0` | 10.00 |
| `aead_top_v4_nodsp_nobram` | 0 | 0 | `cc20_2qr` (2 QR, 2 ngữ cảnh) | `p1305_nodsp` 4x5 (65 `RAM32M`, 719 `LUT6_2`) | `-max_dsp 0 -max_bram 0 -max_uram 0` | 10.00 |

Chi tiết nội bộ của hai nhánh ChaCha20 nằm trong [chacha20.md](chacha20.md), của hai nhánh Poly1305 nằm trong [poly1305.md](poly1305.md), và số liệu post-route trên XC7V2000T, XC7VX485T và XCK26 nằm trong [benchmarks/README.md](../benchmarks/README.md).

## Giao diện cổng, xung nhịp và reset

Tất cả các mô-đun `aead_dma` và `aead_top_v1..v4` hoạt động trong một miền xung nhịp duy nhất `i_clk` (cạnh lên). Reset `i_rst_n` tích cực mức thấp và đồng bộ với `i_clk`. Thuộc tính Vivado trên cổng `i_clk` khai báo `ASSOCIATED_BUSIF s_axi:s_axis:m_axis, ASSOCIATED_RESET i_rst_n`.

| Nhóm | Tín hiệu | Hướng | Độ rộng | Mô tả |
|---|---|---|---:|---|
| Xung nhịp và reset | `i_clk` | vào | 1 | Xung nhịp hệ thống dùng chung cho cả ba bus |
| | `i_rst_n` | vào | 1 | Reset đồng bộ tích cực mức thấp |
| `AXI4-Lite` ghi | `s_axi_wdata` | vào | 32 | Dữ liệu ghi thanh ghi CSR |
| | `s_axi_awaddr` | vào | 6 | Địa chỉ byte ghi (căn lề 4 byte, dải `0x00..0x3C`) |
| | `s_axi_wstrb` | vào | 4 | Mặt nạ byte ghi cho các thanh ghi cấu hình và `CTRL` |
| | `s_axi_awvalid` | vào | 1 | Địa chỉ ghi hợp lệ |
| | `s_axi_awready` | ra | 1 | Sẵn sàng nhận địa chỉ ghi (`!r_aw_pending && !s_axi_bvalid`) |
| | `s_axi_wvalid` | vào | 1 | Dữ liệu ghi hợp lệ |
| | `s_axi_wready` | ra | 1 | Sẵn sàng nhận dữ liệu ghi (`!r_w_pending && !s_axi_bvalid`) |
| | `s_axi_bresp` | ra | 2 | Mã phản hồi ghi, luôn trả `2'b00` (OKAY) |
| | `s_axi_bvalid` | ra | 1 | Phản hồi ghi hợp lệ |
| | `s_axi_bready` | vào | 1 | Master sẵn sàng nhận phản hồi ghi |
| `AXI4-Lite` đọc | `s_axi_araddr` | vào | 6 | Địa chỉ byte đọc (dải `0x00..0x3C`) |
| | `s_axi_arvalid` | vào | 1 | Địa chỉ đọc hợp lệ |
| | `s_axi_arready` | ra | 1 | Sẵn sàng nhận địa chỉ đọc (`!s_axi_rvalid`) |
| | `s_axi_rdata` | ra | 32 | Dữ liệu đọc thanh ghi CSR |
| | `s_axi_rresp` | ra | 2 | Mã phản hồi đọc, luôn trả `2'b00` (OKAY) |
| | `s_axi_rvalid` | ra | 1 | Dữ liệu đọc hợp lệ |
| | `s_axi_rready` | vào | 1 | Master sẵn sàng nhận dữ liệu đọc |
| `AXI4-Stream` vào | `s_axis_tdata` | vào | 128 | Dữ liệu vào 16 byte, lane 0 nằm ở `[7:0]` |
| | `s_axis_tkeep` | vào | 16 | Mặt nạ byte hợp lệ của beat vào |
| | `s_axis_tvalid` | vào | 1 | Beat vào hợp lệ |
| | `s_axis_tready` | ra | 1 | Lõi sẵn sàng nhận beat vào |
| | `s_axis_tlast` | vào | 1 | Đánh dấu beat cuối cùng của toàn bộ giao dịch vào |
| `AXI4-Stream` ra | `m_axis_tdata` | ra | 128 | Dữ liệu ra 16 byte, lane 0 nằm ở `[7:0]` |
| | `m_axis_tkeep` | ra | 16 | Luôn giữ hằng `16'hFFFF` |
| | `m_axis_tvalid` | ra | 1 | Beat ra hợp lệ, giữ ổn định cho tới khi `m_axis_tready = 1` |
| | `m_axis_tready` | vào | 1 | Bên nhận sẵn sàng lấy beat ra |
| | `m_axis_tlast` | ra | 1 | Đánh dấu beat cuối cùng của toàn bộ giao dịch ra |

Khi `i_rst_n = 0`, `aead_dma` xóa toàn bộ thanh ghi CSR, các cờ `r_busy`, `r_done`, `r_auth_ok`, `r_err_frame`, các cờ bắt tay `AXI4-Lite` và đưa lõi nội bộ về `ST_IDLE`. Khi phần mềm ghi bit `SOFT_RST` vào `CTRL[2]`, `aead_dma` phát xung `r_soft_reset` kéo dài 1 chu kỳ (truyền `i_rst_n && !r_soft_reset` xuống `u_engine`), hủy mọi phép tính đang chạy và xóa bốn cờ trạng thái, nhưng vẫn giữ nguyên các thanh ghi cấu hình `MODE`, `AAD_LEN`, `PL_LEN`, `KEY0..7` và `NONCE0..2`.

## Tập thanh ghi điều khiển AXI4-Lite

Kênh ghi `AXI4-Lite` chốt địa chỉ `AW` và dữ liệu `W` độc lập qua `r_aw_pending` và `r_w_pending`. Ngay khi một kênh bắt tay xong, tín hiệu `ready` của kênh đó hạ xuống 0 cho tới khi giao dịch được thực thi (`w_commit`) và `s_axi_bvalid` được trả xong. Thiết kế xử lý từng giao dịch ghi và từng giao dịch đọc một cách tuần tự, luôn trả phản hồi `OKAY` (`2'b00`).

| Offset | Tên | Quyền | Giá trị reset | Mô tả bit |
|---|---|---|---|---|
| `0x00` | `CTRL` | R/W | `0x0000_0000` | Bit 0: `START` (ghi 1 để khởi chạy khi `BUSY = 0` và `SOFT_RST = 0`, tự xóa, đọc về 0). Bit 1: `MODE` (`1` = mã hóa, `0` = giải mã, đọc về đúng `r_mode`). Bit 2: `SOFT_RST` (ghi 1 để reset mềm lõi, ưu tiên cao hơn `START`, đọc về 0). Bit `31:3`: đọc về 0. |
| `0x04` | `STAT` | RO | `0x0000_0000` | Bit 0: `BUSY`. Bit 1: `DONE` (dính). Bit 2: `AUTH_OK` (dính). Bit 3: `ERR_FRAME` (dính). Bit `31:4`: đọc về 0. |
| `0x08` | `AAD_LEN` | R/W | `0x0000_0000` | Độ dài gốc của AAD tính theo byte (32 bit không dấu). |
| `0x0C` | `PL_LEN` | R/W | `0x0000_0000` | Độ dài gốc của payload tính theo byte (32 bit không dấu). |
| `0x10..0x2C` | `KEY0..KEY7` | R/W | `0x0000_0000` | Khóa 256 bit gồm 8 từ 32 bit theo thứ tự little-endian tăng dần (`KEY0` ở `[31:0]`, `KEY7` ở `[255:224]`). |
| `0x30..0x38` | `NONCE0..NONCE2` | R/W | `0x0000_0000` | Nonce 96 bit gồm 3 từ 32 bit theo thứ tự little-endian tăng dần (`NONCE0` ở `[31:0]`, `NONCE2` ở `[95:64]`). |
| `0x3C` | Dự phòng | RO | `0x0000_0000` | Ghi bị bỏ qua, đọc trả 0. |

Các quy tắc bảo vệ và đồng bộ trạng thái trong `aead_dma`:

- Khi `BUSY = 1`, mọi lệnh ghi vào `MODE`, `AAD_LEN`, `PL_LEN`, `KEY0..7`, `NONCE0..2` và `START` đều bị bỏ qua (giao dịch vẫn trả `OKAY`). Duy nhất lệnh ghi `CTRL[2] = 1` với `s_axi_wstrb[0] = 1` (`SOFT_RST`) có tác dụng khi đang bận.
- Các thanh ghi `AAD_LEN`, `PL_LEN`, `KEY0..7` và `NONCE0..2` tôn trọng từng bit của `s_axi_wstrb[3:0]` khi `BUSY = 0`. Thanh ghi `CTRL` yêu cầu `s_axi_wstrb[0] = 1`.
- Tại đúng chu kỳ `w_start_cmd` (khi `BUSY = 0`, `w_data[0] = 1`, `w_data[2] = 0`), `aead_dma` bật ngay `r_busy <= 1`, phát xung `r_start <= 1` trong 1 chu kỳ và xóa ngay ba cờ dính `r_done`, `r_auth_ok`, `r_err_frame` về 0 trước khi trả `s_axi_bvalid`. Nhờ đó, phần mềm đọc `STAT` ngay sau khi hoàn tất lệnh ghi `START` sẽ thấy `BUSY = 1` và không đọc nhầm `DONE` cũ của gói trước.
- Khi lõi nội bộ phát xung `o_done_pulse` lúc `r_busy == 1`, `aead_dma` hạ `r_busy <= 0`, bật `r_done <= 1`, chốt `r_auth_ok <= w_auth_ok` và `r_err_frame <= w_err_frame`. Ba cờ `DONE`, `AUTH_OK`, `ERR_FRAME` giữ nguyên giá trị cho đến lệnh `START` kế tiếp hoặc `SOFT_RST`.
- Ở chế độ mã hóa (`MODE = 1`), `AUTH_OK` luôn bằng 0. Ở chế độ giải mã (`MODE = 0`), `AUTH_OK` chỉ lên 1 khi tag tính được khớp hoàn toàn với tag nhận vào và `ERR_FRAME = 0`. Nếu khung hợp lệ nhưng tag sai, kết thúc gói sẽ có `DONE = 1`, `AUTH_OK = 0` và `ERR_FRAME = 0`.

## Quy tắc đóng khung AXI4-Stream 128 bit

Lõi xử lý trực tiếp trên từng beat 128 bit (16 byte). Với độ dài gốc `AAD_LEN` và `PL_LEN` tính theo byte, kích thước vật lý đã làm tròn lên bội 16 byte của từng đoạn là:

$$A = 16 \cdot \left\lceil \frac{\text{AAD\_LEN}}{16} \right\rceil, \qquad L = 16 \cdot \left\lceil \frac{\text{PL\_LEN}}{16} \right\rceil$$

Số beat vật lý tương ứng là $A/16$ beat cho AAD và $L/16$ beat cho payload. Hai đoạn AAD và payload luôn căn riêng trên biên 16 byte, không chia sẻ cùng một beat. Đoạn có độ dài bằng 0 sẽ có 0 beat (không gửi beat đệm cho đoạn rỗng).

| Chế độ | Nội dung luồng vào `s_axis` | Tổng số byte vào | Vị trí `s_axis_tlast = 1` | Nội dung luồng ra `m_axis` | Tổng số byte ra | Vị trí `m_axis_tlast = 1` |
|---|---|---:|---|---|---:|---|
| Mã hóa (`MODE = 1`) | AAD (`0..A-1`), tiếp theo plaintext (`A..A+L-1`) | $A + L$ | Beat cuối của payload (hoặc beat cuối của AAD nếu `PL_LEN = 0` và `AAD_LEN > 0`; không có beat vào nếu cả hai bằng 0) | Ciphertext (`0..L-1`), tiếp theo tag 16 byte (`L..L+15`) | $L + 16$ | Beat tag cuối cùng |
| Giải mã (`MODE = 0`) | AAD (`0..A-1`), tiếp theo ciphertext (`A..A+L-1`), tiếp theo tag 16 byte (`A+L..A+L+15`) | $A + L + 16$ | Beat tag cuối cùng (`ST_INPUT_TAG`) | Plaintext tạm thời (`0..L-1`) | $L$ | Beat cuối của payload (không xuất beat ra nếu `PL_LEN = 0`) |

Trong mọi trường hợp, lõi mã hóa và giải mã đều xác thực bản mã (ciphertext) theo đúng RFC 8439:

- Ở chế độ mã hóa, mỗi beat plaintext được XOR với 16 byte keystream (cắt byte đệm về 0), ghi đồng thời ra `m_axis_tdata` và nạp vào Poly1305.
- Ở chế độ giải mã, mỗi beat ciphertext (đã cắt byte đệm về 0) được nạp thẳng vào Poly1305, đồng thời XOR với keystream để xuất plaintext tạm thời ra `m_axis_tdata`. Plaintext này chưa được xác thực tại thời điểm xuất ra luồng; phần mềm hoặc lớp trên phải giữ kín và chỉ sử dụng sau khi kiểm tra `STAT.DONE = 1`, `STAT.AUTH_OK = 1` và `STAT.ERR_FRAME = 0`.
- Keystream chỉ được tiêu thụ cho các beat payload (1 beat 128 bit keystream cho mỗi beat payload hợp lệ), không tiêu thụ cho AAD, tag hay khối độ dài.

### Mặt nạ đuôi, kiểm tra TKEEP/TLAST và lỗi khung

Với một đoạn có độ dài không chia hết cho 16 (phần dư $r = \text{len} \bmod 16 \in \{1..15\}$), mặt nạ đuôi liên tiếp từ lane 0 là `16'hFFFF >> (16 - r)`. Khi $r = 0$, mặt nạ là `16'hFFFF`.

- Trong `aead_engine_dsp`, hai mặt nạ `r_aad_tail_keep` và `r_pl_tail_keep` được tính và chốt ngay tại cạnh `i_start` cùng các cờ biên `r_aad_final`, `r_pl_final` và `r_pl_zero` để rút ngắn đường tổ hợp khi chạy ở xung nhịp cao.
- Trong `aead_engine_nodsp`, cùng công thức mặt nạ liên tiếp `w_exact_keep` được tính từ bộ đếm còn lại `r_remaining`.

Tại mọi beat vào được chấp nhận (`s_axis_tvalid && s_axis_tready`), lõi kiểm tra đồng thời `s_axis_tkeep` và `s_axis_tlast`:

- Với mọi beat không phải beat cuối đoạn và với beat tag giải mã (`ST_INPUT_TAG`), chỉ chấp nhận `s_axis_tkeep == 16'hFFFF`.
- Với beat cuối của AAD hoặc payload, lõi chấp nhận cả `s_axis_tkeep == 16'hFFFF` (khi nguồn DMA truyền đủ 16 byte đã đệm) lẫn đúng mặt nạ đuôi liên tiếp `r_aad_tail_keep` hoặc `r_pl_tail_keep` (hay `w_exact_keep`). Mọi mẫu `TKEEP` không liên tiếp hoặc sai số byte đều bị từ chối.
- Dù nguồn gửi `TKEEP = 16'hFFFF` với các byte đệm bất kỳ, lõi luôn dùng mặt nạ đuôi tính từ `AAD_LEN` và `PL_LEN` để ép toàn bộ byte vượt quá độ dài gốc về `8'h00` trước khi XOR và trước khi đưa vào Poly1305. Các byte đệm ở đầu ra `m_axis_tdata` luôn bằng `8'h00`, còn `m_axis_tkeep` luôn cố định `16'hFFFF`.
- Tín hiệu `s_axis_tlast` phải khớp chính xác với vị trí beat cuối cùng của giao dịch vào (`w_expected_last` trong lõi DSP, `w_expect_last` trong lõi không DSP).

Nếu beat vào vi phạm `TKEEP` hoặc `TLAST` (kết thúc sớm, kết thúc muộn hoặc mặt nạ sai), lõi lập tức bật `o_err_frame <= 1`, chuyển sang `ST_ERROR`, không đưa beat lỗi vào MAC hay đầu ra, chờ thanh ghi đầu ra `m_axis_tvalid` thoát hết (nếu còn một beat hợp lệ trước đó đang đợi `m_axis_tready`), rồi phát `o_done_pulse` với `o_auth_ok = 0` và quay về `ST_IDLE`.

### Khối độ dài RFC 8439

Sau toàn bộ AAD và payload (kể cả khi một hoặc cả hai đoạn có độ dài 0), cả hai lõi đều tự động nạp thêm đúng một khối 128 bit biểu diễn độ dài gốc vào Poly1305:

$$\text{lengths\_block} = \{\text{32'd0},\; \text{PL\_LEN},\; \text{32'd0},\; \text{AAD\_LEN}\}$$

Trong biểu diễn little-endian 128 bit, 8 byte thấp (`[63:0]`) là `LE64(AAD_LEN)` và 8 byte cao (`[127:64]`) là `LE64(PL_LEN)`, loại trừ mọi byte đệm và 16 byte tag. Bộ MAC nối thêm bit `1` ở vị trí bit 128 cho khối này giống mọi khối 16 byte khác.

Trong `aead_engine_dsp`, ở chế độ giải mã lõi nhận beat tag (`ST_INPUT_TAG`) trước rồi mới đẩy khối độ dài (`ST_LENGTH`) và chờ xả 8 stripe (`ST_DRAIN`). Trong `aead_engine_nodsp`, lõi đẩy khối độ dài vào `p1305_nodsp` trước (`ST_LENGTH`) rồi sang `ST_INPUT_TAG` để nhận tag song song trong khi MAC hoàn tất 10 chu kỳ tính khối độ dài. Hai lõi dùng cùng thứ tự beat trên `s_axis` và cùng chuỗi khối nạp vào Poly1305.

## Máy trạng thái điều khiển và thông lượng ổn định

Hai lõi triển khai hai lịch làm việc khác nhau phù hợp với tốc độ phần cứng của từng nhánh:

| Đặc tính | `aead_engine_dsp` (`v1`, `v2`) | `aead_engine_nodsp` (`v3`, `v4`) |
|---|---|---|
| Số trạng thái FSM | 18 (`ST_IDLE`..`ST_ERROR`) | 12 (`ST_IDLE`..`ST_ERROR`) |
| Khởi động sau `i_start` | Chờ `cc20_d4` xuất OTK (`ST_OTK`), tính tuần tự 7 lũy thừa $K_2..K_8$ (`ST_POWER`..`ST_STORE`) | Chờ `cc20_2qr` xuất 2 beat OTK (`ST_OTK0`, `ST_OTK1`), bỏ 2 beat thừa của counter 0 (`ST_SKIP0`, `ST_SKIP1`), song song nạp bảng MAC (`ST_FILL`: 256 chu kỳ với `v3`, 32 chu kỳ với `v4`) |
| Khe nhận dữ liệu ổn định | 4 beat trong 5 chu kỳ (`r_phase != 4`), tốc độ 1.25 chu kỳ / 16 B | 1 beat mỗi 10 chu kỳ (giới hạn đồng thời bởi `cc20_2qr` và `p1305_nodsp`), tốc độ 10.0 chu kỳ / 16 B |
| Chu kỳ phát nhận beat đầu tiên (mô phỏng payload-only, không stall) | Chu kỳ 169 sau `i_start` | Chu kỳ 339 (`v3`) hoặc chu kỳ 115 (`v4`) sau `i_start` |
| Chu kỳ hoàn tất 1 KiB payload (64 beat, AAD = 0, mã hóa) | 287 chu kỳ | 997 chu kỳ (`v3`), 779 chu kỳ (`v4`) |
| Thông lượng payload ổn định theo tần số $f$ (MHz) | $102.4 \cdot f$ Mbps (30.72 Gbps ở 300 MHz, 20.48 Gbps ở 200 MHz) | $12.8 \cdot f$ Mbps (2.56 Gbps ở 200 MHz) |

Các mốc chu kỳ khởi động ở bảng trên đo trực tiếp bằng mô phỏng Verilog (`iverilog`) trên `aead_engine_dsp` và `aead_engine_nodsp` với luồng vào/ra luôn sẵn sàng. Thông lượng thực tế của gói ngắn chịu thêm chi phí khởi tạo OTK, thiết lập khóa (lũy thừa $K_2..K_8$ hoặc nạp bảng tra) và pha kết thúc tính tag. Với gói dài, tốc độ tiệm cận 1.25 chu kỳ / 16 B cho `v1`/`v2` và 10.0 chu kỳ / 16 B cho `v3`/`v4`.
