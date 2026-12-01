# SoC Bus Interface & Address Spaces

[← Back to Specification index](README.md) · [← Back to project README](../../README.md)

## Contents

1. [Purpose](#1-purpose)
2. [Shared SoC Memory Map](#2-shared-soc-memory-map)
3. [Two-Channel Communication Architecture](#3-two-channel-communication-architecture)
4. [Memory-Mapped Registers & Status Flags](#4-memory-mapped-registers--status-flags)
5. [The Four Address Spaces (and SPI Opcodes)](#5-the-four-address-spaces-and-spi-opcodes)

---

## 1. Purpose

The SPI-Flash Controller bridges **two independent communication channels**:

- **Channel 1 (SoC MMIO Bus — parallel, inside the FPGA):** connects the FemtoRV32 (`RV32I`) processor to the controller through the shared SoC address decoder and read multiplexer.
- **Channel 2 (Standard SPI — serial, 4 physical wires):** connects the controller to the external SPI NOR Flash chip ([`spi_protocol.md`](spi_protocol.md) and [`flash_commands.md`](flash_commands.md)).

This document specifies **Channel 1** and explicitly separates the four distinct types of addresses that appear across the system, providing the foundation needed to read the hardware/software flowcharts in [`operation_flow.md`](operation_flow.md).

---

## 2. Shared SoC Memory Map

All course peripherals attach to the FemtoRV32 data bus using the same port contract (`d_in`, `cs`, `addr`, `rd`, `wr`, `d_out`). The SoC address decoder inspects the upper bits of `mem_addr` to assert a single chip-select line (`cs0`–`cs9`), and a bus multiplexer selects the active peripheral's `d_out` onto `mem_rdata`:

| Address Range | Select | Peripheral | RTL Target |
|---|---|---|---|
| `0x000000 – 0x3FFFFF` | `cs0` | BRAM (boot / firmware) | `cores/bram/bram.v` |
| `0x400000 – 0x40FFFF` | `cs1` | UART (debug) | `cores/uart/perip_uart.v` |
| `0x410000 – 0x41FFFF` | `cs2` | SPI-RAM | `cores/spiram/perip_spiram.v` |
| **`0x420000 – 0x42FFFF`** | **`cs3` (`CSC`)** | **SPI-Flash (this peripheral)** | **`cores/spi_flash/perip_spiflash.v`** |
| `0x430000 – 0x43FFFF` | `cs4` | PS/2 Keyboard | `cores/ps2_keyboard/perip_ps2kbd.v` |
| `0x440000 – 0x44FFFF` | `cs5` | PS/2 Mouse | `cores/ps2_mouse/perip_ps2mouse.v` |
| `0x450000 – 0x45FFFF` | `cs6` | NES Controller | `cores/nes_ctrl/perip_nes.v` |
| `0x460000 – 0x46FFFF` | `cs7` | I2C (EEPROM / scores) | `cores/i2c/perip_i2c.v` |
| `0x470000 – 0x47FFFF` | `cs8` | I2S (Audio) | `cores/i2s/perip_i2s.v` |
| `0x480000 – 0x4FFFFF` | `cs9` | Display (framebuffer, 512 KB) | `cores/display/perip_display.v` |

---

## 3. Two-Channel Communication Architecture

Figure 1 shows how a single C memory access on Channel 1 propagates through the address decoder and read MUX into the controller's internal registers, and how the controller translates it into a serial SPI transaction on Channel 2:

![Two-channel communication architecture](../../diagrams/architecture/soc_communication.svg)

*Figure 1 — End-to-end communication between the FemtoRV32 CPU, SoC Address Decoder/MUX, SPI-Flash Controller, and external W25Q128JV Flash across Channel 1 (parallel MMIO) and Channel 2 (serial SPI).*

### Channel 1 Bus Signal Summary

| SoC Signal | Peripheral Port | Direction | Role |
|---|---|---|---|
| `mem_addr` | Decoder → `CSC` (`cs3`), `addr` | CPU → Decoder → Peripheral | Upper bits (`0x42xxxx`) assert `CSC = 1`; lower bits select the internal register offset (`addr`). |
| `mem_wdata` | `d_in[31:0]` | CPU → Peripheral | 32-bit write payload (configuration parameters, 24-bit Flash addresses, command triggers, or write data). |
| `wr` | `wr` | CPU → Peripheral | Write strobe (`1` = write `d_in` into the register selected by `addr`). |
| `rd` | `rd` | CPU → Peripheral | Read strobe (`1` = drive the register or status flag selected by `addr` onto `d_out`). |
| `mem_rdata` | `d_out[31:0]` → MUX | Peripheral → MUX → CPU | 32-bit read data or 1-bit status flag; routed to the CPU when `CSC = 1`. |

> [!NOTE]
> `mem_wdata`, `wr`, and `rd` are wired in parallel to all peripherals on the SoC bus, but the SPI-Flash Controller **ignores them whenever `CSC = 0`**. Only accesses inside `0x420000–0x42FFFF` assert `CSC = 1`.

---

## 4. Memory-Mapped Registers & Status Flags

Inside the peripheral, software-visible storage and control points are implemented as **Memory-Mapped Control and Status Registers (CSRs)** — also called **MMIO registers** — each identified by a **register offset (`addr`)** relative to **base address** `0x420000`:

- **Control / Data Registers** accept commands, configuration parameters, or exchange 32-bit data words (for example, writing `0x420018` on the CPU bus asserts `CSC = 1` with `addr = 0x0018` to load `START_ADDR`).
- **Status Flag Registers** are read-only 1-bit flags (`WORD_RDY` at `0x001C`, `LAST` at `0x0024`, `BUSY` at `0x0030`, `ERR` at `0x0038`) exposed on `d_out` (1-cycle synchronous read when `CSC = 1` and `rd = 1`), allowing C firmware to poll transfer progress non-destructively at any time.

### Master Peripheral Register Offset Table

| Offset (`addr`) | CPU Address | Name | Access (`CSC = 1`) | Flow(s) | Function |
|---|---|---|---|---|---|
| `0x0004` | `0x420004` | `CLK_DIV_CFG` | Write (CPU → Ctrl) | All | Set 8-bit `CLK_DIV` (`d_in[7:0]`, reset `8'd0`; `f_SCLK = f_sys / (2*(CLK_DIV+1))`; ignored when `BUSY = 1`) |
| `0x0008` | `0x420008` | `WRITE_CMD` | Write (CPU → Ctrl) | `WRITE` | Trigger `PAGE_PROGRAM` (`WREN 0x06` → `0x02 + START_ADDR` → data → `RDSR1 0x05`) |
| `0x000C` | `0x42000C` | `FAST_READ_CMD` | Write (CPU → Ctrl) | `FAST_READ` | Trigger `FAST_READ` (`0x0B`, + 8 dummy cycles) |
| `0x0010` | `0x420010` | `READ_CMD` | Write (CPU → Ctrl) | `READ` | Trigger `READ` (`0x03`) transaction |
| `0x0014` | `0x420014` | `END_ADDR` | Write (CPU → Ctrl) | `READ`, `FAST_READ`, `WRITE` | Store inclusive 24-bit end address |
| `0x0018` | `0x420018` | `START_ADDR` | Write (CPU → Ctrl) | All (`READ`, `FAST_READ`, `WRITE`, `ERASE`) | Store 24-bit start / write / erase address (ignored by `0x0044` Chip Erase) |
| `0x001C` | `0x42001C` | `STAT_RDY` / `DATA_REQ` | Read (Ctrl → CPU) | `READ`, `FAST_READ`, `WRITE` | `READ`/`FAST_READ`: `WORD_RDY` (32-bit RX word ready); `WRITE`: `DATA_REQ` (request next 32-bit TX word) |
| `0x0020` | `0x420020` | `RX_DATA` | Read (Ctrl → CPU) | `READ`, `FAST_READ` | Read intermediate 32-bit word and resume `SCLK` |
| `0x0024` | `0x420024` | `STAT_LAST` | Read (Ctrl → CPU) | `READ`, `FAST_READ` | Status flag `LAST` — final word ready (`CS# = 1`) |
| `0x0028` | `0x420028` | `VALID_BYTES` | Read (Ctrl → CPU) | `READ`, `FAST_READ` | Number of valid bytes in the final word (`1..4`) |
| `0x002C` | `0x42002C` | `RX_LAST` | Read (Ctrl → CPU) | `READ`, `FAST_READ` | Read final word and reset controller to Idle |
| `0x0030` | `0x420030` | `STAT_BUSY` | Read (Ctrl → CPU) | All | Status flag `BUSY` — transaction in progress (`0` on completion or error) |
| `0x0034` | `0x420034` | `TX_DATA` | Write (CPU → Ctrl) | `WRITE` | Write next 32-bit big-endian payload word (`[31:24]` first) and clear `DATA_REQ` |
| `0x0038` | `0x420038` | `STAT_ERR` | Read (Ctrl → CPU) | All | Status flag `ERR` — invalid range/page-boundary request or `WIP = 1` timeout |
| `0x003C` | `0x42003C` | `SECTOR_ERASE_CMD` | Write (CPU → Ctrl) | `ERASE` | Trigger 4 KB Sector Erase (`WREN 0x06` → `0x20 + START_ADDR` → `RDSR1`) |
| `0x0040` | `0x420040` | `BLOCK_ERASE_CMD` | Write (CPU → Ctrl) | `ERASE` | Trigger 64 KB Block Erase (`WREN 0x06` → `0xD8 + START_ADDR` → `RDSR1`) |
| `0x0044` | `0x420044` | `CHIP_ERASE_CMD` | Write (CPU → Ctrl) | `ERASE` | Trigger 16 MiB Chip Erase (`WREN 0x06` → `0xC7` → `RDSR1`) |

> **Frozen G0/G1 offset registry:** This table is the single source of truth for every register offset across `READ`, `FAST_READ`, `WRITE`, `ERASE`, [`csr_interface.md`](csr_interface.md), [`02_architecture.md`](../02_architecture.md), and [`03_design.md`](../03_design.md).

---

## 5. The Four Address Spaces (and SPI Opcodes)

Because four distinct kinds of addresses coexist in the same transaction, every diagram in this specification distinguishes them explicitly using the callouts shown in Figure 1:

| Callout | Address / Code Type | Example | Scope & Path | Role |
|---|---|---|---|---|
| **①** | **Instruction Address (`PC`)** | `0x00000100` | Internal to CPU (`BRAM`) | Selects the next RV32I instruction to execute; never reaches the peripheral. |
| **②** | **SoC Bus Address (`mem_addr`)** | `0x420018` | CPU → Address Decoder | Upper bits (`0x42`) assert `CSC = 1` (`cs3`); lower bits pass through as the register offset. |
| **③** | **Register Offset (`addr`)** | `0x0018`, `0x0030` | Decoder → Peripheral | Selects which internal MMIO register or status flag is written or read inside the controller. |
| **④** | **External Flash Address** | `start_addr`, `end_addr` (24-bit) | CPU (`d_in`) → Controller → Flash (`MOSI`) | Travels as **data** on Channel 1, then shifts out over `MOSI` on Channel 2 when required by the command to address bytes inside the 16 MiB Flash. |
| **★** | **SPI Command Opcode** | `0x03`, `0x0B`, `0x02`, `0x20` | Controller → Flash (`MOSI`) | 8-bit Flash instruction byte shifted ahead of the 24-bit Flash address ([`flash_commands.md`](flash_commands.md)). |

---

[← Previous: Flash Command Set](flash_commands.md) · [↑ Specification index](README.md) · [Next: Operation Flow →](operation_flow.md)

*Authors: @camahechag, @jcanizalez16, @edfrancos*
