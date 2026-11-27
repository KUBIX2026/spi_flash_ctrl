---
name: local-makefile-workflow
description: >-
  [Tooling] Establishes and runs the deterministic local RTL build, lint, simulation,
  waveform inspection, and cleanup workflow via rtl/Makefile using iverilog, vvp, and
  gtkwave. Use when configuring rtl/Makefile or compiling and simulating RTL.
---

# Local Makefile Workflow (`local-makefile-workflow`)

## Propósito y alcance

Pertenece a la familia **Tooling**. Estandariza el flujo local reproducible de compilación, análisis de advertencias, simulación y limpieza de artefactos en `rtl/Makefile` utilizando las herramientas del curso (`iverilog`, `vvp`, `gtkwave`) y respetando `.gitignore`.

## Entradas requeridas

1. `rtl/Makefile` (actualmente punto de entrada de simulación indicado en `README.md`).
2. Archivos fuente RTL (`rtl/*.v`) y testbenches (`rtl/*_tb.v`).
3. `.gitignore` en la raíz del repositorio (que ya ignora `*.out`, `*.vcd`, `*.fst`, `*.vvp`, `*.lxt2`, `*.ghw`, `*.json`).
4. `README.md` §5 (*Quick Start*: `make sim`, `make waves`).

## Metodología paso a paso

1. **Definición de targets estándar en `rtl/Makefile`**:
   - `all` / `sim`: compila con `iverilog -g2001 -Wall -Wextra` (o `-g2001 -Wall` si `-Wextra` no aplica en la versión instalada) hacia un binario `.vvp` y ejecuta `vvp` con propagación de código de salida.
   - `compile` / `lint`: compila únicamente los módulos RTL sintetizables (sin testbench) con `-g2001 -Wall` para detectar errores de sintaxis, anchos incompatibles o señales no declaradas.
   - `waves`: abre GTKWave sobre el `.vcd` y el `.gtkw` correspondiente (si existe) tras asegurar la simulación.
   - `clean`: elimina todos los artefactos generados (`*.vvp`, `*.vcd`, `*.fst`, `*.out`, logs temporales).
2. **Higiene de artefactos y rutas**:
   - Usa extensiones cubiertas por `.gitignore` (`*.vvp`, `*.vcd`, `*.out`) para no contaminar `git status`.
   - Mantén `rtl/` autocontenido con rutas relativas para que `cd rtl && make sim` funcione de forma idempotente en cualquier máquina con `iverilog`.
3. **Ejecución y captura de evidencia**:
   - Verifica que `make compile` y `make sim` terminen con código `0` y sin warnings ocultos.
   - Ante fallo de compilación o aserción en `vvp`, asegura que `make` devuelva código distinto de cero.
4. **Verificación de estado limpio**:
   - Tras ejecutar pruebas o limpiar, verifica con `git status --short` que no queden archivos binarios o de ondas sin ignorar.

## Artefactos y formato de salida obligatorio

Mantiene `rtl/Makefile` funcional y documenta en cada ejecución:

1. **Targets implementados**: `sim`, `compile` (lint), `waves`, `clean` (compatibles con `README.md`).
2. **Registro de ejecución**:
   - Comando ejecutado (`cd rtl && make compile && make sim`).
   - Versión de `iverilog` usada (si está disponible).
   - Código de retorno, número de warnings y resumen de `PASS`/`FAIL`.

## Criterios de calidad y validación

- `cd rtl && make sim` funciona con un solo comando sin variables de entorno manuales.
- `iverilog` corre siempre con `-g2001 -Wall` para garantizar cumplimiento de `RNF-01`.
- Si un testbench falla, `make sim` retorna error (código != 0) y no reporta éxito falso.
- `make clean` devuelve el directorio `rtl/` a un estado libre de artefactos de simulación.

## Restricciones y antipatrones

- **Prohibido** omitir `-g2001` o suprimir warnings de compilación para ocultar problemas de ancho de bus o tipos.
- **Prohibido** commitear archivos `.vvp`, `.vcd`, `.out` u otros binarios de simulación al repositorio.
- **Antipatrón**: hardcodear rutas absolutas de un usuario específico (`/home/...`) dentro de `rtl/Makefile`.
