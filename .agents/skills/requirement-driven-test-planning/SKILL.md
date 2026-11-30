---
name: requirement-driven-test-planning
description: >-
  [Verification] Creates requirement-driven verification plans and self-checking
  Verilog-2001 testbenches covering all 11 SPI Flash commands, boundary cases, error
  paths, and coverage metrics for Gate G5. Use when authoring docs/04_verification.md
  or rtl/*_tb.v.
---

# Requirement-Driven Test Planning (`requirement-driven-test-planning`)

## Purpose & Scope

Capability family: **Verification** (Gate **G5 — Verification**). Establishes a deterministic methodology to derive verification plans and self-checking Verilog-2001 testbenches directly from `RF-01..RF-30` and `RNF-01..RNF-12`, ensuring full functional coverage of all 11 Flash commands, boundary values, and error paths.

## Required Inputs

1. `docs/01_specification/requirements.md` (acceptance criteria §6.2 and traceability §5).
2. `docs/01_specification/flash_commands.md` and `references/spi_flash/` (expected W25Q128JV behavior).
3. `docs/02_architecture.md`, `docs/03_design.md`, and reviewed RTL modules in `rtl/*.v` (`G4` passed).
4. `rtl/Makefile`.

## Step-by-Step Methodology

1. **Requirement-to-Test Matrix**:
   - Map every simulation-verifiable `RF` and `RNF` to at least one test case specifying stimulus, precondition, and pass/fail oracle.
2. **Mandatory Command, Boundary & Negative Coverage**:
   - **All 11 SPI Flash Commands (`RNF-09`)**: `WREN (06h)`, `WRDI (04h)`, `RDSR1 (05h)`, `RDSR2 (35h)`, `WRSR (01h)`, `READ (03h)`, `FAST_READ (0Bh)` (verifying the 8-clock dummy byte), `PAGE_PROGRAM (02h)`, `SECTOR_ERASE (20h)`, `BLOCK_ERASE (D8h)`, `CHIP_ERASE (C7h)`.
   - **Boundary & Negative Cases**:
     - `LEN = 1` and `LEN = 256` (plus `LEN = 0` / `>256` boundary behavior per `RF-06`).
     - `CLK_DIV` at minimum (`0`) and maximum supported values (`RF-08`).
     - Write to `DATA` when TX FIFO is full → ignored + `STATUS.ERR` (`RF-28`).
     - Read from `DATA` when RX FIFO is empty → `0x00000000` + `STATUS.ERR` (`RF-29`).
     - `STATUS.DONE` clear-on-read behavior (`RF-23`) and `WIP`/`WEL` mirroring from `RDSR1` (`RF-25`).
     - Bus isolation when `cs = 0` (`RF-02`): writes ignored and `d_out` driven to zero/safe idle.
     - Reset idle levels (`CS#=1, SCLK=0, MOSI=0` per `RNF-12`) and mid-transaction reset recovery.
     - Wire-level SPI Mode 0 protocol checks (`SCLK` idle low, sample on rising edge, shift on falling edge, byte-boundary `CS#` deassertion).
3. **Behavioral SPI Flash Slave Model**:
   - Implement a Verilog-2001 SPI Mode 0 Flash slave model that checks `CPOL=0/CPHA=0`, validates received opcodes, 24-bit addresses, `FAST_READ` dummy byte, `WEL`/`WIP` rules, backing memory array, and drives `MISO` accurately.
4. **Self-Checking Execution & Watchdog**:
   - Every testbench must automatically compare MMIO outputs (`d_out`, `STATUS`, `DATA`) and SPI pins (`CS#`, `SCLK`, `MOSI`, `MISO`) against expected values, track `pass_count` / `fail_count`, enforce a simulation timeout watchdog, and exit non-zero (`$fatal` or non-zero failure path) if `fail_count > 0`.

## Mandatory Outputs & Format

Produce or update `docs/04_verification.md`, `rtl/*_tb.v`, and `rtl/waves/*.gtkw` containing:

1. **Verification Plan & Requirement Coverage Matrix**:
   - Columns: `Test ID | Objective | Covered RF/RNF | Stimulus / Precondition | Acceptance Oracle | Testbench File`.
2. **Self-Checking Verilog-2001 Testbench(es)** runnable via `make sim`.
3. **Functional Coverage Summary**:
   - Explicit status for all 11 commands, error/negative scenarios, `LEN`/`CLK_DIV` boundaries, and Mode 0 protocol checks.

## Quality & Validation Criteria

- Zero tests rely on manual waveform inspection to determine pass/fail (`RNF-04`).
- Any assertion failure increments `fail_count` and causes `make sim` to fail with a non-zero exit status.
- Both MMIO bus behavior and physical SPI wire transactions are verified.
- 100% of `requirements.md` §6.2 implementation acceptance criteria are covered.

## Constraints & Anti-Patterns

- **Forbidden**: Writing smoke-only testbenches that dump `.vcd` waveforms without automated assertions.
- **Forbidden**: Using SystemVerilog constructs inside `rtl/*_tb.v`; keep full `iverilog -g2001` compatibility.
- **Anti-Pattern**: Checking `READ` data against an internal TB array without verifying that `MOSI` actually shifted opcode `03h` and the 24-bit address MSB-first.
