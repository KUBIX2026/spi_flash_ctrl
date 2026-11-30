---
name: datapath-derivation
description: >-
  [Design] Produces a formal, pre-RTL structural datapath specification using grouped
  control signals, modular reusable sub-datapaths, and 3 compact tables for Gate G3.
  Use when authoring or reviewing datapath specs in docs/03_design.md.
---

# Datapath Derivation (`datapath-derivation`)

## Purpose & Scope

Capability family: **Design** (Gate **G3 — Datapath + ASM**). Produces a concise, modular, reviewable pre-RTL structural datapath following **Camargo's ASM methodology** (group simultaneous control actions, split by reusable hardware module, keep SVG blocks minimal-text, and capture full RTL precision in 3 compact tables without repetitive prose).

## Required Inputs

1. `docs/02_architecture.md` (or reconciled `docs/01_specification/soc_bus_interface.md` + `RNF-10` module split).
2. Approved G2 flowcharts (`docs/01_specification/operation_flow.md`, `diagrams/design/flow_*.svg`).
3. `docs/01_specification/requirements.md` (`RF-01..RF-30`, `RNF-03`, `RNF-06`, `RNF-08`, `RNF-10`, `RNF-12`).

## Step-by-Step Methodology

1. **Module Partition (`RNF-10`)**:
   - Separate the reusable low-level SPI engine (`spi_master`: `clk_div_cnt`, `sclk_reg`, `tx_sr`, `rx_sr`, `mux_mosi`) from the protocol/MMIO controller (`spi_flash_ctrl`: CSRs, edge detectors, counters, `cs_n_reg`, `err_reg`, `mux_dout`, FSM) so `READ`, `WRITE`, and `ERASE` share `spi_master`.
2. **Resource Extraction (Exact Widths & Resets)**:
   - Extract all state-holding registers, counters (with exact `tc` expressions), combinational operators/comparators, and multiplexers (including ordered inputs, selector width, and `WORD_RDY`/`LAST` read gating).
3. **Group Simultaneous Control Signals (Camargo §1.3, p. 22)**:
   - Whenever multiple datapath actions always fire on the same ASM transition/state, group them under **one** named control signal (e.g., `INIT`, `SH_TX`, `CAP_RX`, `NEXT_WORD`, `LD_LAST`, `INC_HOLD`, `SET_ERR`). Avoid 20+ single-target strobes.
   - Expose concise status flags (`addr_ok`, `tx_done`, `word_full`, `rx_done`, `sclk_rise`, `sclk_fall`, `hold_tc`, `rd_data`, `rd_last`) cleanly back to Control.
4. **Modular Edge-Pin SVG Authoring (~8–10 blocks max per SVG)**:
   - Produce reusable `datapath_spi_master.svg` and compact controller sub-datapaths `datapath_<op>_ctrl.svg` (while peripheral-wide Top-Level Block Decomposition lives in `docs/02_architecture.md` / `diagrams/architecture/controller_architecture.svg`).
   - Use crisp Camargo rectangles (`rx="2"`) with bold block name inside, **inner edge pin labels** (`LD`, `SH`, `CLR`, `INC`, `EN`, `SEL`), thick data arrows, and thin grouped control/status wires. Never dump signal inventories inside boxes.
5. **Structural Sanity Check**:
   - Verify no multi-driver conflicts in any clock cycle, exact operand/result widths, safe async reset (`CS#=1, SCLK=0, MOSI=0`), single `clk` domain (`RNF-03`), and zero combinational loops.

## Mandatory Outputs & Format (`3 Compact Tables` + Modular SVGs, English-Only)

Update `docs/03_design.md` (in English) with modular SVG references and these **3 compact mandatory tables** (no redundant prose):

### 1. Datapath Components (Unified Structural Table)
Unifies Registers, Counters, Multiplexers, and Operators/Comparators grouped by module (`spi_master` / `spi_flash_ctrl`):
- Columns: `Block | Module | Width | Reset | Operation / Equation / Gating`
- Must preserve: reset values (`RNF-12`), `tc` conditions, mux inputs/selector/default & `WORD_RDY`/`LAST` gating, and operand widths.

### 2. Grouped Control & Status Interface
- Columns: `Signal | Dir (Ctrl→DP / DP→Ctrl) | Type (Moore / Mealy / Status) | Meaning / Condition`
- Every grouped control signal and status flag must match `asm-fsm-derivation` 1:1.

### 3. Register Transfers (RT Table)
- Columns: `Signal / Condition | Atomic Transfers (posedge clk)`
- Maps `rst`, MMIO writes, and every grouped control signal (`INIT`, `SH_TX`, `CAP_RX`, etc.) to its exact simultaneous `<=` transfers.

## Constraints & Anti-Patterns

- **Forbidden**: Clocking any flip-flop or counter on `SCLK` (`RNF-03`).
- **Forbidden**: Putting > ~10 functional blocks or multi-line signal inventories inside a single SVG.
- **Anti-Pattern**: Splitting identical component information across 6–8 repetitive tables or repeating diagram boxes word-for-word in Markdown paragraphs.
