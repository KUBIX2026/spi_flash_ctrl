---
name: datapath-derivation
description: >-
  [Design] Produces a formal, pre-RTL datapath specification documenting every register,
  multiplexer, counter, operator/comparator, bus, transfer, and control signal before coding.
  Use when designing docs/03_design.md (datapath.md) or reviewing pre-RTL datapaths.
---

# Datapath Derivation (`datapath-derivation`)

## Propósito y alcance

Pertenece a la familia **Design**. Define de manera formal y verificable toda la ruta de datos del controlador SPI-Flash antes de escribir una sola línea de Verilog, garantizando que cada registro, multiplexor, contador, operador y señal de control pueda ser auditado técnicamente por un revisor independiente.

## Entradas requeridas

1. `docs/02_architecture.md` (partición en bloques, buses CSR y FIFOs/buffers).
2. `docs/01_specification/operation_flow.md` y flowcharts aprobados de `docs/03_design.md`.
3. `docs/01_specification/requirements.md` (`RF-01..RF-30`, `RNF-01..RNF-12`).

## Metodología paso a paso

1. **Extracción de recursos de almacenamiento desde los flowcharts**:
   - Identifica cada dato que debe persistir entre ciclos de `clk`: registros CSR (`ADDR`, `LEN`, `CFG`, `CTRL`, `STATUS`), registros de desplazamiento (`shift_tx`, `shift_rx`), registros de ensamblado/FIFOs y registro de salida `d_out`.
2. **Definición de registros**:
   - Especifica ancho exacto en bits, valor en `rst` (`RNF-12`), fuente(s) de entrada, señales de carga (`load`), desplazamiento (`shift` con dirección y bit entrante) y borrado (`clear`).
3. **Definición de multiplexores (`Mux`)**:
   - Toda ruta donde un registro o bus puede recibir más de una fuente debe modelarse explícitamente como un multiplexor con entradas indexadas, señal selectora, ancho del selector y destino.
4. **Definición de contadores**:
   - Identifica contadores requeridos (divisor `CLK_DIV`, contador de bits `bit_cnt` `0..7`, contador de bytes de dirección `0..2`, contador de longitud `byte_cnt`, punteros FIFO) especificando ancho, dirección, carga, habilitación y condición terminal (`tc`).
5. **Definición de operadores y comparadores**:
   - Documenta sumadores/restadores, comparadores (`byte_cnt == 0`, `addr_done`, `fifo_full`, `fifo_empty`, `clk_div_tc`, `len_valid`) con operandos, *signedness* y ancho del resultado.
6. **Definición de señales de control e interfaz con ASM**:
   - Enumera toda señal de control desde la FSM hacia el datapath y toda bandera de estado desde el datapath hacia la FSM, indicando polaridad, recurso afectado y en qué estado(s) ASM se activa.
7. **Verificación de transferencias por ciclo (RTL abstracto)**:
   - Verifica ausencia de conflictos de escritura simultánea sobre un mismo registro, desajustes de ancho, casos de mux sin cubrir y lazos combinacionales.

## Artefactos y formato de salida obligatorio

Produce o actualiza `docs/03_design.md` (o `datapath.md`) incluyendo **obligatoriamente todas y cada una de las siguientes 5 tablas de especificación**, además de buses y transferencias:

### 1. Registro
Cada registro debe documentar obligatoriamente:
- **Nombre**
- **Ancho** (bits y rango `[N-1:0]`)
- **Reset** (valor exacto bajo `rst=1`)
- **Fuente** (origen de datos o salida de mux)
- **Carga** (`load` — señal y condición)
- **Desplazamiento** (`shift` — señal, dirección MSB/LSB y bit entrante, o `N/A`)
- **Borrado** (`clear` — señal síncrona o `N/A`)

### 2. Mux
Cada multiplexor debe documentar obligatoriamente:
- **Nombre**
- **Entradas** (enumeradas por índice `0, 1, ...`, con su ancho)
- **Selector** (nombre de señal, ancho y codificación)
- **Destino** (registro, puerto o bus alimentado)

### 3. Contador
Cada contador debe documentar obligatoriamente:
- **Nombre**
- **Ancho** (bits)
- **Dirección** (`up` / `down` / `up-down`)
- **Carga** (señal de carga y valor inicial)
- **Habilitación** (señal `en` y condición de conteo)
- **Condición terminal** (`tc` — expresión exacta y señal de estado hacia FSM)

### 4. Operador (aritmético, lógico y comparador)
Cada operador/comparador debe documentar obligatoriamente:
- **Nombre**
- **Operación** (`+`, `-`, `==`, `<`, `>=`, bitwise, etc.)
- **Operandos** (nombre y ancho de cada operando)
- **Signedness** (`unsigned` o `signed`)
- **Ancho de resultado** (bits y manejo de carry/overflow si aplica)

### 5. Señales de control
Cada señal de control debe documentar obligatoriamente:
- **Nombre**
- **Significado** (acción exacta que provoca)
- **Polaridad** (activa en alto `1` / activa en bajo `0`)
- **Recurso afectado** (registro, mux, contador, FIFO o puerto SPI/SoC)
- **Estado ASM que la activa** (lista de estados y si es incondicional/Moore o condicional/Mealy)

### 6. Buses internos, transferencias y banderas de estado
- **Tabla de buses internos**: `Bus | Ancho | Origen | Destino(s)`.
- **Tabla de transferencias RT**: `Estado/Condición | Transferencia (dst <= src) | Señales de control activas`.
- **Tabla de banderas hacia FSM**: `Bandera | Ecuación | Significado para transición`.

## Criterios de calidad y validación

- Todo registro mencionado en los flowcharts o en el mapa CSR aparece en la tabla de **Registro**.
- Ningún registro tiene dos fuentes sin un **Mux** explícito en la tabla correspondiente.
- Los anchos de operandos y resultados en **Operador** son consistentes y libres de truncamientos silenciosos.
- Todo bloque de datos entre `spi_flash_ctrl` y `spi_master` tiene señales de control y banderas de estado bidireccionales completamente especificadas.
- La salida cumple la revisión técnica previa antes de iniciar la codificación RTL.

## Restricciones y antipatrones

- **Prohibido** omitir cualquiera de los campos exigidos en Registro, Mux, Contador, Operador o Señales de control.
- **Prohibido** usar relojes derivados (`SCLK`) para disparar registros o contadores; todo elemento secuencial opera con `clk` y `rst` (`RNF-03`).
- **Antipatrón**: describir el datapath solo con un diagrama de bloques sin tablas de ancho, reset, muxes y señales de control.
