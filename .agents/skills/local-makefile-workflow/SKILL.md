---
name: local-makefile-workflow
description: >-
  [Tooling] Establishes and runs the deterministic local RTL build, available lint,
  simulation, waveform inspection, and cleanup workflow via rtl/Makefile using iverilog,
  vvp, and gtkwave for Gates G4, G5, and G7. Use when configuring rtl/Makefile or
  compiling/simulating RTL.
---

# Local Makefile Workflow (`local-makefile-workflow`)

## Purpose & Scope

Capability family: **Tooling** (supports **G4 — RTL**, **G5 — Verification**, and **G7 — Integration**). Standardizes the reproducible local build, lint, simulation, waveform inspection, and cleanup flow in `rtl/Makefile` using `iverilog`, `vvp`, and `gtkwave` while keeping the git workspace clean.

## Required Inputs

1. `rtl/Makefile` (entry point referenced in `README.md` §5).
2. Synthesizable RTL (`rtl/*.v`) and testbenches (`rtl/*_tb.v`).
3. Root `.gitignore` (already ignores `*.out`, `*.vcd`, `*.fst`, `*.vvp`, `*.lxt2`, `*.ghw`, `*.json`).
4. `README.md` §5 (*Quick Start*: `make sim`, `make waves`).

## Step-by-Step Methodology

1. **Standard `rtl/Makefile` Targets**:
   - `all` / `sim`: compile RTL + testbench with `iverilog -g2001 -Wall` into a `.vvp` executable and run `vvp`, propagating non-zero exit codes on test failure.
   - `compile` / `lint`: compile synthesizable RTL modules alone with `iverilog -g2001 -Wall` (plus any available local linter such as `verilator --lint-only` if installed) to catch syntax issues, width mismatches, undeclared nets, and latches.
   - `waves`: run simulation if needed and launch `gtkwave` on the generated `.vcd` and matching `.gtkw` config.
   - `clean`: remove all generated build and waveform artifacts (`*.vvp`, `*.vcd`, `*.fst`, `*.out`, temporary logs).
   - **Optional FPGA Post-Synth / Post-Route Flow (Camargo Fig. 1.27):** when `yosys`, `nextpnr-ice40`, and `icebox_vlog` are installed, support `sim_post_syn` (`synth_ice40` + `write_verilog` + `$(ICE40_SIM_CELLS)`) and `sim_post_route` (`nextpnr-ice40` + `icebox_vlog` + `$(ICE40_SIM_CELLS)`) so gate-level timing matches behavioral RTL.
2. **Artifact Hygiene**:
   - Restrict generated outputs to extensions covered by `.gitignore` (`*.vvp`, `*.vcd`, `*.out`).
   - Keep `rtl/` self-contained with relative paths so `cd rtl && make sim` works deterministically on any workstation with `iverilog`.
3. **Deterministic Execution & Reporting**:
   - Confirm `make compile` (and available lint) and `make sim` exit with code `0` and zero hidden warnings.
   - Ensure any assertion failure in `vvp` causes `make sim` to return a non-zero exit code.
4. **Workspace Cleanliness Check**:
   - Run `git status --short` after testing/cleaning to ensure no untracked simulation binaries or waveform dumps remain.

## Mandatory Outputs & Format

Maintain a working `rtl/Makefile` and log for every build/simulation run:

1. **Implemented Targets**: `sim`, `compile` (and `lint` if tool available), `waves`, `clean`.
2. **Execution Summary**:
   - Exact command executed (`cd rtl && make compile && make sim`).
   - Tool version(s) observed (`iverilog -V`).
   - Exit code, warning count, and observed `PASS`/`FAIL` result.

## Quality & Validation Criteria

- `cd rtl && make sim` runs end-to-end with one command and no manual environment setup.
- `iverilog` always runs with `-g2001 -Wall` (`RNF-01`).
- Testbench failures reliably produce a non-zero exit code from `make sim`.
- `make clean` removes all generated artifacts under `rtl/`.

## Constraints & Anti-Patterns

- **Forbidden**: Dropping `-g2001` or silencing `-Wall` warnings to hide bit-width or type issues.
- **Forbidden**: Committing `.vvp`, `.vcd`, `.out`, or other simulation binaries to git.
- **Anti-Pattern**: Hardcoding user-specific absolute paths (`/home/...`) inside `rtl/Makefile`.
