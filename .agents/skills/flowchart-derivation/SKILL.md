---
name: flowchart-derivation
description: >-
  [Design] Derives per-operation flowcharts, control algorithms, error paths, safe
  recovery, and explicit hardware/software splits for Gate G2 (and SW sequence alignment
  at G6). Use when authoring docs/01_specification/operation_flow.md or flowchart
  sections of docs/03_design.md.
---

# Flowchart Derivation (`flowchart-derivation`)

## Purpose & Scope

Capability family: **Design** (primary for Gate **G2 — Algorithms**; SW sequence reference at **G6 — Firmware**). Translates command specifications and architectural contracts into unambiguous per-operation algorithms and flowcharts covering all 11 Flash commands, error paths, safe recovery, and explicit hardware/software partitioning.

## Required Inputs

1. `docs/01_specification/flash_commands.md` and `references/spi_flash/` (opcodes, dummy cycles, `CS#` byte-boundary rules).
2. `docs/01_specification/csr_interface.md` and `docs/01_specification/soc_bus_interface.md`.
3. `docs/02_architecture.md` (approved G1 blocks, CSR map, buffers, and handshakes).
4. `docs/01_specification/operation_flow.md` (existing flowcharts, if any).

## Step-by-Step Methodology

1. **Command Family Grouping**: Group all 11 supported SPI Flash commands by wire frame:
   - Opcode only (1 byte): `WREN (06h)`, `WRDI (04h)`, `CHIP_ERASE (C7h)`.
   - Opcode + 1 status byte: `RDSR1 (05h)` (RX), `RDSR2 (35h)` (RX), `WRSR (01h)` (TX).
   - Opcode + 24-bit address: `SECTOR_ERASE (20h)`, `BLOCK_ERASE (D8h)`.
   - Opcode + 24-bit address + payload stream: `READ (03h)`, `FAST_READ (0Bh)` (+ 1 dummy byte / 8 clocks), `PAGE_PROGRAM (02h)`.
2. **Explicit HW / SW Responsibility Split**:
   - Separate Channel 1 (**Firmware / CPU MMIO**) actions from Channel 2 (**Hardware FSM / SPI**) actions for every operation, including mandatory Flash preconditions (`WREN` before write/erase/WRSR, `WIP` polling via `RDSR1`, 256-byte page boundary rules).
3. **Nominal Flow Derivation**:
   - Define trigger condition, parameter validation (`ADDR`, `LEN`, `BUSY`), `CS#` assertion (`0`), MSB-first shift of opcode/address/dummy/data, RX capture or TX drain, byte-boundary `CS#` deassertion (`RF-09`), and completion signaling (`DONE` / `LAST` / `BUSY=0`).
4. **Error Paths & Safe Recovery**:
   - Model every fault: start requested while `BUSY=1`, invalid `LEN` (`0` or `>256`), TX FIFO underrun/overrun, RX FIFO empty-read/overrun, timeout (if enabled), and mid-transaction `rst`.
   - Define deterministic recovery: safe `CS#=1` deassertion, `SCLK=0`, `ERR` flag latching, and return to `IDLE`.
5. **Pre-Datapath / Pre-ASM Annotation**:
   - Label decision nodes and operations cleanly so `datapath-designer` and `asm-fsm-designer` can derive structural resources and ASM states at `G3`.

## Mandatory Outputs & Format

Produce or update `docs/01_specification/operation_flow.md`, the flowchart section of `docs/03_design.md`, and `diagrams/design/flow_*.svg` (following `svg-diagram-style`, as needed) with:

1. **HW/SW Split Table per Operation**: `Step | Actor (SW/HW) | Channel (MMIO/SPI) | Action | CSR / Signal`.
2. **Complete Flowcharts / Algorithms** covering all 11 commands (start, decisions, loops, waits, completion, and return to `IDLE`).
3. **Error & Recovery Matrix**: `Error Condition | Trigger Context | Detection | Impact on CS#/SCLK/CSR | Recovery Path to IDLE`.
4. **Flash Precondition Checklist** (`WREN`, `WIP` polling, 256-byte page wrap rules).

## Quality & Validation Criteria

- Every decision diamond has mutually exclusive, exhaustive exit branches (no dangling edges).
- Every nominal and error path returns cleanly to `IDLE` with `CS#=1` and `SCLK=0`.
- Byte-boundary `CS#` termination (`RF-09`) is explicitly enforced for `WREN`, `WRSR`, `PAGE_PROGRAM`, `SECTOR_ERASE`, `BLOCK_ERASE`, and `CHIP_ERASE`.
- HW vs. SW ownership of `WREN` and `WIP` polling is unambiguous.

## Constraints & Anti-Patterns

- **Forbidden**: Unbounded wait loops with no exit, error, or reset recovery path.
- **Forbidden**: Omitting the 8-clock dummy byte on `FAST_READ (0Bh)` or violating MSB-first bit order.
- **Anti-Pattern**: Drawing high-level conceptual diagrams that omit how CPU MMIO polling/reads synchronize with multi-byte SPI transfers.
