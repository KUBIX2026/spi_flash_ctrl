---
name: design-to-rtl-mapping
description: >-
  [Design] Translates approved architecture, datapath, and ASM/FSM specifications into
  synthesizable Verilog-2001 RTL with strict 1:1 traceability and compliance checks. Use
  when implementing or reviewing modules in rtl/*.v or cores/spi_flash/perip_spiflash.v.
---

# Design-to-RTL Mapping (`design-to-rtl-mapping`)

## Propósito y alcance

Pertenece a la familia **Design**. Garantiza que la implementación en **Verilog-2001** sintetizable dentro de `rtl/` sea una traducción fiel, trazable 1:1 y libre de desviaciones silenciosas respecto a la arquitectura, el datapath y las cartas ASM/FSM aprobadas.

## Entradas requeridas

1. `docs/02_architecture.md` (contratos de interfaz y mapa CSR).
2. `docs/03_design.md` (tablas aprobadas de datapath y ASM/FSM).
3. `docs/01_specification/requirements.md` (en especial `RNF-01`, `RNF-03`, `RNF-05`, `RNF-07`, `RNF-08`, `RNF-10`, `RNF-12`).
4. dictamen aprobatorio previo de `design-reviewer`.

## Metodología paso a paso

1. **Verificación de compuerta pre-RTL**:
   - Comprueba que la especificación de arquitectura, datapath y ASM/FSM no tenga hallazgos `Blocker` abiertos. Si faltan tablas del datapath o hay contradicciones CSR, detén la codificación y devuelve al diseñador correspondiente.
2. **Construcción de la tabla de mapeo 1:1**:
   - Asocia cada bloque arquitectónico a un archivo/módulo `.v` (`spi_master.v`, `spi_flash_ctrl.v`, `perip_spiflash.v`).
   - Asocia cada registro, mux, contador, operador y señal de control del datapath a su declaración exacta `reg`/`wire` y bloque `always` en Verilog-2001.
   - Asocia cada estado de la ASM a un `localparam` y su `case(state)` correspondiente.
3. **Implementación en Verilog-2001 estricto (`RNF-01`)**:
   - Usa exclusivamente sintaxis IEEE 1364-2001 (`module`, `input`, `output reg`, `localparam`, `always @(posedge clk or posedge rst)`, `always @(*)`).
   - Separa claramente bloques secuenciales (`<=`) y lógica combinacional (`=`, con valores por defecto al inicio del `always @(*)` para evitar latches).
   - Implementa la respuesta del bus SoC (`d_out`) respetando `cs`/`CSC` (`RF-02`) y `RNF-08` (máx. una etapa de registro síncrona).
4. **Control de reloj y reset (`RNF-03`, `RNF-12`)**:
   - Todos los registros operan bajo `posedge clk` con `posedge rst` (reset asíncrono activo en alto).
   - Garantiza que `SCLK` se genere síncronamente como salida combinacional o registrada desde `clk`, nunca en listas de sensibilidad `@(posedge sclk)`.
   - Verifica valores de reset: `cs_n <= 1'b1`, `sclk <= 1'b0`, `mosi <= 1'b0`.
5. **Compilación limpia y verificación de mapeo**:
   - Ejecuta la compilación local con `iverilog -g2001 -Wall` (via `local-makefile-workflow`) y resuelve todos los warnings (anchos truncados, señales sin usar, latches).

## Artefactos y formato de salida obligatorio

Produce los módulos RTL en `rtl/` y la tabla de mapeo en `docs/03_design.md` (o sección de mapeo RTL) con:

1. **Archivos Verilog-2001 sintetizables** en `rtl/` (mínimo `spi_master.v` y `spi_flash_ctrl.v`, más el wrapper `perip_spiflash.v` compatible con el contrato del SoC).
2. **Tabla de mapeo Diseño → RTL**:
   - Columnas: `Artefacto de diseño (Bloque / Registro / Estado / Señal) | Archivo Verilog | Símbolo RTL | Líneas | Notas de verificación`.
3. **Lista de verificación Verilog-2001 y síntesis**:
   - Cero construcciones SystemVerilog, cero latches inferidos, cero warnings en `iverilog -g2001 -Wall`, cumplimiento de `RNF-03`, `RNF-08`, `RNF-10`, `RNF-12`.

## Criterios de calidad y validación

- Todo módulo compila con `iverilog -g2001 -Wall` sin errores ni advertencias.
- Cada registro, ancho, mux, contador y estado en el RTL corresponde exactamente al diseño documentado en `docs/03_design.md`.
- No hay lógica combinacional de más de una etapa registrada en la ruta `cs -> d_out`.
- El RTL no toca archivos fuera de `rtl/` o `cores/spi_flash/` (respetando `RNF-05`).

## Restricciones y antipatrones

- **Prohibido** usar SystemVerilog (`logic`, `always_ff`, `always_comb`, `always_latch`, `enum`, `typedef`, `interface`, `package`).
- **Prohibido** cambiar silenciosamente el mapa CSR, anchos de registros o transiciones FSM al codificar Verilog; cualquier cambio requerido debe volver a `docs/02_architecture.md` / `docs/03_design.md`.
- **Antipatrón**: mezclar asignaciones bloqueantes (`=`) y no bloqueantes (`<=`) en un mismo bloque `always` o usar `#delays` sintetizables en módulos RTL (solo permitidos en testbenches).
