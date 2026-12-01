# 00 — How This Peripheral Works (Plain-English Guide)

[← Back to project README](../README.md) · [Next: 01 — Specification →](01_specification/README.md)

If the tables, ASM charts, and Verilog files feel overwhelming, start right here. This short guide explains the **whole system in plain language**, traces one real command from C code all the way to the Flash chip pins, and shows how everything connects to your professor's FemtoRV32 template.

---

## 1. The Big Picture (5 Steps from C Code to the Flash Chip)

Think of our Verilog peripheral as a **hardware translator** sitting between two completely different worlds:

```text
  Your C code (firmware/driver/spiflash.c)
       │  Writes/reads 32-bit numbers at 0x420000 + offset
       ▼
  FemtoRV32 CPU + SoC Bus (clk, rst, cs, addr, wr, rd, d_in, d_out)
       │  Asserts cs = 1 whenever the address is 0x42xxxx
       ▼
  Wrapper (rtl/perip_spiflash.v)
       │  Connects the CPU bus to the controller and SPI engine
       ▼
  Brain + Serial Engine (rtl/spi_flash_ctrl.v + rtl/spi_master.v)
       │  Turns high-level commands into bit-by-bit Mode 0 pulses
       ▼
  External W25Q128JV Flash Chip (CS#, SCLK, MOSI, MISO wires)
```

1. **Why can't the CPU talk directly to the Flash?** The Flash chip only understands serial bits clocked one at a time on `MOSI`/`MISO`, plus strict rules (you must send `WREN 0x06` before writing, and wait for `WIP = 0` afterward).
2. **What our hardware does for you:** Software just writes a start address, an end address, and writes `1` to a command register. Our FSM in [`rtl/spi_flash_ctrl.v`](../rtl/spi_flash_ctrl.v) drives `CS#`, generates `SCLK`, shifts out the opcodes and 24-bit addresses through [`rtl/spi_master.v`](../rtl/spi_master.v), packs incoming bytes into 32-bit words, and handles timeouts automatically.

---

## 2. One Concrete Example End-to-End: Reading 4 Bytes at `0x001000`

Suppose your C program runs:

```c
uint8_t buf[4];
spiflash_read(0x001000, buf, 4);
```

Here is everything that actually happens cycle by cycle:

1. **C driver sets up the range ([`firmware/driver/spiflash.c`](../firmware/driver/spiflash.c#L41-L43)):**
   - Writes `0x001000` to `START_ADDR` (offset `0x0018`, CPU address `0x420018`).
   - Writes `0x001003` to `END_ADDR` (offset `0x0014`, CPU address `0x420014`).
   - Writes `1` to `READ_CMD` (offset `0x0010`, CPU address `0x420010`).

2. **Hardware wakes up and checks the range (`S_IDLE` → `S_VALIDATE`):**
   - `wr_cmd` goes high for 1 clock cycle ([`rtl/spi_flash_ctrl.v`](../rtl/spi_flash_ctrl.v#L171)).
   - The FSM moves from `S_IDLE` to `S_VALIDATE` ([`rtl/spi_flash_ctrl.v`](../rtl/spi_flash_ctrl.v#L492-L516)), sets `busy = 1`, and checks `END_ADDR >= START_ADDR`. Because `0x001003 >= 0x001000`, it loads `{8'h03, 24'h001000}` into the 32-bit transmit shift register (`TX_SR`) inside `spi_master`.

3. **Hardware drops `CS#` and sends opcode + address (`S_CS_ASSERT` → `S_TX_CMD_ADDR`):**
   - `CS#` goes `0` to wake the Flash chip.
   - `spi_master` toggles `SCLK` 32 times ([`rtl/spi_flash_ctrl.v`](../rtl/spi_flash_ctrl.v#L523-L537)), pushing `0x03` followed by `0x001000` out on `MOSI` bit by bit (`MSB` first).

4. **Flash answers on `MISO` (`S_RX_STREAM` → `S_CS_DESELECT` → `S_LAST_RDY`):**
   - For the next 32 `SCLK` rising edges, `spi_master` captures bits from `MISO` into `RX_SR` ([`rtl/spi_master.v`](../rtl/spi_master.v#L89-L103)).
   - Because 4 bytes = 32 bits = the entire transfer (`rx_done`), the FSM records `valid_b = 4`, brings `CS#` back up to `1` (`S_CS_DESELECT`), and raises `last_rdy = 1` (`S_LAST_RDY`, [`rtl/spi_flash_ctrl.v`](../rtl/spi_flash_ctrl.v#L582-L588)).

5. **C driver reads the result and returns to Idle:**
   - Meanwhile, the C `while (spiflash_is_busy())` loop polls `STAT_BUSY` (`0x420030`) and `STAT_LAST` (`0x420024`).
   - When `STAT_LAST` reads `1`, C reads `VALID_BYTES` (`0x420028`, gets `4`) and reads `RX_LAST` (`0x42002C`, gets all 4 bytes packed big-endian).
   - That read edge on `0x42002C` clears `last_rdy`, sends the FSM back to `S_IDLE` (`busy = 0`), and `spiflash_read` unpacks the 4 bytes into `buf[0..3]`.

*(What if you read 13 bytes instead of 4? Every full 32-bit chunk pauses in `S_WORD_RDY` with `SCLK = 0` and `CS# = 0` until C reads `RX_DATA` at `0x420020`, so no data is ever lost even if the CPU is slow!)*

---

## 3. Where the 4 Flash Operations Live in the Code

Every SPI Flash command runs inside the same 25-state FSM in [`rtl/spi_flash_ctrl.v`](../rtl/spi_flash_ctrl.v) and uses the same serial shifter in [`rtl/spi_master.v`](../rtl/spi_master.v):

- **`READ (0x03)`:** Triggered by writing to `READ_CMD` (`0x0010`). Runs through states `S_VALIDATE` → `S_CS_ASSERT` → `S_TX_CMD_ADDR` → `S_RX_STREAM` → `S_WORD_RDY` → `S_CS_DESELECT` → `S_LAST_RDY` ([`rtl/spi_flash_ctrl.v`](../rtl/spi_flash_ctrl.v#L507-L588)). C calls `spiflash_read()`.
- **`FAST_READ (0x0B)`:** Triggered by writing to `FAST_READ_CMD` (`0x000C`), which sets `fast_mode = 1` ([`rtl/spi_flash_ctrl.v`](../rtl/spi_flash_ctrl.v#L233-L236)). It follows the exact same path as `READ`, except after `S_TX_CMD_ADDR` it inserts 8 dummy clocks in `S_DUMMY` with `MOSI = 0` ([`rtl/spi_flash_ctrl.v`](../rtl/spi_flash_ctrl.v#L539-L549)). C calls `spiflash_fast_read()`.
- **`WRITE / PAGE_PROGRAM (0x02)`:** Triggered by writing to `WRITE_CMD` (`0x0008`). First `S_WR_VAL` checks that `START_ADDR` and `END_ADDR` stay inside the same 256-byte Flash page ([`rtl/spi_flash_ctrl.v`](../rtl/spi_flash_ctrl.v#L593-L602)). Next it sends `WREN (0x06)` automatically (`S_WREN_*`), then sends `0x02 + START_ADDR` (`S_PP_CMD_TX`), then pauses in `S_WR_REQ` asking C for each 32-bit word via `TX_DATA` (`0x0034`), and finally polls `RDSR1 (0x05)` (`S_POLL_*`) until the Flash finishes programming (`wip == 0`) or hits the 10 ms timeout. C calls `spiflash_write_page()` or multi-page `spiflash_write()`.
- **`ERASE (0x20 / 0xD8 / 0xC7)`:** Triggered by writing to `SECTOR_ERASE_CMD` (`0x003C`, 4 KB), `BLOCK_ERASE_CMD` (`0x0040`, 64 KB), or `CHIP_ERASE_CMD` (`0x0044`, full chip). It shares the same automatic `WREN (0x06)` sequence (`S_WREN_*`), shifts either 32 bits (`opcode + address`) or 8 bits (`0xC7`) in `S_ER_TX` ([`rtl/spi_flash_ctrl.v`](../rtl/spi_flash_ctrl.v#L694-L721)), and polls `RDSR1 (0x05)` until done (`wip == 0`) or timeout. C calls `spiflash_erase_sector()`, `spiflash_erase_block()`, or `spiflash_erase_chip()`.

---

## 4. How This Matches Your Professor's Template

Your professor's `template/peripheral` examples (`perip_test.v`, `hwmath.c`, `femtorv32.h`) teach one core rule: **a peripheral exposes 4-byte-aligned 32-bit registers (`0x04, 0x08, 0x0C, ...`) with synchronous registered `d_out`, accessed in C through `volatile uint32_t *`.**

Here is how `spi_flash_ctrl` matches that template 1-to-1:

1. **4-byte aligned register offsets (`0x0004`–`0x0044`):** Instead of byte addresses like `0x05`, every register sits on a multiple of 4 (`0x04, 0x08, 0x0C, 0x10, 0x14, 0x18, 0x1C, 0x20, 0x24, 0x28, 0x2C, 0x30, 0x34, 0x38, 0x3C, 0x40, 0x44`), so RISC-V `lw`/`sw` instructions and C array indexing `base[OFFSET >> 2]` ([`firmware/driver/spiflash.c`](../firmware/driver/spiflash.c#L4-L15)) never collide or misalign.
2. **Synchronous registered `d_out`:** Just like `always @(posedge clk)` in `perip_test.v`, `MUX_DOUT` in [`rtl/spi_flash_ctrl.v`](../rtl/spi_flash_ctrl.v#L417-L433) latches `d_out` on `posedge clk` when read, holds it while `cs` stays high, and clears to `0` when `cs` drops.
3. **27 MHz vs 50 MHz SoC clock (`femtorv32.h`):** `femtorv32.h` sets `FEMTORV32_FREQ = 27000000` (`27 MHz`). When instantiating [`rtl/perip_spiflash.v`](../rtl/perip_spiflash.v#L13-L36) inside the course `SOC.v`, override `MS_DIV` so the internal 1 ms timeout timer counts `27,000` cycles instead of `50,000`:

```verilog
perip_spiflash #(
    .MS_DIV (16'd26999)   // 1 ms tick at 27 MHz FemtoRV32 clock
) u_perip_spiflash (
    .clk   (clk),
    .rst   (reset),       // connect to SoC active-high reset
    .d_in  (d_in),
    .cs    (cs3),         // SoC decoder select for 0x420000-0x42FFFF
    .addr  (addr),
    .rd    (rd),
    .wr    (wr),
    .d_out (d_out_cs3),
    .sclk  (spi_flash_sclk),
    .mosi  (spi_flash_mosi),
    .miso  (spi_flash_miso),
    .cs_n  (spi_flash_cs_n)
);
```

---

## 5. Three Commands to Verify Everything Yourself

You do not need an FPGA board yet to prove the hardware and C firmware work together:

```bash
# 1. Simulate the Verilog controller + behavioral W25Q128JV Flash model (197 checks)
make -C rtl sim_cli

# 2. Synthesize for Lattice ECP5 with Yosys and re-simulate gate-level netlist (184 checks)
make -C rtl sim_post_syn

# 3. Compile the real C driver + run it lockstep against the Verilog RTL via VPI (71 checks)
make -C firmware cosim
```

If all three print `PASS` (`spi_err_count=0`), both the Verilog hardware and C driver are verified end to end.
