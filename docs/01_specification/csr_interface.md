# 01.7 — CSR Interface Specification (Gate G1 Frozen Contract)

[← Back to Specification index](README.md) · [← Back to project README](../../README.md)

This document freezes the **Memory-Mapped Control & Status Register (CSR)** contract between FemtoRV32 C firmware and `perip_spiflash` within SoC window **`0x420000–0x42FFFF`** (`CSC = cs3`), superseding all earlier draft FIFO offsets and matching [`soc_bus_interface.md`](soc_bus_interface.md) 1:1.

---

## 1. Consolidated MMIO Register & Status Map

Reads return `32'd0` whenever `CSC = 0`, `rd = 0`, or an address is unmapped. Writes are ignored when `CSC = 0` or `wr = 0`.

| Offset (`addr`) | CPU Address | Name | Access | Reset | Width / Semantics |
|---|---|---|---|---|---|
| `0x0004` | `0x420004` | `CLK_DIV_CFG` | W | `8'd0` | `d_in[7:0]` → `CLK_DIV` ($f_{\text{SCLK}} = f_{\text{sys}} / (2(\text{CLK\_DIV}+1))$); ignored when `BUSY = 1` |
| `0x0005` | `0x420005` | `WRITE_CMD` | W | — | Write pulse (`~BUSY`) clears `ERR`, starts `WREN 0x06` → `PAGE_PROGRAM 0x02` → `RDSR1 0x05` |
| `0x0006` | `0x420006` | `FAST_READ_CMD` | W | — | Write pulse (`~BUSY`) clears `ERR`, starts `FAST_READ 0x0B` (+ 8 dummy cycles) |
| `0x0007` | `0x420007` | `READ_CMD` | W | — | Write pulse (`~BUSY`) clears `ERR`, starts `READ 0x03` |
| `0x0008` | `0x420008` | `END_ADDR` | W | `24'd0` | `d_in[23:0]` inclusive end address (`READ`, `FAST_READ`, `WRITE`); ignored when `BUSY = 1` |
| `0x0009` | `0x420009` | `START_ADDR` | W | `24'd0` | `d_in[23:0]` start / write / erase address (`d_in[31:24]` ignored); ignored when `BUSY = 1` |
| `0x0010` | `0x420010` | `STAT_RDY` / `DATA_REQ` | R | `1'b0` | Bit `0`: `WORD_RDY` (32b RX word ready in `READ`/`FAST_READ`) or `DATA_REQ` (TX word needed in `WRITE`) |
| `0x0011` | `0x420011` | `RX_DATA` | R | `32'd0` | Returns 32b big-endian word if `WORD_RDY=1`, else `0`; rising edge clears `WORD_RDY` and resumes `SCLK` |
| `0x0012` | `0x420012` | `STAT_LAST` | R | `1'b0` | Bit `0`: `LAST = 1` when final partial/full RX word is ready (`CS# = 1`) |
| `0x0013` | `0x420013` | `VALID_BYTES` | R | `3'd0` | Bits `[2:0]`: valid byte count (`1..4`) in `RX_LAST` when `LAST = 1`, else `0` |
| `0x0014` | `0x420014` | `RX_LAST` | R | `32'd0` | Returns final right-aligned RX word if `LAST=1`, else `0`; rising edge completes read → `IDLE` |
| `0x0015` | `0x420015` | `STAT_BUSY` | R | `1'b0` | Bit `0`: `BUSY = 1` while `state != S_IDLE`; returns `0` on completion or error |
| `0x0016` | `0x420016` | `TX_DATA` | W | — | Write edge during `DATA_REQ = 1` loads big-endian `d_in[31:0]` into `TX_SR` and resumes `SCLK` |
| `0x0017` | `0x420017` | `STAT_ERR` | R | `1'b0` | Bit `0`: `ERR = 1` on `END < START`, cross-page write, or `WIP` timeout; sticky until next trigger |
| `0x0020` | `0x420020` | `SECTOR_ERASE_CMD` | W | — | Write pulse (`~BUSY`) clears `ERR`, triggers `WREN` → `0x20 + START` → `RDSR1` (`500 ms` timeout) |
| `0x0021` | `0x420021` | `BLOCK_ERASE_CMD` | W | — | Write pulse (`~BUSY`) clears `ERR`, triggers `WREN` → `0xD8 + START` → `RDSR1` (`2,500 ms` timeout) |
| `0x0030` | `0x420030` | `CHIP_ERASE_CMD` | W | — | Write pulse (`~BUSY`) clears `ERR`, triggers `WREN` → `0xC7` → `RDSR1` (`110,000 ms` timeout) |

---

## 2. Protocol, Word-Packing & Error Rules

- **Edge-triggered handshakes (`RD_EDGE`, `WR_EDGE`):** Multi-cycle FemtoRV32 bus strobes consume/produce exactly **one word** per rising edge on `RX_DATA`/`RX_LAST` or `TX_DATA`.
- **Big-endian RX vs TX alignment:**
  - `READ` / `FAST_READ` intermediate `RX_DATA` packs `[31:24]=B0 .. [7:0]=B3`; final `RX_LAST` shifts right-aligned valid bytes into `[8k-1:0]` with `VALID_BYTES = k` (`1..4`) per [`operation_flow.md`](operation_flow.md#12-final-word-byte-packing-contract).
  - `WRITE` `TX_DATA` expects big-endian `[31:24]=B0 .. [7:0]=B3`; partial final words (`k = 1..3`) must be packed in upper MSBs `[31 : 32-8k]` because `all_tx_done` halts `SCLK` after exact `8 * total_bytes` bits.
- **Validation & timeout errors (`STAT_ERR`):** `END < START` (`READ`/`FAST_READ`/`WRITE`) or `START[23:8] != END[23:8]` (`WRITE`) sets `ERR = 1` immediately with `BUSY = 0` and `CS# = 1` before asserting Flash `CS# = 0`. Expiration of `clk`-driven `TIMEOUT_CNT` during `RDSR1` sets `ERR = 1` and drops `BUSY = 0` (`CS# = 1`).

---

> [!IMPORTANT]
> **Open item for G6/G7:** Offsets are byte-granular (`0x0004`–`0x0030`), so firmware issues `lw`/`sw` to non-word-aligned addresses (e.g. `0x420005`). Confirm against the course FemtoRV32 SoC RTL that `mem_addr[1:0]` reaches `addr[15:0]` intact and that unaligned accesses do not trap; otherwise the map must be re-spaced to 4-byte strides before RTL freeze.

## 3. Canonical Firmware Sequences

### 3.1 `READ` (`0x03`) / `FAST_READ` (`0x0B`)

```c
mmio_write32(0x420009, start_addr & 0x00FFFFFFu);
mmio_write32(0x420008, end_addr   & 0x00FFFFFFu);
mmio_write32(0x420007, 1u); // or 0x420006 for FAST_READ

while (mmio_read32(0x420015)) { // poll BUSY
    if (mmio_read32(0x420010)) *dst++ = mmio_read32(0x420011); // WORD_RDY -> RX_DATA
    if (mmio_read32(0x420012)) {                               // LAST -> VALID_BYTES + RX_LAST
        uint32_t valid = mmio_read32(0x420013);
        uint32_t last  = mmio_read32(0x420014);
        break;
    }
}
if (mmio_read32(0x420017)) return -1; // invalid range (END < START)
```

### 3.2 `WRITE / PAGE_PROGRAM` (`0x02`)

```c
mmio_write32(0x420009, start_addr & 0x00FFFFFFu);
mmio_write32(0x420008, end_addr   & 0x00FFFFFFu); // same 256 B page
mmio_write32(0x420005, 1u);                       // triggers WRITE_CMD

while (mmio_read32(0x420015)) { // poll BUSY
    if (mmio_read32(0x420010)) mmio_write32(0x420016, *src++); // DATA_REQ -> TX_DATA
}
if (mmio_read32(0x420017)) return -1; // cross-page or WIP timeout (>10 ms)
```

### 3.3 `ERASE` (`0x20` / `0xD8` / `0xC7`)

```c
mmio_write32(0x420009, erase_addr & 0x00FFFFFFu); // aligned 4KB/64KB; ignored by Chip
mmio_write32(0x420020, 1u);                       // 0x420020 Sector | 0x420021 Block | 0x420030 Chip
while (mmio_read32(0x420015)) {}                  // wait BUSY == 0 (HW polls RDSR1)
if (mmio_read32(0x420017)) return -1;             // WIP timeout
```

---

[← Previous: Requirements](requirements.md) · [↑ Specification index](README.md) · [Next: 02 — Architecture →](../02_architecture.md)

*Authors: @camahechag, @jcanizalez16, @edfrancos*
