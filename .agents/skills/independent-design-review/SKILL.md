---
name: independent-design-review
description: >-
  [Quality] Conducts structured, non-author technical reviews of requirements,
  architecture, flowcharts, datapaths, ASM/FSM charts, and Verilog-2001 RTL with
  severity-rated findings and formal gate verdicts. Use when reviewing artifacts authored
  by another agent.
---

# Independent Design Review (`independent-design-review`)

## Propósito y alcance

Pertenece a la familia **Quality**. Provee un protocolo riguroso de revisión técnica independiente por pares para los artefactos de especificación, arquitectura, flujo, datapath, ASM/FSM y RTL. Su objetivo es detectar defectos arquitectónicos, ambigüedades, violaciones de temporización/protocolo o incumplimientos de requisitos antes de avanzar a la siguiente compuerta.

## Entradas requeridas

1. Artefactos bajo revisión (requisitos, `02_architecture.md`, `03_design.md`, `diagrams/`, o `rtl/*.v`).
2. Artefactos fuente aguas arriba contra los cuales validar (p. ej. `references/spi_flash/`, `docs/01_specification/*`).
3. Confirmación de que el revisor **no fue autor** de los artefactos revisados.

## Metodología paso a paso

1. **Verificación de independencia**:
   - Comprueba que el revisor no escribió ni editó el artefacto sometido a revisión. Si existiera conflicto de autoría, aborta y solicita otro revisor.
2. **Revisión por lista de verificación específica de la fase**:
   - **Especificación / Arquitectura**: ¿están resueltas las contradicciones CSR? ¿se respeta `0x420000–0x42FFFF`, `cs3` y `RNF-05`? ¿el buffering evita overrun/underrun?
   - **Flowchart**: ¿los 11 comandos y rutas de error están completos? ¿la partición HW/SW es explícita? ¿`CS#` sube en frontera de byte?
   - **Datapath**: ¿están documentados todos los Registros, Muxes, Contadores, Operadores y Señales de control con todos sus campos? ¿hay anchos consistentes y valor de reset?
   - **ASM / FSM**: ¿condiciones mutuamente excluyentes y exhaustivas? ¿SPI Mode 0 exacto (`CPOL=0, CPHA=0`, MSB-first)? ¿estado de reset `CS#=1, SCLK=0, MOSI=0`? ¿sin deadlocks ni relojes derivados?
   - **RTL**: ¿Verilog-2001 estricto (`RNF-01`)? ¿mapeo 1:1 con datapath y ASM? ¿sin latches ni mezcla de `=`/`<=`? ¿`d_out` cumple `RNF-08`?
3. **Clasificación de hallazgos por severidad**:
   - `Blocker`: error funcional, violación de protocolo/timing, contradicción CSR, violación `RNF` o incumplimiento estructural que impide pasar de fase.
   - `Major`: ambigüedad seria, cobertura incompleta, caso límite no manejado o falta de trazabilidad que requiere corrección antes de aprobar.
   - `Minor`: mejora de claridad, estilo o documentación sin riesgo funcional inmediato.
   - `Question`: duda técnica que requiere aclaración del autor antes de cerrar.
4. **Emisión de dictamen formal**:
   - `APPROVED`: 0 `Blocker`, 0 `Major`.
   - `APPROVED WITH COMMENTS`: 0 `Blocker`, 0 `Major`, solo `Minor`.
   - `CHANGES REQUESTED`: al menos 1 `Major` o `Question` bloqueante (0 `Blocker` insalvables), requiere nueva revisión tras corregir.
   - `BLOCKED`: al menos 1 `Blocker` o ausencia de artefactos previos obligatorios.

## Artefactos y formato de salida obligatorio

Produce un **Acta de Revisión Técnica Independiente** (en modo solo lectura, sin editar archivos del autor) con:

1. **Encabezado de revisión**: Fase/Compuerta (`G1`–`G6`), artefactos inspeccionados, fuentes de referencia y declaración de independencia.
2. **Lista de chequeo evaluada**: cada criterio aplicable marcado como `PASS`, `FAIL` o `N/A` con nota breve.
3. **Tabla de hallazgos**:
   - Columnas: `ID | Severidad | Artefacto y ubicación (archivo:línea/sección) | Evidencia concreta | Riesgo técnico | Acción requerida`.
4. **Veredicto final** y condiciones explícitas para desbloquear la siguiente fase.

## Criterios de calidad y validación

- Cada hallazgo cita ubicación exacta (`archivo:línea` o sección) y evidencia observable.
- No existen aprobaciones genéricas ("todo se ve bien") sin checklist evaluada.
- El revisor no corrige el artefacto por su cuenta; devuelve acciones concretas al agente autor.

## Restricciones y antipatrones

- **Prohibido** usar herramientas de edición/escritura sobre los artefactos evaluados.
- **Prohibido** emitir `APPROVED` si existe algún hallazgo `Blocker` o `Major` abierto, o si faltan tablas obligatorias del datapath/ASM.
- **Antipatrón**: revisar RTL solo leyendo estilo de código sin contrastarlo contra las especificaciones de protocolo, CSR, datapath y ASM.
