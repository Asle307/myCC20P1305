/*
 * =============================================================================
 * Biên dịch trên KV260:
 *     gcc -O2 -Wall -o aead_dma aead_dma.c
 * Chạy kiểm thử chức năng (Encrypt + Decrypt + Tamper test):
 *     sudo ./aead_dma
 * Chạy đo thông lượng (ví dụ 16384 byte x 1000 lần):
 *     sudo ./aead_dma 16384 1000
 * =============================================================================
 */

#define _POSIX_C_SOURCE 200809L

#include <dirent.h>
#include <fcntl.h>
#include <stdint.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <sys/mman.h>
#include <time.h>
#include <unistd.h>

/* -----------------------------------------------------------------------------
 * 1. Cấu hình UIO & địa chỉ bộ nhớ trên Kria KV260 (khớp Device Tree phòng lab)
 * ---------------------------------------------------------------------------*/
#define UIO_NAME_IP "MY_IP"     /* Vùng thanh ghi PL (0xA000_0000) */
#define UIO_NAME_DDR "ddr_high" /* Vùng DDR vật lý cho DMA         */
#define DDR_BASE_PHYS                                                          \
  0x0000000800000000ULL           /* Địa chỉ vật lý đầu ddr_high     */
#define IP_MMAP_SIZE 0x00020000U  /* 128 KB: aead_dma + axi_dma      */
#define DDR_MMAP_SIZE 0x00200000U /* 2 MB: 1 MB Input + 1 MB Output  */
#define DST_OFFSET 0x00100000U    /* Output nằm ở nửa sau (offset 1M)*/

/* -----------------------------------------------------------------------------
 * 2. Bản đồ thanh ghi AXI4-Lite của aead_dma.v (Base = 0xA000_0000)
 * ---------------------------------------------------------------------------*/
#define AEAD_BASE_OFF 0x00000U
#define AEAD_CTRL                                                              \
  0x00U /* bit 0: START | bit 1: MODE (1=Enc, 0=Dec) | bit 2: SOFT_RST */
#define AEAD_STAT                                                              \
  0x04U /* bit 0: BUSY  | bit 1: DONE | bit 2: AUTH_OK | bit 3: ERR    */
#define AEAD_AAD_LEN                                                           \
  0x08U /* Độ dài AAD (byte)                                           */
#define AEAD_PL_LEN                                                            \
  0x0CU /* Độ dài Payload (byte)                                       */
#define AEAD_KEY0                                                              \
  0x10U /* 8 thanh ghi 32-bit: 0x10 .. 0x2C (256-bit Key)              */
#define AEAD_NONCE0                                                            \
  0x30U /* 3 thanh ghi 32-bit: 0x30 .. 0x38 (96-bit Nonce)             */

#define CTRL_START (1U << 0)
#define CTRL_ENC (1U << 1)
#define CTRL_SOFT_RST (1U << 2)

#define STAT_BUSY (1U << 0)
#define STAT_DONE (1U << 1)
#define STAT_AUTH_OK (1U << 2)

/* -----------------------------------------------------------------------------
 * 3. Bản đồ thanh ghi Xilinx AXI-DMA Simple Mode (Base = 0xA001_0000)
 *    - MM2S (Memory-Map to Stream): đọc DDR -> đẩy vào s_axis của aead_dma
 *    - S2MM (Stream to Memory-Map): nhận m_axis của aead_dma -> ghi về DDR
 * ---------------------------------------------------------------------------*/
#define DMA_BASE_OFF 0x10000U
#define MM2S_CR 0x00U     /* Control Register  (bit 0: Run, bit 2: Reset) */
#define MM2S_SR 0x04U     /* Status Register   (bit 1: Idle)              */
#define MM2S_SA 0x18U     /* Source Address (32 bit thấp)                 */
#define MM2S_SA_MSB 0x1CU /* Source Address (32 bit cao)                  */
#define MM2S_LEN 0x28U    /* Số byte gửi (DMA chạy khi tác động vào reg)  */

#define S2MM_CR 0x30U     /* Control Register                             */
#define S2MM_SR 0x34U     /* Status Register                              */
#define S2MM_DA 0x48U     /* Destination Address (32 bit thấp)            */
#define S2MM_DA_MSB 0x4CU /* Destination Address (32 bit cao)             */
#define S2MM_LEN 0x58U    /* Số byte nhận (DMA chờ khi tác động vào reg)  */

#define DMA_RUN (1U << 0)
#define DMA_IDLE (1U << 1)
#define DMA_RESET (1U << 2)

/* Helper đọc/ghi thanh ghi 32-bit (dùng volatile để gcc không tối ưu bỏ) */
static inline void reg_write(volatile uint32_t *base, uint32_t off,
                             uint32_t val) {
  base[off / 4U] = val;
}

static inline uint32_t reg_read(volatile uint32_t *base, uint32_t off) {
  return base[off / 4U];
}

/* -----------------------------------------------------------------------------
 * 4. Tìm /dev/uioX theo tên trong /sys/class/uio/uioX/name và mmap()
 * ---------------------------------------------------------------------------*/
static int find_uio(const char *target_name, char *dev_path, size_t cap) {
  DIR *dir = opendir("/sys/class/uio");
  if (!dir)
    return -1;

  struct dirent *ent;
  while ((ent = readdir(dir)) != NULL) {
    if (strncmp(ent->d_name, "uio", 3) != 0)
      continue;

    char path[256], name[64] = {0};
    snprintf(path, sizeof(path), "/sys/class/uio/%s/name", ent->d_name);
    FILE *f = fopen(path, "r");
    if (!f)
      continue;

    if (fgets(name, sizeof(name), f)) {
      name[strcspn(name, "\r\n")] = '\0';
      if (strcmp(name, target_name) == 0) {
        fclose(f);
        closedir(dir);
        snprintf(dev_path, cap, "/dev/%s", ent->d_name);
        return 0;
      }
    }
    fclose(f);
  }
  closedir(dir);
  return -1;
}

static void *uio_mmap(const char *dev_path, size_t size) {
  /* O_SYNC đảm bảo không dùng CPU cache -> CPU và DMA thấy chung dữ liệu DDR */
  int fd = open(dev_path, O_RDWR | O_SYNC);
  if (fd < 0)
    return NULL;
  void *ptr = mmap(NULL, size, PROT_READ | PROT_WRITE, MAP_SHARED, fd, 0);
  close(fd);
  return (ptr == MAP_FAILED) ? NULL : ptr;
}

/* Reset & bật 2 kênh MM2S và S2MM của AXI-DMA */
static void dma_init(volatile uint32_t *dma) {
  reg_write(dma, MM2S_CR, DMA_RESET);
  reg_write(dma, S2MM_CR, DMA_RESET);
  while ((reg_read(dma, MM2S_CR) | reg_read(dma, S2MM_CR)) & DMA_RESET) {
  }
  reg_write(dma, MM2S_CR, DMA_RUN);
  reg_write(dma, S2MM_CR, DMA_RUN);
}

/* -----------------------------------------------------------------------------
 * 5. Chạy 1 phiên AEAD (mode = 1: Encrypt, mode = 0: Decrypt)
 *    Lưu ý: dữ liệu đầu vào đã được đặt sẵn ở đầu vùng DDR (src_buf).
 *    Kết quả đầu ra được DMA ghi về (dst_buf = ddr + DST_OFFSET).
 * ---------------------------------------------------------------------------*/
static int aead_run(volatile uint32_t *aead, volatile uint32_t *dma,
                    const uint32_t key[8], const uint32_t nonce[3],
                    uint32_t aad_len, uint32_t pl_len, int is_encrypt,
                    uint32_t *out_stat) {
  /* Căn biên lên bội số 4 byte theo 32-bit word unpacker của aead_dma.v */
  uint32_t aad_aligned = (aad_len + 3U) & ~3U;
  uint32_t pl_aligned = (pl_len + 3U) & ~3U;

  /* Encrypt: gửi AAD+PT, nhận CT+Tag(16B) | Decrypt: gửi AAD+CT+Tag(16B), nhận
   * PT */
  uint32_t in_bytes = aad_aligned + pl_aligned + (is_encrypt ? 0U : 16U);
  uint32_t out_bytes = pl_aligned + (is_encrypt ? 16U : 0U);

  uint64_t src_phys = DDR_BASE_PHYS;
  uint64_t dst_phys = DDR_BASE_PHYS + DST_OFFSET;

  /* Bước 1: Ghi Key, Nonce, độ dài vào thanh ghi CSR của aead_dma */
  for (int i = 0; i < 8; i++)
    reg_write(aead, AEAD_KEY0 + (uint32_t)i * 4U, key[i]);
  for (int i = 0; i < 3; i++)
    reg_write(aead, AEAD_NONCE0 + (uint32_t)i * 4U, nonce[i]);
  reg_write(aead, AEAD_AAD_LEN, aad_len);
  reg_write(aead, AEAD_PL_LEN, pl_len);

  /* Bước 2: Bật kênh nhận S2MM TRƯỚC để tránh core bị nghẽn ngõ ra
   * (backpressure) */
  if (out_bytes > 0U) {
    reg_write(dma, S2MM_DA, (uint32_t)(dst_phys & 0xFFFFFFFFU));
    reg_write(dma, S2MM_DA_MSB, (uint32_t)(dst_phys >> 32));
    reg_write(dma, S2MM_LEN, out_bytes);
  }

  /* Bước 3: Kích hoạt IP aead_dma (START + chọn chế độ Enc/Dec) */
  reg_write(aead, AEAD_CTRL, CTRL_START | (is_encrypt ? CTRL_ENC : 0U));

  /* Bước 4: Bật kênh gửi MM2S để bắn dữ liệu từ DDR vào s_axis */
  if (in_bytes > 0U) {
    reg_write(dma, MM2S_SA, (uint32_t)(src_phys & 0xFFFFFFFFU));
    reg_write(dma, MM2S_SA_MSB, (uint32_t)(src_phys >> 32));
    reg_write(dma, MM2S_LEN, in_bytes);
  }

  /* Bước 5: Chờ aead_dma báo DONE và kênh nhận S2MM về IDLE */
  int timeout = 10000000;
  while (((reg_read(aead, AEAD_STAT) & STAT_DONE) == 0U) && (--timeout > 0)) {
  }
  if (out_bytes > 0U) {
    while (((reg_read(dma, S2MM_SR) & DMA_IDLE) == 0U) && (--timeout > 0)) {
    }
  }

  if (out_stat)
    *out_stat = reg_read(aead, AEAD_STAT);
  if (timeout <= 0) {
    fprintf(stderr,
            "[LỖI TIMEOUT] AEAD_STAT=0x%08X MM2S_SR=0x%08X S2MM_SR=0x%08X\n",
            reg_read(aead, AEAD_STAT), reg_read(dma, MM2S_SR),
            reg_read(dma, S2MM_SR));
    return -1;
  }
  return 0;
}

/* Helper copy an toàn cho vùng mmap O_SYNC trên ARM64 (tránh SIGBUS do unaligned memcpy) */
static void ddr_write_bytes(volatile uint8_t *dst, const void *src, size_t n) {
    const uint8_t *s = (const uint8_t *)src;
    for (size_t i = 0; i < n; i++) dst[i] = s[i];
}

static void ddr_read_bytes(void *dst, const volatile uint8_t *src, size_t n) {
    uint8_t *d = (uint8_t *)dst;
    for (size_t i = 0; i < n; i++) d[i] = src[i];
}

static void ddr_fill_bytes(volatile uint8_t *dst, uint8_t val, size_t n) {
    for (size_t i = 0; i < n; i++) dst[i] = val;
}

static void print_hex(const char *label, const uint8_t *buf, size_t len) {
  printf("%s (%zu B): ", label, len);
  for (size_t i = 0; i < len; i++)
    printf("%02x", buf[i]);
  printf("\n");
}

static uint64_t now_ns(void) {
  struct timespec ts;
  clock_gettime(CLOCK_MONOTONIC, &ts);
  return (uint64_t)ts.tv_sec * 1000000000ULL + (uint64_t)ts.tv_nsec;
}

/* -----------------------------------------------------------------------------
 * 6. Hàm main: Kiểm thử chức năng (Enc -> Dec -> Tamper) & đo tốc độ nếu cần
 * ---------------------------------------------------------------------------*/
int main(int argc, char **argv) {
  char ip_dev[128], ddr_dev[128];
  if (find_uio(UIO_NAME_IP, ip_dev, sizeof(ip_dev)) != 0 ||
      find_uio(UIO_NAME_DDR, ddr_dev, sizeof(ddr_dev)) != 0) {
    fprintf(stderr, "Không tìm thấy thiết bị UIO '%s' hoặc '%s'\n", UIO_NAME_IP,
            UIO_NAME_DDR);
    return 1;
  }

  uint8_t *ip_base = uio_mmap(ip_dev, IP_MMAP_SIZE);
  uint8_t *ddr = uio_mmap(ddr_dev, DDR_MMAP_SIZE);
  if (!ip_base || !ddr) {
    fprintf(stderr, "mmap thất bại (%s / %s)\n", ip_dev, ddr_dev);
    return 1;
  }

  volatile uint32_t *aead = (volatile uint32_t *)(ip_base + AEAD_BASE_OFF);
  volatile uint32_t *dma = (volatile uint32_t *)(ip_base + DMA_BASE_OFF);
  volatile uint8_t *src_buf = (volatile uint8_t *)ddr;
  volatile uint8_t *dst_buf = (volatile uint8_t *)(ddr + DST_OFFSET);

  dma_init(dma);
  reg_write(aead, AEAD_CTRL, CTRL_SOFT_RST); /* Đưa core về IDLE sạch sẽ */

  /* Khóa 256-bit & Nonce 96-bit mặc định giống hệt script/aead.py (little-endian)
   * key   = "0001020304050607080910111213141516171819202122232425262728293031"
   * nonce = "000102030405060708091011"
   */
  const uint32_t key[8] = {0x03020100U, 0x07060504U, 0x11100908U, 0x15141312U,
                           0x19181716U, 0x23222120U, 0x27262524U, 0x31302928U};
  const uint32_t nonce[3] = {0x03020100U, 0x07060504U, 0x11100908U};

  /* --- Chế độ 1: Kiểm thử chức năng đầy đủ (mặc định giống hệt aead.py) --- */
  if (argc == 1) {
    const char *aad_str = "0001020304050607"; /* 16 bytes (UTF-8) */
    const char *pt_str  = "Hello World!";     /* 12 bytes (UTF-8) */
    uint32_t aad_len = 16U, pl_len = 12U;
    uint8_t ct_saved[12], tag_saved[16], pt_out[12];
    uint32_t stat = 0;

    /* 1) ENCRYPT */
    ddr_write_bytes(src_buf, aad_str, aad_len);
    ddr_write_bytes(src_buf + aad_len, pt_str, pl_len);
    if (aead_run(aead, dma, key, nonce, aad_len, pl_len, 1, &stat) != 0)
      return 1;
    ddr_read_bytes(ct_saved, dst_buf, pl_len);
    ddr_read_bytes(tag_saved, dst_buf + pl_len, 16U);

    printf("=== [1] ENCRYPT ===\n");
    print_hex("CT ", ct_saved, pl_len);
    print_hex("Tag", tag_saved, 16);

    /* 2) DECRYPT (hợp lệ) */
    ddr_write_bytes(src_buf, aad_str, aad_len);
    ddr_write_bytes(src_buf + aad_len, ct_saved, pl_len);
    ddr_write_bytes(src_buf + aad_len + pl_len, tag_saved, 16U);
    if (aead_run(aead, dma, key, nonce, aad_len, pl_len, 0, &stat) != 0)
      return 1;
    ddr_read_bytes(pt_out, dst_buf, pl_len);

    int pt_match = (memcmp(pt_out, pt_str, pl_len) == 0);
    int auth_ok = ((stat & STAT_AUTH_OK) != 0U);
    printf("\n=== [2] DECRYPT (Tag đúng) ===\n");
    printf("Plaintext: \"%.*s\"\n", (int)pl_len, (char *)pt_out);
    printf("Match=%d, AUTH_OK=%d -> %s\n", pt_match, auth_ok,
           (pt_match && auth_ok) ? "PASS" : "FAIL");

    /* 3) DECRYPT (đảo 1 bit Tag để thử chống giả mạo) */
    src_buf[aad_len + pl_len] ^= 0x01U;
    if (aead_run(aead, dma, key, nonce, aad_len, pl_len, 0, &stat) != 0)
      return 1;
    int tampered_ok = ((stat & STAT_AUTH_OK) == 0U);
    printf("\n=== [3] DECRYPT (Đảo 1 bit Tag) ===\n");
    printf("AUTH_OK=%d -> %s\n", (stat & STAT_AUTH_OK) ? 1 : 0,
           tampered_ok ? "PASS (Phát hiện giả mạo!)" : "FAIL");
    return (pt_match && auth_ok && tampered_ok) ? 0 : 1;
  }

  /* --- Chế độ 2: Đo thông lượng khi truyền <pl_len> <iters> --- */
  uint32_t pl_len = (uint32_t)strtoul(argv[1], NULL, 0);
  uint32_t iters = (argc > 2) ? (uint32_t)strtoul(argv[2], NULL, 0) : 1000U;
  uint32_t aad_len = 16U;
  ddr_fill_bytes(src_buf, 0x5A, aad_len + pl_len);

  uint64_t t0 = now_ns();
  for (uint32_t i = 0; i < iters; i++) {
    if (aead_run(aead, dma, key, nonce, aad_len, pl_len, 1, NULL) != 0)
      return 1;
  }
  double sec = (double)(now_ns() - t0) * 1e-9;
  double mbps = ((double)pl_len * (double)iters) / (sec * 1e6);
  printf("BENCH: pl=%u B, iters=%u, time=%.3f ms, throughput=%.2f MB/s (%.2f "
         "Mbps)\n",
         pl_len, iters, sec * 1e3, mbps, mbps * 8.0);
  return 0;
}
