#include <stdbool.h>
#include <stdint.h>
#include <stdio.h>
#include <string.h>

#include "../driver/spiflash.h"

extern uint32_t cosim_get_spi_err_count(void);
extern uint32_t cosim_get_mmio_oob_count(void);

static int g_checks = 0;
static int g_fails  = 0;

#define COSIM_CHECK(cond) do { \
    g_checks++; \
    if (!(cond)) { \
        g_fails++; \
        printf("[COSIM][FAIL] %s:%d: %s\n", __FILE__, __LINE__, #cond); \
    } \
} while (0)

#define COSIM_CHECK_EQ(a, b) do { \
    int _va = (int)(a); \
    int _vb = (int)(b); \
    g_checks++; \
    if (_va != _vb) { \
        g_fails++; \
        printf("[COSIM][FAIL] %s:%d: %s = %d, expected %d\n", \
               __FILE__, __LINE__, #a, _va, _vb); \
    } \
} while (0)

int cosim_main(void)
{
    static const char banner[] = "Hello KUBIX SPI Flash!"; /* 22 bytes */
    uint8_t rx_buf[32];
    uint8_t page_span_tx[16];
    uint8_t page_span_rx[16];
    uint8_t neighbor_tx[4] = { 0xDEu, 0xADu, 0xBEu, 0xEFu };
    uint8_t neighbor_rx[4];
    uint8_t unaligned_tx[3] = { 0x13u, 0x37u, 0x42u };
    uint8_t unaligned_rx[3];
    size_t i;

    printf("[COSIM] Starting C-on-Verilog HW/SW lockstep co-simulation...\n");

    /* 1. Configure SPI clock divider (div=0 -> 25 MHz) */
    COSIM_CHECK_EQ(spiflash_set_clk_div(0u), SPIFLASH_OK);
    COSIM_CHECK(!spiflash_is_busy());
    COSIM_CHECK(!spiflash_has_err());

    /* 2. Store 22-byte non-aligned ASCII string via spiflash_write_page,
     *    then read back via both READ (0x03) and FAST_READ (0x0B) */
    COSIM_CHECK_EQ(spiflash_write_page(0x000013u, banner, 22u), SPIFLASH_OK);

    memset(rx_buf, 0, sizeof(rx_buf));
    COSIM_CHECK_EQ(spiflash_read(0x000013u, rx_buf, 22u), SPIFLASH_OK);
    COSIM_CHECK(memcmp(rx_buf, banner, 22u) == 0);

    memset(rx_buf, 0, sizeof(rx_buf));
    COSIM_CHECK_EQ(spiflash_fast_read(0x000013u, rx_buf, 22u), SPIFLASH_OK);
    COSIM_CHECK(memcmp(rx_buf, banner, 22u) == 0);

    /* 3. Test 3-byte write/read at CLK_DIV=1 (12.5 MHz) */
    COSIM_CHECK_EQ(spiflash_set_clk_div(1u), SPIFLASH_OK);
    COSIM_CHECK_EQ(spiflash_write_page(0x000041u, unaligned_tx, 3u), SPIFLASH_OK);
    memset(unaligned_rx, 0, sizeof(unaligned_rx));
    COSIM_CHECK_EQ(spiflash_read(0x000041u, unaligned_rx, 3u), SPIFLASH_OK);
    COSIM_CHECK(memcmp(unaligned_rx, unaligned_tx, 3u) == 0);

    /* 4. Multi-page write spanning 0x0000F8..0x000107 (16 B across page 0 & 1) */
    for (i = 0u; i < sizeof(page_span_tx); i++) {
        page_span_tx[i] = (uint8_t)(0x30u + i);
    }
    COSIM_CHECK_EQ(spiflash_write(0x0000F8u, page_span_tx, sizeof(page_span_tx)), SPIFLASH_OK);
    memset(page_span_rx, 0, sizeof(page_span_rx));
    COSIM_CHECK_EQ(spiflash_fast_read(0x0000F8u, page_span_rx, sizeof(page_span_rx)), SPIFLASH_OK);
    COSIM_CHECK(memcmp(page_span_rx, page_span_tx, sizeof(page_span_tx)) == 0);

    /* 5. Write sentinel into neighbor sector (0x001000) and erase sector 0 (0x000000) */
    COSIM_CHECK_EQ(spiflash_write_page(0x001000u, neighbor_tx, 4u), SPIFLASH_OK);
    COSIM_CHECK_EQ(spiflash_erase_sector(0x000000u), SPIFLASH_OK);

    /* Verify sector 0 range is erased to 0xFF and neighbor sector is intact */
    memset(rx_buf, 0, sizeof(rx_buf));
    COSIM_CHECK_EQ(spiflash_read(0x000013u, rx_buf, 22u), SPIFLASH_OK);
    for (i = 0u; i < 22u; i++) {
        COSIM_CHECK(rx_buf[i] == 0xFFu);
    }
    memset(page_span_rx, 0, sizeof(page_span_rx));
    COSIM_CHECK_EQ(spiflash_fast_read(0x0000F8u, page_span_rx, sizeof(page_span_rx)), SPIFLASH_OK);
    for (i = 0u; i < sizeof(page_span_rx); i++) {
        COSIM_CHECK(page_span_rx[i] == 0xFFu);
    }
    memset(neighbor_rx, 0, sizeof(neighbor_rx));
    COSIM_CHECK_EQ(spiflash_read(0x001000u, neighbor_rx, 4u), SPIFLASH_OK);
    COSIM_CHECK(memcmp(neighbor_rx, neighbor_tx, 4u) == 0);

    /* 6. Negative checks:
     *    (a) Driver bounds rejection without touching Flash */
    COSIM_CHECK_EQ(spiflash_read(0x00FFFFFCu, rx_buf, 8u), SPIFLASH_ERR_PARAM);
    COSIM_CHECK_EQ(spiflash_write_page(0x0000FEu, page_span_tx, 4u), SPIFLASH_ERR_PARAM);

    /*    (b) Raw hardware CSR cross-page WRITE_CMD (0x0005) -> STAT_ERR=1, Flash uncorrupted */
    spiflash_mmio_write32(SPIFLASH_REG_START_ADDR, 0x0000FEu);
    spiflash_mmio_write32(SPIFLASH_REG_END_ADDR,   0x000101u);
    spiflash_mmio_write32(SPIFLASH_REG_WRITE_CMD,  1u);
    while (spiflash_is_busy()) {
    }
    COSIM_CHECK(spiflash_has_err());

    /*    (c) Raw hardware CSR inverted READ_CMD (END < START) -> STAT_ERR=1 */
    spiflash_mmio_write32(SPIFLASH_REG_START_ADDR, 0x000020u);
    spiflash_mmio_write32(SPIFLASH_REG_END_ADDR,   0x000010u);
    spiflash_mmio_write32(SPIFLASH_REG_READ_CMD,   1u);
    while (spiflash_is_busy()) {
    }
    COSIM_CHECK(spiflash_has_err());

    /* Verify Flash at 0x0000FE..0x000101 remained 0xFF and next valid read clears ERR */
    memset(rx_buf, 0, 4u);
    COSIM_CHECK_EQ(spiflash_read(0x0000FEu, rx_buf, 4u), SPIFLASH_OK);
    COSIM_CHECK(!spiflash_has_err());
    for (i = 0u; i < 4u; i++) {
        COSIM_CHECK(rx_buf[i] == 0xFFu);
    }

    /* Verify zero SPI Mode 0 protocol errors and zero out-of-window MMIO accesses */
    COSIM_CHECK_EQ((int)cosim_get_spi_err_count(), 0);
    COSIM_CHECK_EQ((int)cosim_get_mmio_oob_count(), 0);

    printf("[COSIM] C checks completed: %d checks, %d failures\n", g_checks, g_fails);
    return g_fails;
}
