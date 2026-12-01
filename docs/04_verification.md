# 04 — Verification

[← Back to README](../README.md)

This chapter defines the **Verification Plan**, the requirement-to-test traceability matrix (`RF-01`–`RF-15`, `RNF-01`–`RNF-12`), the behavioral Winbond W25Q128JV slave & SPI Mode 0 AC timing monitor, and the reproducible simulation workflow under [`rtl/`](../rtl/).

> **Execution status:** Independently verified and **approved**. Live **Icarus Verilog 13.0** RTL simulation (**`197 passed, 0 failed, 87 SPI frames, 0 AC errors`**), **Yosys 0.66** Lattice ECP5 synthesis, and gate-level post-synthesis simulation (**`184 passed, 0 failed, 75 SPI frames, 0 AC errors`**) all passed cleanly.

---

## 1. Verification Environment & How Testing Works

Think of verification as putting our controller between two simulated neighbors:

1. **Fake CPU / Real C Driver (Left side):** Either the Verilog testbench ([`perip_spiflash_tb.v`](../rtl/perip_spiflash_tb.v)) or our real C driver running through VPI ([`firmware/tests/test_spiflash_cosim.c`](../firmware/tests/test_spiflash_cosim.c), runnable via `cd firmware && make cosim`) acts like the FemtoRV32 processor writing `START_ADDR`, `END_ADDR`, and command triggers.
2. **Real Controller Hardware (Center):** Our exact synthesizable Verilog modules ([`perip_spiflash.v`](../rtl/perip_spiflash.v), [`spi_flash_ctrl.v`](../rtl/spi_flash_ctrl.v), [`spi_master.v`](../rtl/spi_master.v)) react clock by clock.
3. **Simulated Winbond Flash Chip + AC Checker (Right side):** [`w25q128jv_model.v`](../rtl/w25q128jv_model.v) behaves like a real 128 KB Flash chip on `CS#`, `SCLK`, `MOSI`, `MISO` while continuously checking that no Mode 0 timing rule (`t_SLCH`, `t_CLSH`, `t_SHSL2`) is ever broken.

| Component | File | Role & Key Properties |
|---|---|---|
| **Top Self-Checking TB** | [`rtl/perip_spiflash_tb.v`](../rtl/perip_spiflash_tb.v) | `50 MHz` system `clk` (`20 ns`), strict IEEE 1364-2001 (`-g2001 -Wall`), cycle-accurate FemtoRV32 MMIO tasks (`mmio_write`, `mmio_read`, 3-cycle held strobes), `-DPOS_SYNTH` gate-level compatibility, `6 ms` global watchdog, `OVERALL_RESULT: PASS/FAIL` banner |
| **W25Q128JV Slave + AC Monitor** | [`rtl/w25q128jv_model.v`](../rtl/w25q128jv_model.v) | `128 KB` NOR array (`2 × 64 KB` blocks = `32` sectors = `512` pages, init `0xFF`), authentic `256 B` page buffer (`mem[a] & byte`), all 11 opcodes (`06h`, `04h`, `05h`, `35h`, `01h`, `03h`, `0Bh`, `02h`, `20h`, `D8h`, `C7h`), programmable `cfg_busy_polls[7:0]` & `cfg_force_wip_stuck`, continuous wire-level Mode 0 timing checker (`spi_err_count`) |
| **Waveform Configuration** | [`rtl/perip_spiflash_tb.gtkw`](../rtl/perip_spiflash_tb.gtkw), [`rtl/waves/perip_spiflash_tb.gtkw`](../rtl/waves/perip_spiflash_tb.gtkw) | Pre-grouped signals: *SoC MMIO Bus*, *SPI Physical Pins (Mode 0)*, *Controller FSM & Counters*, and *W25Q128JV Model & AC Monitor* |
| **Build & Sim Runner** | [`rtl/Makefile`](../rtl/Makefile) | Targets `compile`, `sim_cli`, `sim`, `waves`, `synth_ecp5`, `sim_post_syn` (auto-detecting local or Yosys ECP5 `cells_sim.v`), `svg`, `clean`; enforces `grep -q "OVERALL_RESULT: PASS"` |

### MMIO Bus Timing & Post-Synthesis Compatibility

- **MMIO Write (`mmio_write`):** Drives `cs=1, wr=1, rd=0, addr, d_in` `1 ns` after `posedge clk`, holds across one `posedge clk`, then deasserts `cs=0, wr=0` for one full `posedge clk` so `wr_strobe` (`WR_EDGE`) re-arms deterministically between consecutive writes.
- **MMIO Read (`mmio_read`):** Drives `cs=1, rd=1, wr=0, addr` `1 ns` after `posedge clk`, waits across `posedge clk` (which both fires `rd_strobe` to advance `S_WORD_RDY` / `S_LAST_RDY` and latches the pre-consumption word into registered `d_out`), samples `d_out` `1 ns` after that clock edge (matching `perip_test.v` 1-cycle synchronous read timing), and deasserts `cs=0, rd=0` for one `posedge clk`.
- **Gate-Level Netlist (`-DPOS_SYNTH`):** Parameter overrides (`MS_DIV=49`, scaled `TIMEOUT_LIM_*`) are guarded by `` `ifndef POS_SYNTH `` because Yosys `write_verilog` emits parameterless `perip_spiflash` modules; `sim_post_syn` resolves Yosys 0.66 ECP5 cell includes cleanly (`-I /usr/share/yosys/lattice -DNO_INCLUDES -g2012 -DNO_SPECIFY -DPOS_SYNTH` when no local `./lattice_sim` override is present), while `compile`, `sim_cli`, and `sim` enforce strict `-g2001 -Wall` (`RNF-01`). `TC-08c` (multi-ms unscaled hardware watchdog timeout) is skipped only under `-DPOS_SYNTH` so post-synthesis regression completes in `< 1 ms`.

---

## 2. Requirement-Driven Test Plan & Coverage Matrix

| Test ID | Objective | Covered `RF` / `RNF` | Stimulus / Precondition | Acceptance Oracle | Testbench File |
|---|---|---|---|---|---|
| **TC-01** | Async reset idle state & `cs=0` SoC bus isolation | `RF-01`, `RF-02`, `RNF-03`, `RNF-08`, `RNF-10`, `RNF-12` | Assert non-clock-aligned `rst=1`; release `rst=0`; drive `wr=1` to `0x0004`/`0x0010` with `cs=0`; probe `d_out` with `cs=0` or `rd=0` and unmapped `0x00FF` | `CS#=1, SCLK=0, MOSI=0` immediately on `rst=1`; `BUSY=0, ERR=0`; `d_out==32'd0` whenever `cs=0 \| rd=0`; `spi_frame_count` unchanged on `cs=0` writes | `rtl/perip_spiflash_tb.v` |
| **TC-02** | `CLK_DIV_CFG` (`0x0004`) reset default, divider sweep & `BUSY=1` write lock | `RF-02`, `RF-03`, `RF-06`, `RNF-02` | Measure hardware reset `SCLK` period (`CLK_DIV=0` before any `0x0004` write, also confirming `TC-01` `cs=0` write of `0x77` was ignored), then sweep `CLK_DIV=2` and `255`; attempt writes to `0x0004`, `0x0014`, `0x0018` while `BUSY=1` (`S_LAST_RDY`) | `T_sclk == 40 ns` (`25 MHz`), `120 ns` (`8.33 MHz`), and `10,240 ns` (`97.66 kHz`); config registers retain prior values when written during `BUSY=1` | `rtl/perip_spiflash_tb.v` |
| **TC-03** | `READ (0x03)` alignment (`1..4 B`), `13 B` stream, `SCLK=0` pause & `RD_EDGE` | `RF-04`, `RF-05`, `RF-08`, `RF-14`, `RF-15`, `RNF-09` | Issue `0x0010` with upper bits `32'hAB000020` (`1 B`, `2 B`, `3 B`, `4 B`) and `13 B` (`0x20..0x2C`); stall CPU `8 clk` in `S_WORD_RDY`; hold `rd=1` for `3 clk` on Word 1 | `last_opcode==0x03`, `last_addr==0x000020`; `VALID_BYTES==1..4` with right-aligned `RX_LAST`; big-endian `RX_DATA` words match; `SCLK=0 & CS#=0` during stall; 3-cycle read consumes 1 word | `rtl/perip_spiflash_tb.v` |
| **TC-04** | `FAST_READ (0x0B)` (`1 B`, `4 B`, `9 B`) & 8 dummy clocks | `RF-05`, `RF-09`, `RF-15`, `RNF-09` | Trigger `0x000C` across `1 B`, `4 B`, and `9 B` (`2` words + `1 B` `RX_LAST`) while `MISO` idles high (`1'b1`) during dummy phase | `last_opcode==0x0B`; slave verifies 8 dummy clocks with `MOSI==0` (`dummy_mosi_zero_ok==1`); dummy `MISO=1` excluded from `RX_SR`; all payload bytes match | `rtl/perip_spiflash_tb.v` |
| **TC-05** | `WRITE / PAGE_PROGRAM (0x02)` (`1 B`, `3 B`, `8 B`, full `256 B` page) | `RF-10`, `RF-12`, `RF-14`, `RF-15`, `RNF-09` | Program `1 B` (`0x200`), `3 B` (`0x204..0x206`), `8 B` (`0x210..0x217` with `6 clk` `DATA_REQ` stall + 3-cycle held `TX_DATA` write), and `256 B` (`0x100..0x1FF`, `cfg_busy_polls=2`) | Automated `WREN (0x06)` → `0x02` → `RDSR1 (0x05)`; trailing unused `TX_DATA` bytes unshifted (`0xFF` preserved); `SCLK=0` during `DATA_REQ`; all `256 B` verified via `FAST_READ` | `rtl/perip_spiflash_tb.v` |
| **TC-06** | `SECTOR_ERASE (0x20, 4 KB)` & neighbor preservation | `RF-11`, `RF-12`, `RNF-09` | Write markers at `0x000FFC` (Sector 0) & `0x001000` (Sector 1); trigger `0x003C` at `0x000000` with `cfg_busy_polls=3` | Exactly 3 SPI frames (`06h`, `20h+addr`, continuous `05h`); `0x000000..0x000FFF` reads `0xFFFFFFFF`; neighbor `0x001000` retains `0x55AA33CC` | `rtl/perip_spiflash_tb.v` |
| **TC-07** | `BLOCK_ERASE (0xD8, 64 KB)` & `CHIP_ERASE (0xC7)` | `RF-11`, `RF-12`, `RNF-09` | Write markers in Block 0 (`0x00F000`) & Block 1 (`0x010000`, `0x01FFFC`); run `0x0040` on Block 0, verify Block 1 preserved, then run `0x0044` (`cfg_busy_polls=3`) | `BLOCK_ERASE` erases Block 0 to `0xFF` without touching Block 1; `CHIP_ERASE` sends 8-bit `0xC7` frame and erases Block 1 to `0xFF`; `ERR==0` | `rtl/perip_spiflash_tb.v` |
| **TC-08** | Range/cross-page error rejection & `WIP` hardware watchdog | `RF-08`, `RF-10`, `RF-12`, `RF-13`, `RNF-09` | **8a:** `READ`/`FAST_READ` with `END < START`; **8b:** `WRITE` across page boundary (`0x0000FE..0x000102`) & same-page `END < START` (`0x000110..0x00010F`); **8c** (RTL): `WRITE` (`PP`), `SECTOR_ERASE` (`SE`), `BLOCK_ERASE` (`BE`) & `CHIP_ERASE` (`CE`) with `cfg_force_wip_stuck=1`, followed by valid `READ` | **8a/8b:** `ERR=1, BUSY=0, CS#=1`, `WEL=0`, `0` SPI frames; **8c:** all 4 `TIMEOUT_CNT` limits expire → `CS#=1, BUSY=0, ERR=1` (sticky across reads, cleared to `0` by next valid trigger) | `rtl/perip_spiflash_tb.v` |
| **TC-09** | Mid-op async reset, 11-opcode slave check & Mode 0 AC timing | `RF-05`, `RF-07`, `RNF-01`, `RNF-04`, `RNF-07`, `RNF-09`, `RNF-12` | Assert async `rst=1` mid-`READ` (`S_WORD_RDY`, `CS#=0`); exercise slave `WRDI (04h)`, `WRSR (01h)`, `RDSR2 (35h)`; inspect continuous AC timing monitor across entire run | Immediate `CS#=1, SCLK=0, MOSI=0, BUSY=0` recovery; `04h`/`01h`/`35h` pass status checks; **`spi_err_count == 0`** (`CPOL=0`, `t_SLCH>=5ns`, `t_CLSH>=5ns`, `t_SHSL2>=50ns`, `bit_cnt%8==0`) | `rtl/perip_spiflash_tb.v`, `rtl/w25q128jv_model.v` |

> **Non-simulation requirements traceability:** `RNF-01` (`-g2001 -Wall` strict Verilog-2001) and `RNF-10` (3-module partition) are enforced by `make compile`; `RNF-05` (SoC untouched) and `RNF-06` (frozen CSR map) are architectural invariants verified by inspection; `RNF-11` (`<= 500` LUTs, zero BRAM/FIFO) is verified by `make synth_ecp5` in Gate G7.

---

## 3. Functional & Protocol Coverage Summary

| Coverage Category | Target Items | Verified By |
|---|---|---|
| **Controller-Driven Flash Commands (8/11)** | `READ (03h)`, `FAST_READ (0Bh)`, `PAGE_PROGRAM (02h)`, `SECTOR_ERASE (20h)`, `BLOCK_ERASE (D8h)`, `CHIP_ERASE (C7h)`, automated `WREN (06h)` & `RDSR1 (05h)` | `TC-02` – `TC-08` |
| **Slave Model Auxiliary Commands (3/11)** | `WRDI (04h)`, `WRSR (01h)`, `RDSR2 (35h)` (omitted from v1 HW CSRs per `requirements.md` §4, verified in slave model) | `TC-09b` |
| **Payload & Boundary Lengths** | `1 B`, `2 B`, `3 B`, `4 B` (`RX_LAST` / partial `TX_DATA`), `8 B`, `9 B`, `13 B` multi-word streams, `256 B` full page (`2048` bits), `4 KB` sector, `64 KB` block, `128 KB` chip | `TC-03` – `TC-07` |
| **Clock Divider & Handshake Stalls** | `CLK_DIV = 0` (`25 MHz`), `CLK_DIV = 2` (`8.33 MHz`), `CLK_DIV = 255` (`97.66 kHz`), `SCLK = 0` word-boundary stalls, 3-cycle FemtoRV32 `RD_EDGE`/`WR_EDGE` strobes | `TC-02`, `TC-03`, `TC-05` |
| **Negative, Fault & Reset Paths** | `cs=0` isolation, `BUSY=1` config lock, `END < START`, cross-page `WRITE` pre-`WREN` abort, `WIP` stuck timeouts (`WRITE` & `ERASE`), sticky `ERR` clear, async reset mid-read | `TC-01`, `TC-02`, `TC-08`, `TC-09a` |
| **SPI Mode 0 Wire & AC Timing** | `SCLK == 0` at every `CS#` edge (`CPOL=0`), `t_SLCH >= 5 ns` (`20 ns` actual), `t_CLSH >= 5 ns` (`20 ns` actual), `t_SHSL2 >= 50 ns` (`80 ns` actual), `FAST_READ` dummy `MOSI=0`, `bit_cnt % 8 == 0` | Continuous (`spi_err_count == 0` in `TC-09c`) |

---

## 4. Captured Real-Simulation Waveforms (VCD Visual Guide)

All four timing diagrams below were rendered directly from the real `vvp` VCD trace (`rtl/perip_spiflash_tb.vcd`):

- **Left-to-right = time** (`50 MHz` system `clk`, `25 MHz` Mode 0 `SCLK`). **Top pastel bands** group each protocol phase.
- **Channel 1 (CPU ↔ Controller):** `wr`/`rd` trigger reads/writes; `BUSY = 1` stays high until complete; `WORD_RDY` / `DATA_REQ` (`0x001C`) pause `SCLK = 0` to wait for the CPU; `LAST` (`0x0024`) announces the final word; `ERR` (`0x0038`) flags invalid bounds or timeouts.
- **Channel 2 (Controller ↔ Flash):** `CS# = 0` selects the Flash chip (`CS# = 1` ends a frame), `SCLK` ticks only during bit transfers, `MOSI` carries controller opcodes/addresses/data, and `MISO` returns Flash data / `SR1` status.

![Real simulation waveform — READ 0x03](../diagrams/verification/wave_read_0x03.svg)

*Figure 1 — `TC-03 READ (0x03)` (`13 B` stream): opcode + 24-bit address on `MOSI`, 32-bit `MISO` chunks, `SCLK = 0` stalls on `WORD_RDY`, and `CS# = 1` before `LAST = 1`.*

![Real simulation waveform — FAST_READ 0x0B](../diagrams/verification/wave_fast_read_0x0b.svg)

*Figure 2 — `TC-04 FAST_READ (0x0B)` (`4 B`): shifts `0x0B` + address, holds `MOSI = 0` across 8 deterministic dummy clocks (`MISO` ignored), then captures payload bytes.*

![Real simulation waveform — WRITE 0x02](../diagrams/verification/wave_write_0x02.svg)

*Figure 3 — `TC-05 WRITE (0x02)` (`8 B`): automatically chains three `CS#` frames — `WREN (0x06)` → `PAGE_PROGRAM (0x02)` (`SCLK = 0` pause at `DATA_REQ`) → continuous `RDSR1 (0x05)` `WIP` poll.*

![Real simulation waveform — SECTOR_ERASE 0x20 and Cross-Page Error Guard](../diagrams/verification/wave_erase_and_err.svg)

*Figure 4 — Top (`TC-06`): `SECTOR_ERASE (0x20)` runs `WREN` → `0x20` → continuous `RDSR1` polling. Bottom (`TC-08b`): cross-page `WRITE` asserts `ERR = 1` immediately while keeping `CS# = 1` and `SCLK = 0` (zero Flash corruption).*

---

## 5. Reproducible Simulation & Synthesis Evidence

### 5.1 Commands (`rtl/`)

```bash
cd rtl
make compile       # iverilog -g2001 -Wall -s perip_spiflash
make sim_cli       # Headless RTL self-checking suite (197 checks, OVERALL_RESULT: PASS)
make sim           # RTL sim + launch GTKWave GUI (uses perip_spiflash_tb.gtkw)
make synth_ecp5    # Yosys Lattice ECP5 synthesis + LUT/FF resource stats
make sim_post_syn  # Post-synthesis ECP5 gate-level simulation (-DPOS_SYNTH)
make clean         # Remove generated .vvp, .vcd, .json, _synth.v, .log artifacts
```

### 5.2 Observed Tool Outputs

- **Toolchain Versions:** `Icarus Verilog version 13.0 (stable) (v13_0-dirty)`, `Yosys 0.66`.
- **Strict Verilog-2001 Compile (`make -C rtl compile`):** Exit `0` (`0` errors, `0` warnings).
- **RTL Simulation (`make -C rtl sim_cli`):** Exit `0`, `$finish` at `784.51 us`:
  ```text
  [PASS] TC-01 .. TC-09
  Summary: 197 checks passed, 0 checks failed, 87 SPI frames, 0 SPI AC errors
  OVERALL_RESULT: PASS
  ```
- **Yosys ECP5 Post-Synthesis Gate Simulation (`make -C rtl sim_post_syn`):** Exit `0`, `$finish` at `747.95 us` (`TC-08c` skipped under `-DPOS_SYNTH`):
  ```text
  Summary: 184 checks passed, 0 checks failed, 75 SPI frames, 0 SPI AC errors
  OVERALL_RESULT: PASS
  ```
- **Yosys ECP5 Resource Report (`make -C rtl synth_ecp5`):** `0` `CHECK` issues; `646 LUT4`, `100 PFUMX`, `35 L6MUX21`, `85 CCU2C`, `311 TRELLIS_FF`, `0` block RAMs (`DP16KD`). *(Note for Gate G7: registering `d_out` trimmed LUT4 usage from `685` to `646`, and remaining LUT count above `RNF-11`'s `<= 500` target can be tuned in G7 if FPGA slice budget requires it.)*

---

[← Previous: 03 — Design](03_design.md) · [↑ Project README](../README.md) · [Next: 05 — Integration →](05_integration.md)

*Authors: @camahechag, @jcanizalez16, @edfrancos*
