# 01.6 — Controller Requirements

[← Back to Specification index](README.md) · [← Back to project README](../../README.md)

This baseline defines the consolidated functional (`RF-NN`) and non-functional (`RNF-NN`) requirements reconciled across [`flash_memory.md`](flash_memory.md), [`spi_protocol.md`](spi_protocol.md), [`flash_commands.md`](flash_commands.md), [`soc_bus_interface.md`](soc_bus_interface.md), and [`operation_flow.md`](operation_flow.md).

---

## 1. Functional Requirements (`RF`)

### 1.1 SoC MMIO Bus & Configuration

| ID | Requirement | Source |
|---|---|---|
| **RF-01** | Expose the course peripheral port contract (`clk`, `rst`, `d_in[31:0]`, `CSC`/`cs`, `addr[15:0]`, `rd`, `wr`, `d_out[31:0]`) at window `0x420000–0x42FFFF`. | `soc_bus_interface.md` §1–2 |
| **RF-02** | Ignore writes when `CSC = 0` and drive `d_out[31:0] = 32'd0` whenever `CSC = 0` or `rd = 0`. | `soc_bus_interface.md` §2 |
| **RF-03** | Decode active 4-byte-aligned MMIO offsets `0x0004`–`0x0044` per the CSR table ([`csr_interface.md`](csr_interface.md#1-consolidated-mmio-register--status-map)); ignore configuration writes (`CLK_DIV_CFG`, `START_ADDR`, `END_ADDR`) while `BUSY = 1`. | `csr_interface.md` §1 |
| **RF-04** | Latch 24-bit Flash addresses in `START_ADDR` (`0x0018`) and `END_ADDR` (`0x0014`), ignoring upper bits `d_in[31:24]`. | `flash_memory.md` §5 |

### 1.2 Physical Mode 0 Master (`spi_master`)

| ID | Requirement | Source |
|---|---|---|
| **RF-05** | Operate in Standard 4-wire SPI **Mode 0** (`CPOL = 0`, `CPHA = 0`, MSB-first): shift `MOSI` on `SCLK ↓` (`sclk_fall`) and capture `MISO` on `SCLK ↑` (`sclk_rise`). | `spi_protocol.md` §5 |
| **RF-06** | Program `SCLK` via `CLK_DIV_CFG` (`0x0004`, reset `8'd0`): $f_{\text{SCLK}} = f_{\text{sys}} / (2 \cdot (\text{CLK\_DIV} + 1))$, safely pausing `SCLK = 0` between 32-bit words without half-pulses. | `spi_protocol.md` §3; `03_design.md` |
| **RF-07** | Enforce W25Q128JV `CS#` AC margins across every SPI frame: `t_SLCH >= 5 ns` (`1 clk = 20 ns` in `S_*_CS`) and `t_SHSL2 >= 50 ns` (`HOLD_CYC = 3`, `60 ns` at `50 MHz`). | `flash_memory.md` §7 |

### 1.3 Supported Flash Command Flows

| ID | Requirement | Source |
|---|---|---|
| **RF-08** | **`READ (0x03)` via `0x0010`:** Reject `END < START` (`ERR = 1`); otherwise stream 32-bit RX words (`0x001C WORD_RDY` / `0x0020 RX_DATA`) and terminate cleanly at `END_ADDR` (`0x0024 LAST`, `0x0028 VALID_BYTES` `1..4`, `0x002C RX_LAST`). | `operation_flow.md` §1 |
| **RF-09** | **`FAST_READ (0x0B)` via `0x000C`:** Identical to `RF-08` with 8 deterministic dummy clocks (`MOSI = 0`, `MISO` ignored) between `START_ADDR` and payload bit 0. | `operation_flow.md` §2 |
| **RF-10** | **`WRITE / PAGE_PROGRAM (0x02)` via `0x0008`:** Validate `(END >= START) & (START[23:8] == END[23:8])` (`1..256` B) before issuing `WREN (0x06)`; automatically run `WREN (0x06)` → `PAGE_PROGRAM (0x02)` (`0x001C DATA_REQ` / `0x0034 TX_DATA`, MSB-first big-endian, partial trailing words packed `[31:32-8k]`) → continuous `RDSR1 (0x05)`. | `operation_flow.md` §3 |
| **RF-11** | **`SECTOR_ERASE (0x20)`, `BLOCK_ERASE (0xD8)`, `CHIP_ERASE (0xC7)` via `0x003C`, `0x0040`, `0x0044`:** Automatically issue `WREN (0x06)` → erase frame (`32b` with `START_ADDR` for `0x20`/`0xD8`; `8b` opcode only for `0xC7`) → continuous `RDSR1 (0x05)`. | `operation_flow.md` §4 |
| **RF-12** | **Automated `WIP` Polling & Timeout:** In `WRITE` and `ERASE`, continuously poll `WIP = rx_dout[0]` via `RDSR1 (0x05)` under a `clk`-driven `1 ms` timeout (`10 ms` PP, `500 ms` SE, `2,500 ms` BE, `110,000 ms` CE), setting `ERR = 1` and releasing `BUSY = 0` on expiration. | `operation_flow.md` §3–4 |

### 1.4 Status, Edge Detection & Zero-FIFO Streaming

| ID | Requirement | Source |
|---|---|---|
| **RF-13** | Expose `BUSY` (`0x0030`) during active operations and `ERR` (`0x0038`, sticky until next valid command trigger) on validation or timeout failure. | `soc_bus_interface.md` §4 |
| **RF-14** | Detect single-cycle CPU read/write edges (`RD_EDGE` on `RX_DATA`/`RX_LAST`, `WR_EDGE` on `TX_DATA`) so multi-cycle FemtoRV32 bus cycles advance once per access. | `03_design.md` §2, §5 |
| **RF-15** | Stream 32-bit big-endian data directly between `spi_master` (`TX_SR`/`RX_SR`) and the CPU without internal BRAM/FIFOs. | `02_architecture.md` §3 |

---

## 2. Non-Functional Requirements (`RNF`)

| ID | Requirement | Source |
|---|---|---|
| **RNF-01** | Synthesizable **Verilog-2001** only (`iverilog -g2001 -Wall`); SystemVerilog constructs forbidden. | Engineering rules §3 |
| **RNF-02** | Support Mode 0 `SCLK` within W25Q128JV bounds (`<= 50 MHz` `READ`, `<= 133 MHz` `FAST_READ` / `25 MHz` max at `50 MHz` `clk`). | `flash_memory.md` §7 |
| **RNF-03** | Single clock domain (`clk`) with asynchronous active-high reset (`rst`); zero derived/gated internal clocks. | Engineering rules §3 |
| **RNF-04** | Verified via self-checking testbenches under `iverilog` + `vvp` + `gtkwave` covering all implemented commands and error/timeout paths. | Engineering rules §3 |
| **RNF-05** | Do not modify FemtoRV32 CPU, address decoder, or unrelated peripherals. | Engineering rules §3 |
| **RNF-06** | Freeze CSR map (`csr_interface.md`) before starting Gate G4 RTL implementation. | Engineering rules §1 |
| **RNF-07** | Standard 4-wire SPI only (`CS#`, `SCLK`, `MOSI`, `MISO`); Dual/Quad SPI excluded. | Engineering rules §3 |
| **RNF-08** | Keep `CSC -> d_out` within `<= 1` synchronous registered stage (`perip_test.v` convention). | `02_architecture.md` §3 |
| **RNF-09** | Exercise boundary conditions (1–4 B, multi-word, cross-page rejection, `CLK_DIV`, timeouts) in Gate G5 verification. | `04_verification.md` |
| **RNF-10** | Partition RTL cleanly across `perip_spiflash` (wrapper), `spi_flash_ctrl` (control/MMIO), and `spi_master` (SPI engine). | `02_architecture.md` §2 |
| **RNF-11** | Target `<= 500` FPGA LUTs (zero FIFO/BRAM inference). | `02_architecture.md` §3 |
| **RNF-12** | Guarantee reset state `CS# = 1`, `SCLK = 0`, `MOSI = 0`, `BUSY = 0`, `ERR = 0`. | Engineering rules §3 |

---

## 3. Consolidated Traceability Matrix

| Requirement(s) | Scope / Command | MMIO Offset(s) | Design Reference | Verification Target |
|---|---|---|---|---|
| `RF-01`–`RF-04`, `RF-13`–`RF-15` | SoC MMIO, edge detect, streaming | `0x0004`–`0x0044` | `02_architecture.md`; `03_design.md` | `04_verification.md` (`TC-01`–`TC-08`) + `firmware/tests/` |
| `RF-05`–`RF-07` | Mode 0 `spi_master`, `CLK_DIV`, `CS#` hold | `0x0004` | `03_design.md` §1 | `04_verification.md` (`TC-02`–`TC-09`) |
| `RF-08` | `READ (0x03)` | `0x0010`–`0x0038` | `03_design.md` §2–3 | `04_verification.md` (`TC-03`, `TC-08a`) + `spiflash_read` |
| `RF-09` | `FAST_READ (0x0B)` | `0x000C`, `0x0014`–`0x0038` | `03_design.md` §2–3 | `04_verification.md` (`TC-04`, `TC-08a`) + `spiflash_fast_read` |
| `RF-10`, `RF-12` | `WRITE (0x02)` + `WREN`/`RDSR1` | `0x0008`, `0x0014`–`0x001C`, `0x0030`–`0x0038` | `03_design.md` §5 | `04_verification.md` (`TC-05`, `TC-08b/c`) + `spiflash_write` |
| `RF-11`, `RF-12` | `ERASE (0x20/0xD8/0xC7)` + `WREN`/`RDSR1` | `0x0018`, `0x0030`, `0x0038`–`0x0044` | `03_design.md` §4 | `04_verification.md` (`TC-06`, `TC-07`, `TC-08c`) |
| `RNF-01`, `RNF-03`, `RNF-10`, `RNF-12` | Verilog-2001, single `clk`/async `rst`, module split, safe reset | — | `02_architecture.md` §2–3; `rtl_structural_schematic.svg` | `make compile` + `TC-01` / `TC-09a` |
| `RNF-02`, `RNF-07` | `SCLK` limits, Standard SPI only | `0x0004` | `03_design.md` §1 | `TC-02` (`CLK_DIV = 0, 2, 255`) |
| `RNF-04`, `RNF-09` | Self-checking TB, boundary & error coverage | All | — | `04_verification.md` (`197` RTL + `184` post-syn + `71` C co-sim) |
| `RNF-05`, `RNF-06`, `RNF-08`, `RNF-11` | SoC untouched, CSR frozen, `CSC→d_out` depth, `<= 500` LUTs | All | `02_architecture.md` §3; `csr_interface.md` | Yosys `synth_ecp5` (`646 LUT4`, `0` BRAM — tuning in `05_integration.md`) |

---

## 4. Acceptance Criteria & Out-of-Scope Baseline

- **Baseline acceptance:** Every `RF`/`RNF` maps without contradiction to [`csr_interface.md`](csr_interface.md), [`02_architecture.md`](../02_architecture.md), and [`03_design.md`](../03_design.md); all command flows (`READ`, `FAST_READ`, `WRITE`, `ERASE`) pass Gate G2/G3 before Gate G4 RTL starts.
- **Deliberately out of scope (v1):** Dual/Quad SPI, hardware IRQ lines, DMA, protection/BP bits (`WRDI 0x04`, `RDSR2 0x35`, `WRSR 0x01` are omitted because `WREN 0x06`/`RDSR1 0x05` are hardware-automated inside `WRITE` and `ERASE` and `WEL` auto-clears upon completion), and Suspend/Resume.

---

[← Previous: Operation Flow](operation_flow.md) · [↑ Specification index](README.md) · [Next: CSR Interface →](csr_interface.md)

*Authors: @camahechag, @jcanizalez16, @edfrancos*
