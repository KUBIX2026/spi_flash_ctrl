---
name: requirement-driven-test-planning
description: >-
  [Verification] Creates requirement-driven verification plans and self-checking
  Verilog-2001 testbenches covering all 11 SPI Flash commands, boundary cases, error
  paths, and coverage metrics. Use when authoring docs/04_verification.md or rtl/*_tb.v.
---

# Requirement-Driven Test Planning (`requirement-driven-test-planning`)

## Propósito y alcance

Pertenece a la familia **Verification**. Define una metodología sistemática para derivar planes de prueba y testbenches autochecking en Verilog-2001 directamente desde `RF-01..RF-30` y `RNF-01..RNF-12`, asegurando cobertura funcional completa de los 11 comandos Flash, condiciones límite y rutas de error.

## Entradas requeridas

1. `docs/01_specification/requirements.md` (criterios de aceptación §6.2 y matriz `RF`/`RNF`).
2. `docs/01_specification/flash_commands.md` y `references/spi_flash/` (comportamiento esperado del dispositivo W25Q128JV).
3. `docs/02_architecture.md` y `docs/03_design.md` (mapa CSR vigente, datapath y ASM).
4. Módulos RTL en `rtl/*.v` y `rtl/Makefile`.

## Metodología paso a paso

1. **Matriz requisito → caso de prueba**:
   - Mapea cada `RF` y `RNF` verificable en simulación a al menos un escenario de prueba concreto con estímulo, precondición y resultado esperado.
2. **Cobertura mínima obligatoria de comandos y casos límite**:
   - **11 comandos SPI (`RNF-09`)**: `WREN (06h)`, `WRDI (04h)`, `RDSR1 (05h)`, `RDSR2 (35h)`, `WRSR (01h)`, `READ (03h)`, `FAST_READ (0Bh)` (verificando el byte dummy de 8 ciclos), `PAGE_PROGRAM (02h)`, `SECTOR_ERASE (20h)`, `BLOCK_ERASE (D8h)`, `CHIP_ERASE (C7h)`.
   - **Casos límite y negativos**:
     - `LEN = 1` y `LEN = 256` (y límites `LEN = 0` / `>256` según `RF-06`).
     - `CLK_DIV` en mínimo (`0`) y máximo soportado (`RF-08`).
     - Escritura a `DATA` con TX FIFO lleno → ignorado + `STATUS.ERR` (`RF-28`).
     - Lectura de `DATA` con RX FIFO vacío → `0x00000000` + `STATUS.ERR` (`RF-29`).
     - Comportamiento de `STATUS.DONE` clear-on-read (`RF-23`) y espejo de `WIP`/`WEL` desde `RDSR1` (`RF-25`).
     - Aislamiento cuando `cs = 0` (`RF-02`): escrituras ignoradas y `d_out == 32'h0` (o estado definido).
     - Reset en estado idle (`CS#=1, SCLK=0, MOSI=0` por `RNF-12`) y reset en mitad de transacción.
     - Verificación de protocolo Mode 0 en el bus SPI (`SCLK` inactivo en `0`, muestreo en subida, cambio en bajada, `CS#` en frontera de byte).
3. **Modelo conductual de Flash SPI en el testbench**:
   - Implementa un slave SPI Mode 0 en Verilog-2001 que verifique en vivo `CPOL=0/CPHA=0`, opcode recibido, dirección de 24 bits, dummy byte en `0Bh`, estado `WEL`/`WIP`, almacenamiento de memoria simulada y retorno de bytes por `MISO`.
4. **Autochecking y reportes deterministas**:
   - Todo testbench debe ser autochecking: compara cada byte leído, cada bandera CSR y cada protocolo de pin contra oráculos esperados, contabiliza `pass_count` y `fail_count`, incluye watchdog de timeout para evitar lazos infinitos y termina con `$fatal(1, ...)` o código de salida no nulo si `fail_count > 0`.

## Artefactos y formato de salida obligatorio

Produce o actualiza `docs/04_verification.md` y los testbenches en `rtl/*_tb.v` (más archivos `.gtkw` en `rtl/waves/`) con:

1. **Plan de verificación y matriz de trazabilidad**:
   - Columnas: `Test ID | Objetivo | Requisitos cubiertos (RF/RNF) | Estímulo / Precondición | Oráculo de aceptación | Archivo TB`.
2. **Testbench(es) Verilog-2001 autochecking** en `rtl/` ejecutables vía `make sim`.
3. **Resumen de cobertura funcional**:
   - Tabla de los 11 comandos, casos de error, límites de `LEN`/`CLK_DIV` y verificación Mode 0.

## Criterios de calidad y validación

- Cero pruebas que requieran inspección visual manual de ondas para saber si pasaron (`RNF-04`).
- Todo `FAIL` aborta o retorna código de error distinto de cero al sistema operativo.
- Cada testbench verifica tanto el lado MMIO (`d_out`, `STATUS`, `DATA`) como las señales físicas SPI (`CS#`, `SCLK`, `MOSI`, `MISO`).
- Los 11 comandos y todas las rutas de error documentadas en `requirements.md` §6.2 están cubiertos.

## Restricciones y antipatrones

- **Prohibido** escribir testbenches "solo de humo" que únicamente generan `.vcd` sin aserciones automáticas.
- **Prohibido** usar constructos SystemVerilog en `rtl/*_tb.v`; mantener compatibilidad `iverilog -g2001`.
- **Antipatrón**: validar `READ` leyendo de un arreglo interno del TB sin comprobar que `MOSI` realmente transmitió el opcode `03h` y los 24 bits de dirección en orden MSB-first.
