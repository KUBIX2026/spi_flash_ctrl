# SPI-Flash Controller Peripheral — FemtoRV32 SoC

**Project:** FPGA Retro Video Game Console (KUBIX)  
**Course:** Digital Design I — 2026-2
**Institution:** Universidad Nacional de Colombia — Sede Bogotá  
**Faculty:** Ingeniería — Departamento de Ingeniería Eléctrica y Electrónica  
**Course Upstream Repository:** [digital_UN (`2026_1`)](https://github.com/cicamargoba/digital_UN/tree/main/2026_1)

## Development Team

- Jhon Dairon Canizalez Arias — [@jcanizalez16](https://github.com/jcanizalez16)
- Edwin Franco Sánchez — [@edfrancos](https://github.com/edfrancos)
- Carlos Alfonso Mahecha González — [@camahechag](https://github.com/camahechag)

---

## 1. Project Overview

> **New to this project? [Start here: How This Peripheral Works (Plain-English Guide)](docs/00_how_it_works.md)** — traces a real command from C code (`spiflash_read`) to Verilog and SPI pins without tables or jargon.

This repository contains the specification, hardware architecture, RTL implementation, verification environment, and SoC integration artifacts for the **SPI-Flash Controller** — a memory-mapped peripheral connecting the course's FemtoRV32 SoC to an external SPI NOR Flash memory.

In the KUBIX console platform, the external Flash provides non-volatile storage for game assets (sprites, level data, and read-only media). The controller bridges the processor's 32-bit memory-mapped CSR bus and the 4-wire Standard SPI physical interface:

![System overview](diagrams/architecture/system_overview.svg)

_Figure 1 — System-level role of the SPI-Flash Controller between the FemtoRV32 SoC bus and the external SPI NOR Flash._

The project follows the course's top-down engineering methodology (**flowchart → ASM → RTL → hardware**), where each stage produces verified engineering artifacts consumed by the next:

![Methodology](diagrams/architecture/methodology.svg)

_Figure 2 — Project methodology. The five chapters under `docs/` map directly to these design stages._

---

## 2. Scope

The FemtoRV32 core, address decoder, and shared bus multiplexer are provided by the course as black-box components and must not be modified. The scope of this team's deliverable covers:

- **Device & protocol baseline:** target SPI NOR Flash characteristics, Standard SPI Mode 0 timing, and supported command set.
- **Hardware architecture & control design:** block diagrams, command datapaths, ASM charts, and FSM specification.
- **Controller interface & requirements:** formal requirements and memory-mapped CSR contract derived directly from the hardware blocks.
- **Synthesizable RTL:** Verilog-2001 implementation compliant with the course peripheral port contract.
- **Functional verification:** automated, self-checking testbenches (`iverilog` / `gtkwave`).
- **Firmware & integration:** C driver routines, integration into `cores/spi_flash/` of the shared SoC repository, and on-FPGA hardware validation.

---

## 3. Course SoC Interface Contract

The shared SoC memory map and bus interconnect (`diagrama_soc_digital1_v3.svg` in the upstream course repository) fix the external boundary of this peripheral:

| Attribute               | Course Assignment                                                   |
| ----------------------- | ------------------------------------------------------------------- |
| Base address            | `0x420000`                                                          |
| Address window          | `0x420000 – 0x42FFFF` (64 KB)                                       |
| Decoder chip select     | `cs3` (referred to as `CSC` in controller flows)                          |
| Bus port contract       | `clk`, `rst`, `d_in[31:0]`, `CSC` (`cs`), `addr`, `rd`, `wr`, `d_out[31:0]` |
| External SPI interface  | 4-wire Standard SPI (`SCLK`, `MOSI`, `MISO`, `CS#`), Mode 0               |
| Integration target file | `cores/spi_flash/perip_spiflash.v`                                  |

The controller bridges **two distinct communication channels**: the parallel SoC memory-mapped bus (`Channel 1`) and the 4-wire serial SPI bus (`Channel 2`). The complete SoC memory map, decoder/MUX routing, and four address spaces are detailed in [`docs/01_specification/soc_bus_interface.md`](docs/01_specification/soc_bus_interface.md).

---

## 4. Repository Structure & Documentation

| Path                                                        | Role                                                                                                                          |
| ----------------------------------------------------------- | ----------------------------------------------------------------------------------------------------------------------------- |
| [`docs/00_how_it_works.md`](docs/00_how_it_works.md)        | **Start Here — Plain-English Guide:** end-to-end walkthrough and professor template alignment                                 |
| [`docs/01_specification/`](docs/01_specification/README.md) | **Chapter 01 — Specification:** target Flash device, SPI Mode 0 protocol, command set, operation flows, requirements & frozen CSR contract |
| [`docs/02_architecture.md`](docs/02_architecture.md)        | **Chapter 02 — Architecture:** hardware block decomposition and datapath/control partitioning                                 |
| [`docs/03_design.md`](docs/03_design.md)                    | **Chapter 03 — Design:** flowcharts, ASM charts, FSM, datapath details, and RTL mapping                                       |
| [`docs/04_verification.md`](docs/04_verification.md)        | **Chapter 04 — Verification:** test plan, simulation evidence, and coverage                                                   |
| [`docs/05_integration.md`](docs/05_integration.md)          | **Chapter 05 — Integration:** SoC bus integration and FPGA hardware validation                                                |
| `diagrams/`                                                 | Original engineering SVG diagrams (`architecture/`, `design/`, `protocol/`)                                                   |
| `references/spi_flash/`                                     | Manufacturer datasheet excerpts used for waveform cross-checking                                                              |
| `rtl/`                                                      | Synthesizable Verilog RTL, testbenches, GTKWave configs, and `Makefile`                                                       |
| `firmware/`                                                 | C driver (`driver/`), standalone tests (`tests/`), and usage examples (`examples/`)                                           |
| [`planificacion/README.md`](planificacion/README.md)        | Team Git workflow, issue conventions, and milestone tracking                                                                  |

---

## 5. Quick Start (Simulation)

```bash
git clone git@github.com:KUBIX2026/spi_flash_ctrl.git
cd spi_flash_ctrl/rtl
make compile       # lint & compile synthesizable Verilog-2001 RTL (-g2001 -Wall)
make sim_cli       # run headless self-checking testbench (checks OVERALL_RESULT: PASS)
make sim           # run simulation and open organized waveforms in GTKWave
make sim_post_syn  # run Yosys ECP5 post-synthesis gate-level simulation
```

> **Toolchain requirements:** `iverilog`, `vvp`, `gtkwave` (and `yosys` for post-synthesis / netlist targets). `rtl/` is fully self-contained (`w25q128jv_model.v` + `perip_spiflash_tb.v`) so the core can be verified independently before SoC integration.

---

## 6. Planning & Course References

| Resource                       | Link                                                                                                                   |
| ------------------------------ | ---------------------------------------------------------------------------------------------------------------------- |
| GitHub Organization            | [KUBIX2026](https://github.com/KUBIX2026)                                                                              |
| Team Repository                | [KUBIX2026/spi_flash_ctrl](https://github.com/KUBIX2026/spi_flash_ctrl)                                                |
| Team Workflow & Plan           | [`planificacion/README.md`](planificacion/README.md)                                                                   |
| Course Project Spec (`2026_1`) | [`2026_1/README.md`](https://github.com/cicamargoba/digital_UN/blob/main/2026_1/README.md)                             |
| Shared Issue Template          | [`tarea.yml`](https://github.com/cicamargoba/digital_UN/blob/main/2026_1/template/.github/ISSUE_TEMPLATE/tarea.yml)    |
| Evaluation Rubric              | [`rubrica_evaluacion_proyecto.md`](https://github.com/cicamargoba/digital_UN/blob/main/rubrica_evaluacion_proyecto.md) |

---

## 7. Development Status

| Stage                             | Artifact                                                                             | Status                  |
| --------------------------------- | ------------------------------------------------------------------------------------ | ----------------------- |
| 01.1 — Target Flash Device        | [`docs/01_specification/flash_memory.md`](docs/01_specification/flash_memory.md)     | ✅ Complete             |
| 01.2 — SPI Protocol               | [`docs/01_specification/spi_protocol.md`](docs/01_specification/spi_protocol.md)     | ✅ Complete             |
| 01.3 — Flash Command Set          | [`docs/01_specification/flash_commands.md`](docs/01_specification/flash_commands.md)       | ✅ Complete             |
| 01.4 — SoC Bus Interface          | [`docs/01_specification/soc_bus_interface.md`](docs/01_specification/soc_bus_interface.md) | ✅ Complete             |
| 01.5 — Operation Flow (`READ` / `FAST_READ` / `WRITE` / `ERASE`) | [`docs/01_specification/operation_flow.md`](docs/01_specification/operation_flow.md) | ✅ Complete (All 4 command flows) |
| Block Diagrams & Architecture     | [`docs/02_architecture.md`](docs/02_architecture.md)                                       | ✅ Complete (3-module structural schematic & interfaces) |
| Requirements & Consolidated CSR   | [`docs/01_specification/requirements.md`](docs/01_specification/requirements.md), [`csr_interface.md`](docs/01_specification/csr_interface.md) | ✅ Complete (4-byte-aligned CSR contract `0x0004`–`0x0044`) |
| ASM / FSM & RTL Implementation    | [`docs/03_design.md`](docs/03_design.md), `rtl/`                                     | ✅ Complete (`spi_master.v`, `spi_flash_ctrl.v`, `perip_spiflash.v`; `iverilog`/`yosys` compiled) |
| Functional Verification           | [`docs/04_verification.md`](docs/04_verification.md), `rtl/perip_spiflash_tb.v`, `rtl/w25q128jv_model.v` | ✅ Complete (`197/197` RTL, `184/184` ECP5 gate-level + real-VCD SVGs) |
| Firmware Driver                   | [`firmware/README.md`](firmware/README.md), [`spiflash.h`](firmware/driver/spiflash.h), [`spiflash.c`](firmware/driver/spiflash.c) | ✅ Complete (`138/138` unit + `71/71` live C↔Verilog VPI co-sim) |
| SoC Integration & FPGA Validation | [`docs/05_integration.md`](docs/05_integration.md)                                   | ⏳ Guide ready (on-FPGA bring-up pending board) |

---

[Next: 01 — Specification →](docs/01_specification/README.md)
