#include <stdio.h>
#include <stdint.h>
#include <stdbool.h>
#include <string.h>

#include "../driver/spiflash.h"

/* =========================================================================
 * Stateful Host Mock for perip_spiflash CSR Map (0x420000 + 0x0004..0x0044)
 * ========================================================================= */
#define MOCK_FLASH_SIZE (128u * 1024u) /* 128 KB (2 x 64 KB blocks) */

typedef enum {
    MOCK_IDLE = 0,
    MOCK_READ_STREAM,
    MOCK_READ_LAST,
    MOCK_WRITE_STREAM
} mock_state_t;

typedef struct {
    uint8_t      mem[MOCK_FLASH_SIZE];
    uint8_t      clk_div;
    uint32_t     start_addr;
    uint32_t     end_addr;
    bool         busy;
    bool         err;
    bool         word_rdy;
    bool         last_rdy;
    bool         data_req;
    uint32_t     valid_bytes;
    uint32_t     rx_word;
    mock_state_t state;

    /* Active transfer tracking */
    uint32_t     cur_addr;
    uint32_t     rem_bytes;
    uint32_t     poll_delay;

    /* Observability & fault injection */
    bool         inject_hw_err;
    uint32_t     last_cmd_off;
    uint32_t     write_cmd_count;
    uint32_t     read_cmd_count;
    uint32_t     fast_read_cmd_count;
    uint32_t     erase_cmd_count;
    uint32_t     tx_words[64];
    uint32_t     tx_word_count;
    uint32_t     oob_accesses;
} mock_spiflash_t;

static mock_spiflash_t g_mock;

static void mock_reset(void)
{
    memset(&g_mock, 0, sizeof(g_mock));
    memset(g_mock.mem, 0xFF, sizeof(g_mock.mem));
    g_mock.state = MOCK_IDLE;
}

static void mock_prepare_next_rx(void)
{
    uint32_t chunk;
    uint32_t w = 0u;
    uint32_t i;

    if (g_mock.rem_bytes > 4u) {
        chunk = 4u;
        for (i = 0u; i < 4u; i++) {
            uint8_t b = g_mock.mem[(g_mock.cur_addr + i) % MOCK_FLASH_SIZE];
            w |= ((uint32_t)b) << (24u - (i * 8u));
        }
        g_mock.rx_word  = w;
        g_mock.word_rdy = true;
        g_mock.last_rdy = false;
        g_mock.state    = MOCK_READ_STREAM;
    } else {
        chunk = g_mock.rem_bytes;
        for (i = 0u; i < chunk; i++) {
            uint8_t b = g_mock.mem[(g_mock.cur_addr + i) % MOCK_FLASH_SIZE];
            w |= ((uint32_t)b) << ((chunk - 1u - i) * 8u);
        }
        g_mock.rx_word     = w;
        g_mock.valid_bytes = chunk;
        g_mock.word_rdy    = false;
        g_mock.last_rdy    = true;
        g_mock.state       = MOCK_READ_LAST;
    }
    g_mock.cur_addr  += chunk;
    g_mock.rem_bytes -= chunk;
}

void spiflash_mmio_write32(uint32_t addr, uint32_t val)
{
    uint32_t off;
    if ((addr & 0xFFFF0000u) != SPIFLASH_BASE) {
        g_mock.oob_accesses++;
        return;
    }
    off = addr & 0xFFFFu;

    switch (off) {
        case SPIFLASH_OFF_CLK_DIV_CFG:
            if (!g_mock.busy) {
                g_mock.clk_div = (uint8_t)(val & 0xFFu);
            }
            break;
        case SPIFLASH_OFF_END_ADDR:
            if (!g_mock.busy) {
                g_mock.end_addr = val & 0x00FFFFFFu;
            }
            break;
        case SPIFLASH_OFF_START_ADDR:
            if (!g_mock.busy) {
                g_mock.start_addr = val & 0x00FFFFFFu;
            }
            break;
        case SPIFLASH_OFF_READ_CMD:
        case SPIFLASH_OFF_FAST_READ_CMD:
            if (!g_mock.busy) {
                g_mock.last_cmd_off = off;
                if (off == SPIFLASH_OFF_READ_CMD) {
                    g_mock.read_cmd_count++;
                } else {
                    g_mock.fast_read_cmd_count++;
                }
                g_mock.err = false;
                if (g_mock.inject_hw_err || (g_mock.end_addr < g_mock.start_addr)) {
                    g_mock.inject_hw_err = false;
                    g_mock.err  = true;
                    g_mock.busy = false;
                    g_mock.state = MOCK_IDLE;
                } else {
                    g_mock.busy       = true;
                    g_mock.cur_addr   = g_mock.start_addr;
                    g_mock.rem_bytes  = (g_mock.end_addr - g_mock.start_addr) + 1u;
                    g_mock.poll_delay = 2u;
                    mock_prepare_next_rx();
                }
            }
            break;
        case SPIFLASH_OFF_WRITE_CMD:
            if (!g_mock.busy) {
                g_mock.last_cmd_off = off;
                g_mock.write_cmd_count++;
                g_mock.tx_word_count = 0u;
                g_mock.err = false;
                if (g_mock.inject_hw_err ||
                    (g_mock.end_addr < g_mock.start_addr) ||
                    ((g_mock.start_addr & 0xFFFF00u) != (g_mock.end_addr & 0xFFFF00u))) {
                    g_mock.inject_hw_err = false;
                    g_mock.err   = true;
                    g_mock.busy  = false;
                    g_mock.state = MOCK_IDLE;
                } else {
                    g_mock.busy      = true;
                    g_mock.data_req  = true;
                    g_mock.cur_addr  = g_mock.start_addr;
                    g_mock.rem_bytes = (g_mock.end_addr - g_mock.start_addr) + 1u;
                    g_mock.state     = MOCK_WRITE_STREAM;
                }
            }
            break;
        case SPIFLASH_OFF_TX_DATA:
            if (g_mock.busy && (g_mock.state == MOCK_WRITE_STREAM) && g_mock.data_req) {
                uint32_t chunk = (g_mock.rem_bytes >= 4u) ? 4u : g_mock.rem_bytes;
                uint32_t i;
                if (g_mock.tx_word_count < 64u) {
                    g_mock.tx_words[g_mock.tx_word_count++] = val;
                }
                for (i = 0u; i < chunk; i++) {
                    uint8_t b = (uint8_t)((val >> (24u - (i * 8u))) & 0xFFu);
                    g_mock.mem[(g_mock.cur_addr + i) % MOCK_FLASH_SIZE] &= b;
                }
                g_mock.cur_addr  += chunk;
                g_mock.rem_bytes -= chunk;
                if (g_mock.rem_bytes == 0u) {
                    g_mock.data_req = false;
                    g_mock.busy     = false;
                    g_mock.state    = MOCK_IDLE;
                }
            }
            break;
        case SPIFLASH_OFF_SECTOR_ERASE_CMD:
            if (!g_mock.busy) {
                g_mock.last_cmd_off = off;
                g_mock.erase_cmd_count++;
                g_mock.err = false;
                if (g_mock.inject_hw_err) {
                    g_mock.inject_hw_err = false;
                    g_mock.err  = true;
                    g_mock.busy = false;
                } else {
                    uint32_t base = (g_mock.start_addr & 0xFFF000u) % MOCK_FLASH_SIZE;
                    memset(&g_mock.mem[base], 0xFF, SPIFLASH_SECTOR_SIZE);
                    g_mock.busy = false;
                }
            }
            break;
        case SPIFLASH_OFF_BLOCK_ERASE_CMD:
            if (!g_mock.busy) {
                g_mock.last_cmd_off = off;
                g_mock.erase_cmd_count++;
                g_mock.err = false;
                if (g_mock.inject_hw_err) {
                    g_mock.inject_hw_err = false;
                    g_mock.err  = true;
                    g_mock.busy = false;
                } else {
                    uint32_t base = (g_mock.start_addr & 0xFF0000u) % MOCK_FLASH_SIZE;
                    memset(&g_mock.mem[base], 0xFF, SPIFLASH_BLOCK_SIZE);
                    g_mock.busy = false;
                }
            }
            break;
        case SPIFLASH_OFF_CHIP_ERASE_CMD:
            if (!g_mock.busy) {
                g_mock.last_cmd_off = off;
                g_mock.erase_cmd_count++;
                g_mock.err = false;
                if (g_mock.inject_hw_err) {
                    g_mock.inject_hw_err = false;
                    g_mock.err  = true;
                    g_mock.busy = false;
                } else {
                    memset(g_mock.mem, 0xFF, MOCK_FLASH_SIZE);
                    g_mock.busy = false;
                }
            }
            break;
        default:
            break;
    }
}

uint32_t spiflash_mmio_read32(uint32_t addr)
{
    uint32_t off;
    if ((addr & 0xFFFF0000u) != SPIFLASH_BASE) {
        g_mock.oob_accesses++;
        return 0u;
    }
    off = addr & 0xFFFFu;

    switch (off) {
        case SPIFLASH_OFF_STAT_RDY:
            if (g_mock.poll_delay > 0u) {
                g_mock.poll_delay--;
                return 0u;
            }
            return (g_mock.word_rdy || g_mock.data_req) ? 1u : 0u;
        case SPIFLASH_OFF_RX_DATA:
            if (g_mock.word_rdy) {
                uint32_t v = g_mock.rx_word;
                g_mock.poll_delay = 1u;
                mock_prepare_next_rx();
                return v;
            }
            return 0u;
        case SPIFLASH_OFF_STAT_LAST:
            return g_mock.last_rdy ? 1u : 0u;
        case SPIFLASH_OFF_VALID_BYTES:
            return g_mock.last_rdy ? g_mock.valid_bytes : 0u;
        case SPIFLASH_OFF_RX_LAST:
            if (g_mock.last_rdy) {
                uint32_t v = g_mock.rx_word;
                g_mock.last_rdy    = false;
                g_mock.valid_bytes = 0u;
                g_mock.busy        = false;
                g_mock.state       = MOCK_IDLE;
                return v;
            }
            return 0u;
        case SPIFLASH_OFF_STAT_BUSY:
            return g_mock.busy ? 1u : 0u;
        case SPIFLASH_OFF_STAT_ERR:
            return g_mock.err ? 1u : 0u;
        default:
            return 0u;
    }
}

/* =========================================================================
 * Minimal Test Harness
 * ========================================================================= */
static int g_tests_run = 0;
static int g_tests_failed = 0;

#define EXPECT_TRUE(cond) do { \
    g_tests_run++; \
    if (!(cond)) { \
        g_tests_failed++; \
        fprintf(stderr, "FAIL %s:%d: condition false: %s\n", __FILE__, __LINE__, #cond); \
    } \
} while (0)

#define EXPECT_EQ_U32(actual, expected) do { \
    uint32_t _a = (uint32_t)(actual); \
    uint32_t _e = (uint32_t)(expected); \
    g_tests_run++; \
    if (_a != _e) { \
        g_tests_failed++; \
        fprintf(stderr, "FAIL %s:%d: %s = 0x%08x, expected 0x%08x\n", \
                __FILE__, __LINE__, #actual, _a, _e); \
    } \
} while (0)

#define EXPECT_EQ_INT(actual, expected) do { \
    int _a = (actual); \
    int _e = (expected); \
    g_tests_run++; \
    if (_a != _e) { \
        g_tests_failed++; \
        fprintf(stderr, "FAIL %s:%d: %s = %d, expected %d\n", \
                __FILE__, __LINE__, #actual, _a, _e); \
    } \
} while (0)

static void test_csr_offsets_and_clk_div(void)
{
    mock_reset();
    EXPECT_EQ_U32(SPIFLASH_REG_CLK_DIV_CFG,      0x420004u);
    EXPECT_EQ_U32(SPIFLASH_REG_WRITE_CMD,        0x420008u);
    EXPECT_EQ_U32(SPIFLASH_REG_FAST_READ_CMD,    0x42000Cu);
    EXPECT_EQ_U32(SPIFLASH_REG_READ_CMD,         0x420010u);
    EXPECT_EQ_U32(SPIFLASH_REG_END_ADDR,         0x420014u);
    EXPECT_EQ_U32(SPIFLASH_REG_START_ADDR,       0x420018u);
    EXPECT_EQ_U32(SPIFLASH_REG_STAT_RDY,         0x42001Cu);
    EXPECT_EQ_U32(SPIFLASH_REG_RX_DATA,          0x420020u);
    EXPECT_EQ_U32(SPIFLASH_REG_STAT_LAST,        0x420024u);
    EXPECT_EQ_U32(SPIFLASH_REG_VALID_BYTES,      0x420028u);
    EXPECT_EQ_U32(SPIFLASH_REG_RX_LAST,          0x42002Cu);
    EXPECT_EQ_U32(SPIFLASH_REG_STAT_BUSY,        0x420030u);
    EXPECT_EQ_U32(SPIFLASH_REG_TX_DATA,          0x420034u);
    EXPECT_EQ_U32(SPIFLASH_REG_STAT_ERR,         0x420038u);
    EXPECT_EQ_U32(SPIFLASH_REG_SECTOR_ERASE_CMD, 0x42003Cu);
    EXPECT_EQ_U32(SPIFLASH_REG_BLOCK_ERASE_CMD,  0x420040u);
    EXPECT_EQ_U32(SPIFLASH_REG_CHIP_ERASE_CMD,   0x420044u);

    EXPECT_EQ_INT(spiflash_set_clk_div(0x05u), SPIFLASH_OK);
    EXPECT_EQ_U32(g_mock.clk_div, 0x05u);
    EXPECT_TRUE(!spiflash_is_busy());
    EXPECT_TRUE(!spiflash_has_err());
    EXPECT_EQ_U32(spiflash_mmio_read32(SPIFLASH_BASE + 0x0099u), 0u);
    EXPECT_EQ_U32(g_mock.oob_accesses, 0u);
}

static void test_read_and_fast_read_lengths(void)
{
    static const size_t lengths[] = { 1u, 2u, 3u, 4u, 9u };
    uint8_t rx[16];
    size_t idx;

    mock_reset();
    for (idx = 0u; idx < 32u; idx++) {
        g_mock.mem[0x001000u + idx] = (uint8_t)(0xA0u + idx);
    }

    for (idx = 0u; idx < (sizeof(lengths) / sizeof(lengths[0])); idx++) {
        size_t len = lengths[idx];

        memset(rx, 0x55, sizeof(rx));
        EXPECT_EQ_INT(spiflash_read(0x001000u, rx, len), SPIFLASH_OK);
        EXPECT_EQ_U32(g_mock.last_cmd_off, SPIFLASH_OFF_READ_CMD);
        EXPECT_EQ_U32(g_mock.start_addr, 0x001000u);
        EXPECT_EQ_U32(g_mock.end_addr, 0x001000u + (uint32_t)(len - 1u));
        EXPECT_TRUE(memcmp(rx, &g_mock.mem[0x001000u], len) == 0);
        EXPECT_EQ_U32(rx[len], 0x55u); /* no buffer overrun */

        memset(rx, 0x33, sizeof(rx));
        EXPECT_EQ_INT(spiflash_fast_read(0x001003u, rx, len), SPIFLASH_OK);
        EXPECT_EQ_U32(g_mock.last_cmd_off, SPIFLASH_OFF_FAST_READ_CMD);
        EXPECT_EQ_U32(g_mock.start_addr, 0x001003u);
        EXPECT_EQ_U32(g_mock.end_addr, 0x001003u + (uint32_t)(len - 1u));
        EXPECT_TRUE(memcmp(rx, &g_mock.mem[0x001003u], len) == 0);
        EXPECT_EQ_U32(rx[len], 0x33u);
    }
}

static void test_write_packing_and_multipage(void)
{
    uint8_t p1[1] = { 0xABu };
    uint8_t p3[3] = { 0x11u, 0x22u, 0x33u };
    uint8_t p8[8] = { 0x01u, 0x23u, 0x45u, 0x67u, 0x89u, 0xABu, 0xCDu, 0xEFu };
    uint8_t big_tx[300];
    uint8_t big_rx[300];
    size_t i;

    mock_reset();

    /* 1 B write -> packed in [31:24], lower bytes 0 */
    EXPECT_EQ_INT(spiflash_write_page(0x000010u, p1, 1u), SPIFLASH_OK);
    EXPECT_EQ_U32(g_mock.tx_word_count, 1u);
    EXPECT_EQ_U32(g_mock.tx_words[0], 0xAB000000u);
    EXPECT_EQ_U32(g_mock.mem[0x000010u], 0xABu);

    /* 3 B write -> packed in [31:8], [7:0] = 0 */
    EXPECT_EQ_INT(spiflash_write_page(0x000020u, p3, 3u), SPIFLASH_OK);
    EXPECT_EQ_U32(g_mock.tx_word_count, 1u);
    EXPECT_EQ_U32(g_mock.tx_words[0], 0x11223300u);
    EXPECT_TRUE(memcmp(&g_mock.mem[0x000020u], p3, 3u) == 0);

    /* 8 B write -> two big-endian 32-bit words */
    EXPECT_EQ_INT(spiflash_write_page(0x000030u, p8, 8u), SPIFLASH_OK);
    EXPECT_EQ_U32(g_mock.tx_word_count, 2u);
    EXPECT_EQ_U32(g_mock.tx_words[0], 0x01234567u);
    EXPECT_EQ_U32(g_mock.tx_words[1], 0x89ABCDEFu);
    EXPECT_TRUE(memcmp(&g_mock.mem[0x000030u], p8, 8u) == 0);

    /* Multi-page split: 300 B starting at 0x0002F0 -> 16 B + 256 B + 28 B */
    for (i = 0u; i < sizeof(big_tx); i++) {
        big_tx[i] = (uint8_t)(i ^ 0x5Au);
    }
    g_mock.write_cmd_count = 0u;
    EXPECT_EQ_INT(spiflash_write(0x0002F0u, big_tx, sizeof(big_tx)), SPIFLASH_OK);
    EXPECT_EQ_U32(g_mock.write_cmd_count, 3u);
    EXPECT_EQ_INT(spiflash_fast_read(0x0002F0u, big_rx, sizeof(big_rx)), SPIFLASH_OK);
    EXPECT_TRUE(memcmp(big_rx, big_tx, sizeof(big_tx)) == 0);
}

static void test_erase_variants(void)
{
    uint8_t buf[8] = { 0x12u, 0x34u, 0x56u, 0x78u, 0x9Au, 0xBCu, 0xDEu, 0xF0u };

    mock_reset();
    EXPECT_EQ_INT(spiflash_write(0x000100u, buf, 8u), SPIFLASH_OK);
    EXPECT_EQ_INT(spiflash_write(0x001100u, buf, 8u), SPIFLASH_OK);

    /* Sector erase at 0x000000 clears sector 0, preserves sector 1 (0x001000) */
    EXPECT_EQ_INT(spiflash_erase_sector(0x000000u), SPIFLASH_OK);
    EXPECT_EQ_U32(g_mock.last_cmd_off, SPIFLASH_OFF_SECTOR_ERASE_CMD);
    EXPECT_EQ_U32(g_mock.mem[0x000100u], 0xFFu);
    EXPECT_EQ_U32(g_mock.mem[0x001100u], 0x12u);

    /* Block erase at 0x000000 clears block 0 (including sector 1) */
    EXPECT_EQ_INT(spiflash_write(0x010100u, buf, 4u), SPIFLASH_OK);
    EXPECT_EQ_INT(spiflash_erase_block(0x000000u), SPIFLASH_OK);
    EXPECT_EQ_U32(g_mock.last_cmd_off, SPIFLASH_OFF_BLOCK_ERASE_CMD);
    EXPECT_EQ_U32(g_mock.mem[0x001100u], 0xFFu);
    EXPECT_EQ_U32(g_mock.mem[0x010100u], 0x12u);

    /* Chip erase clears entire array */
    EXPECT_EQ_INT(spiflash_erase_chip(), SPIFLASH_OK);
    EXPECT_EQ_U32(g_mock.last_cmd_off, SPIFLASH_OFF_CHIP_ERASE_CMD);
    EXPECT_EQ_U32(g_mock.mem[0x010100u], 0xFFu);
}

static void test_error_paths(void)
{
    uint8_t buf[16] = { 0 };

    mock_reset();

    /* Parameter validation checks */
    EXPECT_EQ_INT(spiflash_read(0x000000u, NULL, 4u), SPIFLASH_ERR_PARAM);
    EXPECT_EQ_INT(spiflash_read(0x000000u, buf, 0u), SPIFLASH_ERR_PARAM);
    EXPECT_EQ_INT(spiflash_read(0x01000000u, buf, 1u), SPIFLASH_ERR_PARAM);
    EXPECT_EQ_INT(spiflash_read(0x00FFFFFCu, buf, 8u), SPIFLASH_ERR_PARAM);
    EXPECT_EQ_INT(spiflash_fast_read(0x00FFFFFEu, buf, 4u), SPIFLASH_ERR_PARAM);

    EXPECT_EQ_INT(spiflash_write_page(0x000000u, NULL, 4u), SPIFLASH_ERR_PARAM);
    EXPECT_EQ_INT(spiflash_write_page(0x000000u, buf, 0u), SPIFLASH_ERR_PARAM);
    EXPECT_EQ_INT(spiflash_write_page(0x000000u, buf, 257u), SPIFLASH_ERR_PARAM);
    EXPECT_EQ_INT(spiflash_write_page(0x0000FEu, buf, 4u), SPIFLASH_ERR_PARAM); /* cross-page */
    EXPECT_EQ_INT(spiflash_write_page(0x01000000u, buf, 1u), SPIFLASH_ERR_PARAM);

    EXPECT_EQ_INT(spiflash_write(0x000000u, NULL, 4u), SPIFLASH_ERR_PARAM);
    EXPECT_EQ_INT(spiflash_write(0x000000u, buf, 0u), SPIFLASH_ERR_PARAM);
    EXPECT_EQ_INT(spiflash_write(0x00FFFFFCu, buf, 8u), SPIFLASH_ERR_PARAM);

    EXPECT_EQ_INT(spiflash_erase_sector(0x01000000u), SPIFLASH_ERR_PARAM);
    EXPECT_EQ_INT(spiflash_erase_block(0x01000000u), SPIFLASH_ERR_PARAM);

    /* Hardware STAT_ERR checks */
    g_mock.inject_hw_err = true;
    EXPECT_EQ_INT(spiflash_read(0x000000u, buf, 4u), SPIFLASH_ERR_HW);

    g_mock.inject_hw_err = true;
    EXPECT_EQ_INT(spiflash_fast_read(0x000000u, buf, 4u), SPIFLASH_ERR_HW);

    g_mock.inject_hw_err = true;
    EXPECT_EQ_INT(spiflash_write_page(0x000000u, buf, 4u), SPIFLASH_ERR_HW);

    g_mock.inject_hw_err = true;
    EXPECT_EQ_INT(spiflash_erase_sector(0x000000u), SPIFLASH_ERR_HW);

    g_mock.inject_hw_err = true;
    EXPECT_EQ_INT(spiflash_erase_block(0x000000u), SPIFLASH_ERR_HW);

    g_mock.inject_hw_err = true;
    EXPECT_EQ_INT(spiflash_erase_chip(), SPIFLASH_ERR_HW);

    /* Next valid op clears sticky error */
    EXPECT_EQ_INT(spiflash_read(0x000000u, buf, 4u), SPIFLASH_OK);
    EXPECT_TRUE(!spiflash_has_err());
    EXPECT_EQ_U32(g_mock.oob_accesses, 0u);
}

int main(void)
{
    test_csr_offsets_and_clk_div();
    test_read_and_fast_read_lengths();
    test_write_packing_and_multipage();
    test_erase_variants();
    test_error_paths();

    printf("test_spiflash_unit: %d assertions run, %d failed\n",
           g_tests_run, g_tests_failed);
    if (g_tests_failed == 0) {
        printf("UNIT_RESULT: PASS\n");
        return 0;
    }
    printf("UNIT_RESULT: FAIL\n");
    return 1;
}
