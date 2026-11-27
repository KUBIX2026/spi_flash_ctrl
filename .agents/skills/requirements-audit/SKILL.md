---
name: requirements-audit
description: >-
  [Design] Extracts, normalizes, and audits functional (RF) and non-functional (RNF)
  requirements, detecting cross-document contradictions, open decisions, acceptance
  criteria, and traceability links. Use when authoring or auditing specification
  requirements in docs/01_specification/.
---

# Requirements Audit (`requirements-audit`)

## Propósito y alcance

Pertenece a la familia **Design**. Proporciona una metodología reproducible para extraer, normalizar y auditar requisitos funcionales (`RF-NN`) y no funcionales (`RNF-NN`) del controlador SPI-Flash (`spi_flash_ctrl`), asegurando que cada requisito sea verificable, no ambiguo, libre de contradicciones y trazable hacia la arquitectura y la verificación.

## Entradas requeridas

1. Especificación de dispositivo, protocolo y comandos:
   - `docs/01_specification/flash_memory.md`
   - `docs/01_specification/spi_protocol.md`
   - `docs/01_specification/flash_commands.md`
2. Interfaz SoC y CSR vigentes:
   - `docs/01_specification/soc_bus_interface.md`
   - `docs/01_specification/csr_interface.md`
   - `docs/01_specification/operation_flow.md`
3. Fuente física de referencia:
   - `references/spi_flash/` (datasheet W25Q128JV y extractos de comandos/timing).
4. Requisitos previos (si existen):
   - `docs/01_specification/requirements.md`.

## Metodología paso a paso

1. **Inventario de fuentes**: lee todas las entradas y extrae restricciones de hardware, puertos SoC (`d_in`, `cs`/`CSC`, `addr`, `rd`, `wr`, `d_out`), comandos SPI (11 opcodes), tiempos Mode 0, buffers/FIFOs y reglas no funcionales (`Verilog-2001`, presupuesto LUTs, reloj único, reset).
2. **Normalización de requisitos (`RF-NN`, `RNF-NN`)**:
   - Redacta cada requisito de forma atómica ("El controlador debe..."), medible y sin términos vagos ("rápido", "suficiente", "adecuado").
   - Asigna identificador único estable, categoría, fuente autoritativa y criterio de verificación.
3. **Detección de contradicciones entre documentos**:
   - Compara explícitamente offsets CSR, nombres de registros/flags, modelo de buffer (FIFO vs palabra 32-bit/streaming), condición de `DONE`/`LAST`/`BUSY` y manejo de `LEN` entre `requirements.md`, `csr_interface.md`, `soc_bus_interface.md` y `operation_flow.md`.
   - Documenta toda discrepancia como conflicto abierto con su impacto en diseño y RTL.
4. **Registro de decisiones pendientes (TBD)**:
   - Identifica todo parámetro no cerrado (p. ej., comportamiento de clamping vs rechazo en `LEN`, profundidad de buffer, ancho de `CLK_DIV`, manejo de timeout) y asigna dueño e impacto.
5. **Derivación de criterios de aceptación y trazabilidad**:
   - Vincula cada `RF` y `RNF` a su fuente de origen, elemento de arquitectura/CSR esperado y prueba de verificación mínima requerida.
   - Identifica requisitos huérfanos (sin fuente o sin criterio de prueba) y comandos/registros sin requisito asociado.

## Artefactos y formato de salida obligatorio

Actualiza o produce las siguientes secciones obligatorias (en `docs/01_specification/requirements.md` o reporte de auditoría de requisitos):

1. **Tabla de requisitos normalizados (`RF-NN` y `RNF-NN`)**:
   - Columnas: `ID | Categoría | Enunciado verificable | Fuente exacta | Método de verificación | Estado (Cerrado / Conflicto / TBD)`.
2. **Registro de contradicciones**:
   - Columnas: `ID Conflicto | Documento A (sección/línea) | Documento B (sección/línea) | Descripción exacta | Impacto técnico | Resolución propuesta`.
3. **Registro de decisiones pendientes (TBD)**:
   - Columnas: `ID TBD | Pregunta técnica | Opciones | Responsable | Bloquea fase`.
4. **Criterios de aceptación medibles**:
   - Lista verificable a nivel documental (pre-arquitectura) y a nivel de implementación (para `04_verification.md`).
5. **Matriz de trazabilidad inicial**:
   - Cobertura 100 % de los 11 comandos Flash, interfaz SoC, interfaz SPI Mode 0, reporte de estado y restricciones `RNF`.

## Criterios de calidad y validación

- Ningún requisito agrupa dos comportamientos independientes verificables por separado.
- El 100 % de los comandos soportados en `flash_commands.md` tiene al menos un `RF` explícito.
- El 100 % de los `RF`/`RNF` tiene criterio de aceptación observable en simulación o inspección RTL.
- Todas las divergencias entre `soc_bus_interface.md`, `csr_interface.md`, `operation_flow.md` y `requirements.md` están explícitamente listadas en el registro de contradicciones; ninguna se oculta ni se resuelve silenciosamente sin trazabilidad.

## Restricciones y antipatrones

- **Prohibido** inventar requisitos que contradigan `references/spi_flash/` o el contrato del SoC FemtoRV32 (`0x420000–0x42FFFF`, `cs3`).
- **Prohibido** marcar un requisito como aprobado o cerrado si existe una contradicción abierta sobre sus registros o flujo.
- **Antipatrón**: copiar tablas viejas sin verificar si los nombres de registros o flags coinciden con la versión vigente de `soc_bus_interface.md` y `operation_flow.md`.
