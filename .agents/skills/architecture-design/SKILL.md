---
name: architecture-design
description: >-
  [Design] Defines hardware block decomposition, SoC MMIO and SPI interface contracts,
  CSR maps, buffer/FIFO strategies, and architectural constraints. Use when designing
  docs/02_architecture.md, reconciling CSR interfaces, or verifying peripheral boundaries.
---

# Architecture Design (`architecture-design`)

## Propósito y alcance

Pertenece a la familia **Design**. Define **cómo** se descompone el controlador SPI-Flash en bloques funcionales, los contratos de sus interfaces interna y externa, el mapa CSR y las restricciones de reloj, reset, buffering y área antes de detallar datapath y ASM.

## Entradas requeridas

1. `docs/01_specification/requirements.md` (requisitos `RF`/`RNF` y contradicciones resueltas o registradas).
2. `docs/01_specification/soc_bus_interface.md` (contrato del bus del SoC FemtoRV32).
3. `docs/01_specification/csr_interface.md` y `docs/01_specification/operation_flow.md`.
4. `docs/01_specification/spi_protocol.md` y `docs/01_specification/flash_commands.md`.
5. `docs/02_architecture.md` (plantilla o estado actual).

## Metodología paso a paso

1. **Delimitación del sistema y fronteras externas**:
   - Fija la frontera Channel 1 (SoC MMIO `0x420000–0x42FFFF`, `cs3`/`CSC`, `clk`, `rst`, `d_in[31:0]`, `addr`, `rd`, `wr`, `d_out[31:0]`, sin modificar FemtoRV32 ni el decodificador por `RNF-05`).
   - Fija la frontera Channel 2 (SPI Mode 0 de 4 hilos: `SCLK`, `MOSI`, `MISO`, `CS#`).
2. **Descomposición en bloques (`RNF-10`)**:
   - Separa explícitamente al menos: interfaz CSR/decodificación de offsets, bloque de buffering/ensamblado de datos (TX/RX FIFO o registros de palabra según especificación consolidada), FSM/controlador de transacciones (`spi_flash_ctrl`) y maestro SPI a nivel de bit (`spi_master`), integrados bajo el wrapper del periférico (`perip_spiflash`).
   - Define responsabilidades excluyentes para evitar lógica duplicada entre `spi_flash_ctrl` y `spi_master`.
3. **Contratos de interfaz entre bloques**:
   - Especifica cada señal entre bloques: nombre, dirección, ancho en bits, polaridad activa, dominio de reloj (`clk`) y protocolo de handshake (p. ej. `start`/`busy`/`done`, `tx_valid`/`tx_ready`, `rx_valid`).
4. **Definición consolidada de CSR y semántica de acceso**:
   - Documenta cada registro/offset relativo a `0x420000`: dirección, nombre, campos de bits, valor de reset, tipo de acceso (`R`, `W`, `RW`, `RC`/`W1C`) y efectos secundarios (p. ej., qué escritura dispara una transacción o qué lectura limpia `DONE`/`RDY`).
   - Verifica alineación de bits, comportamiento cuando `CSC = 0` (`RF-02`) y latencia de lectura (`RNF-08`: máx. 1 etapa de registro entre `cs` y `d_out`).
5. **Estrategia de buffering, backpressure y control de errores**:
   - Define cómo se evita pérdida o corrupción de bytes cuando la velocidad del bus SoC difiere de `SCLK` (p. ej., pausa de `SCLK` por `WORD_RDY` o profundidad de FIFO TX/RX, underrun/overrun y señalización de `ERR`).
6. **Restricciones arquitectónicas de implementación**:
   - Dominio único `clk`, reset asíncrono activo en alto `rst` (`RNF-03`), niveles de reset seguros (`CS#=1`, `SCLK=0`, `MOSI=0` por `RNF-12`), presupuesto de área (`<= 500` LUTs por `RNF-11`) y exclusión explícita de Dual/Quad SPI (`RNF-07`).

## Artefactos y formato de salida obligatorio

Produce o actualiza `docs/02_architecture.md` (y `docs/01_specification/csr_interface.md` cuando aplique) con:

1. **Diagrama y tabla de descomposición en bloques**: bloque, módulo RTL destino, responsabilidad única y requisitos `RF`/`RNF` que satisface.
2. **Contratos de interfaz externa e interna**: tabla `Señal | Origen | Destino | Ancho | Polaridad | Semántica temporal`.
3. **Mapa CSR consolidado y modelo de programación**: tabla `Offset | Nombre | Acceso | Reset | Campos [bits] | Efecto secundario`.
4. **Estrategia de buffering, reloj/reset y presupuesto de recursos**: justificación explícita de sincronía y cumplimiento de `RNF-03`, `RNF-08`, `RNF-11`, `RNF-12`.
5. **Restricciones de no-modificación (`RNF-05`) y elementos fuera de alcance**.

## Criterios de calidad y validación

- Toda señal interna entre `spi_flash_ctrl` y `spi_master` tiene productor único, consumidor(es) definidos, ancho exacto y handshake sin ambigüedad.
- No quedan contradicciones sin resolver entre el mapa CSR arquitectónico y `soc_bus_interface.md` / `requirements.md`.
- Se cumple `RNF-10` (separación mínima `spi_master` + `spi_flash_ctrl`) y `RNF-08` (sin cadenas combinacionales largas hacia `d_out`).
- El diseño explica cómo maneja la diferencia de tasa entre CPU y `SCLK` sin corrupción de datos.

## Restricciones y antipatrones

- **Prohibido** generar relojes internos usados como clock de flip-flops (`SCLK` solo es salida hacia la Flash).
- **Prohibido** incluir lógica de Dual/Quad SPI o DMA fuera de alcance.
- **Antipatrón**: definir registros CSR en `docs/02_architecture.md` con offsets distintos a `docs/01_specification/` sin actualizar ni registrar la reconciliación.
