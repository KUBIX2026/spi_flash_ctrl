---
name: requirements-audit
description: >-
  [Design] Audits README.md and specifications, extracts and normalizes functional (RF)
  and non-functional (RNF) requirements, detects ambiguities and contradictions, and
  produces acceptance criteria and initial traceability for Gate G0. Use when authoring
  or auditing docs/01_specification/requirements.md.
---

# Requirements Audit (`requirements-audit`)

## Purpose & Scope

Capability family: **Design** (Gate **G0 — Specification Baseline**). Provides a reproducible methodology to audit `README.md` and `docs/01_specification/*`, extract and normalize functional (`RF-NN`) and non-functional (`RNF-NN`) requirements, surface ambiguities and cross-document contradictions, lock down measurable acceptance criteria, and establish initial traceability.

## Required Inputs

1. Top-level overview and status:
   - `README.md`
2. Device, protocol, and command specifications:
   - `docs/01_specification/flash_memory.md`
   - `docs/01_specification/spi_protocol.md`
   - `docs/01_specification/flash_commands.md`
3. SoC bus, CSR, and operational flow drafts:
   - `docs/01_specification/soc_bus_interface.md`
   - `docs/01_specification/csr_interface.md`
   - `docs/01_specification/operation_flow.md`
4. Hardware reference sources:
   - `references/spi_flash/` (Winbond W25Q128JV datasheet extracts and waveform figures)
5. Existing requirements catalog (if present):
   - `docs/01_specification/requirements.md`

## Step-by-Step Methodology

1. **Baseline Document & README Audit**:
   - Inspect `README.md` and `docs/01_specification/*` for stale claims, conflicting status tables, broken links, or mismatched SoC contract statements (`0x420000–0x42FFFF`, `cs3`/`CSC`, port list, integration path).
2. **Requirement Extraction & Normalization (`RF-NN`, `RNF-NN`)**:
   - Write each requirement as an atomic, testable statement ("The controller shall..."), free of vague adjectives ("fast", "adequate", "sufficient").
   - Assign a stable unique ID, category, authoritative source, verification method, and current status.
3. **Ambiguity & Cross-Document Contradiction Detection**:
   - Cross-check CSR offsets, register/flag names, buffering models (TX/RX FIFO vs. 32-bit word streaming), `DONE`/`LAST`/`BUSY` semantics, and `LEN` bounds across `README.md`, `requirements.md`, `csr_interface.md`, `soc_bus_interface.md`, and `operation_flow.md`.
   - Record every mismatch explicitly with exact file/section citations and technical impact.
4. **Open Decisions (`TBD`) Register**:
   - Capture every unresolved parameter (e.g., `LEN=0`/`>256` clamping vs. rejection, buffer depth, `CLK_DIV` width, timeout policy), naming an owner and blocking gate.
5. **Acceptance Criteria & Initial Traceability**:
   - Link every `RF` and `RNF` to its upstream source, target architectural/CSR element, and minimum verification proof.
   - Flag orphan requirements (no source or no testability) and unbacked commands or ports.

## Mandatory Outputs & Format

Produce or update `docs/01_specification/requirements.md` (or a G0 baseline audit report) containing:

1. **Normalized Requirements Catalog (`RF-NN` and `RNF-NN`)**:
   - Columns: `ID | Category | Verifiable Statement | Authoritative Source | Verification Method | Status (Closed / Conflict / TBD)`.
2. **Ambiguity & Contradiction Register**:
   - Columns: `Conflict ID | Source A (file:section) | Source B (file:section) | Exact Discrepancy | Technical Impact | Proposed Resolution`.
3. **Open Decisions (`TBD`) Register**:
   - Columns: `TBD ID | Technical Question | Options | Owner | Blocking Gate`.
4. **Measurable Acceptance Criteria**:
   - Document-level baseline criteria (for G0 exit) and implementation-level criteria (consumed at G5).
5. **Initial Traceability Matrix**:
   - 100% coverage of all 11 Flash commands, SoC bus contract, SPI Mode 0 rules, status reporting, and `RNF` constraints.

## Quality & Validation Criteria

- Every requirement tests one atomic behavior.
- 100% of commands in `flash_commands.md` map to at least one `RF`.
- 100% of `RF`/`RNF` entries define an objective pass/fail verification criterion.
- All discrepancies across `README.md`, `requirements.md`, `csr_interface.md`, `soc_bus_interface.md`, and `operation_flow.md` are explicitly logged; none are silently masked.

## Constraints & Anti-Patterns

- **Forbidden**: Inventing requirements that contradict `references/spi_flash/` or the FemtoRV32 SoC contract (`0x420000–0x42FFFF`, `cs3`).
- **Forbidden**: Marking a requirement as closed when an open CSR or behavioral contradiction affects it.
- **Anti-Pattern**: Copying legacy CSR tables without verifying alignment against the current `soc_bus_interface.md` and `operation_flow.md`.
