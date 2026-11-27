---
name: asm-fsm-derivation
description: >-
  [Design] Derives formal Algorithmic State Machine (ASM) charts, FSM transition tables,
  cycle-by-cycle control actions, and SPI Mode 0 timing semantics. Use when authoring
  docs/03_design.md (asm.md, fsm.md) or auditing control state machines pre-RTL.
---

# ASM / FSM Derivation (`asm-fsm-derivation`)

## Propósito y alcance

Pertenece a la familia **Design**. Especifica formalmente las máquinas de estado algorítmicas (ASM) y tablas FSM del controlador (`spi_flash_ctrl` y `spi_master`), fijando estados, transiciones, salidas Moore/Mealy, señales de control activas por ciclo y la semántica temporal exacta de `clk`, `SCLK`, `MOSI`, `MISO` y `CS#` en SPI Mode 0.

## Entradas requeridas

1. `docs/01_specification/spi_protocol.md` (reglas de temporización Mode 0 `CPOL=0, CPHA=0`).
2. `docs/01_specification/operation_flow.md` y flowcharts aprobados.
3. Especificación del datapath producida con `datapath-derivation` (tablas de registros, contadores, banderas de estado y señales de control).

## Metodología paso a paso

1. **Partición de control jerárquico (`RNF-10`)**:
   - Define la FSM de alto nivel (`spi_flash_ctrl`: secuencia de transacción CSR/opcode/address/dummy/data/error/done).
   - Define la FSM de bajo nivel (`spi_master`: generación síncrona de `SCLK` con `CLK_DIV`, desplazamiento MSB-first en flanco de bajada de `SCLK` y muestreo de `MISO` en flanco de subida de `SCLK`).
2. **Definición de estados y codificación**:
   - Lista todos los estados con nombre simbólico, propósito, valor de reset (`IDLE`, con `CS#=1`, `SCLK=0`, `MOSI=0` según `RNF-12`) y estrategia de codificación (`localparam` binario/one-hot).
3. **Derivación de la carta ASM y tabla de transiciones**:
   - Para cada estado: define salidas incondicionales (cajas de estado / Moore), decisiones en orden de prioridad (rombos sobre banderas del datapath), salidas condicionales (cajas condicionales / Mealy) y estado siguiente.
   - Asegura asignaciones por defecto en todas las salidas combinacionales para evitar latches implícitos.
4. **Verificación de semántica temporal ciclo a ciclo**:
   - Traza exactamente en qué ciclo de `clk` se carga `shift_tx`, cae `CS#`, sube/baja `SCLK`, cambia `MOSI` (flanco de bajada de `SCLK` o setup previo al primer flanco de subida), se muestrea `MISO` (flanco de subida de `SCLK`), y sube `CS#` en frontera de byte (`RF-09`).
5. **Análisis de completitud y ausencia de bloqueos**:
   - Verifica que todo estado sea alcanzable desde el reset, tenga transición de salida garantizada (sin deadlocks ante errores o `LEN=0`/timeout), y vuelva a estado seguro ante `rst=1`.

## Artefactos y formato de salida obligatorio

Produce o actualiza `docs/03_design.md` (`asm.md`, `fsm.md`) y diagramas en `diagrams/design/` con:

1. **Lista de estados y codificación** (para `spi_flash_ctrl` y `spi_master`).
2. **Tabla completa de transiciones y acciones ASM**:
   - Columnas: `Estado actual | Salidas Moore (incondicionales) | Condición de transición | Salidas Mealy (condicionales) | Estado siguiente`.
3. **Tabla de semántica temporal Mode 0**:
   - Relación exacta entre `clk`, `clk_div_tc`, flanco de subida/bajada de `SCLK`, setup/hold de `MOSI` y captura de `MISO` para el bit 7 (primer bit tras `CS#=0`) hasta el bit 0 y desasertación de `CS#`.
4. **Verificación de consistencia con Datapath**:
   - Confirmación de que cada señal de control usada en la ASM existe en la tabla de señales de control del datapath y cada condición de transición proviene de una bandera o entrada declarada.

## Criterios de calidad y validación

- Todas las condiciones que salen de un mismo estado son mutuamente excluyentes y cubren el 100 % del espacio booleano (rama `else` explícita).
- En `IDLE` tras `rst=1`, se garantiza `CS#=1`, `SCLK=0`, `MOSI=0` (`RNF-12`).
- El primer bit MSB está estable en `MOSI` antes del primer flanco de subida de `SCLK` (SPI Mode 0).
- `CS#` solo regresa a `1` cuando el último bit del último byte ha completado su semiciclo final y `SCLK` está en `0` (`RF-09`).
- No existen estados inalcanzables ni trampas sin salida ante `STATUS.ERR`.

## Restricciones y antipatrones

- **Prohibido** muestrear o cambiar datos usando `posedge SCLK` o `negedge SCLK` en un `always` (`RNF-03`); toda transición usa `posedge clk` con habilitadores síncronos.
- **Prohibido** modificar señales de control sin declararlas previamente en el datapath.
- **Antipatrón**: dejar condiciones de transición ambiguas ("cuando termine SPI") sin referenciar la bandera exacta (`spi_done`, `bit_cnt_tc`, etc.).
