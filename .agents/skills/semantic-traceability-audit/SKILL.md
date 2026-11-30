---
name: semantic-traceability-audit
description: >-
  [Quality] Audits end-to-end semantic consistency and traceability across datasheets,
  README, specification, architecture, design, RTL, verification, firmware, and SoC
  integration (Gates G0–G7). Use to verify offsets, bitfields, signal widths,
  polarities, opcodes, and coverage.
---

# Semantic Traceability Audit (`semantic-traceability-audit`)

## Purpose & Scope

Capability family: **Quality** (spans **G0–G7**; mandatory at **G0**, **G1**, **G3**, **G6**, and **G7**). Audits the full engineering chain (`references/spi_flash/` → `README.md` → `docs/01_specification/*` → `docs/02_architecture.md` → `docs/03_design.md` → `rtl/` → `docs/04_verification.md` → `firmware/` → `docs/05_integration.md`), checking **actual semantic agreement** rather than superficial ID matching.

## Required Inputs

1. All artifacts produced up to the active gate:
   - `references/spi_flash/*`
   - `README.md` and `docs/01_specification/*`
   - `docs/02_architecture.md`, `docs/03_design.md`, `docs/04_verification.md`, `docs/05_integration.md`
   - `diagrams/*`, `rtl/*`, `firmware/*`
2. Traceability matrices (`requirements.md` §5, `03_design.md` 1:1 mapping, `04_verification.md` test matrix).

## Step-by-Step Methodology

1. **Bidirectional Chain Audit**:
   - Forward check: confirm every `RF`/`RNF` maps down to architecture blocks, design elements, RTL symbols, test cases, and firmware/integration artifacts (up to the current gate).
   - Backward check: confirm every CSR register, RTL port/module, and C driver constant traces back to an approved requirement.
   - Flag orphan requirements, unbacked features, and stale `Pending`/`TBD` markers on closed gates.
2. **Cross-Artifact Semantic Verification**:
   - **CSR Offsets & Bitfields**: verify exact match on offset, CPU address (`0x42xxxx`), register name, bit widths, reset value, and R/W/clear semantics across `requirements.md`, `csr_interface.md`, `soc_bus_interface.md`, `operation_flow.md`, `02_architecture.md`, `rtl/*.v`, and `firmware/driver/*`.
   - **SPI Opcodes & Frames**: verify all 11 opcodes (`06h`, `04h`, `05h`, `35h`, `01h`, `03h`, `0Bh`, `02h`, `20h`, `D8h`, `C7h`), 24-bit addresses, and `FAST_READ` 8-clock dummy byte against `references/spi_flash/`.
   - **Signals, Widths & Polarities**: verify consistent naming, bit widths, and active levels (`rst`, `cs`/`CSC`, `CS#`, `DONE`, `BUSY`, `ERR`, `WORD_RDY`, `LAST`) across SVG diagrams, Markdown tables, datapath/ASM, RTL ports, and SoC wrapper.
   - **Timing Semantics**: verify consistent SPI Mode 0 (`CPOL=0, CPHA=0`), `CLK_DIV` frequency formula, and `d_out` register-stage limits.
3. **Drift Classification**:
   - Distinguish expected downstream `Pending` gates (future gates not yet started) from active semantic contradictions within completed or baseline documents.

## Mandatory Outputs & Format

Produce a read-only **Semantic Traceability Audit Report** containing:

1. **Chain Coverage Map**: gate-by-gate status (`G0` through `G7`).
2. **Semantic Cross-Check Matrix**:
   - Columns: `Item (CSR / Signal / Opcode / RF-RNF) | Source A | Source B | Match? (Yes/No) | Exact Divergence`.
3. **Orphan & Gap List**: unverified requirements, unbacked registers/signals, or diagram-to-text mismatches.
4. **Consistency Verdict**: `APPROVED` / `APPROVED WITH COMMENTS` / `CHANGES REQUESTED` / `BLOCKED` (with explicit semantic status tag: `CONSISTENT`, `DRIFT DETECTED`, or `BROKEN TRACEABILITY`).

## Quality & Validation Criteria

- Catches subtle semantic drift (e.g., FIFO `0x0C` vs. streaming `0x11` or `READ_CMD` `0x07`) with exact file and line citations.
- Every mismatch between two active documents specifies technical impact on RTL, verification, and firmware.
- Never marks traceability complete if IDs match nominally while offsets, widths, or meanings diverge.

## Constraints & Anti-Patterns

- **Forbidden**: Assuming two documents agree simply because both mention `RF-03` or `STATUS`.
- **Forbidden**: Modifying authored files during an audit when acting as `traceability-auditor`.
- **Anti-Pattern**: Claiming end-to-end traceability is closed while downstream gates (`G1`–`G7`) remain `Pending`.
