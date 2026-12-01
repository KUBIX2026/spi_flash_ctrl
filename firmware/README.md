# SPI-Flash Controller Firmware (`firmware/`)

[← Back to project README](../README.md)

This directory contains the freestanding FemtoRV32 (`RV32I`) C driver for the `perip_spiflash` peripheral (`0x420000–0x42FFFF`), host unit tests, a real **C-on-Verilog HW/SW lockstep co-simulation** environment, and KUBIX SoC integration examples.

---

## 1. Directory Structure

| Path | Role |
|---|---|
| `driver/spiflash.h`, `driver/spiflash.c` | Freestanding C99 MMIO driver mapped 1:1 to 4-byte-aligned CSR offsets `0x0004`–`0x0044` |
| `tests/test_spiflash_unit.c` | Host unit test suite with a stateful mock CSR/Flash backend |
| `tests/cosim_vpi.c` | Icarus Verilog VPI + `pthread` bridge forwarding C MMIO calls into Verilog |
| `tests/cosim_tb.v` | Lockstep Verilog-2001 testbench instantiating `perip_spiflash` + `w25q128jv_model` |
| `tests/test_spiflash_cosim.c` | C firmware test suite executing directly against live RTL via VPI |
| `examples/flash_demo/main.c` | Minimal KUBIX FemtoRV32 SoC example demonstrating erase, multi-page write, and fast read |
| `examples/fpga_bringup_test/main.c` | Standalone FemtoRV32 UART CLI menu (`115200` baud) to run hardware Tests 1–3 + cross-page check on any FPGA |
| `examples/blink/main.c` | Reference course peripheral example (`blink`) |
| `Makefile` | Build and run targets (`test`, `cosim`, `demo-check`, `clean`) |

---

## 2. Driver Public API (`driver/spiflash.h`)

The driver uses only `<stdint.h>`, `<stddef.h>`, and `<stdbool.h>` (no `stdio.h` or `stdlib.h` inside `driver/`).

### Return Codes

| Symbol | Value | Meaning |
|---|---|---|
| `SPIFLASH_OK` | `0` | Operation completed without error |
| `SPIFLASH_ERR_PARAM` | `-1` | Invalid pointer, zero length, out-of-range 24-bit address (`>= 0x1000000`), or cross-page `spiflash_write_page` |
| `SPIFLASH_ERR_HW` | `-2` | Controller reported `STAT_ERR` (`0x420038`) after completion (`!BUSY`) |

### Functions

- `int spiflash_set_clk_div(uint8_t div)` — Waits for `!BUSY` and configures `CLK_DIV_CFG` (`0x420004`, $f_{\text{SCLK}} = f_{\text{sys}} / (2(\text{div}+1))$).
- `bool spiflash_is_busy(void)` — Reads `STAT_BUSY` (`0x420030`).
- `bool spiflash_has_err(void)` — Reads sticky `STAT_ERR` (`0x420038`).
- `int spiflash_read(uint32_t start_addr, void *dst, size_t len)` — Executes `READ` (`0x03`), unpacking big-endian `RX_DATA` (`0x420020`) and right-aligned `RX_LAST` (`0x42002C` with `VALID_BYTES` at `0x420028`).
- `int spiflash_fast_read(uint32_t start_addr, void *dst, size_t len)` — Executes `FAST_READ` (`0x0B` + 8 dummy clocks) with identical RX unpacking.
- `int spiflash_write_page(uint32_t start_addr, const void *src, size_t len)` — Programs `1..256` bytes within a single 256-byte page (`WREN 0x06` → `PAGE_PROGRAM 0x02` → `RDSR1 0x05`), packing big-endian `TX_DATA` (`0x420034`) words with partial trailing bytes in the upper MSBs `[31 : 32-8k]`.
- `int spiflash_write(uint32_t start_addr, const void *src, size_t len)` — Automatically splits arbitrarily aligned writes across 256-byte page boundaries via `spiflash_write_page`.
- `int spiflash_erase_sector(uint32_t addr)` — Triggers 4 KB Sector Erase (`0x20`, `0x42003C`) and waits for hardware `RDSR1` completion.
- `int spiflash_erase_block(uint32_t addr)` — Triggers 64 KB Block Erase (`0xD8`, `0x420040`) and waits for hardware `RDSR1` completion.
- `int spiflash_erase_chip(void)` — Triggers full-chip Erase (`0xC7`, `0x420044`) and waits for hardware `RDSR1` completion.

### MMIO Backend Selection

- **FemtoRV32 SoC (default):** 32-bit word indexing (`volatile uint32_t *base = (volatile uint32_t *)SPIFLASH_BASE; base[offset >> 2]`), matching the course `hwmath.c` template.
- **Host / VPI Co-Simulation (`-DSPIFLASH_MMIO_CUSTOM`):** Delegates bus cycles to `spiflash_mmio_write32()` and `spiflash_mmio_read32()`, allowing the exact unmodified driver C source to run against either the host mock or real Verilog RTL.

---

## 3. Running Tests & C-on-Verilog Co-Simulation

### Host Unit Tests (`make test`)

Compiles `driver/spiflash.c` and `tests/test_spiflash_unit.c` with `gcc -Wall -Wextra -Werror -std=c99` and validates CSR offsets, `1/2/3/4/9 B` read unpacking, `1/3/8 B` big-endian TX packing, multi-page splitting, all erase commands, and error handling:

```bash
make -C firmware test
```

### Real HW/SW Lockstep Co-Simulation (`make cosim`)

Compiles `tests/cosim_vpi.c`, `tests/test_spiflash_cosim.c`, and `driver/spiflash.c` into a shared VPI module (`cosim_vpi.vpi`) using `iverilog-vpi`, compiles the RTL (`perip_spiflash`, `spi_flash_ctrl`, `spi_master`, `w25q128jv_model`) with `iverilog -g2001 -Wall`, and executes `vvp -M. -mcosim_vpi cosim_tb.vvp`. Every `spiflash_mmio_write32` / `spiflash_mmio_read32` call from C locks step with Verilog `clk` cycles and drives real SPI signals (`SCLK`, `MOSI`, `MISO`, `CS#`) against `w25q128jv_model`:

```bash
make -C firmware cosim
```

To capture waveforms during co-simulation:

```bash
cd firmware/tests && vvp -M. -mcosim_vpi cosim_tb.vvp +DUMP_VCD
```

### Freestanding Check & Cleanup

```bash
make -C firmware demo-check
make -C firmware clean
```
