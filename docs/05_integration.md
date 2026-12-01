# 05 — Integration (Plugging into the Shared Course SoC)

[← Back to README](../README.md)

This chapter is a practical, step-by-step checklist for plugging the SPI-Flash Controller and its C driver into the shared FemtoRV32 SoC repository (`KUBIX2026` / `2026_1`) and validating it on the physical FPGA board.

*(For a beginner-friendly walkthrough of how the C driver, Verilog modules, and Flash pins talk to each other, see [00 — How This Peripheral Works](00_how_it_works.md).)*

---

## 1. Drop-in Files for the Shared SoC (`cores/spi_flash/`)

Following the course repository layout ([`2026_1/README.md`](https://github.com/cicamargoba/digital_UN/blob/main/2026_1/README.md)), our peripheral lives under `cores/spi_flash/` inside the shared SoC repo. Copy these exact verified files:

- **Into `cores/spi_flash/rtl/` (required hardware + standalone sim):**
  - [`rtl/perip_spiflash.v`](../rtl/perip_spiflash.v) — Top SoC bus wrapper (`cs3` → `cs`, `d_in`, `d_out`, `sclk`, `mosi`, `miso`, `cs_n`)
  - [`rtl/spi_flash_ctrl.v`](../rtl/spi_flash_ctrl.v) — 4-byte-aligned CSR interface (`0x0004`–`0x0044`), registered `d_out`, and unified 25-state FSM
  - [`rtl/spi_master.v`](../rtl/spi_master.v) — Standard SPI Mode 0 serial engine (`SCLK`, `MOSI`, `MISO`)
  - [`rtl/perip_spiflash_tb.v`](../rtl/perip_spiflash_tb.v), [`rtl/w25q128jv_model.v`](../rtl/w25q128jv_model.v), and [`rtl/Makefile`](../rtl/Makefile) — Standalone self-checking verification (`197` checks)

- **Into `cores/spi_flash/firmware/` (C driver for game & test code):**
  - [`firmware/driver/spiflash.h`](../firmware/driver/spiflash.h) — Base address (`0x420000`), CSR offsets (`0x0004`–`0x0044`), and public C API
  - [`firmware/driver/spiflash.c`](../firmware/driver/spiflash.c) — Freestanding C99 MMIO driver (`base[offset >> 2]` word indexing matching `hwmath.c`)

---

## 2. Wiring `perip_spiflash` into `SOC.v` (`cs3`, `0x420000–0x42FFFF`)

The shared SoC address decoder already reserves chip select **`cs3`** for **`0x420000–0x42FFFF`**. Instantiate [`perip_spiflash`](../rtl/perip_spiflash.v) alongside the other peripherals and connect `d_out_cs3` to the shared SoC read multiplexer:

```verilog
perip_spiflash #(
    // Use 16'd26999 when the course FemtoRV32 clock is 27 MHz (femtorv32.h),
    // or omit / use 16'd49999 when running at 50 MHz.
    .MS_DIV (16'd26999)
) u_spiflash (
    .clk   (clk),
    .rst   (reset),                  // Active-high SoC reset
    .d_in  (mem_wdata),              // 32-bit write data from CPU
    .cs    (cs3),                    // Address decoder select (0x420000-0x42FFFF)
    .addr  ({4'b0000, mem_addr[11:0]}), // Zero-extend lower offset bits if SoC bus < 16b
    .rd    (rd),
    .wr    (wr),
    .d_out (d_out_spiflash),         // Routed to SoC mem_rdata mux when cs3 == 1
    .sclk  (spi_flash_sclk),
    .mosi  (spi_flash_mosi),
    .miso  (spi_flash_miso),
    .cs_n  (spi_flash_cs_n)
);
```

### Bus Compatibility Notes
- **Address width (`addr[15:0]`):** Only bits `[6:0]` are needed to decode `0x0004`–`0x0044`. If `SOC.v` passes a narrower peripheral offset bus (e.g. `12` bits), zero-extend the upper bits as shown above rather than leaving upper bits unconnected (`X`).
- **1-cycle registered `d_out`:** `spi_flash_ctrl` registers `d_out` on `posedge clk` (matching `perip_test.v`) and clears `d_out <= 32'd0` whenever `cs` drops.
- **No modifications to FemtoRV32 or decoder (`RNF-05`):** Leave the CPU core, BRAM, and shared address decoder untouched; only wire `cs3` and the 4 external SPI wires.

---

## 3. External SPI Pins & Measured ECP5 Footprint

Route the 4 Mode 0 wires on the top FPGA module and constraint file (`.lpf` / `.pcf` depending on the board) to the external W25Q128JV Flash header or onboard pins:

- `spi_flash_cs_n` → Flash pin 1 (`CS#`) — resets safely to `1`
- `spi_flash_miso` → Flash pin 2 (`DO` / `IO1`, FPGA **input**)
- `spi_flash_sclk` → Flash pin 6 (`CLK`) — resets safely to `0` (`CPOL = 0`)
- `spi_flash_mosi` → Flash pin 5 (`DI` / `IO0`, FPGA **output**) — resets safely to `0`
- **External pull-ups:** Tie `WP#` (pin 3) and `HOLD# / RESET#` (pin 7) high (`3.3 V`) on the Flash board so Standard 4-wire SPI writes/erases are never hardware-inhibited or paused.

**Measured Lattice ECP5 Resource Usage (`make -C rtl synth_ecp5`, Yosys 0.66):**
- `646 LUT4` (`100 PFUMX`, `35 L6MUX21`, `85 CCU2C`), `311 TRELLIS_FF`, **`0` block RAMs (`DP16KD`)**.
- *(Fits comfortably in ECP5 FPGAs; remaining LUT count above `RNF-11`'s initial `<= 500` target can be trimmed later only if full-SoC routing becomes tight.)*

---

## 4. Calling the Driver from Game or Test C Code

Just like [`blink_test/main.c`](https://github.com/cicamargoba/digital_UN/blob/main/2026_1/template/firmware/blink_test/main.c) in the course template, include `spiflash.h` from your shared SoC C code and call the high-level API (a complete runnable example is in [`firmware/examples/flash_demo/main.c`](../firmware/examples/flash_demo/main.c)):

```c
#include <stdint.h>
#include "../../cores/spi_flash/firmware/spiflash.h"

int test_flash_storage(void)
{
    uint8_t tx[4] = { 'K', 'U', 'B', 'X' };
    uint8_t rx[4] = { 0 };

    spiflash_set_clk_div(1u);                  /* safe SCLK divisor (e.g. sys_clk / 4) */
    if (spiflash_erase_sector(0x000000u) != SPIFLASH_OK) return -1;
    if (spiflash_write_page(0x000000u, tx, 4u) != SPIFLASH_OK) return -2;
    if (spiflash_fast_read(0x000000u, rx, 4u) != SPIFLASH_OK)  return -3;

    return (rx[0] == 'K' && rx[3] == 'X') ? 0 : -4;
}
```

---

## 5. On-FPGA Bring-Up Checklist (⏳ Pending Physical Board Access)

Everything up through **post-synthesis gate-level simulation (`184/184`)** and **C-on-Verilog VPI co-simulation (`71/71`)** has already passed. When flashing the combined SoC bitstream onto the physical FPGA:

- [ ] **Pinout & `27 MHz` clock check:** Confirm `.MS_DIV` matches the board clock (`16'd26999` for `27 MHz` or `16'd49999` for `50 MHz`) and `WP#`/`HOLD#` are tied to `3.3 V`.
- [ ] **First readback smoke test:** Run `spiflash_set_clk_div(4u)` (conservative initial SCLK) → erase sector `0` → write a 4-byte pattern → `spiflash_fast_read` back and verify via UART `printf`.
- [ ] **Logic analyzer Mode 0 check (optional):** Probe `CS#`, `SCLK`, `MOSI`, `MISO` to confirm `CPOL = 0` (`SCLK` idles `0`), `WREN (0x06)` precedes `PAGE_PROGRAM (0x02)`/`ERASE`, and `CS#` returns to `1` after completion.
- [ ] **Cross-page negative test:** Confirm `spiflash_write()` splits writes cleanly across `0x0000FE..0x00010B` without hardware error (`STAT_ERR == 0`).

---

[← Previous: 04 — Verification](04_verification.md) · [↑ Project README](../README.md)
