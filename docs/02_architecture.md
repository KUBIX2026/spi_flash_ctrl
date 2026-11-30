# 02 — Architecture

[← Back to README](../README.md)

This chapter defines the **structural architecture** of the SPI-Flash Controller peripheral (`perip_spiflash`): external channel boundaries, module partitioning (`RNF-10`), clock/reset rules, CPU–controller handshake policy, and resource targets.

> **Current baseline status:** Gate **G0/G1** architectural baseline complete. The 3-module partitioning below supports **`READ (0x03)`**, **`FAST_READ (0x0B)`**, **`WRITE (0x02)`**, and **`ERASE (0x20 / 0xD8 / 0xC7)`** cleanly against the frozen CSR contract ([csr_interface.md](01_specification/csr_interface.md), [soc_bus_interface.md](01_specification/soc_bus_interface.md)).

---

## 1. System Boundary (Black-Box I/O)

| Interface | Signals | Role |
|---|---|---|
| **Channel 1 — SoC MMIO** | `clk`, `rst`, `d_in[31:0]`, `CSC` (`cs3`), `addr[15:0]`, `rd`, `wr`, `d_out[31:0]` | FemtoRV32 bus window `0x420000–0x42FFFF` (64 KB). Peripheral ignores writes and drives `d_out = 32'd0` when `CSC = 0` (`RF-01`, `RF-02`, `RNF-05`). |
| **Channel 2 — Standard SPI** | `SCLK`, `MOSI`, `MISO`, `CS#` | 4-wire Standard SPI **Mode 0** (`CPOL=0`, `CPHA=0`, MSB-first). Dual/Quad SPI are not used (`RF-07`, `RNF-07`). |

---

## 2. Module Decomposition (`RNF-10`)

![Peripheral controller architecture](../diagrams/architecture/controller_architecture.svg)

*Figure 1 — Top-level partitioning between `spi_master` (reusable Mode 0 serial engine) and `spi_flash_ctrl` (MMIO registers, counters, `CS#`, and ASM Control FSM).*

![3-module structural RTL schematic](../diagrams/architecture/rtl_structural_schematic.svg)

*Figure 2 — Detailed structural schematic mapping the 3 conceptual hardware sections (**1. CPU MMIO Interface** + **2. Command Processing & Control Unit** inside `spi_flash_ctrl`, and **3. Flash SPI RX/TX Engine** inside `spi_master`, wrapped at top level by `perip_spiflash`) onto a single global `clk` and async `rst` without combinational clock gating.*

| Module | Source File *(planned)* | Responsibility | Reuse Scope |
|---|---|---|---|
| **`perip_spiflash`** | `rtl/perip_spiflash.v` | Course SoC top wrapper bridging `cs3`/`CSC`, `addr[15:0]`, `rd`, `wr`, `d_in`, `d_out`, and external SPI pins to `spi_flash_ctrl` and `spi_master` | Integration top |
| **`spi_master`** | `rtl/spi_master.v` | Programmable `CLK_DIV` SCLK generator (`clk_div_cfg[7:0]`), 32-bit TX/RX shift engines, `MUX_MOSI`, and Mode 0 edge strobes | Shared by `READ`, `WRITE`, `ERASE` |
| **`spi_flash_ctrl`** | `rtl/spi_flash_ctrl.v` | MMIO address decode (`CLK_DIV_CFG`, `START`/`END`, commands), `WR`/`RD_EDGE`, length/bit/word/hold/timeout counters, `CS#`, `ERR`, gated `MUX_DOUT`, and ASM Control FSM | Command engine |

---

## 3. Clock, Reset, Handshake & Resource Constraints

- **Single Clock & Safe Reset (`RNF-03`, `RNF-12`):** All sequential logic runs strictly on `posedge clk` with asynchronous active-high `rst`. No flip-flop or counter is clocked on `SCLK`. On `rst = 1`, hardware enforces `CS# = 1`, `SCLK = 0`, `MOSI = 0`, and `BUSY = 0`.
- **Zero-FIFO Word Handshake (`RNF-06`, `RNF-08`, `RNF-11`):** Instead of allocating internal BRAM/FIFOs, multi-byte transfers stream directly between `spi_master` 32-bit shift registers and the CPU while cleanly pausing `SCLK = 0` (`CS# = 0` held active) on word boundaries (`WORD_RDY` / `DATA_REQ`), paired with pre-staged combinational `d_out` (zero extra register stages between `CSC` and `d_out`, keeping LUT usage within the `<= 500 LUTs` budget).
- **MMIO Protection & Gating:** Parameter writes are ignored while `BUSY = 1`, read-data ports return `32'd0` without side effects when their ready flag (`WORD_RDY` / `LAST`) is `0`, and `RD_EDGE` ensures multi-cycle bus reads consume each word exactly once.

---

## 4. Living Interface Contract & Next Steps

The active MMIO offsets are consolidated in the [Master Peripheral Register Offset Table](01_specification/soc_bus_interface.md#master-peripheral-register-offset-table) and [CSR Interface Specification](01_specification/csr_interface.md) (`0x0004`–`0x0030` covering `CLK_DIV_CFG`, `WRITE`, `FAST_READ`, `READ`, `ERASE`, `STAT_RDY`/`DATA_REQ`, `TX_DATA`, `STAT_BUSY`, and `STAT_ERR`; `spi_master` handles all of them without structural changes). Detailed structural datapaths and FSM state diagrams are defined in [03 — Design](03_design.md).

---

[← Previous: 01 — Specification](01_specification/README.md) · [↑ Project README](../README.md) · [Next: 03 — Design →](03_design.md)
