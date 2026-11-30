---
name: design-to-rtl-mapping
description: >-
  [Design] Translates approved architecture, datapath, and ASM/FSM specifications into
  synthesizable Verilog-2001 RTL with strict 1:1 traceability, compilation, and lint
  checks for Gate G4. Use when implementing or reviewing rtl/*.v or perip_spiflash.v.
---

# Design-to-RTL Mapping (`design-to-rtl-mapping`)

## Purpose & Scope

Capability family: **Design** (Gate **G4 — RTL**). Translates the G1–G3 approved architecture, structural datapath, and ASM/FSM specifications into synthesizable **Verilog-2001** RTL under `rtl/`, enforcing strict 1:1 traceability, clean compilation/linting, and zero silent design drift.

## Required Inputs

1. `docs/02_architecture.md` (approved G1 block boundaries and CSR map).
2. `docs/03_design.md` (approved G3 datapath and ASM/FSM tables).
3. `docs/01_specification/requirements.md` (`RNF-01`, `RNF-03`, `RNF-05`, `RNF-07`, `RNF-08`, `RNF-10`, `RNF-12`).
4. Passing independent sign-off from `design-reviewer` (and `traceability-auditor` at G3).

## Step-by-Step Methodology

1. **Pre-RTL Gate Check**:
   - Confirm G0–G3 passed without open `Blocker` findings. If datapath/ASM tables are missing or CSR conflicts remain, stop and return to the G1–G3 authors.
2. **1:1 Structural Modularity & Traceability Mapping (Camargo Fig. 1.23)**:
   - Follow Camargo's structural Verilog-2001 pattern: implement small, focused datapath and control submodules (counters, shift registers, comparators, FSM control) instantiated cleanly inside `spi_master.v`, `spi_flash_ctrl.v`, and `perip_spiflash.v` (`RNF-10`).
   - Map every datapath register, multiplexer, counter, operator, grouped control signal, and ASM `localparam` state 1:1 from `docs/03_design.md` tables into a compact Markdown mapping table (no verbose prose).
3. **Strict Verilog-2001 Coding (`RNF-01`)**:
   - Use IEEE 1364-2001 syntax only (`module`, `input`, `output reg`, `localparam`, `always @(posedge clk or posedge rst)`, `always @(*)`).
   - Keep sequential (`<=`) and combinational (`=`) blocks strictly separated; assign safe defaults at the top of every `always @(*)` to avoid inferred latches.
   - Implement SoC read response `d_out` respecting `cs`/`CSC` isolation (`RF-02`) and `RNF-08` (at most one registered stage on `cs` → `d_out`).
4. **Clock & Reset Enforcement (`RNF-03`, `RNF-12`)**:
   - Clock all flip-flops solely on `posedge clk` with asynchronous active-high `posedge rst`.
   - Drive `SCLK` synchronously as an output pin only (never inside `@(posedge sclk)`).
   - Guarantee reset state `cs_n <= 1'b1`, `sclk <= 1'b0`, `mosi <= 1'b0`.
5. **Compilation & Available Lint Checks**:
   - Run `iverilog -g2001 -Wall` (plus any available lint target in `rtl/Makefile` via `local-makefile-workflow`) and resolve 100% of warnings (width mismatches, implicit nets, unused signals, latches).

## Mandatory Outputs & Format

Produce RTL modules in `rtl/` and a 1:1 mapping section in `docs/03_design.md`:

1. **Synthesizable Verilog-2001 Modules** in `rtl/` (at least `spi_master.v` and `spi_flash_ctrl.v` per `RNF-10`, plus `perip_spiflash.v` matching the SoC port contract).
2. **Design-to-RTL Mapping Table**:
   - Columns: `Design Artifact (Block / Register / State / Control Signal) | Verilog File | RTL Symbol | Line Range | Notes`.
3. **Compilation & Compliance Summary**:
   - Exact `iverilog -g2001 -Wall` (and lint) command output showing zero errors/warnings and verification of `RNF-01`, `RNF-03`, `RNF-08`, `RNF-10`, `RNF-12`.

## Quality & Validation Criteria

- Clean compilation with `iverilog -g2001 -Wall` (zero errors, zero warnings) and passing available lint checks.
- Exact 1:1 correspondence with G3 datapath widths, reset values, muxes, and ASM transitions.
- Zero combinational paths exceeding one register stage between `cs` and `d_out` (`RNF-08`).
- Zero edits to FemtoRV32, address decoder, or other peripherals (`RNF-05`).

## Constraints & Anti-Patterns

- **Forbidden**: Any SystemVerilog construct (`logic`, `always_ff`, `always_comb`, `always_latch`, `enum`, `typedef`, `interface`, `package`).
- **Forbidden**: Silently altering CSR offsets, register widths, or FSM behavior in Verilog without updating G1/G3 docs and re-reviewing.
- **Anti-Pattern**: Mixing blocking (`=`) and non-blocking (`<=`) assignments in the same `always` block, or placing `#delay` statements inside synthesizable RTL modules.
