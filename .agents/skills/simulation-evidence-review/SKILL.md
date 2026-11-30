---
name: simulation-evidence-review
description: >-
  [Verification] Independently audits testbenches, real simulation execution logs,
  waveforms, and verification claims for Gate G5 (and G6 SW test evidence) to detect
  vacuous passes, missing checks, or unverified requirements. Use when auditing
  verification evidence in rtl/ and docs/04_verification.md.
---

# Simulation Evidence Review (`simulation-evidence-review`)

## Purpose & Scope

Capability family: **Verification** (primary for Gate **G5 — Verification**; also supports software test evidence at **G6 — Firmware**). Defines the independent audit protocol to verify that claims in `docs/04_verification.md` match freshly executed, self-checking simulations with real assertions and complete requirement coverage.

## Required Inputs

1. `docs/04_verification.md` (verification plan, coverage matrix, and reported results).
2. `docs/01_specification/requirements.md` (`RF-01..RF-30`, `RNF-01..RNF-12`, §6.2).
3. RTL source (`rtl/*.v`), testbenches (`rtl/*_tb.v`), and `rtl/Makefile` (or `firmware/tests/*` at G6).
4. Captured logs or GTKWave setups (`rtl/waves/*.gtkw`), if present.

## Step-by-Step Methodology

1. **Independence Check**:
   - Confirm the auditor did not author the RTL, testbench, or `docs/04_verification.md` under review.
2. **Clean Local Reproduction**:
   - Re-run compilation and simulation from scratch (`cd rtl && make clean && make sim` or read-only `iverilog -g2001 -Wall` + `vvp` invocation writing temporaries outside tracked files) and record exact commands, exit codes, warnings, and printed output.
3. **Testbench Quality Audit (Vacuous Pass Detection)**:
   - Verify every test case claimed in `docs/04_verification.md` is actually executed in the testbench `initial` sequence (no commented-out calls or unreachable branches).
   - Verify failed assertions increment a failure counter and return a non-zero status (`$fatal`), never printing an unconditional `PASS`.
   - Inspect the SPI slave model to confirm it checks real Mode 0 wire protocol, opcodes, 24-bit addresses, `FAST_READ` dummy cycles, and byte-boundary `CS#`.
4. **Requirement Cross-Check**:
   - Cross-check every `RF` and `RNF` (especially all 11 commands in `RNF-09` and error paths `RF-28`, `RF-29`, `RF-23`, `RNF-12`) against actual assertions observed in testbench code and fresh simulator output.
5. **Claim Accuracy Audit**:
   - Flag any unexecuted test, extrapolated count, hidden compiler warning, or missing command/error path in `docs/04_verification.md`.

## Mandatory Outputs & Format

Produce a read-only **Verification Audit Report** containing:

1. **Reproduced Execution Evidence**: exact command run, exit code, compiler warnings, and observed `PASS`/`FAIL` summary.
2. **Audited Requirement Coverage Table**: `Requirement | Test Case in TB | Real Verification (Yes/Partial/Vacuous/Missing) | Evidence (file:line)`.
3. **Findings Table**: `ID | Severity (Blocker|Major|Minor|Question) | Location | Evidence | Risk | Required Action`.
4. **Explicit Gate Verdict**: `APPROVED` | `APPROVED WITH COMMENTS` | `CHANGES REQUESTED` | `BLOCKED`.

## Quality & Validation Criteria

- Every approved claim is backed by a fresh simulation run observed on the current repository state.
- Any vacuous check, silent timeout, compiler warning, or missing assertion generates a `Major` or `Blocker` finding.
- If RTL or testbenches are absent or fail to compile, the verdict must be `BLOCKED`.

## Constraints & Anti-Patterns

- **Forbidden**: Editing `rtl/*_tb.v`, `rtl/*.v`, or `docs/04_verification.md` during an audit.
- **Forbidden**: Approving based on stale logs without re-running the simulation.
- **Anti-Pattern**: Trusting a printed `ALL TESTS PASSED` line without inspecting the assertions and slave model behind it.
