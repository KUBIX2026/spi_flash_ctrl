# Target Flash Device

[← Back to Specification index](README.md) · [← Back to project README](../../README.md)

## Contents

1. [Purpose](#1-purpose)
2. [Device Class: 128 Mbit SPI NOR Flash](#2-device-class-128-mbit-spi-nor-flash)
3. [Reference Part: Winbond W25Q128JV](#3-reference-part-winbond-w25q128jv)
4. [Memory Organization](#4-memory-organization)
5. [Address Decomposition](#5-address-decomposition)
6. [IC Pinout](#6-ic-pinout)
7. [AC Timing Parameters](#7-ac-timing-parameters)
8. [Device Identification (JEDEC ID)](#8-device-identification-jedec-id)
9. [Hardware Constraints for Controller Design](#9-hardware-constraints-for-controller-design)

---

## 1. Purpose

This document characterizes the external SPI NOR Flash memory that the controller must drive. Establishing the target device's internal geometry, address boundaries, pinout, and electrical timing bounds provides the hardware constraints needed by the protocol specification ([`spi_protocol.md`](spi_protocol.md)), the command set ([`flash_commands.md`](flash_commands.md)), and the downstream controller architecture.

---

## 2. Device Class: 128 Mbit SPI NOR Flash

In the KUBIX FPGA console, external SPI NOR Flash stores non-volatile game assets (sprites, level maps, and static data). Rather than binding the controller to a single vendor, the design targets a **JEDEC-standard 128 Mbit (16 MiB) SPI NOR Flash** device class defined by four constraints:

| Constraint | Engineering Rationale |
|---|---|
| Standard 4-wire SPI interface | Matches the FPGA I/O allocation and course protocol scope |
| Capacity ≥ 16 MiB (24-bit addressing) | Accommodates game assets without requiring 32-bit extended addressing |
| 4 KB uniform sector erase | Allows localized updates without erasing large memory regions |
| Single 3.3 V supply (2.7 V – 3.6 V) | Direct electrical compatibility with 3.3 V FPGA I/O banks |

> **Reference part policy.** All timing figures and register definitions in this specification use the **Winbond W25Q128JV** as the concrete reference device because it is widely available, follows JEDEC SPI NOR conventions, and matches every constraint above. Substituting another 128 Mbit JEDEC-compliant part affects only the worst-case timing values (Section 7) and JEDEC ID bytes (Section 8); the command set and RTL remain unchanged.

---

## 3. Reference Part: Winbond W25Q128JV

| Parameter | Specification |
|---|---|
| Density | 128 Mbit (16 MiB = 16,777,216 bytes) |
| Internal geometry | 256 blocks (64 KB) · 4,096 sectors (4 KB) · 65,536 pages (256 B) |
| Supply voltage ($V_{CC}$) | 2.7 V – 3.6 V |
| Maximum clock frequency | 50 MHz (`READ`) · 133 MHz (`FAST_READ`, 3.0 V – 3.6 V) |
| Supported interfaces | Standard SPI (used), Dual SPI, Quad SPI |
| Endurance / retention | ≥ 100,000 program/erase cycles · > 20 years data retention |

---

## 4. Memory Organization

NOR Flash memory is structured in four nested power-of-two levels because read, program, and erase operations act at different physical granularities:

| Level | Count | Size | Address Field | Primary Operation |
|---|---|---|---|---|
| Block | 256 | 64 KB | `A[23:16]` | `BLOCK_ERASE` (`0xD8`) |
| Sector | 16 per block (4,096 total) | 4 KB | `A[15:12]` | `SECTOR_ERASE` (`0x20`) |
| Page | 16 per sector (65,536 total) | 256 B | `A[11:8]` | `PAGE_PROGRAM` (`0x02`) |
| Byte | 256 per page | 1 B | `A[7:0]` | `READ` (`0x03`) / `FAST_READ` (`0x0B`) |

![Memory hierarchy](../../diagrams/protocol/memory_hierarchy.svg)

*Figure 1 — Hierarchical organization of a 128 Mbit SPI NOR Flash (256 × 16 × 16 × 256 = 16,777,216 bytes).*

Key physical asymmetry of NOR Flash:
- **Erase** sets every bit in an entire sector (4 KB), block (64 KB), or chip to `1` (`0xFF`).
- **Program** can only clear bits from `1` to `0`, and operates within a single 256-byte page buffer.
- **Read** streams sequentially from any byte address and automatically increments across page, sector, and block boundaries.

---

## 5. Address Decomposition

Every addressed command transmits a 24-bit byte address `A[23:0]` MSB-first across three bytes. The device decodes the bit fields directly according to the hierarchy in Section 4:

![Address decomposition](../../diagrams/protocol/address_decomposition.svg)

*Figure 2 — Bit-field mapping of the 24-bit Flash address `A[23:0]`.*

Three boundary rules govern valid accesses:

1. **Page wrap on program:** `A[7:0]` selects the starting byte inside a 256-byte page. If a `PAGE_PROGRAM` transfers bytes past offset `0xFF`, the internal address counter wraps to `0x00` **within the same page**, silently overwriting the beginning of that page. Multi-page writes must be split at page boundaries.
2. **Sector erase alignment:** `SECTOR_ERASE` (`0x20`) erases the entire 4 KB sector containing `A[23:12]`; bits `A[11:0]` are ignored by the Flash.
3. **Block erase alignment:** `BLOCK_ERASE` (`0xD8`) erases the entire 64 KB block containing `A[23:16]`; bits `A[15:0]` are ignored by the Flash.

---

## 6. IC Pinout

The reference device uses an 8-pin SOIC-208 package. Under Standard SPI, four pins carry the bus signals while write-protect and hold functions are disabled by tying `WP#` and `HOLD#` high to 3.3 V:

| Pin | Name | Direction | Standard SPI Role |
|---|---|---|---|
| 1 | `CS#` | Input (FPGA → Flash) | Active-low chip select |
| 2 | `DO` (`IO1`) | Output (Flash → FPGA) | Serial data out (`MISO`) |
| 3 | `WP#` (`IO2`) | Input | Write protect — tied to `VCC` (disabled) |
| 4 | `GND` | Power | Common ground |
| 5 | `DI` (`IO0`) | Input (FPGA → Flash) | Serial data in (`MOSI`) |
| 6 | `CLK` | Input (FPGA → Flash) | Serial clock (`SCLK`) |
| 7 | `HOLD#` (`IO3`) | Input | Hold / pause — tied to `VCC` (disabled) |
| 8 | `VCC` | Power | 3.3 V supply |

For the four-wire bus topology and FPGA signal mapping, see [`spi_protocol.md` §3](spi_protocol.md#3-bus-signals-and-physical-connection).

---

## 7. AC Timing Parameters

Values from the Winbond W25Q128JV datasheet (Rev. E, §9.6, AC Electrical Characteristics at 3.0 V – 3.6 V):

| Symbol | Parameter | Min | Typ | Max | Unit |
|---|---|---|---|---|---|
| $f_R$ | Clock frequency — `READ` (`0x03`) | DC | — | 50 | MHz |
| $f_C$ | Clock frequency — `FAST_READ` (`0x0B`) & other commands | DC | — | 133 | MHz |
| $t_{SHSL2}$ | `CS#` deselect high time after program/erase | 50 | — | — | ns |
| $t_{PUW}$ | Power-up delay before first write/erase | 5 | — | — | ms |
| $t_{PP}$ | Page Program time (up to 256 B) | — | 0.7 | 3 | ms |
| $t_{SE}$ | Sector Erase time (4 KB) | — | 45 | 400 | ms |
| $t_{BE}$ | Block Erase time (64 KB) | — | 150 | 2,000 | ms |
| $t_{CE}$ | Chip Erase time (16 MiB) | — | 20 | 100 | s |

**Timing implications for the controller and driver:**
- **Internal busy window:** Once `CS#` rises after a program or erase command, the Flash executes an internal write cycle lasting from milliseconds (`t_PP`, `t_SE`) up to seconds (`t_BE`, `t_CE`) while asserting its internal `WIP`/`BUSY` bit. Completion must be verified by polling Status Register 1 (`RDSR1`) rather than assuming fixed delays.
- **Minimum `CS#` high pulse:** Consecutive transactions must keep `CS#` high for at least $t_{SHSL2} \ge 50\text{ ns}$ so the Flash reliably latches command completion.

---

## 8. Device Identification (JEDEC ID)

JEDEC-compliant SPI NOR Flash chips respond to the `RDID` (`0x9F`) instruction with three fixed identification bytes (datasheet §8.2.27):

| Byte | Value | Meaning |
|---|---|---|
| Byte 0 — Manufacturer ID | `0xEF` | Winbond |
| Byte 1 — Memory Type | `0x40` | SPI NOR, 3.3 V |
| Byte 2 — Capacity | `0x18` | 128 Mbit (16 MiB) |

Because the controller targets the 128 Mbit device class rather than one vendor, runtime logic does not depend on this ID. However, reading `0x9F` is a safe, non-destructive sanity check during FPGA hardware bring-up.

---

## 9. Hardware Constraints for Controller Design

The table below summarizes every device-level fact from this document that directly constrains the controller's block architecture:

| Device Property | Constraint on Hardware Architecture |
|---|---|
| 16 MiB capacity | Address path must store and shift **24 bits** (3 bytes, MSB-first). |
| 256-byte page buffer | Write transfers cannot exceed 256 bytes per `PAGE_PROGRAM` without wrapping. |
| 4 KB / 64 KB erase granularity | Erase commands carry a 24-bit address (except `CHIP_ERASE`) and 0 data bytes. |
| `WIP` / `WEL` internal state | Controller must support issuing `WREN` and reading Status Register 1 (`RDSR1`). |
| $f_R \le 50\text{ MHz}$ | Generated `SCLK` must be bounded below 50 MHz for standard `READ`. |
| $t_{SHSL2} \ge 50\text{ ns}$ | Controller must maintain a valid `CS#` high idle gap between transactions. |
| 4-wire Standard SPI (`WP#`, `HOLD#` tied high) | Only `SCLK`, `MOSI`, `MISO`, and `CS#` are driven/sampled by the RTL. |

---

[← Specification index](README.md) · [Next: SPI Protocol →](spi_protocol.md)

*Authors: @camahechag, @jcanizalez16, @edfrancos*
