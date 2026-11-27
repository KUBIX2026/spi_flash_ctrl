---
trigger: always_on
---

# Reglas de Flujo de Ingeniería — `spi_flash_ctrl`

Estas reglas gobiernan todo trabajo de especificación, diseño, RTL, verificación, firmware e integración dentro del repositorio `spi_flash_ctrl`.

## 1. Compuertas Top-Down Obligatorias

Sigue estrictamente la metodología del proyecto (`specification → architecture → flowchart → datapath → ASM/FSM → RTL → verification → firmware → integration`):

1. **No escribir RTL ni testbenches finales** antes de contar con requisitos normalizados, contrato CSR/bus consistente, diagramas de flujo por operación, especificación completa de datapath y tablas ASM/FSM revisadas.
2. **Reconciliar contradicciones documentales primero**: cualquier discrepancia entre `docs/01_specification/requirements.md`, `csr_interface.md`, `soc_bus_interface.md` y `operation_flow.md` debe registrarse y resolverse antes de congelar arquitectura o RTL.
3. **Respetar las fuentes de verdad del dominio**: las hojas de datos en `references/spi_flash/` (W25Q128JV) y las interfaces del SoC FemtoRV32 prevalecen sobre suposiciones implícitas.

## 2. Separación Estricta Autor / Revisor

Un agente **nunca** debe producir un artefacto, auditarlo por su cuenta y declararlo aprobado:

- Los **9 agentes de ingeniería** (`requirements-engineer`, `hardware-architect`, `algorithm-designer`, `datapath-designer`, `asm-fsm-designer`, `rtl-engineer`, `verification-engineer`, `firmware-engineer`, `integration-engineer`) crean o modifican artefactos usando sus skills y entregan trabajo listo para revisión.
- Los **4 agentes de revisión independiente** (`design-reviewer`, `rtl-reviewer`, `verification-auditor`, `traceability-auditor`) operan en modo solo lectura sobre los artefactos de otros autores y emiten veredictos (`APPROVED`, `APPROVED WITH COMMENTS`, `CHANGES REQUESTED`, `BLOCKED`).
- Ante un veredicto `CHANGES REQUESTED` o `BLOCKED`, las correcciones regresan al agente autor correspondiente y deben someterse a una nueva pasada de revisión independiente.

## 3. Enrutamiento de Tareas a Agentes y Skills

| Tipo de tarea | Agente autor | Skill(s) obligatoria(s) | Revisor independiente |
|---|---|---|---|
| Requisitos y consistencia inicial | `requirements-engineer` | `requirements-audit`, `semantic-traceability-audit` | `design-reviewer`, `traceability-auditor` |
| Bloques, buses, CSR y buffers | `hardware-architect` | `architecture-design` | `design-reviewer`, `traceability-auditor` |
| Flujos por operación, errores y HW/SW | `algorithm-designer` | `flowchart-derivation` | `design-reviewer` |
| Registros, muxes, contadores, operadores y control | `datapath-designer` | `datapath-derivation` | `design-reviewer` |
| Estados ASM/FSM y temporalidad | `asm-fsm-designer` | `asm-fsm-derivation` | `design-reviewer` |
| RTL sintetizable y compilación local | `rtl-engineer` | `design-to-rtl-mapping`, `local-makefile-workflow` | `rtl-reviewer` |
| Testbenches y evidencia de simulación | `verification-engineer` | `requirement-driven-test-planning`, `local-makefile-workflow` | `verification-auditor` |
| Driver C, ejemplos y tests de firmware | `firmware-engineer` | `architecture-design`, `flowchart-derivation` | `traceability-auditor`, `verification-auditor` |
| Integración SoC/FPGA (`perip_spiflash.v`) | `integration-engineer` | `architecture-design`, `local-makefile-workflow` | `rtl-reviewer`, `traceability-auditor` |

## 4. Restricciones Técnicas No Negociables

- **Lenguaje RTL (`RNF-01`)**: exclusivamente **Verilog-2001** sintetizable (`iverilog -g2001 -Wall`). Prohibido usar construcciones SystemVerilog (`logic`, `always_ff`, `always_comb`, `enum`, `struct`, `interface`).
- **Dominio de reloj y reset (`RNF-03`, `RNF-12`)**: un único reloj del sistema `clk` con reset asíncrono activo en alto `rst`. Ningún flip-flop interno puede usar `SCLK` u otra señal derivada como reloj. En reset: `CS# = 1`, `SCLK = 0`, `MOSI = 0`.
- **Protocolo SPI (`RF-07`, `RNF-07`)**: exclusivamente Standard SPI de 4 hilos (`SCLK`, `MOSI`, `MISO`, `CS#`) en **Mode 0** (`CPOL=0`, `CPHA=0`, MSB-first). Prohibido Dual o Quad SPI.
- **Contrato SoC (`RF-01`, `RF-02`, `RNF-05`, `RNF-08`)**: ventana `0x420000–0x42FFFF` (64 KB), selección `cs3` (`CSC`), puertos estándar (`clk`, `rst`, `d_in[31:0]`, `cs`/`CSC`, `addr`, `rd`, `wr`, `d_out[31:0]`), destino `cores/spi_flash/perip_spiflash.v`. Prohibido modificar FemtoRV32, el decodificador de direcciones u otros periféricos.
- **Evidencia verificable (`RNF-04`, `RNF-09`)**: toda afirmación de verificación debe respaldarse con comandos reproducibles (`make sim` / `iverilog` + `vvp`), salidas reales y cobertura de los 11 comandos de Flash y rutas de error.
