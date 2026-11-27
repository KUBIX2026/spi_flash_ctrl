---
name: semantic-traceability-audit
description: >-
  [Quality] Audits end-to-end semantic consistency and traceability across datasheet
  references, specification, architecture, design, RTL, verification, firmware, and
  integration. Use to verify offsets, bitfields, signal widths, polarities, and coverage.
---

# Semantic Traceability Audit (`semantic-traceability-audit`)

## Propósito y alcance

Pertenece a la familia **Quality**. Audita de extremo a extremo la cadena documental y técnica del proyecto (`references/spi_flash/` → `docs/01_specification/` → `docs/02_architecture.md` → `docs/03_design.md` → `rtl/` → `docs/04_verification.md` → `firmware/` → `docs/05_integration.md`), validando **coherencia semántica real** y no únicamente presencia nominal de identificadores en una tabla.

## Entradas requeridas

1. Cadena completa de artefactos disponibles hasta la fase actual:
   - `references/spi_flash/*`
   - `docs/01_specification/*`
   - `docs/02_architecture.md`, `docs/03_design.md`, `docs/04_verification.md`, `docs/05_integration.md`
   - `diagrams/*`
   - `rtl/*`, `firmware/*`
2. Matriz de trazabilidad de `docs/01_specification/requirements.md` y mapeos de diseño/verificación.

## Metodología paso a paso

1. **Verificación de cadena estructural (hacia adelante y hacia atrás)**:
   - Comprueba que cada `RF`/`RNF` tenga fuente aguas arriba y objetivo aguas abajo (bloque arquitectónico, señal/estado de diseño, módulo/símbolo RTL, caso de prueba, rutina de firmware).
   - Detecta requisitos huérfanos (sin prueba), código/registros huérfanos (no respaldados por ningún requisito) y promesas documentales incumplidas ("Pending"/"TBD" en fases supuestamente cerradas).
2. **Auditoría semántica cruzada (valores y contratos exactos)**:
   - **Offsets CSR y direcciones**: compara offset, dirección CPU (`0x42xxxx`), nombre de registro, ancho, bits y efecto de lectura/escritura entre `requirements.md`, `csr_interface.md`, `soc_bus_interface.md`, `operation_flow.md`, `02_architecture.md`, `rtl/*.v` y `firmware/driver/*`.
   - **Opcodes y tramas SPI**: compara los 11 opcodes (`06h`, `04h`, `05h`, `35h`, `01h`, `03h`, `0Bh`, `02h`, `20h`, `D8h`, `C7h`), dummy bytes y requisitos de dirección de 24 bits contra `references/spi_flash/`.
   - **Señales, anchos y polaridades**: compara nombres, bit-widths, activo-alto vs activo-bajo (`rst`, `cs`/`CSC`, `CS#`, `DONE`, `BUSY`, `ERR`, `WORD_RDY`, `LAST`) entre diagramas SVG, tablas Markdown, datapath/ASM y puertos RTL.
   - **Semántica temporal**: verifica acuerdo en SPI Mode 0 (`CPOL=0, CPHA=0`), fórmula de `CLK_DIV` y latencia de `d_out`.
3. **Clasificación de rupturas semánticas**:
   - Distingue entre brechas esperadas por fase aún no iniciada (`Pending` explícito) y contradicciones activas entre documentos supuestamente vigentes.

## Artefactos y formato de salida obligatorio

Emite un **Reporte de Auditoría de Trazabilidad Semántica** (sin modificar los documentos auditados cuando actúa el `traceability-auditor`) con:

1. **Mapa de cobertura de la cadena**: estado por eslabón (`Spec → Arch → Design → RTL → Verif → FW → Integ`).
2. **Matriz de verificación semántica cruzada**:
   - Columnas: `Concepto (CSR / Señal / Opcode / RF-RNF) | Fuente A | Fuente B | ¿Coinciden? | Divergencia exacta`.
3. **Lista de huérfanos y brechas**: requisitos sin prueba, registros/señales sin requisito, o secciones con discrepancias de nombre/ancho/offset.
4. **Dictamen de consistencia**: `CONSISTENT` / `DRIFT DETECTED` / `BROKEN TRACEABILITY`.

## Criterios de calidad y validación

- Detecta diferencias sutiles (p. ej. un registro que en un doc es FIFO `0x0C` y en otro es streaming `0x11` o `READ_CMD` en `0x07`) con citas exactas de archivo y línea.
- Toda divergencia entre dos documentos vigentes se reporta explícitamente con impacto en firmware, RTL y testbenches.
- Ningún vínculo de trazabilidad se marca completo si solo coincide el ID pero difiere el significado técnico.

## Restricciones y antipatrones

- **Prohibido** asumir que dos documentos coinciden solo porque ambos mencionan `RF-03` o `STATUS`.
- **Prohibido** que el `traceability-auditor` modifique los artefactos fuente durante la auditoría (debe reportar al autor responsable).
- **Antipatrón**: reportar trazabilidad "100 % completa" cuando `docs/02_architecture.md`, `03_design.md` o `04_verification.md` siguen en estado `Pending`.
