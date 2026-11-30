# `.agents/` — Engineering Agents, Independent Reviewers & Capability Skills

This directory defines the multi-agent engineering architecture, strict read-only independent review roles, and capability-grouped skills for the top-down design and verification of the **SPI-Flash Controller** peripheral (`spi_flash_ctrl`) for the FemtoRV32 SoC (KUBIX FPGA Retro Console — Digital Design I, UNAL).

---

## 1. Top-Down Gated Engineering Methodology (`G0`–`G7`)

Every artifact progresses through eight sequential gates. An authoring agent **never** reviews or approves its own output; every gate transition requires an explicit sign-off (`APPROVED` or `APPROVED WITH COMMENTS`) from the designated independent reviewer(s).

```text
G0 Specification Baseline ──▶ G1 Architecture ──▶ G2 Algorithms ──▶ G3 Datapath + ASM
          │                          │                   │                   │
          ▼                          ▼                   ▼                   ▼
 [design-reviewer,          [design-reviewer,    [design-reviewer]   [design-reviewer,
  traceability-auditor]      traceability-auditor]                    traceability-auditor]
                                                                             │
G7 Integration ◀── G6 Firmware ◀── G5 Verification ◀── G4 RTL ◀──────────────┘
      │                 │                  │                │
      ▼                 ▼                  ▼                ▼
[rtl-reviewer,   [traceability-auditor, [verification-  [rtl-reviewer]
 traceability-    verification-auditor]  auditor]
 auditor]
```

---

## 2. Engineering Agents (Authors — 9)

| Agent | File | Gate(s) | Core Responsibility | Owned Artifacts | Primary Skills |
|---|---|---|---|---|---|
| `requirements-engineer` | [`agents/requirements-engineer.md`](agents/requirements-engineer.md) | `G0` | Audits `README.md` and specs, normalizes `RF`/`RNF` catalog, detects ambiguities/contradictions, defines acceptance criteria and initial traceability | [`docs/01_specification/requirements.md`](../docs/01_specification/requirements.md) | `requirements-audit`, `semantic-traceability-audit` |
| `hardware-architect` | [`agents/hardware-architect.md`](agents/hardware-architect.md) | `G1` | Defines block decomposition, SoC/SPI interface contracts, CSR map, clock/reset, buffering/FIFOs, and module responsibilities | [`docs/02_architecture.md`](../docs/02_architecture.md), `csr_interface.md`, `soc_bus_interface.md`, `diagrams/architecture/` | `architecture-design` |
| `algorithm-designer` | [`agents/algorithm-designer.md`](agents/algorithm-designer.md) | `G2` | Derives per-operation flowcharts (all 11 Flash commands), error paths, safe recovery, and HW/SW responsibility split | [`docs/01_specification/operation_flow.md`](../docs/01_specification/operation_flow.md), [`docs/03_design.md`](../docs/03_design.md), `diagrams/design/flow_*.svg` | `flowchart-derivation` |
| `datapath-designer` | [`agents/datapath-designer.md`](agents/datapath-designer.md) | `G3` | Designs registers, operators, comparators, multiplexers, counters, internal buses, register transfers, and control signals | [`docs/03_design.md`](../docs/03_design.md), `diagrams/design/` | `datapath-derivation` |
| `asm-fsm-designer` | [`agents/asm-fsm-designer.md`](agents/asm-fsm-designer.md) | `G3` | Designs ASM charts, FSM states, transitions, cycle-by-cycle actions, control signals, and SPI Mode 0 timing semantics | [`docs/03_design.md`](../docs/03_design.md), `diagrams/design/` | `asm-fsm-derivation` |
| `rtl-engineer` | [`agents/rtl-engineer.md`](agents/rtl-engineer.md) | `G4` | Implements approved design in synthesizable Verilog-2001, maintains 1:1 mapping, runs local compilation and available lint | `rtl/*.v`, [`rtl/Makefile`](../rtl/Makefile) | `design-to-rtl-mapping`, `local-makefile-workflow` |
| `verification-engineer` | [`agents/verification-engineer.md`](agents/verification-engineer.md) | `G5` | Builds requirement-driven self-checking testbenches, runs real simulations (`make sim`), measures coverage, and documents evidence | `rtl/*_tb.v`, `rtl/waves/*.gtkw`, [`docs/04_verification.md`](../docs/04_verification.md) | `requirement-driven-test-planning`, `local-makefile-workflow` |
| `firmware-engineer` | [`agents/firmware-engineer.md`](agents/firmware-engineer.md) | `G6` | Develops C driver, MMIO API, and software operation sequences/tests against the frozen CSR interface | `firmware/driver/`, `firmware/tests/`, `firmware/examples/`, [`firmware/README.md`](../firmware/README.md) | `architecture-design`, `flowchart-derivation` |
| `integration-engineer` | [`agents/integration-engineer.md`](agents/integration-engineer.md) | `G7` | Integrates `cores/spi_flash/perip_spiflash.v` with FemtoRV32 SoC (`cs3`), FPGA pins/constraints, LUT budget, and bring-up evidence | [`docs/05_integration.md`](../docs/05_integration.md), `diagrams/integration/` | `architecture-design`, `local-makefile-workflow` |

---

## 3. Independent Review Agents (Read-Only — 4)

Independent reviewers have strictly read-only tools (`read_file`, `run_command` for read-only inspection or non-destructive compilation/simulation checks). They **must never** author or edit design, RTL, testbench, firmware, or documentation files.

| Agent | File | Gates Reviewed | Audit Focus | Primary Skills |
|---|---|---|---|---|
| `design-reviewer` | [`agents/design-reviewer.md`](agents/design-reviewer.md) | `G0`, `G1`, `G2`, `G3` | Requirements, architecture, flowcharts, datapath tables, ASM/FSM charts, and G3 datapath-to-ASM cross-review | `independent-design-review`, `datapath-derivation`, `asm-fsm-derivation` |
| `rtl-reviewer` | [`agents/rtl-reviewer.md`](agents/rtl-reviewer.md) | `G4`, `G7` | Synthesizable Verilog-2001 RTL (`RNF-01`, `RNF-03`, `RNF-08`, `RNF-10`, `RNF-12`), 1:1 design mapping, and SoC wrapper contract | `independent-design-review`, `design-to-rtl-mapping` |
| `verification-auditor` | [`agents/verification-auditor.md`](agents/verification-auditor.md) | `G5`, `G6` | Testbenches, real simulation execution logs, waveforms, requirement/11-command coverage, and firmware test claims | `simulation-evidence-review`, `requirement-driven-test-planning` |
| `traceability-auditor` | [`agents/traceability-auditor.md`](agents/traceability-auditor.md) | `G0`, `G1`, `G3`, `G6`, `G7` | End-to-end semantic consistency (CSR offsets, bitfields, signal widths, polarities, opcodes, timing, and orphan checks) | `semantic-traceability-audit` |

---

## 4. Capability Skills (12)

Skills are grouped by engineering capability rather than isolated tasks. Each skill defines required inputs, a deterministic methodology, mandatory output schemas, validation criteria, and anti-patterns. All agents that author or review diagrams under `diagrams/` must also follow `svg-diagram-style`.

### Design (6)

| Skill | Path | Capability |
|---|---|---|
| `requirements-audit` | [`skills/requirements-audit/SKILL.md`](skills/requirements-audit/SKILL.md) | `G0` — `README.md` & spec audit, `RF`/`RNF` normalization, ambiguity/contradiction detection, acceptance criteria |
| `architecture-design` | [`skills/architecture-design/SKILL.md`](skills/architecture-design/SKILL.md) | `G1`/`G6`/`G7` — Block decomposition, SoC/SPI contracts, CSR map, clock/reset, buffering, constraints |
| `flowchart-derivation` | [`skills/flowchart-derivation/SKILL.md`](skills/flowchart-derivation/SKILL.md) | `G2`/`G6` — Per-operation flowcharts, error paths, safe recovery, HW/SW responsibility split |
| `datapath-derivation` | [`skills/datapath-derivation/SKILL.md`](skills/datapath-derivation/SKILL.md) | `G3` — Pre-RTL datapath specification (Registers, Multiplexers, Counters, Operators/Comparators, Control Signals) |
| `asm-fsm-derivation` | [`skills/asm-fsm-derivation/SKILL.md`](skills/asm-fsm-derivation/SKILL.md) | `G3` — Formal ASM charts, FSM transition tables, cycle-by-cycle actions, SPI Mode 0 timing semantics |
| `design-to-rtl-mapping` | [`skills/design-to-rtl-mapping/SKILL.md`](skills/design-to-rtl-mapping/SKILL.md) | `G4` — Strict 1:1 translation from approved architecture/datapath/ASM into Verilog-2001 |

### Verification (2)

| Skill | Path | Capability |
|---|---|---|
| `requirement-driven-test-planning` | [`skills/requirement-driven-test-planning/SKILL.md`](skills/requirement-driven-test-planning/SKILL.md) | `G5` — Requirement-to-test matrices, self-checking Verilog-2001 testbenches, boundary/negative tests, coverage |
| `simulation-evidence-review` | [`skills/simulation-evidence-review/SKILL.md`](skills/simulation-evidence-review/SKILL.md) | `G5`/`G6` — Independent audit of testbenches, real simulation logs, waveforms, and verification claims |

### Tooling (2)

| Skill | Path | Capability |
|---|---|---|
| `local-makefile-workflow` | [`skills/local-makefile-workflow/SKILL.md`](skills/local-makefile-workflow/SKILL.md) | `G4`/`G5`/`G7` — Deterministic `rtl/Makefile` workflow (`iverilog -g2001 -Wall`, lint, `vvp`, `gtkwave`, clean hygiene) |
| `svg-diagram-style` | [`skills/svg-diagram-style/SKILL.md`](skills/svg-diagram-style/SKILL.md) | `G1`–`G7` — Native SVG visual design system (transparent canvas, draw.io pastel palette, typography, `#333` arrows, visual checks) |

### Quality (2)

| Skill | Path | Capability |
|---|---|---|
| `independent-design-review` | [`skills/independent-design-review/SKILL.md`](skills/independent-design-review/SKILL.md) | `G0`–`G4` — Non-author technical review with severity taxonomy (`Blocker`/`Major`/`Minor`/`Question`) and verdicts |
| `semantic-traceability-audit` | [`skills/semantic-traceability-audit/SKILL.md`](skills/semantic-traceability-audit/SKILL.md) | `G0`–`G7` — End-to-end semantic consistency audit across datasheets, specs, design, RTL, tests, firmware, and SoC |

---

## 5. Gate Checklist (`G0`–`G7`)

| Gate | Name | Entry Scope & Exit Condition | Mandatory Reviewer(s) |
|---|---|---|---|
| **G0** | **Specification Baseline** | `README.md`, `docs/01_specification/*`, normalized `RF`/`RNF` catalog, ambiguity/contradiction log, acceptance criteria, and initial traceability audited | `design-reviewer`, `traceability-auditor` |
| **G1** | **Architecture** | Block decomposition, SoC/SPI interface contracts, consolidated CSR map, clock/reset, buffering/FIFOs, and module responsibilities reviewed | `design-reviewer`, `traceability-auditor` |
| **G2** | **Algorithms** | Per-operation flowcharts for all 11 Flash commands, error paths, safe `CS#` recovery, and explicit HW/SW split approved | `design-reviewer` |
| **G3** | **Datapath + ASM** | Complete structural datapath (Registers, Muxes, Counters, Operators/Comparators, Control Signals), ASM/FSM states, cycle-by-cycle Mode 0 semantics, and cross-review passed | `design-reviewer`, `traceability-auditor` |
| **G4** | **RTL** | Verilog-2001 RTL implemented with 1:1 mapping, clean `iverilog -g2001 -Wall` compilation, available lint checks passed, and independently reviewed | `rtl-reviewer` |
| **G5** | **Verification** | Self-checking testbenches executed via `make sim`, 11 commands + boundary/error paths covered, real logs/waveforms audited | `verification-auditor` |
| **G6** | **Firmware** | C driver, MMIO API, and software test sequences aligned with the frozen CSR interface and audited | `traceability-auditor`, `verification-auditor` |
| **G7** | **Integration** | SoC integration (`perip_spiflash.v` at `cs3` / `0x420000–0x42FFFF`), FPGA pins/constraints, `<= 500 LUTs` check, and real hardware bring-up evidence approved | `rtl-reviewer`, `traceability-auditor` |

---

## 6. How to Work with This Structure

1. **Drive everything from chat**: Request work by gate or goal (e.g., *"Run G0 Specification Baseline audit"* or *"Design G1 Architecture"*).
2. **Orchestrator pattern**: The primary assistant dispatches the gate's authoring subagent, then dispatches the independent read-only reviewer subagent(s).
3. **Iterate on findings**: If a reviewer returns `CHANGES REQUESTED` or `BLOCKED`, fixes go back to the original authoring agent and undergo a fresh independent review.
4. **User gate control**: The primary assistant presents the gate deliverables, open decisions, and reviewer verdict so you decide when to advance to the next gate or commit changes.
