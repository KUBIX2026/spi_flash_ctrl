# Operation Flow

[← Back to Specification index](README.md) · [← Back to project README](../../README.md)

This document defines the hardware/software execution flows between the RV32I processor and the SPI-Flash Controller. Each diagram specifies the exact states, SPI Mode 0 boundaries, MMIO handshake rules, and datapath widths required before deriving the structural datapath and ASM/FSM.

---

## 1. READ Operation (`0x03`)

The `READ` flow transfers an arbitrary inclusive byte range (`start_addr` through `end_addr`) from the Flash to the RV32I processor in **32-bit words**, pausing `SCLK` cleanly at `0` while keeping `CS# = 0` between words (no internal multi-byte FIFO required).

![READ (0x03) hardware/software flowchart](../../diagrams/design/flow_read.svg)

*Figure 1 — Stage-by-stage `READ` (`0x03`) flowchart between the RV32I CPU (software) and the SPI-Flash Controller (hardware).*

Register offsets (`0x0007`–`0x0015`, `0x0017`) and full CPU bus addresses (`0x420007`–`0x420015`, `0x420017`) are defined in the [Master Peripheral Register Offset Table](soc_bus_interface.md#4-memory-mapped-registers--status-flags).

### 1.1 CPU–Controller Handshake & Access Contract

To prevent read-timing races and deadlocks on the course combinational read bus (`perip_blink.v` convention):

- **Pre-staged combinational `d_out`:** Whenever `WORD_RDY = 1`, `0x0011` (`RX_DATA`) already drives the stable 32-bit `rx_shift_reg` onto `d_out` before the CPU reads it. Likewise, while `LAST = 1`, both `0x0013` (`VALID_BYTES`) and `0x0014` (`RX_LAST`) are combinatorially valid and stable.
- **Single-event consume & release:** The CPU read event (`CSC = 1 && rd = 1` on `0x0011` or `0x0014`) both returns the pre-staged `d_out` in that bus cycle and triggers the synchronous state update on the clock edge:
  - Reading `0x0011` while `WORD_RDY = 1` clears `rx_shift_reg = 0`, `word_bit_cnt = 0`, and `WORD_RDY = 0`, then resumes `SCLK`.
  - Reading `0x0013` (`VALID_BYTES`) while `LAST = 1` is **non-destructive** and may be read zero, one, or multiple times.
  - Reading `0x0014` (`RX_LAST`) while `LAST = 1` is the **sole closing event**: it returns the final `rx_shift_reg`, resets internal counters/registers, clears `LAST = 0` and `BUSY = 0`, and returns the controller to `IDLE`.

| Bus Access Condition | Controller Behavior |
|---|---|
| Write to `0x0006` (`FAST_READ_CMD`) or `0x0007` (`READ_CMD`) with `end_addr < start_addr` | Rejected before asserting `CS#`: sets `STAT_ERR` (`ERR = 1`), keeps `BUSY = 0`, `CS# = 1`, `SCLK = 0`. |
| Write to `0x0006`–`0x0009` while `BUSY = 1` | Ignored (active transaction is never corrupted). |
| Valid write to `0x0006` or `0x0007` while `BUSY = 0` | Clears `ERR = 0`, latches `FAST_MODE` (`1` / `0`) and `BUSY = 1`, starts SPI transaction. |
| Read of `0x0011` when `WORD_RDY = 0` or `0x0014` when `LAST = 0` | Returns `0x00000000` with **no** side effects (does not clear or reset active state). |
| Read of `0x0010`, `0x0012`, `0x0013`, `0x0015`, `0x0017` | Non-destructive; valid at any time. |

### 1.2 Final-Word Byte Packing Contract

Because `rx_shift_reg` shifts left MSB-first from `0x00000000` (`{rx_shift_reg[30:0], MISO}`) and is cleared after every intermediate word read, all returned words follow **big-endian byte order**, with partial final words **right-aligned** in `[8k-1:0]` (`k = valid_bytes = word_bit_cnt >> 3`):

| `valid_bytes` (`0x0013`) | `d_out[31:24]` | `d_out[23:16]` | `d_out[15:8]` | `d_out[7:0]` |
|---|---|---|---|---|
| `1` (1 byte) | `0x00` | `0x00` | `0x00` | `B0` |
| `2` (2 bytes) | `0x00` | `0x00` | `B0` | `B1` |
| `3` (3 bytes) | `0x00` | `B0` | `B1` | `B2` |
| `4` (4 bytes) | `B0` | `B1` | `B2` | `B3` |

### 1.3 Datapath Bit Widths & SPI Mode 0 Boundary Rules

| Signal / Register | Min Width | Range / Role |
|---|---|---|
| `start_addr_reg`, `end_addr_reg` | 24 bits | Inclusive Flash byte addresses (`0x000000`–`0xFFFFFF`) |
| `total_bytes` | 25 bits | `end_addr_reg - start_addr_reg + 1` (covers full $2^{24}$ bytes) |
| `total_bits`, `rx_total_bit_cnt` | 28 bits | `total_bytes << 3` (covers up to $2^{27}$ bits without overflow) |
| `tx_shift_reg`, `rx_shift_reg` | 32 bits | `{0x03, start_addr_reg[23:0]}` TX header / 4-byte RX word |
| `tx_bit_cnt` | 5 bits | `0..31` (checked at `31` after the 32nd bit completes) |
| `word_bit_cnt` | 6 bits | `0..32` (post-capture count in current 32-bit word) |
| `valid_bytes` | 3 bits | `word_bit_cnt >> 3` (`1..4` bytes) |

- **Unified 32-bit TX loop & `0..31` boundary:** Concatenating `{0x03, start_addr_reg[23:0]}` transmits opcode + 24-bit address MSB-first across 32 `SCLK` cycles. Evaluating `tx_bit_cnt == 31` after the 32nd bit completes prevents Verilog non-blocking off-by-one errors.
- **Post-capture RX evaluation:** `rx_shift_reg`, `word_bit_cnt`, and `rx_total_bit_cnt` are updated on each `SCLK` rising edge (Mode 0, `CPOL = 0`, `CPHA = 0`); end-of-transfer and `word_bit_cnt == 32` comparisons include the newly sampled bit.
- **Safe `SCLK` pause & `CS#` deselect sequence:** In Branch A, the FSM waits for the trailing falling edge (`SCLK = 0`) before pausing `SCLK` while keeping `CS# = 0` (so no half-pulse glitches occur). In Branch B, it waits for the trailing falling edge (`SCLK = 0`), stops `SCLK`, deasserts `CS# = 1` (maintaining $t_{SHSL2} \ge 50\text{ ns}$ before the next command), and then asserts `LAST = 1`.

---

## 2. FAST_READ Operation (`0x0B`)

The `FAST_READ` flow extends [`READ (0x03)`](#1-read-operation-0x03) by adding an explicit **8-cycle dummy wait phase** between the 24-bit Flash address and the first received data bit, permitting higher `SCLK` frequencies up to the W25Q128JV `133 MHz` limit (`RNF-02`; `25 MHz` at `CLK_DIV = 0`, `50 MHz` `clk`).

![FAST_READ (0x0B) hardware/software flowchart](../../diagrams/design/flow_fast_read.svg)

*Figure 2 — Stage-by-stage `FAST_READ` (`0x0B`) flowchart showing explicit TX, 8-cycle Dummy, and RX phases.*

`FAST_READ` reuses the exact **CPU–Controller Handshake & Access Contract (`§1.1`)**, **Final-Word Byte Packing Contract (`§1.2`)**, and **Datapath Bit Widths & Mode 0 Boundaries (`§1.3`)**, with four specific extensions:

- **Trigger offset & opcode (`0x0006`):** Writing `0x0006` (`FAST_READ_CMD`) while `BUSY = 0` selects opcode `0x0B` (`{0x0B, start_addr_reg[23:0]}`) and sets `FAST_MODE = 1`.
- **40-clock serial header (TX + Dummy):** After shifting 32 bits (`0x0B` + `start_addr_reg`) MSB-first, the controller executes **8 deterministic dummy clocks** (`dum_cnt = 0..7`) before starting reception.
- **Deterministic dummy line state:** During the 8 dummy clocks, hardware holds `CS# = 0`, toggles `SCLK`, forces **`MOSI = 0`**, and **ignores `MISO`** (`rx_shift_reg = 0`, `word_bit_cnt = 0`, and `rx_total_bit_cnt = 0` remain untouched).
- **Exact Dummy → RX handoff:** The Flash launches `DataByte0[7]` on `MISO` within $t_{CLQV} \le 6\text{ ns}$ after the **40th `SCLK ↓`**; the controller samples that first valid data bit on the next `SCLK ↑` (`rx_total_bit_cnt` advances `0 → 1`).

---

## 3. WRITE Operation (`0x02`)

The `WRITE` flow automates pre-command 256-byte page boundary validation, write enable (`WREN 0x06`), big-endian payload streaming under `PAGE_PROGRAM (0x02)` with safe 32-bit `SCLK = 0` flow control, and continuous `RDSR1 (0x05)` `WIP` polling guarded by a `10 ms` system-clock timeout ([`flash_memory.md`](flash_memory.md#7-ac-timing-parameters)).

![WRITE (PAGE_PROGRAM 0x02) hardware/software flowchart](../../diagrams/design/flow_write.svg)

*Figure 3 — Multi-transaction `WRITE` (`0x02`) flowchart covering page validation, `WREN`, `PAGE_PROGRAM` word handshake (`0x0010` / `0x0016`), and continuous `RDSR1` polling.*

### 3.1 Page Validation, Word Handshake & Byte Packing Contracts

- **Pre-`WREN` page-boundary & range guard:** Before asserting `CS# = 0` for `WREN (0x06)`, hardware checks `wr_valid = (end_addr >= start_addr) & (start_addr[23:8] == end_addr[23:8])`. This guarantees `1 <= total_bytes <= 256` (`total_bits = total_bytes << 3` in `8..2048`) and prevents W25Q128JV 256-byte page wrap-around. Invalid requests latch **`ERR = 1` (`0x0017`)**, keep `BUSY = 0`, `CS# = 1`, `SCLK = 0`, and return immediately to `IDLE` without issuing `WREN`.
- **Dual-mode `0x0010` (`DATA_REQ`) & atomic `0x0016` (`TX_DATA`) handshake:** After shifting the 32-bit header `{0x02, start_addr[23:0]}`, hardware pauses `SCLK = 0` with `CS# = 0` and asserts **`DATA_REQ = 1` (`0x0010`)**. Firmware polls `0x0010` (for `DATA_REQ == 1`, using `BUSY == 0` at `0x0015` for end-of-operation and `0x0017` for timeout error), then writes the next 32-bit word to **`TX_DATA` (`0x0016`)**. A single-cycle write-edge detector (`wr_tx_data`) atomically captures `d_in[31:0]` into `TX_SR`, clears `DATA_REQ = 0`, and waits `1 clk` (`20 ns >= t_DVCH`) before resuming `SCLK`.
- **Big-endian word layout & partial final word:** Each `TX_DATA` word is shifted MSB-first (`[31:24]` = first byte at current address, `[23:16]`, `[15:8]`, `[7:0]`). When a transfer is not a multiple of 4 bytes (`k in {1, 2, 3}` trailing bytes), firmware packs those `k` bytes in the upper MSBs `[31 : 32 - 8k]` (zero-padded lower bytes are never clocked because `all_tx_done = ((tx_total_cnt + 1) == total_bits)` terminates `SCLK` cleanly on the exact final byte).
- **Preconditions & continuous `RDSR1` polling:** Firmware must supply an already erased page (`0xFF`) in an unprotected Flash region (`WEL` is enabled automatically by `WREN 0x06`, `t_SHSL2 >= 50 ns`). After the last payload bit (`CS# = 1 >= 50 ns`), hardware issues `RDSR1 (0x05)` once and continuously polls `WIP = rx_shift_reg[0]` every 8th `SCLK ↓` under `TIMEOUT_LIM_PP = 10 ms` ($t_{PP\text{ max}} = 3\text{ ms}$). If timeout triggers, the controller cleanly raises `CS# = 1`, sets `ERR = 1`, and clears `BUSY = 0` (noting that the Flash internal page-program cycle may still be active until $t_{PP}$ finishes).

---

## 4. ERASE Operations (`0x20` / `0xD8` / `0xC7`)

The `ERASE` flow automates Flash write enable (`WREN 0x06`), command/address dispatch (`SECTOR_ERASE 0x20`, `BLOCK_ERASE 0xD8`, or `CHIP_ERASE 0xC7`), and continuous status-register polling (`RDSR1 0x05`) under a system-clock timeout guard derived from W25Q128JV maximum specifications ([`flash_memory.md`](flash_memory.md#7-ac-timing-parameters)).

![ERASE hardware/software flowchart](../../diagrams/design/flow_erase.svg)

*Figure 4 — Multi-transaction `ERASE` (`0x20` / `0xD8` / `0xC7`) flowchart spanning `WREN`, command issue, and continuous `RDSR1` `WIP` polling with system-clock timeout.*

### 4.1 Erase Command Variants & Timeout Parameters

| Offset | Trigger Name | SPI Opcode | Address Frame | W25Q128JV $t_{\text{max}}$ | Controller Timeout Limit |
|---|---|---|---|---|---|
| `0x0020` | `SECTOR_ERASE_CMD` | `0x20` (4 KB) | `START_ADDR[23:0]` (32b total) | $t_{SE} = 400\text{ ms}$ | `500 ms` (`TIMEOUT_LIM_SE`) |
| `0x0021` | `BLOCK_ERASE_CMD` | `0xD8` (64 KB) | `START_ADDR[23:0]` (32b total) | $t_{BE} = 2{,}000\text{ ms}$ | `2,500 ms` (`TIMEOUT_LIM_BE`) |
| `0x0030` | `CHIP_ERASE_CMD` | `0xC7` (16 MiB) | None (`8b` total) | $t_{CE} = 100\text{ s}$ | `110,000 ms` (`TIMEOUT_LIM_CE`) |

### 4.2 Protocol, Timing & Error Rules

- **Software address alignment precondition:** Per [`flash_memory.md`](flash_memory.md#5-address-decomposition), firmware must supply 4 KB-aligned addresses (`start_addr[11:0] == 0`) for Sector Erase and 64 KB-aligned addresses (`start_addr[15:0] == 0`) for Block Erase (`Chip Erase` ignores `START_ADDR`).
- **Three separate SPI frames (`t_SHSL2 >= 50 ns`):** Hardware runs (1) `WREN (0x06)` (`8` clocks), raises `CS# = 1` (`>= 50 ns`) so the Flash sets `WEL = 1`, (2) the Erase instruction (`8` or `32` clocks), raises `CS# = 1` (`>= 50 ns`) to start the internal erase cycle (`WIP = 1`), and (3) `RDSR1 (0x05)`.
- **Continuous `RDSR1 (0x05)` polling:** Hardware transmits `0x05` once (`8` clocks), then keeps `CS# = 0` and `MOSI = 0` while clocking repeated 8-bit Status Register 1 reads. After each complete byte (`word_bit_cnt == 8` on `SCLK ↓`), hardware inspects **`WIP = rx_shift_reg[0]`** (the 8th captured MSB-first bit).
- **System-clock-driven timeout:** A `1 ms` prescaler driven by `clk` (independent of `SCLK` frequency) increments `timeout_cnt` continuously from the `CS# ↑` edge exiting the Erase command through `RDSR1` polling.
- **`STAT_ERR` & completion behavior:** `WIP == 0` terminates `RDSR1` (`SCLK = 0`, `CS# = 1`), clears `BUSY = 0`, and returns to `IDLE` with `ERR = 0`. Reaching `timeout_cnt >= timeout_limit` while `WIP == 1` terminates `RDSR1` cleanly (`SCLK = 0`, `CS# = 1`), latches **`ERR = 1` (`0x0017`)**, clears `BUSY = 0`, and preserves `ERR` until cleared by the next valid command trigger.

---

[← Previous: SoC Bus Interface](soc_bus_interface.md) · [↑ Specification index](README.md) · [Next: 02 — Architecture →](../02_architecture.md)

*Authors: @camahechag, @jcanizalez16, @edfrancos*
