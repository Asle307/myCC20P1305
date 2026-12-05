# Kiến trúc khối ChaCha20

Các mô-đun ChaCha20 trong `rtl/chacha20/` thực hiện chuẩn [RFC 8439](../references.md) mục 2.3 và 2.4 (20 vòng, khóa 256 bit, bộ đếm 32 bit, nonce 96 bit). Khối cơ sở `cc20_qr.v` có tham số `STAGES` (2 hoặc 4 tầng ống) được dùng chung cho cả hai nhánh: `cc20_d4.v` kèm FIFO LUTRAM `rtl/aead/aead_ks_fifo.v` trên biến thể DSP (`aead_top_dsp`), và `cc20_2qr.v` trên biến thể không DSP (`aead_top_nodsp`).

## Trạng thái khởi tạo ChaCha20

Ma trận trạng thái 512 bit gồm 16 từ 32 bit xếp theo thứ tự little-endian tăng dần (`word[0]` ở `[31:0]`, `word[15]` ở `[511:480]`):

| Chỉ số từ | Thành phần | Giá trị trong RTL |
|---|---|---|
| `0..3` | Hằng số `"expand 32-byte k"` | `32'h61707865`, `32'h3320646e`, `32'h79622d32`, `32'h6b206574` |
| `4..11` | Khóa 256 bit | `r_key[0..255]` (8 từ 32 bit) |
| `12` | Bộ đếm khối 32 bit | `0` cho khóa một lần (OTK) Poly1305; `1..N` cho payload |
| `13..15` | Nonce 96 bit | `r_nonce[0..95]` (3 từ 32 bit) |

Mỗi khối 64 byte trải qua 20 vòng (10 vòng kép gồm một vòng cột và một vòng chéo), sau đó cộng theo từng từ 32 bit (modulo $2^{32}$) với đúng ma trận khởi tạo ban đầu (phép feed-forward).

## Các khối cơ sở dùng chung

### Khối quarter-round tham số hóa (`rtl/chacha20/cc20_qr.v`)

`cc20_qr #(parameter STAGES = 2)` thực hiện một phép quarter-round trên bốn từ 32 bit `(i_a, i_b, i_c, i_d)`, chấp nhận một bộ bốn mới ở mỗi chu kỳ. Tham số `STAGES` chọn giữa hai cấu hình ống:

- `STAGES = 2` (mặc định, dùng trong `cc20_2qr`): chia bốn bước ARX thành hai tầng ống (`r_a..r_d` rồi `o_a..o_d`), mỗi tầng thực hiện hai phép cộng 32 bit nối tiếp xen kẽ XOR và xoay vòng cố định (ROTL 16, 12 ở tầng 1; ROTL 8, 7 ở tầng 2). Độ trễ là 2 chu kỳ.
- `STAGES = 4` (dùng trong `cc20_round` của `cc20_d4`): đặt thanh ghi sau từng bước ARX (`r1_*`, `r2_*`, `r3_*`, `o_*`), nên mỗi chu kỳ chỉ đi qua đúng một phép cộng 32 bit cộng một phép XOR và nối dây xoay vòng:

```verilog
// Tầng 1: chốt r1_a..r1_d
w_a1     = i_a + i_b;
w_d1_xor = i_d ^ w_a1;
w_d1     = {w_d1_xor[15:0], w_d1_xor[31:16]}; // ROTL 16

// Tầng 2: chốt r2_a..r2_d
w_c2     = r1_c + r1_d;
w_b2_xor = r1_b ^ w_c2;
w_b2     = {w_b2_xor[19:0], w_b2_xor[31:20]}; // ROTL 12

// Tầng 3: chốt r3_a..r3_d
w_a3     = r2_a + r2_b;
w_d3_xor = r2_d ^ w_a3;
w_d3     = {w_d3_xor[23:0], w_d3_xor[31:24]}; // ROTL 8

// Tầng 4: chốt o_a..o_d
w_c4     = r3_c + r3_d;
w_b4_xor = r3_b ^ w_c4;
w_b4     = {w_b4_xor[24:0], w_b4_xor[31:25]}; // ROTL 7
```

Nhờ cắt đường cộng nối tiếp xuống một bộ cộng 32 bit mỗi tầng, `STAGES = 4` giúp nhánh `cc20_d4` đóng timing sạch ở 300 MHz trên `xck26-sfvc784-2LV-c`. Trong cả hai cấu hình, `i_rst_n` đóng vai trò tín hiệu cho phép cập nhật thanh ghi (`if (i_rst_n)`) để giảm tải cây reset cho dữ liệu; tính hợp lệ của dữ liệu được theo dõi ở tầng điều khiển phía trên.

### Khối một vòng đầy đủ (`rtl/chacha20/cc20_round.v`)

`cc20_round` ghép song song 4 bản sao `cc20_qr #(.STAGES (4))` để thực hiện trọn một vòng ChaCha20 trên trạng thái 512 bit `i_state`, chấp nhận một vòng độc lập mỗi chu kỳ và xuất `o_state` cùng `o_valid` sau 4 chu kỳ.

Cổng `i_diagonal` chọn ánh xạ 16 từ `w_st_in[0..15]` vào bốn hàng `{a, b, c, d}` của `u_qr[0..3]`:

| Chỉ số QR | Vòng cột (`i_diagonal = 0`) | Vòng chéo (`i_diagonal = 1`) |
|---|---|---|
| QR 0 | `{0, 4, 8, 12}` | `{0, 5, 10, 15}` |
| QR 1 | `{1, 5, 9, 13}` | `{1, 6, 11, 12}` |
| QR 2 | `{2, 6, 10, 14}` | `{2, 7, 8, 13}` |
| QR 3 | `{3, 7, 11, 15}` | `{3, 4, 9, 14}` |

Hai thanh ghi dịch 4 bit `r_valid_p` và `r_diagonal_p` (reset đồng bộ về 0 khi `!i_rst_n`) dẫn song song tín hiệu hợp lệ và chế độ cột/chéo qua đúng bốn tầng thanh ghi của `cc20_qr`. Ở đầu ra, bộ trộn ngược dựa vào `r_diagonal_p[3]` để trả 16 từ về đúng vị trí ma trận trạng thái 512 bit và xuất `o_valid = r_valid_p[3]`.

## Bộ sinh keystream 4 vòng nối tiếp (`cc20_d4.v` và `aead_ks_fifo.v`)

Nhánh DSP (`aead_top_dsp`) cần thông lượng keystream đạt 4 beat 128 bit trong 5 chu kỳ (1.25 chu kỳ / 16 B) để khớp tốc độ của mảng 40 DSP Poly1305. Nhiệm vụ này do `rtl/chacha20/cc20_d4.v` kết hợp với `rtl/aead/aead_ks_fifo.v` đảm nhiệm.

### Đường ống C-D-C-D độ sâu 16 và lịch 5 lượt không xung đột

`cc20_d4` nối tiếp 4 bản sao `cc20_round` (`g = 0..3`, tổng cộng 16 `cc20_qr` với `STAGES=4`) với chế độ cố định luân phiên cột, chéo, cột, chéo: `g = 0` (`i_diagonal = 0`), `g = 1` (`1`), `g = 2` (`0`), `g = 3` (`1`). Khi `i_diagonal` nối hằng, công cụ tổng hợp loại bỏ các bộ chọn đầu vào/ra của `cc20_round`.

Tổng độ sâu đường ống là `L = 16` tầng thanh ghi (4 vòng x 4 chu kỳ/vòng), hoàn tất 4 vòng trong một lượt (pass). Để chạy đủ 20 vòng ChaCha20, mỗi bộ đếm đi qua đường ống đúng 5 lượt (`r_pass = 0..4`).

Bộ đếm pha `r_phase` quay vòng `0, 1, 2, 3, 4`. Các khối mới chỉ được phát ở khe `r_phase == 0` (`w_launch`). Khi không bị dừng ngược, lượt $j \in \{0, 1, 2, 3, 4\}$ của bộ đếm $b \in \{0, 1, \dots\}$ được nạp vào đầu đường ống tại chu kỳ:

$$t = 5b + 16j$$

Một token nạp ở cạnh $t$ xuất hiện ở đầu ra `w_round[3]` sau cạnh $t + 15$ và được chọn qua bộ ghép `w_input = w_feedback ? w_round[3] : w_initial` để nạp lại cho lượt kế tiếp ngay tại cạnh $t + 16$. Để giảm fanout cho bộ chọn 512 bit, thanh ghi `(* max_fanout = 16 *) reg r_fb_sel` tính sẵn điều kiện phản hồi từ tầng 14 (`r_fb_sel <= r_valid[14] && (r_pass[14] != 3'd4)`), nên `w_feedback = r_fb_sel`.

| Lượt $j$ | Thời điểm nạp $t - 5b$ | Số dư $16j \bmod 5$ (`r_phase`) | Nguồn nạp `w_input` |
|---:|---:|---:|---|
| 0 | 0 | 0 | `w_initial` (khởi tạo counter mới `b`) |
| 1 | 16 | 1 | `w_round[3]` (phản hồi lượt 0) |
| 2 | 32 | 2 | `w_round[3]` (phản hồi lượt 1) |
| 3 | 48 | 3 | `w_round[3]` (phản hồi lượt 2) |
| 4 | 64 | 4 | `w_round[3]` (phản hồi lượt 3) |

Do $16 \equiv 1 \pmod 5$, năm giá trị $16j \bmod 5$ là `0, 1, 2, 3, 4`, đôi một phân biệt. Mọi token phản hồi của lượt `1..4` đều rơi vào khe `r_phase != 0` và không tranh chấp với khe phát mới `r_phase == 0`. Siêu dữ liệu trễ 16 tầng (`r_valid[15:0]`, `r_pass[0:15]`, `r_token_counter[0:15]`) chạy song song với bốn `cc20_round`. Khi FIFO đầy, mạch chỉ chặn lệnh phát mới `w_launch` ở khe `r_phase == 0`; các token đang chạy trong đường ống vẫn quay vòng bình thường mà không cần tín hiệu stall vào các tầng `cc20_qr`.

### Tách luồng OTK và định dạng 128 bit tuần tự

Khi `i_start` lên 1, `cc20_d4` chốt khóa và nonce, tính số khối payload 64 byte cần sinh bằng phép cộng mở rộng 33 bit `r_payload_blocks <= ({1'b0, i_pl_len} + 33'd63) >> 6`, rồi bắt đầu phát từ `r_counter = 0`. Khi `r_valid[15] && (r_pass[15] == 3'd4)` báo một khối đã xong 20 vòng (tại cạnh $5b + 80$ tính từ lúc khởi phát), đầu ra được rẽ làm hai nhánh theo `r_token_counter[15]`:

- Với `r_token_counter[15] == 0` (khóa một lần OTK cho Poly1305): 8 từ thấp của `w_round[3]` cộng trực tiếp với 8 từ thấp của `w_initial` (chỉ gồm hằng và khóa, độc lập với `r_counter`) để ghi 256 bit vào `o_otk` (128 bit thấp cho `r`, 128 bit cao cho `s`) và phát xung `o_otk_valid` trong 1 chu kỳ. Counter 0 đi qua nhánh riêng này nên không giữ chỗ và không ghi vào FIFO (`o_reserve = w_launch && (r_counter != 0)`).
- Với `r_token_counter[15] >= 1` (keystream cho payload): toàn bộ 512 bit của `w_round[3]` được chốt vào `r_result` cùng `r_result_counter <= r_token_counter[15]`, đồng thời bật `r_format <= 1` và đặt `r_quarter <= 0`. Trong 4 chu kỳ liên tiếp ($5b + 81..5b + 84$), bốn bộ cộng 32 bit tổ hợp cộng từng nhóm 4 từ liên tiếp của `r_result` với `w_result_initial` (dùng đúng `r_result_counter`) để xuất 4 beat 128 bit little-endian trên `o_ks_data` với `o_ks_write = r_format`. Việc định dạng 4 chu kỳ luôn hoàn tất trước khi khối kế tiếp ra khỏi đường ống 5 chu kỳ sau đó.

Khi gói kết thúc hoặc phát hiện lỗi khung, `aead_engine_dsp` kéo `i_flush = 1` ở trạng thái nghỉ để xóa sạch `r_valid`, `r_active`, `r_format`, `r_fb_sel` và trạng thái của `cc20_round`, ngăn keystream thừa của gói trước lọt sang gói sau.

### Bộ đệm keystream 128 ô LUTRAM (`rtl/aead/aead_ks_fifo.v`)

`aead_ks_fifo` là hàng đợi sâu 128 ô, rộng 128 bit, khai báo tường minh `(* ram_style = "distributed" *) reg [127:0] r_mem [0:127]` (0 BRAM) kèm thanh ghi đọc đầu ra `r_data`. Hai bộ đếm 8 bit `r_occupied` (số beat đã ghi sẵn trong LUTRAM) và `r_reserved` (số beat đã cấp credit cho các counter đang chạy trong `cc20_d4` nhưng chưa ghi xong) kiểm soát lưu lượng theo quy tắc:

- Cấp credit 4 ô cho mỗi counter mới: `o_reserve_ready = ({1'b0, r_occupied} + {1'b0, r_reserved} <= 9'd124)`.
- Khi `w_reserve = i_reserve && o_reserve_ready` xảy ra (không có ghi cùng chu kỳ), `r_reserved` tăng 4. Khi có một beat ghi vào RAM (`w_write = i_write && (r_reserved != 0)`), `r_reserved` giảm 1 và `r_occupied` tăng 1. Nếu cả `w_reserve` và `w_write` xảy ra cùng chu kỳ, `r_reserved` tăng 3.
- Tầng đọc đồng bộ có thanh ghi giữ đầu ra `r_data` và cờ `r_valid`: `w_read = (r_occupied != 0) && (!r_valid || i_ready)`. Mỗi lần đọc kéo một beat từ LUTRAM ra thanh ghi đầu ra và giảm `r_occupied` đi 1 (giữ nguyên nếu có ghi đồng thời).

Độ sâu 128 ô cấp credit cho tối đa 32 counter. Do độ trễ từ lúc phát một counter đến khi ghi xong 4 beat vào FIFO là 84 chu kỳ (khoảng 17 counter đang bay trong đường ống `L=16`), 128 ô đủ để `cc20_d4` phát liên tục 1 counter mỗi 5 chu kỳ và còn dư khoảng đệm lớn khi phía tiêu thụ hoặc DMA tạm dừng.

## Bộ sinh keystream 2 QR xen kẽ 2 ngữ cảnh (`rtl/chacha20/cc20_2qr.v`)

Nhánh không dùng DSP (`aead_top_nodsp`) chạy ở tốc độ 10.0 chu kỳ / 16 B theo tốc độ của `p1305_nodsp`, nên dùng 2 bản sao `cc20_qr` (mặc định `STAGES = 2`) trong mô-đun `cc20_2qr` (gắn thuộc tính `(* use_dsp = "no" *)`) và không dùng `aead_ks_fifo`.

### Lịch 80 khe phát cho hai ngữ cảnh song song

`cc20_2qr` xử lý đồng thời hai bộ đếm liên tiếp `r_counter` (ngữ cảnh 0) và `r_counter + 1` (ngữ cảnh 1) trên ngân hàng thanh ghi làm việc 32 từ `r_work [0:31]` (16 từ cho ngữ cảnh 0 ở chỉ số `0..15`, 16 từ cho ngữ cảnh 1 ở chỉ số `16..31`).

Bộ đếm phát 7 bit `r_issue` chạy từ `0` đến `79` (tổng cộng 80 chu kỳ cho 2 khối 64 byte, tức 40 chu kỳ / 64 B hay đúng `10.0` chu kỳ / 16 B). Các bit của `r_issue` giải mã trực tiếp lịch làm việc:

| Trường bit của `r_issue` | Ý nghĩa |
|---|---|
| `r_issue[6:2]` | Chỉ số vòng `0..19` |
| `r_issue[2]` | Kiểu vòng: `0` là vòng cột (vòng chẵn), `1` là vòng chéo (vòng lẻ) |
| `r_issue[1]` | Ngữ cảnh hiện hành: `0` là `r_counter`, `1` là `r_counter + 1` |
| `r_issue[0]` | Nửa vòng: `0` phát tuple `(0, 1)`, `1` phát tuple `(2, 3)` vào 2 `cc20_qr` |

Trong mỗi vòng, 4 khe phát liên tiếp đi theo thứ tự:

1. Khe 0: ngữ cảnh 0, tuple `(0, 1)`.
2. Khe 1: ngữ cảnh 0, tuple `(2, 3)`.
3. Khe 2: ngữ cảnh 1, tuple `(0, 1)`. Đồng thời kết quả của khe 0 (độ trễ 2 chu kỳ từ `cc20_qr`) được ghi về `r_work[0..15]`.
4. Khe 3: ngữ cảnh 1, tuple `(2, 3)`. Đồng thời kết quả của khe 1 được ghi về `r_work[0..15]`.

Khi bước sang khe 0 của vòng kế tiếp (chu kỳ thứ 4), cả 16 từ của ngữ cảnh 0 đã nằm ổn định trong `r_work[0..15]`, và tương tự cho ngữ cảnh 1 ở khe 2. Toàn bộ chỉ số điều khiển (`r_valid_pipe`, `r_ctx_pipe`, `r_half_pipe`, `r_diag_pipe`, `r_final_pipe`, `r_pair_pipe`, `r_count_pipe[0:1]`) đều đi qua đường ống 2 tầng song song với `cc20_qr`.

### Feed-forward gối đầu và 4 khe kết quả 512 bit

Để giữ đúng 40 chu kỳ cho mỗi khối 64 byte mà không mất thêm chu kỳ nạp hay cộng đầu cuối:

- Tại vòng 0 (`r_issue[6:2] == 0`), đầu vào `w_in_a..d` đọc trực tiếp từ hàm tổ hợp `f_initial(index, w_issue_count)`, không tốn chu kỳ nạp `r_work`.
- Tại vòng 19 (`r_final_pipe[1] == 1`), khi kết quả từ 2 `cc20_qr` quay về, 8 bộ cộng 32 bit cộng ngay từng từ đầu ra với `f_initial(..., r_count_pipe[1])` và ghi thẳng vào khe kết quả `r_result[w_write_slot]` (với `w_write_slot = {r_pair_pipe[1], r_ctx_pipe[1]}`). Cờ `r_full[w_write_slot]` bật lên 1 ngay khi nửa sau của vòng 19 hoàn tất (`r_final_pipe[1] && r_half_pipe[1]`).

Mảng đầu ra `(* ram_style = "registers" *) reg [511:0] r_result [0:3]` gồm 4 khe 512 bit (chứa tối đa 16 beat 128 bit bằng flip-flop) vận hành theo hai cặp ping-pong chọn bởi `r_pair`: cặp 0 dùng khe `{0, 1}`, cặp 1 dùng khe `{2, 3}`. Khi kết thúc `r_issue == 79`, bộ điều khiển đảo `r_pair` và cộng 2 vào `r_counter`:

- Nếu cặp khe kế tiếp chưa trống cả hai ô (`r_full` chưa bằng `00`), lõi đặt `r_active <= 0` để tạm nghỉ và tự động bật lại ngay khi phía đọc giải phóng đủ cả hai ô của cặp đó.
- Nếu `r_counter == 32'hFFFF_FFFE`, lõi bật `r_exhausted <= 1` và dừng phát để tránh tràn vòng bộ đếm 32 bit.

Phía đọc (`aead_engine_nodsp`) lấy tuần tự 4 beat 128 bit (`r_read_word = 0..3`) từ `r_result[r_read_slot]` qua giao thức `o_valid` / `i_ready`. Khi đọc xong beat thứ 4 (`r_read_word == 2'd3`), khe đó được xóa cờ `r_full[r_read_slot] <= 0` và `r_read_slot` tăng lên 1. Đối với khối counter 0 (khe 0), `aead_engine_nodsp` lấy 2 beat đầu làm khóa 256 bit OTK (`ST_OTK0`, `ST_OTK1`), bỏ qua 2 beat sau (`ST_SKIP0`, `ST_SKIP1`), rồi dùng các beat từ counter 1 trở đi (khe 1) làm keystream cho payload.
