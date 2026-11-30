---
name: architecture-design
description: >-
  [Design] Defines hardware block decomposition, SoC MMIO and SPI interface contracts,
  CSR maps, clock/reset rules, buffering strategies, and module responsibilities for
  Gate G1 (and reference contracts for G6/G7). Use when designing docs/02_architecture.md
  or reconciling CSR/peripheral boundaries.
---

# Architecture Design (`architecture-design`)

## Purpose & Scope

Capability family: **Design** (primary for Gate **G1 — Architecture**; interface contract reference for **G6 — Firmware** and **G7 — Integration**). Defines **how** the SPI-Flash Controller is decomposed into hardware blocks, internal and external interface contracts, the consolidated CSR map, clock/reset discipline, buffering strategy, and resource constraints prior to detailed design.

## Required Inputs

1. `docs/01_specification/requirements.md` (`G0` normalized `RF`/`RNF` catalog and resolved/logged conflicts).
2. `docs/01_specification/soc_bus_interface.md` (FemtoRV32 SoC MMIO bus contract).
3. `docs/01_specification/csr_interface.md` and `docs/01_specification/operation_flow.md`.
4. `docs/01_specification/spi_protocol.md` and `docs/01_specification/flash_commands.md`.
5. `docs/02_architecture.md` (existing chapter template or draft).

## Step-by-Step Methodology

1. **System Boundaries & External Contracts**:
   - Lock Channel 1 (SoC MMIO `0x420000–0x42FFFF`, `cs3`/`CSC`, `clk`, `rst`, `d_in[31:0]`, `addr`, `rd`, `wr`, `d_out[31:0]`, zero changes to FemtoRV32 or address decoder per `RNF-05`).
   - Lock Channel 2 (4-wire Standard SPI Mode 0: `SCLK`, `MOSI`, `MISO`, `CS#`; no Dual/Quad SPI per `RNF-07`).
2. **Block Decomposition & Responsibility Partitioning (`RNF-10`)**:
   - Partition cleanly into at least: CSR/MMIO decode block, data buffering/word-assembly block (TX/RX FIFOs or staging registers per reconciled spec), transaction controller (`spi_flash_ctrl`), and bit-level SPI engine (`spi_master`), wrapped by `perip_spiflash`.
   - Assign mutually exclusive responsibilities to eliminate duplicated state or shift logic.
3. **Internal Interface Contracts**:
   - Define every inter-block signal: name, direction, bit-width, active polarity, clock domain (`clk`), and handshake semantics (e.g., `start`/`busy`/`done`, `tx_valid`/`tx_ready`, `rx_valid`).
4. **Consolidated CSR Register Map & Access Semantics**:
   - Specify every register/offset relative to `0x420000`: offset, name, bitfields, reset value, access type (`R`, `W`, `RW`, `RC`/`W1C`), and side effects (transaction launch, clear-on-read flags, idle-ignore rules when `CSC=0` per `RF-02`).
   - Enforce `RNF-08`: at most one registered stage on the `cs` → `d_out` read path.
5. **Buffering, Backpressure & Error Handling Strategy**:
   - Explain how rate mismatch between the SoC bus and `SCLK` is handled without byte loss or corruption (e.g., `SCLK` stall on `WORD_RDY` or TX/RX FIFO depth, overrun/underrun detection, and `STATUS.ERR` reporting).
6. **Clock, Reset & Resource Constraints**:
   - Enforce single clock `clk`, asynchronous active-high `rst` (`RNF-03`), safe reset levels (`CS#=1, SCLK=0, MOSI=0` per `RNF-12`), and FPGA area budget (`<= 500 LUTs` per `RNF-11`).

## Mandatory Outputs & Format

Produce or update `docs/02_architecture.md` (and reconcile `csr_interface.md` / `soc_bus_interface.md` when needed) with:

1. **Block Decomposition Table & Diagram** (`diagrams/architecture/`, following `svg-diagram-style`): block name, target RTL module, single responsibility, and mapped `RF`/`RNF` IDs.
2. **External & Internal Interface Tables**: `Signal | Source | Destination | Width | Polarity | Timing / Handshake`.
3. **Consolidated CSR Register Map**: `Offset | CPU Addr | Name | Access | Reset | Bitfields | Side Effects`.
4. **Clock, Reset, Buffering & Resource Budget Section**: explicit justification for `RNF-03`, `RNF-08`, `RNF-11`, `RNF-12`.
5. **Non-Modification & Out-of-Scope Boundaries** (`RNF-05`, `RNF-07`).

## Quality & Validation Criteria

- Every inter-block signal has a single driver, explicit width, and unambiguous handshake.
- Zero unresolved CSR offset or flag conflicts remain between `docs/02_architecture.md` and `docs/01_specification/`.
- Satisfies `RNF-10` (clean separation of `spi_master` and `spi_flash_ctrl`) and `RNF-08` (no deep combinational `d_out` paths).
- Buffering/stall mechanism prevents data loss across supported `CLK_DIV` frequencies.

## Constraints & Anti-Patterns

- **Forbidden**: Using `SCLK` or any derived clock to clock internal flip-flops.
- **Forbidden**: Adding Dual/Quad SPI, DMA, or IRQ logic outside approved scope.
- **Anti-Pattern**: Changing CSR offsets in `02_architecture.md` without updating and logging reconciliation against `01_specification/`.
