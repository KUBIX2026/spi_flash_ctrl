#include <stdbool.h>
#include <stddef.h>
#include <stdint.h>

#include "../../driver/spiflash.h"

#define DEMO_SECTOR_ADDR  0x000000u
#define DEMO_WRITE_ADDR   0x0000F8u

static bool bytes_equal(const uint8_t *a, const uint8_t *b, size_t len)
{
    size_t i;
    for (i = 0u; i < len; i++) {
        if (a[i] != b[i]) {
            return false;
        }
    }
    return true;
}

static int run_flash_demo(void)
{
    static const uint8_t payload[20] = {
        'K', 'U', 'B', 'I', 'X', '-', 'F', 'L',
        'A', 'S', 'H', '-', 'O', 'K', '!', '\0',
        0xCAu, 0xFEu, 0xBAu, 0xBEu
    };
    uint8_t readback[20];
    int rc;

    /* 25 MHz SPI clock at 50 MHz SoC system clock (CLK_DIV = 0) */
    rc = spiflash_set_clk_div(0u);
    if (rc != SPIFLASH_OK) {
        return rc;
    }

    /* Erase 4 KB sector before programming */
    rc = spiflash_erase_sector(DEMO_SECTOR_ADDR);
    if (rc != SPIFLASH_OK) {
        return rc;
    }

    /* Write across 256-byte page boundary (0x0000F8..0x00010B) */
    rc = spiflash_write(DEMO_WRITE_ADDR, payload, sizeof(payload));
    if (rc != SPIFLASH_OK) {
        return rc;
    }

    /* Read back via FAST_READ (0x0B) and verify byte-for-byte */
    rc = spiflash_fast_read(DEMO_WRITE_ADDR, readback, sizeof(readback));
    if (rc != SPIFLASH_OK) {
        return rc;
    }

    if (!bytes_equal(payload, readback, sizeof(payload))) {
        return SPIFLASH_ERR_HW;
    }

    return SPIFLASH_OK;
}

int main(void)
{
    volatile int demo_status = run_flash_demo();
    (void)demo_status;

    while (1) {
    }

    return 0;
}
