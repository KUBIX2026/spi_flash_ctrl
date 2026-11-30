# 01 — Specification

[← Back to project README](../../README.md)

This chapter establishes the technical foundation of the SPI-Flash Controller. It is organized in two parts:

- **Part A (Hardware, Protocol & SoC Bus Baseline — ✅ Complete):** defines the external Flash memory device, **Channel 2** (Standard SPI Mode 0 and command frames), and **Channel 1** (FemtoRV32 SoC MMIO bus, address decoding, and address-space separation). These four documents establish both external boundaries of the controller.
- **Part B (Operation Flows, Requirements & CSR Map — ✅ Complete):** derives hardware/software flowcharts, formal requirements, and the frozen CSR register map directly from the command architectures (`READ 0x03`, `FAST_READ 0x0B`, `WRITE 0x02`, and `ERASE 0x20/0xD8/0xC7`).

---

## Contents

### Part A — Device, Protocol & Bus Baseline (Stable)

| # | Document | Scope | Status |
|---|---|---|---|
| 1 | [flash_memory.md](flash_memory.md) | Target device class, W25Q128JV reference, memory geometry, SOIC-8 pinout, AC timings, JEDEC ID | ✅ Complete |
| 2 | [spi_protocol.md](spi_protocol.md) | Channel 2: Standard SPI 4-wire bus, FPGA↔Flash wiring, Mode 0 timing, generic transaction envelope | ✅ Complete |
| 3 | [flash_commands.md](flash_commands.md) | Channel 2: Supported command set (11 commands), structural grouping, wire sequences, frame tables, waveforms | ✅ Complete |
| 4 | [soc_bus_interface.md](soc_bus_interface.md) | Channel 1: SoC memory map, CPU↔Decoder/MUX↔Peripheral signaling, MMIO registers/flags, 4 address spaces | ✅ Complete |

### Part B — Controller Flows, Requirements & CSR Contract

| # | Document | Scope | Status |
|---|---|---|---|
| 5 | [operation_flow.md](operation_flow.md) | Hardware/software operation flowcharts (`READ`, `FAST_READ`, `WRITE`, `ERASE`) | ✅ Complete |
| 6 | [requirements.md](requirements.md) | Functional and non-functional requirements + traceability matrix | ✅ Complete |
| 7 | [csr_interface.md](csr_interface.md) | Consolidated memory-mapped CSR register map and C programming model | ✅ Complete |

---

## Reading Order

Each document builds strictly on the preceding one without duplicating its definitions:

1. **[`flash_memory.md`](flash_memory.md)** — *What chip are we talking to?* (organization, addressing rules, pinout, and AC timing limits).
2. **[`spi_protocol.md`](spi_protocol.md)** — *How does Channel 2 work?* (4-wire SPI signals, Mode 0 clock edges, and frame envelope).
3. **[`flash_commands.md`](flash_commands.md)** — *What byte sequences travel over Channel 2?* (opcodes `0x01`–`0xD8`, command groups, frames, and waveforms).
4. **[`soc_bus_interface.md`](soc_bus_interface.md)** — *How does Channel 1 work?* (SoC memory map, CPU bus signals, decoder/MUX selection, MMIO registers, and the 4 address spaces).
5. **[`operation_flow.md`](operation_flow.md)** — *How do Channel 1 and Channel 2 work together in each operation?*
6. **[`requirements.md`](requirements.md)** — *What must the controller guarantee?* (`RF`/`RNF` baseline and traceability).
7. **[`csr_interface.md`](csr_interface.md)** — *What exactly does firmware see?* (frozen CSR map and C sequences).

---

## Diagrams in This Chapter

All engineering diagrams are original SVGs editable in draw.io, stored under [`diagrams/protocol/`](../../diagrams/protocol/), [`diagrams/architecture/`](../../diagrams/architecture/), and [`diagrams/design/`](../../diagrams/design/).

| Figure | File | Document |
|---|---|---|
| Memory hierarchy | [`memory_hierarchy.svg`](../../diagrams/protocol/memory_hierarchy.svg) | [`flash_memory.md`](flash_memory.md#4-memory-organization) |
| Address decomposition | [`address_decomposition.svg`](../../diagrams/protocol/address_decomposition.svg) | [`flash_memory.md`](flash_memory.md#5-address-decomposition) |
| FPGA ↔ Flash physical connection | [`connection_fpga_flash.svg`](../../diagrams/protocol/connection_fpga_flash.svg) | [`spi_protocol.md`](spi_protocol.md#3-bus-signals-and-physical-connection) |
| SPI Mode 0 bit timing | [`spi_mode0_timing.svg`](../../diagrams/protocol/spi_mode0_timing.svg) | [`spi_protocol.md`](spi_protocol.md#5-mode-0-timing-in-detail) |
| `WREN` (`0x06`) waveform | [`waveform_wren.svg`](../../diagrams/protocol/waveform_wren.svg) | [`flash_commands.md`](flash_commands.md#41-write-enable--wren-0x06) |
| `WRDI` (`0x04`) waveform | [`waveform_wrdi.svg`](../../diagrams/protocol/waveform_wrdi.svg) | [`flash_commands.md`](flash_commands.md#42-write-disable--wrdi-0x04) |
| `RDSR1` (`0x05`) waveform | [`waveform_rdsr1.svg`](../../diagrams/protocol/waveform_rdsr1.svg) | [`flash_commands.md`](flash_commands.md#43-read-status-register-1--rdsr1-0x05) |
| `RDSR2` (`0x35`) waveform | [`waveform_rdsr2.svg`](../../diagrams/protocol/waveform_rdsr2.svg) | [`flash_commands.md`](flash_commands.md#44-read-status-register-2--rdsr2-0x35) |
| `WRSR` (`0x01`) waveform | [`waveform_wrsr.svg`](../../diagrams/protocol/waveform_wrsr.svg) | [`flash_commands.md`](flash_commands.md#45-write-status-register--wrsr-0x01) |
| `READ` (`0x03`) waveform | [`waveform_read.svg`](../../diagrams/protocol/waveform_read.svg) | [`flash_commands.md`](flash_commands.md#51-read-data--read-0x03) |
| `FAST_READ` (`0x0B`) waveform | [`waveform_fast_read.svg`](../../diagrams/protocol/waveform_fast_read.svg) | [`flash_commands.md`](flash_commands.md#52-fast-read--fast_read-0x0b) |
| `PAGE_PROGRAM` (`0x02`) waveform | [`waveform_page_program.svg`](../../diagrams/protocol/waveform_page_program.svg) | [`flash_commands.md`](flash_commands.md#61-page-program--page_program-0x02) |
| `SECTOR_ERASE` (`0x20`) waveform | [`waveform_sector_erase.svg`](../../diagrams/protocol/waveform_sector_erase.svg) | [`flash_commands.md`](flash_commands.md#62-sector-erase--sector_erase-0x20) |
| `BLOCK_ERASE` (`0xD8`) waveform | [`waveform_block_erase.svg`](../../diagrams/protocol/waveform_block_erase.svg) | [`flash_commands.md`](flash_commands.md#63-block-erase--block_erase-0xd8) |
| `CHIP_ERASE` (`0xC7`) waveform | [`waveform_chip_erase.svg`](../../diagrams/protocol/waveform_chip_erase.svg) | [`flash_commands.md`](flash_commands.md#64-chip-erase--chip_erase-0xc7) |
| Two-channel SoC communication | [`soc_communication.svg`](../../diagrams/architecture/soc_communication.svg) | [`soc_bus_interface.md`](soc_bus_interface.md#3-two-channel-communication-architecture) |
| `READ` (`0x03`) operation flowchart | [`flow_read.svg`](../../diagrams/design/flow_read.svg) | [`operation_flow.md`](operation_flow.md#1-read-operation-0x03) |
| `FAST_READ` (`0x0B`) operation flowchart | [`flow_fast_read.svg`](../../diagrams/design/flow_fast_read.svg) | [`operation_flow.md`](operation_flow.md#2-fast_read-operation-0x0b) |
| `WRITE` (`0x02`) flowchart | [`flow_write.svg`](../../diagrams/design/flow_write.svg) | [`operation_flow.md`](operation_flow.md#3-write-operation-0x02) |
| `ERASE` (`0x20`/`0xD8`/`0xC7`) flowchart | [`flow_erase.svg`](../../diagrams/design/flow_erase.svg) | [`operation_flow.md`](operation_flow.md#4-erase-operations-0x20--0xd8--0xc7) |

---

## Checkpoint 1 Progress

- [x] Target Flash device specification (`flash_memory.md`)
- [x] Channel 2: SPI Mode 0 protocol specification (`spi_protocol.md`)
- [x] Channel 2: Command set, frames, and waveforms (`flash_commands.md`)
- [x] Channel 1: SoC bus interface & address spaces (`soc_bus_interface.md`)
- [x] `READ` (`0x03`), `FAST_READ` (`0x0B`), `WRITE` (`0x02`), and `ERASE` (`0x20`/`0xD8`/`0xC7`) flowcharts (`operation_flow.md`)
- [x] Finalized requirements and consolidated CSR register map (`requirements.md`, `csr_interface.md`)

---

## Next

[← Project README](../../README.md) · [Next: 01.1 — Target Flash Device →](flash_memory.md)
