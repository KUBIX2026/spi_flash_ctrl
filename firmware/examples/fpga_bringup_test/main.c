#include <stdbool.h>
#include <stddef.h>
#include <stdint.h>

#ifdef SPIFLASH_HOST_CHECK
/* Host syntax-check stub; on the real FemtoRV32 SoC use <femtorv32.h> */
extern int printf(const char *fmt, ...);
extern int getchar(void);
#else
#include <femtorv32.h>
#endif

#include "../../driver/spiflash.h"

#define BRINGUP_SECTOR_ADDR  0x000000u
#define BRINGUP_MSG_LEN      16u
#define BRINGUP_SPAN_ADDR    0x0000F8u
#define BRINGUP_SPAN_LEN     20u

static const uint8_t EXPECTED_MSG[BRINGUP_MSG_LEN] = {
    'K', 'U', 'B', 'I', 'X', '-', 'F', 'L',
    'A', 'S', 'H', '-', 'O', 'K', '!', '\0'
};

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

static void print_hex_byte(uint8_t b)
{
    static const char HEX_DIGITS[17] = "0123456789ABCDEF";
    printf("%c%c", HEX_DIGITS[(b >> 4) & 0xFu], HEX_DIGITS[b & 0xFu]);
}

static void print_ascii_and_hex(const char *tag, const uint8_t *buf, size_t len)
{
    size_t i;
    printf("%s ASCII=\"", tag);
    for (i = 0u; i + 1u < len; i++) {
        uint8_t ch = buf[i];
        printf("%c", (ch >= 32u && ch <= 126u) ? (char)ch : '.');
    }
    printf("\" HEX=");
    for (i = 0u; i < len; i++) {
        print_hex_byte(buf[i]);
        if (i + 1u < len) {
            printf(" ");
        }
    }
    printf("\n\r");
}

static void print_menu(void)
{
    printf("\n\r==================================================\n\r");
    printf(" KUBIX perip_spiflash FPGA UART Bring-Up Menu\n\r");
    printf("==================================================\n\r");
    printf(" [1] Test 1: Erase + Write + Readback (\"KUBIX-FLASH-OK!\")\n\r");
    printf(" [2] Test 2: Power-Cycle Read-Only check (no write)\n\r");
    printf(" [3] Test 3: Scope/Logic-Analyzer burst (10x READ 0x03)\n\r");
    printf(" [4] Bonus : Cross-page write & error guard test\n\r");
    printf("Press 1..4 on your serial terminal:\n\r");
}

static void run_test1_write_read(void)
{
    uint8_t rx_slow[BRINGUP_MSG_LEN];
    uint8_t rx_fast[BRINGUP_MSG_LEN];
    size_t i;
    int rc;

    for (i = 0u; i < BRINGUP_MSG_LEN; i++) {
        rx_slow[i] = 0u;
        rx_fast[i] = 0u;
    }

    printf("\n\r[Test 1] Setting conservative SCLK divider (div=4)...\n\r");
    (void)spiflash_set_clk_div(4u);

    printf("[Test 1] Erasing 4 KB sector 0x000000...\n\r");
    rc = spiflash_erase_sector(BRINGUP_SECTOR_ADDR);
    if (rc != SPIFLASH_OK) {
        printf("RESULT: FAIL (erase rc=%d, hw_err=%d)\n\r", rc, spiflash_has_err() ? 1 : 0);
        return;
    }

    printf("[Test 1] Writing \"KUBIX-FLASH-OK!\"...\n\r");
    rc = spiflash_write(BRINGUP_SECTOR_ADDR, EXPECTED_MSG, BRINGUP_MSG_LEN);
    if (rc != SPIFLASH_OK) {
        printf("RESULT: FAIL (write rc=%d, hw_err=%d)\n\r", rc, spiflash_has_err() ? 1 : 0);
        return;
    }

    rc = spiflash_read(BRINGUP_SECTOR_ADDR, rx_slow, BRINGUP_MSG_LEN);
    if (rc != SPIFLASH_OK) {
        printf("RESULT: FAIL (READ rc=%d)\n\r", rc);
        return;
    }

    rc = spiflash_fast_read(BRINGUP_SECTOR_ADDR, rx_fast, BRINGUP_MSG_LEN);
    if (rc != SPIFLASH_OK) {
        printf("RESULT: FAIL (FAST_READ rc=%d)\n\r", rc);
        return;
    }

    print_ascii_and_hex("  READ      (0x03):", rx_slow, BRINGUP_MSG_LEN);
    print_ascii_and_hex("  FAST_READ (0x0B):", rx_fast, BRINGUP_MSG_LEN);

    if (bytes_equal(rx_slow, EXPECTED_MSG, BRINGUP_MSG_LEN) &&
        bytes_equal(rx_fast, EXPECTED_MSG, BRINGUP_MSG_LEN)) {
        printf("RESULT: PASS (Erase + Write + Readback matched!)\n\r");
    } else {
        printf("RESULT: FAIL (Data mismatch)\n\r");
    }
}

static void run_test2_power_cycle_readonly(void)
{
    uint8_t rx[BRINGUP_MSG_LEN];
    size_t i;
    int rc;

    for (i = 0u; i < BRINGUP_MSG_LEN; i++) {
        rx[i] = 0u;
    }

    printf("\n\r[Test 2] Reading 0x000000 WITHOUT writing (power-cycle proof)...\n\r");
    (void)spiflash_set_clk_div(4u);

    rc = spiflash_fast_read(BRINGUP_SECTOR_ADDR, rx, BRINGUP_MSG_LEN);
    if (rc != SPIFLASH_OK) {
        printf("RESULT: FAIL (FAST_READ rc=%d, hw_err=%d)\n\r", rc, spiflash_has_err() ? 1 : 0);
        return;
    }

    print_ascii_and_hex("  FAST_READ (0x0B):", rx, BRINGUP_MSG_LEN);

    if (bytes_equal(rx, EXPECTED_MSG, BRINGUP_MSG_LEN)) {
        printf("RESULT: PASS (\"KUBIX-FLASH-OK!\" persisted!)\n\r");
    } else {
        printf("RESULT: FAIL (Expected \"KUBIX-FLASH-OK!\" not found)\n\r");
    }
}

static void run_test3_scope_burst(void)
{
    uint8_t rx[BRINGUP_MSG_LEN];
    int n;
    volatile uint32_t spin;

    printf("\n\r[Test 3] Sending 10x READ (0x03) bursts for scope/logic-analyzer...\n\r");
    (void)spiflash_set_clk_div(4u);

    for (n = 1; n <= 10; n++) {
        int rc = spiflash_read(BRINGUP_SECTOR_ADDR, rx, BRINGUP_MSG_LEN);
        printf("  Burst #%d: rc=%d first 4 bytes = ", n, rc);
        print_hex_byte(rx[0]); printf(" ");
        print_hex_byte(rx[1]); printf(" ");
        print_hex_byte(rx[2]); printf(" ");
        print_hex_byte(rx[3]); printf("\n\r");
        for (spin = 0u; spin < 400000u; spin++) {
        }
    }
    printf("RESULT: DONE\n\r");
}

static void run_test4_crosspage_and_guard(void)
{
    static const uint8_t span_tx[BRINGUP_SPAN_LEN] = {
        'P', 'A', 'G', 'E', '-', 'S', 'P', 'A',
        'N', '-', 'O', 'K', '!', '!', '\0', 0x55u,
        0xCAu, 0xFEu, 0xBAu, 0xBEu
    };
    uint8_t span_rx[BRINGUP_SPAN_LEN];
    size_t i;
    int rc;

    for (i = 0u; i < BRINGUP_SPAN_LEN; i++) {
        span_rx[i] = 0u;
    }

    printf("\n\r[Test 4] Checking page guard + cross-page write (0xF8..0x10B)...\n\r");
    (void)spiflash_set_clk_div(4u);

    if (spiflash_write_page(BRINGUP_SPAN_ADDR, span_tx, BRINGUP_SPAN_LEN) != SPIFLASH_ERR_PARAM) {
        printf("RESULT: FAIL (spiflash_write_page did not reject cross-page)\n\r");
        return;
    }

    rc = spiflash_erase_sector(BRINGUP_SECTOR_ADDR);
    if (rc != SPIFLASH_OK) {
        printf("RESULT: FAIL (erase rc=%d)\n\r", rc);
        return;
    }

    rc = spiflash_write(BRINGUP_SPAN_ADDR, span_tx, BRINGUP_SPAN_LEN);
    if (rc != SPIFLASH_OK) {
        printf("RESULT: FAIL (cross-page spiflash_write rc=%d)\n\r", rc);
        return;
    }

    rc = spiflash_fast_read(BRINGUP_SPAN_ADDR, span_rx, BRINGUP_SPAN_LEN);
    if (rc != SPIFLASH_OK) {
        printf("RESULT: FAIL (FAST_READ rc=%d)\n\r", rc);
        return;
    }

    if (bytes_equal(span_tx, span_rx, BRINGUP_SPAN_LEN)) {
        printf("RESULT: PASS (Cross-page split + guard verified!)\n\r");
    } else {
        printf("RESULT: FAIL (Cross-page readback mismatch)\n\r");
    }
}

int main(void)
{
    print_menu();

    while (1) {
        int c = getchar();
        if (c == '\r' || c == '\n' || c == ' ') {
            continue;
        }
        if (c == '1') {
            run_test1_write_read();
        } else if (c == '2') {
            run_test2_power_cycle_readonly();
        } else if (c == '3') {
            run_test3_scope_burst();
        } else if (c == '4') {
            run_test4_crosspage_and_guard();
        } else {
            printf("Unknown choice: %c\n\r", (char)c);
        }
        print_menu();
    }

    return 0;
}
