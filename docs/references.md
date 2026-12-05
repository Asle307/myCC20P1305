# Tài liệu tham khảo

Thư mục `docs/references/` lưu năm file PDF làm cơ sở cho thiết kế.

| Tài liệu | Nội dung dùng trong dự án |
|---|---|
| [RFC 8439 - ChaCha20 and Poly1305 for IETF Protocols](<references/RFC 8439 - ChaCha20 and Poly1305 for IETF Protocols.pdf>) | Định nghĩa chuẩn của ChaCha20, Poly1305 và AEAD, thứ tự byte và vector kiểm tra |
| [A Hardware Perspective on the ChaCha Ciphers](<references/A Hardware Perspective on the ChaCha Ciphers.pdf>) | Kiến trúc phần cứng cho mã khối ChaCha |
| [ChaCha20-Poly1305 Authenticated Encryption with AdditionalData for Transport Layer Security 1.3](<references/ChaCha20–Poly1305 Authenticated Encryption with AdditionalData for Transport Layer Security 1.3.pdf>) | Serrano et al. (2022): AEAD phần cứng cho TLS 1.3, nguồn của số liệu đối chiếu 948 Mbps, 3,034 Slice trên XC7VX485T |
| [High-Throughput Low-Area Hardware Design of Authenticated Encryption with Associated Data Cryptosystem that Uses ChaCha20 and Poly1305](<references/High-Throughput Low-Area Hardware Design of Authenticated Encryption with Associated Data Cryptosystem that Uses ChaCha20 and Poly1305.pdf>) | Kanda và Ryoo (2019): thiết kế AEAD ChaCha20-Poly1305 thông lượng cao, diện tích nhỏ |
| [Research on Hardware Primitives for Root-of-Trust in Secure Systems](<references/Research on Hardware Primitives for Root-of-Trust in Secure Systems.pdf>) | Luận án tiến sĩ của Serrano (2023) về các khối phần cứng bảo mật cho root-of-trust, gồm AEAD |

Các bài báo đo trên thiết bị, cấu hình tải và quy trình triển khai khác nhau; bảng đối chiếu với Serrano et al. (2022) trên XC7VX485T và số liệu của `myCC20P1305` nằm trong [benchmarks/README.md](benchmarks/README.md).
