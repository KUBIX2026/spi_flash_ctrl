---
name: simulation-evidence-review
description: >-
  [Verification] Independently audits testbenches, simulation execution logs, waveforms,
  and verification claims to detect vacuous passes, missing checks, or unverified
  requirements. Use when auditing verification evidence in rtl/ and docs/04_verification.md.
---

# Simulation Evidence Review (`simulation-evidence-review`)

## Propósito y alcance

Pertenece a la familia **Verification**. Establece el protocolo de auditoría independiente para comprobar que los resultados reportados en `docs/04_verification.md` corresponden a simulaciones realmente ejecutadas, con testbenches autochecking válidos y sin afirmaciones infundadas.

## Entradas requeridas

1. `docs/04_verification.md` (plan de pruebas, matriz y resultados declarados).
2. `docs/01_specification/requirements.md` (`RF-01..RF-30`, `RNF-01..RNF-12`, §6.2).
3. Código fuente RTL (`rtl/*.v`), testbenches (`rtl/*_tb.v`) y `rtl/Makefile`.
4. Logs de ejecución de `make sim` / `iverilog` / `vvp` y archivos `.gtkw` si existen.

## Metodología paso a paso

1. **Verificación de independencia**:
   - Confirma que el auditor no es el autor del testbench ni del RTL bajo examen.
2. **Reproducción limpia en entorno local**:
   - Ejecuta desde cero el flujo de compilación y simulación (`make clean && make sim` en `rtl/` o comandos `iverilog -g2001 -Wall` + `vvp` en modo solo lectura sobre fuentes rastreadas) y captura salida estándar, código de retorno y warnings.
3. **Auditoría del testbench (detección de falsos positivos / pruebas vacuas)**:
   - Revisa que cada caso listado en `docs/04_verification.md` realmente se invoque en el bloque `initial` del testbench (sin llamadas comentadas ni ramas muertas).
   - Verifica que los errores incrementen un contador de fallos y produzcan un exit code distinto de cero (`$fatal` / `$finish` tras reporte de error), nunca un `PASS` incondicional.
   - Verifica que el modelo de Flash SPI compruebe protocolo real (flancos Mode 0, opcodes, direcciones, dummy byte, `CS#` en frontera de byte) en lugar de aceptar cualquier salida.
4. **Cruce de evidencia contra requisitos**:
   - Contrasta cada `RF` y `RNF` (especialmente los 11 comandos de `RNF-09` y los errores de `RF-28`/`RF-29`/`RF-23`) contra las aserciones reales vistas en el testbench y la salida del simulador.
5. **Auditoría de claims documentales**:
   - Verifica que `docs/04_verification.md` no cite pruebas no ejecutadas, conteos extrapolados, comandos faltantes ni oculte warnings de `iverilog`.

## Artefactos y formato de salida obligatorio

Genera un **Reporte de Auditoría de Verificación** (en la respuesta de revisión, sin editar archivos de diseño o verificación) con:

1. **Evidencia de ejecución reproducida**: comando exacto ejecutado, código de salida, warnings observados y resumen real de `PASS`/`FAIL`.
2. **Tabla de cobertura auditada por requisito**: `Requisito | Caso de prueba en TB | Verificación real (Sí/Parcial/Vacua/Ausente) | Evidencia (archivo:línea)`.
3. **Registro de hallazgos**: `ID | Severidad (Blocker/Major/Minor) | Ubicación | Evidencia | Riesgo | Acción requerida`.
4. **Veredicto explícito**: `VERIFIED` / `APPROVED WITH COMMENTS` / `CHANGES REQUESTED` / `BLOCKED`.

## Criterios de calidad y validación

- Todo claim aprobado ha sido verificado directamente tras correr el simulador en el estado actual del repositorio.
- Cualquier prueba vacua, timeout silencioso, warning de ancho/latch o requisito sin aserción real genera al menos un hallazgo `Major` o `Blocker`.
- Si no existe aún código RTL/TB en `rtl/`, el veredicto debe ser `BLOCKED` (o `CHANGES REQUESTED`) explicando qué evidencia falta.

## Restricciones y antipatrones

- **Prohibido** editar `rtl/*_tb.v`, `rtl/*.v` o `docs/04_verification.md` durante la auditoría.
- **Prohibido** aprobar basándose en logs antiguos sin volver a ejecutar la simulación sobre los archivos actuales.
- **Antipatrón**: aceptar un `ALL TESTS PASSED` impreso en consola sin inspeccionar si las aserciones realmente evalúan el caso de prueba.
