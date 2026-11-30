# Flash Command Set

[← Back to Specification index](README.md) · [← Back to project README](../../README.md)

## Contents

1. [Purpose](#1-purpose)
2. [Command Summary](#2-command-summary)
3. [Structural Grouping for Hardware Design](#3-structural-grouping-for-hardware-design)
4. [State and Control Commands](#4-state-and-control-commands)
5. [Read Commands](#5-read-commands)
6. [Write and Erase Commands](#6-write-and-erase-commands)
7. [Cross-Cutting Protocol Rules](#7-cross-cutting-protocol-rules)
8. [Commands Out of Scope](#8-commands-out-of-scope)
9. [References](#9-references)

---

## 1. Purpose

While [`spi_protocol.md`](spi_protocol.md) defines how individual bits move across the bus, this document defines **the exact byte sequences** for the eleven SPI NOR Flash instructions in the target command set.

> [!NOTE]
> In v1, `WREN (0x06)` and `RDSR1 (0x05)` run automatically inside `WRITE` and `ERASE`; standalone `WRDI (0x04)`, `RDSR2 (0x35)`, and `WRSR (0x01)` are documented here for completeness but are not exposed as CSRs ([`requirements.md` §4](requirements.md#4-acceptance-criteria--out-of-scope-baseline)).

Each instruction is specified uniformly with:
1. **Purpose** — operational behavior of the Flash device.
2. **Wire sequence & frame table** — phase-by-phase bytes on `MOSI` and `MISO` (all bytes MSB-first, Mode 0, hexadecimal `0xNN` notation).
3. **Waveform** — original SVG timing figure cross-referenced against the Winbond W25Q128JV datasheet ([`references/spi_flash/`](../../references/spi_flash/)).
4. **Hardware note** — wire-level constraints relevant to controller design.

---

## 2. Command Summary

| Opcode | Mnemonic | Family | Address | Dummy | Data Phase | Requires `WREN` | Triggers `WIP` |
|---|---|---|---|---|---|---|---|
| `0x06` | `WREN` | Control | — | — | — | No | No |
| `0x04` | `WRDI` | Control | — | — | — | No | No |
| `0x05` | `RDSR1` | Control | — | — | `MISO` (1 B, repeatable) | No | No |
| `0x35` | `RDSR2` | Control | — | — | `MISO` (1 B, repeatable) | No | No |
| `0x01` | `WRSR` | Control | — | — | `MOSI` (1 B) | Yes | Yes |
| `0x03` | `READ` | Read | 3 B | — | `MISO` ($N$ B) | No | No |
| `0x0B` | `FAST_READ` | Read | 3 B | 1 B | `MISO` ($N$ B) | No | No |
| `0x02` | `PAGE_PROGRAM` | Write | 3 B | — | `MOSI` (1–256 B) | Yes | Yes |
| `0x20` | `SECTOR_ERASE` | Erase | 3 B | — | — | Yes | Yes |
| `0xD8` | `BLOCK_ERASE` | Erase | 3 B | — | — | Yes | Yes |
| `0xC7` | `CHIP_ERASE` | Erase | — | — | — | Yes | Yes |

---

## 3. Structural Grouping for Hardware Design

Although eleven instructions are supported, they collapse into **four hardware frame patterns**. This grouping directly guides the hardware flowcharts and block architecture:

| Pattern | Wire Envelope (`CS# = 0` → `CS# = 1`) | Instructions |
|---|---|---|
| **G1 — Opcode only** | `[Opcode (1 B)]` | `WREN`, `WRDI`, `CHIP_ERASE` |
| **G2 — Opcode + 1-byte data** | `[Opcode (1 B)] → [Data (1 B, TX or RX)]` | `RDSR1`, `RDSR2`, `WRSR` |
| **G3 — Opcode + Address** | `[Opcode (1 B)] → [Addr (3 B)]` | `SECTOR_ERASE`, `BLOCK_ERASE` |
| **G4 — Opcode + Address + Payload** | `[Opcode (1 B)] → [Addr (3 B)] → [Dummy (0/1 B)] → [Data (N B, TX or RX)]` | `READ`, `FAST_READ`, `PAGE_PROGRAM` |

Notice that for **G3** and **G4**, the 8-bit opcode and 24-bit address form a single contiguous **32-bit header** (`{opcode, addr[23:0]}`) that can be shifted MSB-first in one unified 32-bit TX loop.

---

## 4. State and Control Commands

These instructions control the Write Enable Latch (`WEL`) and inspect or modify the Flash's internal 8-bit status registers.

### 4.1 Write Enable — `WREN` (`0x06`)

**Purpose.** Sets the internal **Write Enable Latch (`WEL = 1`)**. The Flash ignores any `PAGE_PROGRAM`, `SECTOR_ERASE`, `BLOCK_ERASE`, `CHIP_ERASE`, or `WRSR` command unless `WEL` is set beforehand.

**Wire sequence:** `CS# = 0` → shift `0x06` on `MOSI` → `CS# = 1`.

| Phase | `MOSI` (FPGA → Flash) | `MISO` (Flash → FPGA) |
|---|---|---|
| Opcode | `0x06` | High-Z |

![WREN (0x06) waveform](../../diagrams/protocol/waveform_wren.svg)

*Figure 1 — `WREN` (`0x06` = `0000_0110`). Datasheet ref: §8.2.1, Fig. 5.*

**Hardware note.** Pattern **G1** (single byte). `CS#` must rise cleanly on the 8-bit byte boundary for `WEL` to latch.

---

### 4.2 Write Disable — `WRDI` (`0x04`)

**Purpose.** Clears `WEL` to `0`, preventing subsequent write or erase instructions from executing. (The Flash also clears `WEL` automatically upon completion of any program, erase, or `WRSR` cycle.)

**Wire sequence:** `CS# = 0` → shift `0x04` on `MOSI` → `CS# = 1`.

| Phase | `MOSI` (FPGA → Flash) | `MISO` (Flash → FPGA) |
|---|---|---|
| Opcode | `0x04` | High-Z |

![WRDI (0x04) waveform](../../diagrams/protocol/waveform_wrdi.svg)

*Figure 2 — `WRDI` (`0x04` = `0000_0100`). Datasheet ref: §8.2.3, Fig. 7.*

**Hardware note.** Pattern **G1** — identical datapath and timing to `WREN`, differing only in the opcode byte.

---

### 4.3 Read Status Register 1 — `RDSR1` (`0x05`)

**Purpose.** Reads the 8-bit **Status Register 1**, which exposes the two operational flags needed to synchronize with the Flash: `BUSY`/`WIP` and `WEL`. `RDSR1` is valid at any time, including while an internal program or erase cycle is active.

**Wire sequence:** `CS# = 0` → shift `0x05` on `MOSI` → clock 1 byte (or more; the Flash repeats `S7..S0` continuously while `CS# = 0`) from `MISO` → `CS# = 1`.

| Phase | `MOSI` (FPGA → Flash) | `MISO` (Flash → FPGA) |
|---|---|---|
| Opcode | `0x05` | High-Z |
| Data | Don't care | `S7..S0` (repeats if clocked further) |

![RDSR1 (0x05) waveform](../../diagrams/protocol/waveform_rdsr1.svg)

*Figure 3 — `RDSR1` (`0x05`). Datasheet ref: §8.2.4, Fig. 8a.*

**Status Register 1 bit map:**

| Bit | Name | Meaning |
|---|---|---|
| `S0` | `BUSY` / `WIP` | `1` while an internal program, erase, or `WRSR` cycle is running |
| `S1` | `WEL` | `1` when Write Enable Latch is set |
| `S7:S2` | `SRP0`, `SEC`, `TB`, `BP2:BP0` | Block write-protection configuration (unused in this project) |

**Hardware note.** Pattern **G2** (1-byte RX). Only a single status byte needs to be clocked per transaction.

---

### 4.4 Read Status Register 2 — `RDSR2` (`0x35`)

**Purpose.** Reads the 8-bit **Status Register 2** (`S15..S8`), providing read-only visibility into bits such as `QE` (Quad Enable, `S9`), `CMP` (`S14`), and `SUS` (`S15`). Included for diagnostic completeness and potential future Quad-SPI expansion.

**Wire sequence:** `CS# = 0` → shift `0x35` on `MOSI` → clock 1 byte (`S15..S8`) from `MISO` → `CS# = 1`.

| Phase | `MOSI` (FPGA → Flash) | `MISO` (Flash → FPGA) |
|---|---|---|
| Opcode | `0x35` | High-Z |
| Data | Don't care | `S15..S8` (repeats if clocked further) |

![RDSR2 (0x35) waveform](../../diagrams/protocol/waveform_rdsr2.svg)

*Figure 4 — `RDSR2` (`0x35` = `0011_0101`). Datasheet ref: §8.2.4, Fig. 8a.*

**Hardware note.** Pattern **G2** (1-byte RX) — identical to `RDSR1` except for the opcode. Note that bit 0 of Status Register 2 (`S8`) is `SRL` (Status Register Lock), **not** `WIP`.

---

### 4.5 Write Status Register — `WRSR` (`0x01`)

**Purpose.** Writes the non-volatile bits of Status Register 1 (`S7..S0`). Included for completeness (e.g., clearing unexpected block-protection bits during bring-up). Requires a preceding `WREN` transaction.

**Wire sequence:** `WREN` (separate transaction) → `CS# = 0` → shift `0x01` on `MOSI` → shift 1 status byte (`S7..S0`) on `MOSI` → `CS# = 1` on byte boundary → poll `RDSR1` until `WIP = 0`.

| Phase | `MOSI` (FPGA → Flash) | `MISO` (Flash → FPGA) |
|---|---|---|
| Opcode | `0x01` | High-Z |
| Data | `S7..S0` | High-Z |

![WRSR (0x01) waveform](../../diagrams/protocol/waveform_wrsr.svg)

*Figure 5 — `WRSR` (`0x01`). Datasheet ref: §8.2.5, Fig. 9a.*

**Hardware note.** Pattern **G2** (1-byte TX). `CS#` must rise strictly on the 16th clock boundary (after the data byte); otherwise the Flash aborts the write.

---

## 5. Read Commands

Read commands retrieve sequential bytes from the memory array. The Flash auto-increments its internal address pointer on every byte clocked while `CS# = 0`, wrapping from `0xFFFFFF` back to `0x000000`.

### 5.1 Read Data — `READ` (`0x03`)

**Purpose.** Reads $N \ge 1$ consecutive bytes starting at a 24-bit byte address at clock frequencies up to $f_R = 50\text{ MHz}$.

**Wire sequence:** `CS# = 0` → shift `0x03` → shift `A[23:0]` (3 bytes) → sample $N$ bytes from `MISO` → `CS# = 1`.

| Phase | `MOSI` (FPGA → Flash) | `MISO` (Flash → FPGA) |
|---|---|---|
| Opcode | `0x03` | High-Z |
| Address (3 bytes) | `A[23:16]`, `A[15:8]`, `A[7:0]` | High-Z |
| Data `0 .. N-1` | Don't care | `D0`, `D1`, …, `D(N-1)` |

![READ (0x03) waveform](../../diagrams/protocol/waveform_read.svg)

*Figure 6 — `READ` (`0x03`). Datasheet ref: §8.2.6, Fig. 14.*

**Hardware note.** Pattern **G4** (0 dummy bytes, RX). Full CPU–hardware execution flow is documented in [`operation_flow.md` §1](operation_flow.md#1-read-operation-0x03).

---

### 5.2 Fast Read — `FAST_READ` (`0x0B`)

**Purpose.** Identical to `READ`, except an 8-clock dummy byte is inserted after the 24-bit address to give the Flash internal array read setup time, permitting `SCLK` frequencies up to $f_C = 133\text{ MHz}$.

**Wire sequence:** `CS# = 0` → shift `0x0B` → shift `A[23:0]` (3 bytes) → clock 1 dummy byte (`MOSI`/`MISO` don't care) → sample $N$ bytes from `MISO` → `CS# = 1`.

| Phase | `MOSI` (FPGA → Flash) | `MISO` (Flash → FPGA) |
|---|---|---|
| Opcode | `0x0B` | High-Z |
| Address (3 bytes) | `A[23:16]`, `A[15:8]`, `A[7:0]` | High-Z |
| Dummy (1 byte) | Don't care | Don't care |
| Data `0 .. N-1` | Don't care | `D0`, `D1`, …, `D(N-1)` |

![FAST_READ (0x0B) waveform](../../diagrams/protocol/waveform_fast_read.svg)

*Figure 7 — `FAST_READ` (`0x0B`). Datasheet ref: §8.2.7, Fig. 16a.*

**Hardware note.** Pattern **G4** (1 dummy byte, RX). Reuses the `READ` datapath with one extra discarded byte transfer between the address and data phases.

---

## 6. Write and Erase Commands

Every command in this family modifies non-volatile memory and shares three mandatory protocol rules:
1. A separate **`WREN` (`0x06`)** transaction must precede it.
2. **`CS#` must rise on a whole byte boundary** after the last byte; otherwise the Flash discards the command.
3. After `CS# = 1`, the Flash executes an internal write/erase cycle (`WIP = 1`); subsequent commands (except status reads) are ignored until **`RDSR1` reports `WIP = 0`**.

### 6.1 Page Program — `PAGE_PROGRAM` (`0x02`)

**Purpose.** Programs 1 to 256 bytes within a single 256-byte page starting at `A[23:0]`. Bits can only transition from `1` to `0`; target bytes must be previously erased (`0xFF`) for arbitrary writes.

**Wire sequence:** `WREN` → `CS# = 0` → shift `0x02` → shift `A[23:0]` (3 bytes) → shift 1–256 data bytes on `MOSI` → `CS# = 1` on byte boundary → poll `RDSR1` until `WIP = 0`.

| Phase | `MOSI` (FPGA → Flash) | `MISO` (Flash → FPGA) |
|---|---|---|
| Opcode | `0x02` | High-Z |
| Address (3 bytes) | `A[23:16]`, `A[15:8]`, `A[7:0]` | High-Z |
| Data (1–256 bytes) | `D0`, `D1`, …, `D(N-1)` | High-Z |

![PAGE_PROGRAM (0x02) waveform](../../diagrams/protocol/waveform_page_program.svg)

*Figure 8 — `PAGE_PROGRAM` (`0x02`). Datasheet ref: §8.2.13, Fig. 29a.*

**Hardware note.** Pattern **G4** (0 dummy bytes, TX). Sending bytes past the end of the 256-byte page wraps `A[7:0]` to `0x00` within the same page ([`flash_memory.md` §5](flash_memory.md#5-address-decomposition)). Typical/max internal time: $0.7\text{ ms}$ / $3\text{ ms}$.

---

### 6.2 Sector Erase — `SECTOR_ERASE` (`0x20`)

**Purpose.** Erases the 4 KB sector selected by `A[23:12]` to `0xFF`.

**Wire sequence:** `WREN` → `CS# = 0` → shift `0x20` → shift `A[23:0]` (3 bytes; `A[11:0]` ignored by Flash) → `CS# = 1` → poll `RDSR1` until `WIP = 0`.

| Phase | `MOSI` (FPGA → Flash) | `MISO` (Flash → FPGA) |
|---|---|---|
| Opcode | `0x20` | High-Z |
| Address (3 bytes) | `A[23:16]`, `A[15:8]`, `A[7:0]` (`A[11:0]` ignored) | High-Z |

![SECTOR_ERASE (0x20) waveform](../../diagrams/protocol/waveform_sector_erase.svg)

*Figure 9 — `SECTOR_ERASE` (`0x20`). Datasheet ref: §8.2.15, Fig. 31a.*

**Hardware note.** Pattern **G3** (0 data bytes). Typical/max internal time: $45\text{ ms}$ / $400\text{ ms}$.

---

### 6.3 Block Erase — `BLOCK_ERASE` (`0xD8`)

**Purpose.** Erases the 64 KB block selected by `A[23:16]` to `0xFF`.

**Wire sequence:** `WREN` → `CS# = 0` → shift `0xD8` → shift `A[23:0]` (3 bytes; `A[15:0]` ignored by Flash) → `CS# = 1` → poll `RDSR1` until `WIP = 0`.

| Phase | `MOSI` (FPGA → Flash) | `MISO` (Flash → FPGA) |
|---|---|---|
| Opcode | `0xD8` | High-Z |
| Address (3 bytes) | `A[23:16]`, `A[15:8]`, `A[7:0]` (`A[15:0]` ignored) | High-Z |

![BLOCK_ERASE (0xD8) waveform](../../diagrams/protocol/waveform_block_erase.svg)

*Figure 10 — `BLOCK_ERASE` (`0xD8`). Datasheet ref: §8.2.17, Fig. 33a.*

**Hardware note.** Pattern **G3** — identical to `SECTOR_ERASE` except for the opcode. Typical/max internal time: $150\text{ ms}$ / $2{,}000\text{ ms}$.

---

### 6.4 Chip Erase — `CHIP_ERASE` (`0xC7`)

**Purpose.** Erases the entire 16 MiB memory array to `0xFF`.

**Wire sequence:** `WREN` → `CS# = 0` → shift `0xC7` → `CS# = 1` → poll `RDSR1` until `WIP = 0`.

| Phase | `MOSI` (FPGA → Flash) | `MISO` (Flash → FPGA) |
|---|---|---|
| Opcode | `0xC7` | High-Z |

![CHIP_ERASE (0xC7) waveform](../../diagrams/protocol/waveform_chip_erase.svg)

*Figure 11 — `CHIP_ERASE` (`0xC7`). Datasheet ref: §8.2.18, Fig. 34.*

**Hardware note.** Pattern **G1** (single byte, no address). Typical/max internal time: $20\text{ s}$ / $100\text{ s}$. Destructive operation.

---

## 7. Cross-Cutting Protocol Rules

Every hardware block designed from this specification must enforce these wire-level invariants:

1. **One command per `CS#` pulse:** Each instruction requires its own `CS#` low–high frame, separated by at least $t_{SHSL2} \ge 50\text{ ns}$ with `CS# = 1`.
2. **Whole-byte termination:** Write and erase commands (`WREN`, `WRSR`, `PAGE_PROGRAM`, `SECTOR_ERASE`, `BLOCK_ERASE`, `CHIP_ERASE`) are rejected by the Flash if `CS#` rises mid-byte.
3. **Composite sequences are multi-transaction:** Operations like write (`WREN` → `PAGE_PROGRAM` → `RDSR1` loop) and erase (`WREN` → `*_ERASE` → `RDSR1` loop) consist of independent SPI transactions.
4. **No page-crossing writes:** `PAGE_PROGRAM` wraps `A[7:0]` inside the 256-byte page; multi-page transfers must be split into separate transactions.

---

## 8. Commands Out of Scope

Of the 47 instructions in the W25Q128JV datasheet, the following families are intentionally excluded because they require extra I/O pins or device-management features unneeded by the KUBIX console:

- **Dual / Quad I/O commands** (`0x3B`, `0xBB`, `0x6B`, `0xEB`, `0x32`) — require `IO2`/`IO3` wiring and `QE = 1`.
- **Status Register 3 & extended status writes** (`0x15`, `0x31`, `0x11`).
- **Individual block/sector locks & security registers** (`0x36`, `0x39`, `0x3D`, `0x7E`, `0x98`, `0x42`, `0x44`, `0x48`).
- **Erase/Program Suspend & Resume** (`0x75`, `0x7A`).
- **Power-down & Software Reset** (`0xB9`, `0xAB`, `0x66`, `0x99`).
- **Device ID & SFDP instructions** (`0x4B`, `0x5A`, `0x90`, `0x92`, `0x94`).

> **Note on `RDID` (`0x9F`):** Although not required for game runtime, reading the 3-byte JEDEC ID ([`flash_memory.md` §8](flash_memory.md#8-device-identification-jedec-id)) reuses the **G2** pattern (opcode + 3 RX bytes) and may be added as a bring-up diagnostic command during architecture design.

---

## 9. References

- Winbond **W25Q128JV** Datasheet, Rev. E (Nov 2017) — §8 (Instructions) and §9.6 (AC Electrical Characteristics).
- Local datasheet extracts: [`references/spi_flash/`](../../references/spi_flash/).
- Target device constraints: [`flash_memory.md`](flash_memory.md).
- SPI Mode 0 wire timing: [`spi_protocol.md`](spi_protocol.md).

---

[← Previous: SPI Protocol](spi_protocol.md) · [↑ Specification index](README.md) · [Next: SoC Bus Interface →](soc_bus_interface.md)

*Authors: @camahechag, @jcanizalez16, @edfrancos*
