---
name: flowchart-derivation
description: >-
  [Design] Derives per-operation flowcharts, control algorithms, error detection and safe
  recovery paths, and explicit hardware/software responsibility splits. Use when authoring
  docs/01_specification/operation_flow.md or flowchart sections in docs/03_design.md.
---

# Flowchart Derivation (`flowchart-derivation`)

## Propósito y alcance

Pertenece a la familia **Design**. Transforma los requisitos de comandos y el contrato arquitectónico en algoritmos operativos y diagramas de flujo sin ambigüedad para cada operación del controlador SPI-Flash, delimitando exactamente qué ejecuta el firmware (Canal 1) y qué ejecuta el hardware (Canal 2).

## Entradas requeridas

1. `docs/01_specification/flash_commands.md` (secuencia de bytes, dummy cycles y reglas de `CS#` para los 11 comandos).
2. `docs/01_specification/csr_interface.md` y `docs/01_specification/soc_bus_interface.md`.
3. `docs/01_specification/operation_flow.md` (flujos existentes).
4. `docs/02_architecture.md` (bloques, buffers y handshakes disponibles).

## Metodología paso a paso

1. **Clasificación de operaciones**: agrupa los 11 comandos según su patrón de trama SPI:
   - Solo opcode (1 byte): `WREN (06h)`, `WRDI (04h)`, `CHIP_ERASE (C7h)`.
   - Opcode + 1 byte estado: `RDSR1 (05h)` (RX), `RDSR2 (35h)` (RX), `WRSR (01h)` (TX).
   - Opcode + dirección 24 bits: `SECTOR_ERASE (20h)`, `BLOCK_ERASE (D8h)`.
   - Opcode + dirección 24 bits + flujo TX/RX: `READ (03h)`, `FAST_READ (0Bh)` (con 1 byte dummy), `PAGE_PROGRAM (02h)`.
2. **Partición explícita Hardware / Software**:
   - Para cada operación, separa en dos carriles o columnas las acciones del **Firmware (CPU sobre MMIO)** y del **Controlador HW (FSM + SPI)**, incluyendo precondiciones obligatorias en Flash (p. ej. `WREN` y polling de `WIP=0` vía `RDSR1` antes de `PAGE_PROGRAM` / `ERASE` / `WRSR`).
3. **Derivación paso a paso del flujo nominal**:
   - Especifica condición de disparo, validación de parámetros (`ADDR`, `LEN`, estado `BUSY`), aserción de `CS#=0`, emisión MSB-first de opcode/dirección/dummy/datos, captura RX o drenado TX, terminación en frontera de byte (`RF-09`) y retorno `CS#=1`.
4. **Derivación de rutas de error y recuperación segura**:
   - Modela explícitamente: intento de inicio con `BUSY=1`, `LEN` fuera de rango (`0` o `>256`), TX FIFO underrun/overrun, RX FIFO overrun/empty-read, timeout (si aplica) y reset asíncrono en mitad de transacción.
   - Define la acción de recuperación para cada error: cómo se levanta `CS#=1` de forma segura, qué flag de error (`ERR`) se activa y cómo vuelve el controlador a `IDLE`.
5. **Mapeo hacia diseño detallado**:
   - Etiqueta cada bloque de decisión y acción del flujo para que `datapath-designer` identifique registros/contadores/comparadores y `asm-fsm-designer` derive estados ASM.

## Artefactos y formato de salida obligatorio

Produce o actualiza `docs/01_specification/operation_flow.md` y la sección de flowcharts de `docs/03_design.md` (más diagramas en `diagrams/design/flow_*.svg` cuando aplique) con:

1. **Tabla de partición HW/SW por operación**: `Paso | Actor (SW/HW) | Canal (MMIO/SPI) | Acción | CSR/Señal involucrada`.
2. **Algoritmo / Flowchart completo por familia de operaciones** (cubriendo los 11 comandos, con nodos de inicio, decisión, transferencia, espera, fin y retorno a Idle).
3. **Matriz de errores y recuperación**: `Condición de error | Cuándo ocurre | Detección | Efecto en CS#/SCLK/CSR | Ruta de recuperación a Idle`.
4. **Checklist de precondiciones de Flash** (regla `WREN` + `WIP` para escritura/borrado y alineación de página de 256 bytes en `PAGE_PROGRAM`).

## Criterios de calidad y validación

- Todo nodo de decisión tiene salidas mutuamente excluyentes y exhaustivas (sin ramas colgantes).
- Toda operación termina explícitamente en `CS# = 1`, `SCLK = 0` y estado Idle observable por firmware.
- Se respeta la terminación exacta en frontera de byte exigida por `RF-09` para `WREN`, `WRSR`, `PAGE_PROGRAM`, `SECTOR_ERASE`, `BLOCK_ERASE` y `CHIP_ERASE`.
- No existe ambigüedad sobre si el polling de `WIP` tras programar/borrar lo hace el firmware o una secuencia hardware.

## Restricciones y antipatrones

- **Prohibido** dejar lazos infinitos sin condición de salida, timeout o salida por reset/error.
- **Prohibido** omitir `FAST_READ` dummy byte (8 ciclos) o mezclar orden LSB/MSB.
- **Antipatrón**: dibujar un diagrama conceptual de alto nivel que oculta cómo se sincronizan la CPU y la FSM durante transferencias multibyte.
