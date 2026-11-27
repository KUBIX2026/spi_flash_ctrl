# `.agents/` — Arquitectura de Agentes de Ingeniería y Revisión Independiente

Este directorio define la estructura de **agentes especializados**, **revisores independientes** y **skills por capacidad de ingeniería** para el desarrollo top-down del periférico **SPI-Flash Controller** (`spi_flash_ctrl`) del SoC FemtoRV32 (proyecto KUBIX — Diseño Digital I, UNAL).

---

## 1. Metodología Top-Down y Compuertas de Fase

El flujo del proyecto sigue una cadena estricta de ingeniería donde cada etapa produce artefactos verificables antes de pasar a la siguiente:

```text
requirements ──▶ architecture ──▶ flowchart ──▶ datapath ──▶ ASM/FSM ──▶ RTL (Verilog-2001)
     │                │               │            │            │               │
     ▼                ▼               ▼            ▼            ▼               ▼
[design-reviewer / traceability-auditor]                    [rtl-reviewer]
                                                                    │
                                                                    ▼
firmware + integration ◀──── verification (iverilog/vvp) ◀──────────┘
         │                              │
         ▼                              ▼
[traceability-auditor]        [verification-auditor]
```

Ningún agente autor puede revisar ni aprobar sus propios artefactos. Toda transición entre etapas exige aprobación explícita del agente revisor independiente correspondiente.

---

## 2. Agentes de Ingeniería (Autores — 9)

| Agente | Archivo | Responsabilidad principal | Artefactos propios | Skills primarias |
|---|---|---|---|---|
| `requirements-engineer` | [`agents/requirements-engineer.md`](agents/requirements-engineer.md) | Extrae, normaliza (`RF`/`RNF`) y audita requisitos; detecta contradicciones, decisiones pendientes y trazabilidad | [`docs/01_specification/requirements.md`](../docs/01_specification/requirements.md) | `requirements-audit`, `semantic-traceability-audit` |
| `hardware-architect` | [`agents/hardware-architect.md`](agents/hardware-architect.md) | Define descomposición en bloques, contratos de interfaz SoC/SPI, mapa CSR, buffers/FIFOs y restricciones | [`docs/02_architecture.md`](../docs/02_architecture.md), `csr_interface.md`, `soc_bus_interface.md`, `diagrams/architecture/` | `architecture-design` |
| `algorithm-designer` | [`agents/algorithm-designer.md`](agents/algorithm-designer.md) | Deriva diagramas de flujo por operación, algoritmos, manejo de errores, recuperación y partición HW/SW | [`docs/01_specification/operation_flow.md`](../docs/01_specification/operation_flow.md), [`docs/03_design.md`](../docs/03_design.md), `diagrams/design/flow_*.svg` | `flowchart-derivation` |
| `datapath-designer` | [`agents/datapath-designer.md`](agents/datapath-designer.md) | Diseña registros, operadores, muxes, contadores, comparadores, buses, transferencias y tablas de control | [`docs/03_design.md`](../docs/03_design.md), `diagrams/design/` | `datapath-derivation` |
| `asm-fsm-designer` | [`agents/asm-fsm-designer.md`](agents/asm-fsm-designer.md) | Diseña estados, transiciones, acciones por ciclo, señales de control y semántica temporal Mode 0 | [`docs/03_design.md`](../docs/03_design.md), `diagrams/design/` | `asm-fsm-derivation` |
| `rtl-engineer` | [`agents/rtl-engineer.md`](agents/rtl-engineer.md) | Implementa el diseño aprobado en Verilog-2001 sintetizable, mapea artefactos y ejecuta el flujo local | `rtl/*.v`, [`rtl/Makefile`](../rtl/Makefile) | `design-to-rtl-mapping`, `local-makefile-workflow` |
| `verification-engineer` | [`agents/verification-engineer.md`](agents/verification-engineer.md) | Diseña testbenches autochecking derivados de requisitos, casos límite, cobertura y evidencia | `rtl/*_tb.v`, `rtl/waves/*.gtkw`, [`docs/04_verification.md`](../docs/04_verification.md) | `requirement-driven-test-planning`, `local-makefile-workflow` |
| `firmware-engineer` | [`agents/firmware-engineer.md`](agents/firmware-engineer.md) | Desarrolla driver en C, API MMIO, secuencias de operación, ejemplos y pruebas de software | `firmware/driver/`, `firmware/examples/`, `firmware/tests/` | `architecture-design`, `flowchart-derivation` |
| `integration-engineer` | [`agents/integration-engineer.md`](agents/integration-engineer.md) | Integra `cores/spi_flash/perip_spiflash.v` con el SoC FemtoRV32 (`cs3`), pines FPGA, restricciones y bring-up | [`docs/05_integration.md`](../docs/05_integration.md) | `architecture-design`, `local-makefile-workflow` |

---

## 3. Agentes de Revisión Independiente (Solo lectura — 4)

Estos agentes **tienen prohibido crear o editar artefactos de diseño, código o documentación** (sus herramientas están restringidas a lectura y ejecución de verificación). Su función es emitir dictámenes técnicos con evidencia verificable.

| Agente | Archivo | Qué revisa | Skills primarias |
|---|---|---|---|
| `design-reviewer` | [`agents/design-reviewer.md`](agents/design-reviewer.md) | Requisitos, arquitectura, flowcharts, datapath y ASM/FSM antes de habilitar RTL | `independent-design-review`, `datapath-derivation`, `asm-fsm-derivation` |
| `rtl-reviewer` | [`agents/rtl-reviewer.md`](agents/rtl-reviewer.md) | Implementación Verilog-2001 frente a arquitectura, datapath, ASM y requisitos `RNF` | `independent-design-review`, `design-to-rtl-mapping` |
| `verification-auditor` | [`agents/verification-auditor.md`](agents/verification-auditor.md) | Testbenches, logs de simulación (`iverilog`/`vvp`), ondas, cobertura y validez de claims | `simulation-evidence-review`, `requirement-driven-test-planning` |
| `traceability-auditor` | [`agents/traceability-auditor.md`](agents/traceability-auditor.md) | Cadena completa de trazabilidad semántica y consistencia documental de extremo a extremo | `semantic-traceability-audit` |

---

## 4. Skills por Capacidad de Ingeniería (11)

Cada skill encapsula una metodología reproducible con entradas, pasos obligatorios, formato de salida, criterios de calidad y antipatrones.

### Design (6)

| Skill | Ruta | Capacidad |
|---|---|---|
| `requirements-audit` | [`skills/requirements-audit/SKILL.md`](skills/requirements-audit/SKILL.md) | Extracción, normalización (`RF`/`RNF`), detección de contradicciones y criterios de aceptación |
| `architecture-design` | [`skills/architecture-design/SKILL.md`](skills/architecture-design/SKILL.md) | Descomposición en bloques, contratos de bus/SPI, CSR, FIFOs y restricciones |
| `flowchart-derivation` | [`skills/flowchart-derivation/SKILL.md`](skills/flowchart-derivation/SKILL.md) | Derivación de diagramas de flujo por operación, errores, recuperación y división HW/SW |
| `datapath-derivation` | [`skills/datapath-derivation/SKILL.md`](skills/datapath-derivation/SKILL.md) | Especificación formal pre-RTL de registros, muxes, contadores, operadores, comparadores y señales de control |
| `asm-fsm-derivation` | [`skills/asm-fsm-derivation/SKILL.md`](skills/asm-fsm-derivation/SKILL.md) | Derivación formal de cartas ASM, tablas FSM, acciones por ciclo y semántica temporal SPI Mode 0 |
| `design-to-rtl-mapping` | [`skills/design-to-rtl-mapping/SKILL.md`](skills/design-to-rtl-mapping/SKILL.md) | Traducción 1:1 de arquitectura/datapath/ASM a Verilog-2001 sintetizable |

### Verification (2)

| Skill | Ruta | Capacidad |
|---|---|---|
| `requirement-driven-test-planning` | [`skills/requirement-driven-test-planning/SKILL.md`](skills/requirement-driven-test-planning/SKILL.md) | Planes de prueba por requisito, testbenches autochecking, casos límite y cobertura |
| `simulation-evidence-review` | [`skills/simulation-evidence-review/SKILL.md`](skills/simulation-evidence-review/SKILL.md) | Auditoría independiente de testbenches, logs, ondas y veracidad de evidencia |

### Tooling (1)

| Skill | Ruta | Capacidad |
|---|---|---|
| `local-makefile-workflow` | [`skills/local-makefile-workflow/SKILL.md`](skills/local-makefile-workflow/SKILL.md) | Flujo local reproducible en `rtl/Makefile` (`iverilog -g2001 -Wall`, `vvp`, `gtkwave`, limpieza) |

### Quality (2)

| Skill | Ruta | Capacidad |
|---|---|---|
| `independent-design-review` | [`skills/independent-design-review/SKILL.md`](skills/independent-design-review/SKILL.md) | Revisión técnica independiente con taxonomía de severidad (`Blocker`/`Major`/`Minor`/`Question`) y veredicto |
| `semantic-traceability-audit` | [`skills/semantic-traceability-audit/SKILL.md`](skills/semantic-traceability-audit/SKILL.md) | Auditoría semántica de extremo a extremo (offsets, bits, señales, anchos, polaridades, timing y cobertura) |

---

## 5. Checklist de Compuertas de Revisión

| Compuerta | Artefactos de entrada | Revisor obligatorio | Condición de paso |
|---|---|---|---|
| **G1 — Especificación** | `docs/01_specification/*` | `design-reviewer` + `traceability-auditor` | Sin contradicciones CSR/opcodes; matriz de requisitos completa |
| **G2 — Arquitectura y Flujos** | `docs/02_architecture.md`, `operation_flow.md` | `design-reviewer` | Contratos HW/SW y bloques cerrados; sin `Blocker` abiertos |
| **G3 — Diseño Detallado Pre-RTL** | `docs/03_design.md` (flowchart, datapath, ASM/FSM) | `design-reviewer` + `traceability-auditor` | Tablas de registros, muxes, contadores, operadores, control y ASM completas |
| **G4 — Implementación RTL** | `rtl/*.v`, `rtl/Makefile` | `rtl-reviewer` | Compila con `iverilog -g2001 -Wall`; mapeo 1:1 verificado |
| **G5 — Verificación Funcional** | `rtl/*_tb.v`, `docs/04_verification.md` | `verification-auditor` | Todos los `RF`/`RNF` y los 11 comandos probados con logs reproducibles |
| **G6 — Firmware e Integración SoC** | `firmware/`, `docs/05_integration.md` | `rtl-reviewer` + `traceability-auditor` | Contrato `perip_spiflash` intacto; `RNF-05` respetado; trazabilidad cerrada |
