---
name: independent-design-review
description: >-
  [Quality] Conducts structured, non-author technical reviews for Gates G0 through G4
  (and G7 SoC wrapper checks) with severity-rated findings and formal gate verdicts.
  Use when reviewing artifacts authored by another agent.
---

# Independent Design Review (`independent-design-review`)

## Purpose & Scope

Capability family: **Quality** (enforces Gates **G0–G4** and wrapper checks at **G7**). Provides a structured peer-review protocol for requirements, architecture, algorithms/flowcharts, structural datapath, ASM/FSM specifications, and Verilog-2001 RTL to catch defects before advancing gates.

## Required Inputs

1. Target gate artifacts under review (`README.md`/`01_specification/*` for G0, `02_architecture.md` for G1, `operation_flow.md`/`flowcharts` for G2, `03_design.md` datapath + ASM/FSM for G3, `rtl/*.v` for G4, or `perip_spiflash.v` for G7).
2. Upstream baseline artifacts (e.g., `references/spi_flash/`, prior approved gate outputs).
3. Confirmation that the reviewer **did not author** any artifact under review.

## Step-by-Step Methodology

1. **Author/Reviewer Independence Verification**:
   - Verify the reviewer did not create or modify the artifact being evaluated. Abort and reassign if an authorship conflict exists.
2. **Gate-Specific Technical Checklist**:
   - **G0 (Specification Baseline)**: `README.md` consistency, atomic/testable `RF`/`RNF`, logged contradictions/TBD items, measurable acceptance criteria, 11-command traceability.
   - **G1 (Architecture)**: `spi_master` + `spi_flash_ctrl` split (`RNF-10`), `0x420000–0x42FFFF`/`cs3` contract (`RNF-05`), consolidated CSR map, buffering/stall strategy, single `clk` + async `rst` (`RNF-03`), `<= 500 LUTs` budget (`RNF-11`).
   - **G2 (Algorithms)**: All 11 Flash commands covered, exhaustive decision branches, error detection and safe byte-boundary `CS#` recovery (`RF-09`), explicit HW/SW split.
   - **G3 (Datapath + ASM)**: 3 compact datapath tables (Unified Datapath Components, Grouped Control & Status Interface, Key Register Transfers), modular reusable sub-datapaths (Top ASM + `spi_master` + controller sub-datapath; max ~8–10 blocks and <= 2 lines per SVG box; no signal dumps inside boxes), mutually exclusive/exhaustive ASM transitions using grouped control signals, SPI Mode 0 timing (`CPOL=0, CPHA=0`, MSB-first), reset state `CS#=1, SCLK=0, MOSI=0` (`RNF-12`), `WORD_RDY`/`LAST` read gating, and full datapath ↔ ASM cross-check.
   - **G4 (RTL) / G7 (Wrapper)**: Strict Verilog-2001 (`RNF-01`), clean `iverilog -g2001 -Wall` and available lint, 1:1 mapping to G3, no `SCLK`-clocked FFs (`RNF-03`), no inferred latches, `d_out` latency (`RNF-08`), zero edits to FemtoRV32/decoder (`RNF-05`).
3. **Severity Taxonomy**:
   - `Blocker`: Functional defect, protocol/timing violation, CSR conflict, `RNF` violation, or missing mandatory gate deliverable that prevents gate passage.
   - `Major`: Significant ambiguity, missing edge/error case, incomplete cross-reference, or traceability gap requiring fix before approval.
   - `Minor`: Clarity, naming, or documentation improvement with no functional risk.
   - `Question`: Technical clarification required from the author before closing.
4. **Formal Gate Verdict**:
   - `APPROVED`: 0 `Blocker`, 0 `Major`.
   - `APPROVED WITH COMMENTS`: 0 `Blocker`, 0 `Major`, only `Minor` notes.
   - `CHANGES REQUESTED`: >= 1 `Major` or blocking `Question` (0 unresolvable `Blocker`s); requires rework and re-review.
   - `BLOCKED`: >= 1 `Blocker` or missing prerequisite gate artifacts.

## Mandatory Outputs & Format

Produce a read-only **Independent Technical Review Report** containing:

1. **Review Header**: Gate (`G0`–`G4`/`G7`), inspected files, reference baselines, and independence declaration.
2. **Gate Checklist**: Every criterion marked `PASS`, `FAIL`, or `N/A` with concise notes.
3. **Findings Table**:
   - Columns: `ID | Severity | Artifact & Location (file:line/section) | Concrete Evidence | Technical Risk | Required Action`.
4. **Formal Gate Verdict** and explicit exit conditions.

## Quality & Validation Criteria

- Every finding cites exact file paths and lines/sections with observed evidence.
- Approvals are backed by a completed gate checklist, never generic sign-offs.
- The reviewer never edits the author's files; all fixes go back to the responsible authoring agent.

## Constraints & Anti-Patterns

- **Forbidden**: Using write/edit tools on reviewed artifacts.
- **Forbidden**: Issuing `APPROVED` when any `Blocker`, `Major`, or missing datapath/ASM table exists.
- **Anti-Pattern**: Reviewing RTL style without cross-checking against G1 CSR, G3 datapath/ASM, and SPI Mode 0 specs.
