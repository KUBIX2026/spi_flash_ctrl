---
name: asm-fsm-derivation
description: >-
  [Design] Derives concise Algorithmic State Machine (ASM) charts with grouped control
  signals, compact state/transition tables, and SPI Mode 0 timing verification for Gate G3.
  Use when authoring docs/03_design.md or diagrams/design/asm_*.svg.
---

# ASM / FSM Derivation (`asm-fsm-derivation`)

## Purpose & Scope

Capability family: **Design** (Gate **G3 — Datapath + ASM**). Derives clean, scannable ASM charts and FSM tables using **grouped control signals** (Camargo §1.3) and verifiable SPI Mode 0 (`CPOL=0, CPHA=0`) cycle semantics.

## Required Inputs

1. `docs/01_specification/spi_protocol.md` (Mode 0 `CPOL=0, CPHA=0`, `CLK_DIV`).
2. Approved G2 flowcharts (`docs/01_specification/operation_flow.md`).
3. Modular datapath & grouped control/status tables from `datapath-derivation`.

## Step-by-Step Methodology

1. **Dense State Encoding & Reset Safety**:
   - Define symbolic states (`localparam`), minimal binary encoding (no unreachable states where avoidable), and async reset state (`S_IDLE`: `CS#=1, SCLK=0, MOSI=0`, `BUSY=0`).
   - Prefer combinational Moore decodes (`BUSY`, `WORD_RDY`, `LAST`) from `state` over redundant status flip-flops to avoid 1-cycle MMIO lag and save LUTs (`RNF-06`).
2. **Circular FSM Diagram with Grouped Signals (`diagrams/design/asm_<op>.svg`)**:
   - Represent each state as a **circle (`<circle>`)** containing the state name, binary code, and active Moore outputs (footer states unlisted outputs default to `0`).
   - Connect states with clean directed arrows labeled `condition / MEALY_ACTION` using **short grouped Mealy signals** (`INIT`, `SH_TX`, `CAP_RX`, `NEXT_WORD`, `LD_LAST`, `INC_HOLD`, `SET_ERR`).
3. **SPI Mode 0 Worst-Case Timing Check (`CLK_DIV = 0`)**:
   - Verify `CS#` setup (`t_SLCH >= 5 ns`) via dedicated assert cycle (`S_CS_ASSERT` or equivalent) before first `SCLK ↑`.
   - Verify `MOSI` setup before `SCLK ↑`, shift on `sclk_fall`, `MISO` capture on `sclk_rise`, `SCLK = 0` stop alignment before pause/`CS#` deselect, and `t_SHSL2 >= 50 ns` hold cycles.

## Mandatory Outputs & Format (Compact, English-Only)

In `docs/03_design.md` (in English) and `diagrams/design/asm_<op>.svg`:

1. **Compact States & Transitions Table**:
   - Columns: `State (bin) | Active Moore (others = 0) | Condition → Mealy Action → Next State`
   - Covers 100% of states and boolean branches concisely in one table (no duplicated state-only + transition-only tables unless module count requires it).
2. **Key-Cycle Mode 0 Timing Table** (compact `5–8` rows):
   - Traces critical transitions (`Validate`, `CS# assert`, first/last TX bit, first/last RX bit, `CS# deselect` hold) with margins against W25Q128JV specs at `CLK_DIV=0, f_sys=50 MHz`.

## Constraints & Anti-Patterns

- **Forbidden**: Using `posedge SCLK` or `negedge SCLK` (`RNF-03`); inferring latches; leaving deadlocks or unguarded `t_SLCH = 0` at `CLK_DIV=0`.
- **Anti-Pattern**: Listing 8+ fine-grained micro-strobes inside every ASM conditional oval instead of grouped signals.
