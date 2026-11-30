---
trigger: always_on
---

# Engineering Workflow Rules — `spi_flash_ctrl`

These rules govern all specification, architecture, algorithm, datapath, ASM/FSM, RTL, verification, firmware, and integration work in `spi_flash_ctrl`.

## 1. Mandatory Top-Down Gates (`G0`–`G7`)

Follow the project's eight-gate top-down pipeline strictly in order:

| Gate | Name | Author Agent(s) | Required Skill(s) | Mandatory Independent Reviewer(s) |
|---|---|---|---|---|
| **G0** | **Specification Baseline** | `requirements-engineer` | `requirements-audit`, `semantic-traceability-audit` | `design-reviewer`, `traceability-auditor` |
| **G1** | **Architecture** | `hardware-architect` | `architecture-design` | `design-reviewer`, `traceability-auditor` |
| **G2** | **Algorithms** | `algorithm-designer` | `flowchart-derivation` | `design-reviewer` |
| **G3** | **Datapath + ASM** | `datapath-designer`, `asm-fsm-designer` | `datapath-derivation`, `asm-fsm-derivation` | `design-reviewer`, `traceability-auditor` |
| **G4** | **RTL** | `rtl-engineer` | `design-to-rtl-mapping`, `local-makefile-workflow` | `rtl-reviewer` |
| **G5** | **Verification** | `verification-engineer` | `requirement-driven-test-planning`, `local-makefile-workflow` | `verification-auditor` |
| **G6** | **Firmware** | `firmware-engineer` | `architecture-design`, `flowchart-derivation` | `traceability-auditor`, `verification-auditor` |
| **G7** | **Integration** | `integration-engineer` | `architecture-design`, `local-makefile-workflow` | `rtl-reviewer`, `traceability-auditor` |

### Gate Rules

1. **No RTL before G0–G3**: Do not write production RTL (`rtl/*.v`) or final testbenches before `G0` Specification Baseline, `G1` Architecture, `G2` Algorithms, and `G3` Datapath + ASM have been produced and reviewed.
2. **Reconcile contradictions first**: Any discrepancy across `README.md`, `docs/01_specification/requirements.md`, `csr_interface.md`, `soc_bus_interface.md`, and `operation_flow.md` must be logged in `G0` and resolved in `G1` before freezing CSR offsets or RTL.
3. **Domain sources of truth prevail**: Manufacturer datasheets in `references/spi_flash/` (Winbond W25Q128JV) and the FemtoRV32 SoC bus contract override implicit assumptions.

## 2. Strict Author / Reviewer Separation

An agent **must never** author an artifact, review it itself, and declare it approved:

- The **9 engineering agents** create or update artifacts using their assigned capability skills and submit work for review.
- The **4 independent review agents** (`design-reviewer`, `rtl-reviewer`, `verification-auditor`, `traceability-auditor`) operate strictly in read-only mode on work authored by other agents and issue formal verdicts: `APPROVED`, `APPROVED WITH COMMENTS`, `CHANGES REQUESTED`, or `BLOCKED`.
- On `CHANGES REQUESTED` or `BLOCKED`, fixes return to the responsible authoring agent and must pass a subsequent independent review pass before advancing to the next gate.

## 3. Non-Negotiable Technical Constraints

- **RTL Language (`RNF-01`)**: Synthesizable **Verilog-2001** only (`iverilog -g2001 -Wall`). SystemVerilog constructs (`logic`, `always_ff`, `always_comb`, `enum`, `struct`, `interface`) are strictly forbidden.
- **Clock & Reset Domain (`RNF-03`, `RNF-12`)**: Single system clock `clk` with asynchronous active-high reset `rst`. No internal flip-flop may be clocked by `SCLK` or any derived signal. Reset state must enforce `CS# = 1`, `SCLK = 0`, `MOSI = 0`.
- **SPI Protocol (`RF-07`, `RNF-07`)**: 4-wire Standard SPI (`SCLK`, `MOSI`, `MISO`, `CS#`) in **Mode 0** (`CPOL=0`, `CPHA=0`, MSB-first) only. Dual and Quad SPI are forbidden.
- **SoC Contract (`RF-01`, `RF-02`, `RNF-05`, `RNF-08`)**: Window `0x420000–0x42FFFF` (64 KB), decoder select `cs3` (`CSC`), standard ports (`clk`, `rst`, `d_in[31:0]`, `cs`/`CSC`, `addr`, `rd`, `wr`, `d_out[31:0]`), integration target `cores/spi_flash/perip_spiflash.v`. Never modify FemtoRV32, the address decoder, or other peripherals.
- **Verifiable Evidence (`RNF-04`, `RNF-09`)**: Every verification claim must be backed by reproducible commands (`make sim` / `iverilog` + `vvp`), real simulation output, self-checking assertions, and coverage of all 11 Flash commands plus error paths.

## 4. Hardware Design Methodology Parameters (Gajski-Kuhn & Datapath/Control Split)

All hardware design work follows the course textbook synthesis model (**Gajski-Kuhn Y-Chart** and top-down **Behavioral → Structural** refinement):

1. **Five Abstraction Levels:** Progress top-down from **Architecture** (CPU, memories, buses, address decoder) → **Algorithm** (behavioral flowcharts) → **Functional Block** (RTL Datapath + Control Unit) → **Logic** (gates, flip-flops via synthesis) → **Circuit** (FPGA physical mapping).
2. **Strict Datapath / Control Unit Split (Camargo ASM Style):** Every hardware module must separate the **Datapath** (registers with `load`/`shift`/`clear`, operators/comparators, muxes, counters, internal buses) from the **Control Unit** (ASM/FSM). Data never enters Control; communication uses only named **Status Flags** (Datapath → Control) and **Grouped Control Signals** (Control → Datapath, combining simultaneous actions such as `INIT`, `SH_TX`, `CAP_RX`, `NEXT_WORD`, `LD_LAST` per Camargo §1.3 rather than 20+ separate atomic strobes).
3. **Modular Sub-Datapaths & Reuse:** Decompose complex peripherals into reusable per-module sub-datapaths (Top ASM Black-Box, shared `spi_master` datapath, and per-command/controller sub-datapaths; max ~8–10 functional blocks per SVG) so `READ`, `WRITE`, and `ERASE` reuse shared modules cleanly.
4. **English-Only Docs, Consistent Navigation & Minimal-Text Diagrams:** All Markdown files (`README.md`, `docs/*.md`), diagrams, and repository status tables must be written in **English**, keeping Previous/Next navigation links and `README.md` status synchronized whenever any chapter is updated. Keep specs concise with consolidated tables (no prose repeating diagrams).
5. **Camargo Geometric Conventions & Required Diagrams (Native SVG Standard):**
   - **SoC & Controller Block Architecture** (`diagrams/architecture/soc_communication.svg`, `diagrams/architecture/controller_architecture.svg`): peripheral-wide black-box I/O and `spi_master`/`spi_flash_ctrl` split.
   - **Behavioral Flowcharts** (`diagrams/design/flow_*.svg`): rounded start/end terminals, decision diamonds, operation rectangles, and dotted callout arrows (`···>`) naming implied hardware components.
   - **Edge-Pin Datapaths** (`diagrams/design/datapath_spi_master.svg`, `diagrams/design/datapath_*_ctrl.svg`): crisp rectangles (`rx="2"`) with bold block name inside, **internal pin labels along inner edges** (`LD`, `SH`, `CLR`, `INC`, `EN`, `SEL`), thicker primary data arrows (`stroke-width="2"`), and thin grouped control/status wires (`stroke-width="1.2"`).
   - **Circular FSM Diagrams** (`diagrams/design/asm_*.svg`): **circles (`<circle>`)** for states (state name, code, and active Moore outputs inside; unlisted outputs default to `0`) connected by arrows labeled `condition / MEALY_ACTION`.
   - *Format rule:* All diagrams must be native, transparent-canvas SVGs strictly compliant with `.agents/skills/svg-diagram-style/SKILL.md`.
