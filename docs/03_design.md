# 03 — Design

[← Back to README](../README.md)

This chapter translates the [Chapter 02 Architecture](02_architecture.md) into pre-RTL **edge-pin structural sub-datapaths** and **circular FSM control diagrams** following the course ASM methodology.

> **Current baseline status:** Complete ASM/datapath design specification and **Verilog-2001 RTL implementation** across all four operational groups (**`READ 0x03`**, **`FAST_READ 0x0B`**, **`ERASE 0x20 / 0xD8 / 0xC7`**, and **`WRITE 0x02`**) ([operation_flow.md](01_specification/operation_flow.md), [soc_bus_interface.md](01_specification/soc_bus_interface.md)), reusing a single shared `spi_master` (`rtl/spi_master.v`, `rtl/spi_flash_ctrl.v`, `rtl/perip_spiflash.v`).

> **How to read this chapter (Flowchart → Datapath → FSM → Verilog):**
> Every controller module splits hardware into two halves:
> - **Datapath (the "muscles")** — edge-pin rectangles storing values (`START`, `END`, `TX_SR`, `RX_SR`), counting bits/timeouts (`CNT_TX`, `CNT_HOLD`), and reporting yes/no **Status Flags** (`tx_done`, `word_full`, `wip`). Data *never* enters the control logic directly.
> - **Control Unit (the "brain")** — circular FSM states waiting on those flags and emitting grouped **Control Commands** (`INIT`, `SH_TX`, `CAP_RX`, `NEXT_WORD`) that tell the datapath what to do on each clock cycle. Section 6 shows the exact Verilog-2001 code behind each diagram.

---

## 1. Shared Physical Sub-Datapath (`spi_master`)

`spi_master` has zero knowledge of Flash opcodes, pages, or CPU addresses—it is simply a programmable Mode 0 serial bit pump shared across all operations. When `spi_flash_ctrl` hands it a 32-bit word (`tx_din`) and asserts `SCLK_EN`, it divides `clk` down to `SCLK`, shifts `MOSI` out MSB-first on falling edges, and captures `MISO` on rising edges.

![Shared SPI Master sub-datapath](../diagrams/design/datapath_spi_master.svg)

_Figure 1 — Reusable Mode 0 physical engine (`spi_master`): programmable clock divider (`clk_div_cfg[7:0]`, reset `8'd0`), `SCLK_GEN`, 32-bit `TX_SR`, `MUX_MOSI` (`MOSI=0` during dummy/RX), and 32-bit `RX_SR`._

---

## 2. `READ (0x03)` & `FAST_READ (0x0B)` Controller Sub-Datapath (`spi_flash_ctrl`)

To read Flash memory, `spi_flash_ctrl` verifies `END >= START`, streams the 32-bit `{opcode, START_ADDR}` header (`8` extra `MOSI=0` dummy clocks if `0x0B`), and collects incoming `MISO` bits into `RX_SR`. Every 32 bits, the FSM pauses `SCLK = 0` (`S_WORD_RDY`) until the CPU reads `0x0020 RX_DATA`, finishing at `END_ADDR` with `CS# = 1` and `LAST = 1` (`0x0024`).

![READ and FAST_READ controller sub-datapath](../diagrams/design/datapath_read_ctrl.svg)

_Figure 2 — `spi_flash_ctrl` datapath resources for `READ (0x03)` and `FAST_READ (0x0B)` (`HOLD_CYC = 3'd3` = 60 ns at 50 MHz)._

### 2.1 Datapath Components

| Block                            | Module           |                 Width | Reset           | Operation / Equation / Gating                                                                                                                                                                                                               |
| -------------------------------- | ---------------- | --------------------: | --------------- | ------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------- |
| `CLK_DIV`                        | `spi_master`     |            8b (Cnt ↑) | `8'd0`          | Increments when `SCLK_EN`; clears on `INIT \| NEXT_WORD \| div_tc`; `div_tc = (clk_div == clk_div_cfg)`                                                                                                                                     |
| `CLK_DIV_CFG`                    | `spi_flash_ctrl` |              8b (Reg) | `8'd0`          | Loads `d_in[7:0]` when `CSC & wr & ~BUSY` at `addr[15:0] == 16'h0004` (`f_SCLK = f_sys / (2*(clk_div_cfg+1))`)                                                                                                                              |
| `SCLK_GEN`                       | `spi_master`     |              1b (Reg) | `1'b0`          | Clears to `0` if `~SCLK_EN`; toggles on `SCLK_EN & div_tc`; `sclk_rise = SCLK_EN & ~sclk & div_tc`, `sclk_fall = SCLK_EN & sclk & div_tc`                                                                                                   |
| `TX_SR`                          | `spi_master`     |             32b (Reg) | `32'd0`         | `INIT`: `{(FAST_MODE ? 8'h0B : 8'h03), START}`; `SH_TX`: `{tx_sr[30:0], 1'b0}` (MSB-first)                                                                                                                                                  |
| `MUX_MOSI`                       | `spi_master`     |              1b (Mux) | —               | `MOSI_EN ? tx_sr[31] : 1'b0` (`MOSI = 0` in idle, dummy, and RX)                                                                                                                                                                            |
| `RX_SR`                          | `spi_master`     |             32b (Reg) | `32'd0`         | `INIT \| NEXT_WORD`: `32'd0`; `CAP_RX`: `{rx_sr[30:0], MISO}` (never asserted in `S_DUMMY`)                                                                                                                                                 |
| `START`, `END`                   | `spi_flash_ctrl` |           2×24b (Reg) | `24'd0`         | Loads `d_in[23:0]` when `CSC & wr & ~BUSY` at `addr[15:0] == 16'h0018` / `16'h0014`                                                                                                                                                         |
| `FAST_MODE`                      | `spi_flash_ctrl` |              1b (Reg) | `1'b0`          | `LD_MODE`: latches `1'b1` for `0x000C` (`FAST_READ`), `1'b0` for `0x0010` (`READ`)                                                                                                                                                          |
| `CMP_ADDR`, `LEN_CALC`           | `spi_flash_ctrl` |         1b / 28b (Op) | —               | `addr_ok = (END >= START)`; `len_bits = ({1'b0, END} - {1'b0, START} + 25'd1) << 3`                                                                                                                                                         |
| `TOTAL_BITS`                     | `spi_flash_ctrl` |             28b (Reg) | `28'd0`         | Loads `len_bits` on `INIT`                                                                                                                                                                                                                  |
| `RD_EDGE`                        | `spi_flash_ctrl` |           1b (Reg+Op) | `1'b0`          | `rd_prev <= CSC & rd`; `rd_strobe = (CSC & rd) & ~rd_prev`                                                                                                                                                                                  |
| `CNT_TX`                         | `spi_flash_ctrl` |            6b (Cnt ↑) | `6'd0`          | Clears on `INIT \| CLR_TX`; increments on `SH_TX`; `tx_done = (cnt_tx == 6'd31)`, `dum_done = (cnt_tx == 6'd7)`                                                                                                                             |
| `CNT_WORD`, `CNT_RX`, `CNT_HOLD` | `spi_flash_ctrl` | 6b / 28b / 3b (Cnt ↑) | `0`             | Terminal counts: `word_full=(==32)`, `rx_done=(==TOTAL_BITS)`, `hold_tc=(==HOLD_CYC)`                                                                                                                                                       |
| `VALID_B`                        | `spi_flash_ctrl` |              3b (Reg) | `3'd0`          | `LD_LAST`: `word_cnt[5:3]` (`1..4` valid bytes)                                                                                                                                                                                             |
| `CS_REG`, `ERR_REG`              | `spi_flash_ctrl` |         1b / 1b (Reg) | `1'b1` / `1'b0` | `cs_reg <= CS_N`; `ERR_REG`: `1` on `SET_ERR`, `0` on `INIT`                                                                                                                                                                                |
| `MUX_DOUT`                       | `spi_flash_ctrl` |             32b (Reg) | `32'd0`         | Synchronous `rd_strobe` reg (`default 32'd0`, clears on `!csc`): `0x001C`: `WORD_RDY \| DATA_REQ`, `0x0020`: `WORD_RDY ? rx_sr : 0`, `0x0024`: `LAST`, `0x0028`: `LAST ? VALID_B : 0`, `0x002C`: `LAST ? rx_sr : 0`, `0x0030`: `BUSY`, `0x0038`: `ERR_REG` |

### 2.2 Grouped Control & Status Interface + Register Transfers

| Signal                                                                                             | Dir     | Type   | Atomic Action (`posedge clk`) / Boolean Condition                                                                                                   |
| -------------------------------------------------------------------------------------------------- | ------- | ------ | --------------------------------------------------------------------------------------------------------------------------------------------------- |
| `BUSY`, `WORD_RDY`, `LAST`                                                                         | Ctrl→DP | Moore  | Combinational: `(state != S_IDLE)`, `(state == S_WORD_RDY)`, `(state == S_LAST_RDY)`                                                                |
| `CS_N`, `SCLK_EN`, `MOSI_EN`                                                                       | Ctrl→DP | Moore  | Drives `CS_REG`, `SCLK_GEN`/`CLK_DIV` enable, and `MUX_MOSI` select                                                                                 |
| `LD_MODE`                                                                                          | Ctrl→DP | Mealy  | `fast_mode <= (addr[15:0] == 16'h000C)`                                                                                                             |
| `SET_ERR`                                                                                          | Ctrl→DP | Mealy  | `err_reg <= 1'b1`                                                                                                                                   |
| `INIT`                                                                                             | Ctrl→DP | Mealy  | `err_reg <= 0`; `total_bits <= len_bits`; `tx_sr <= {(fast_mode ? 8'h0B : 8'h03), START}`; clear `clk_div`, `cnt_tx`, `rx_cnt`, `word_cnt`, `rx_sr` |
| `SH_TX`                                                                                            | Ctrl→DP | Mealy  | `tx_sr <= {tx_sr[30:0], 1'b0}`; `cnt_tx <= cnt_tx + 1`                                                                                              |
| `CLR_TX`                                                                                           | Ctrl→DP | Mealy  | `cnt_tx <= 6'd0` (prepares 8-cycle dummy count `0..7` at `S_TX_CMD` exit)                                                                           |
| `CAP_RX`                                                                                           | Ctrl→DP | Mealy  | `rx_sr <= {rx_sr[30:0], MISO}`; `word_cnt <= word_cnt + 1`; `rx_cnt <= rx_cnt + 1`                                                                  |
| `NEXT_WORD`                                                                                        | Ctrl→DP | Mealy  | `word_cnt <= 0`; `rx_sr <= 0`; `clk_div <= 0`                                                                                                       |
| `LD_LAST`                                                                                          | Ctrl→DP | Mealy  | `valid_bytes <= word_cnt[5:3]`; `hold_cnt <= 0`                                                                                                     |
| `INC_HOLD`                                                                                         | Ctrl→DP | Mealy  | `hold_cnt <= hold_cnt + 1`                                                                                                                          |
| `wr_cmd`, `rd_data`, `rd_last`                                                                     | DP→Ctrl | Status | `wr_strobe & (addr[15:0]==16'h000C \|\| addr[15:0]==16'h0010)`, `rd_strobe & (addr[15:0]==16'h0020)`, `rd_strobe & (addr[15:0]==16'h002C)`         |
| `fast_mode`, `addr_ok`, `sclk_rise/fall`, `tx_done`, `dum_done`, `word_full`, `rx_done`, `hold_tc` | DP→Ctrl | Status | Mode flag and comparator flags from Table 2.1                                                                                                       |

---

## 3. `READ (0x03)` & `FAST_READ (0x0B)` Control Unit (Circular FSM)

![READ and FAST_READ 9-state circular FSM](../diagrams/design/asm_read.svg)

_Figure 3 — 9-state Control FSM (`state[3:0]`, unused encodings default to `S_IDLE`) supporting both `READ (0x03)` and `FAST_READ (0x0B)`._

### 3.1 States & Transitions _(unlisted Moore/Mealy outputs default to `0`)_

| State (`4b`)          | Active Moore                      | Condition → Mealy Action → Next State                                                                                                                                                                                |
| --------------------- | --------------------------------- | -------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------- |
| `0000 S_IDLE` _(rst)_ | `CS_N=1`                          | `~wr_cmd` → `S_IDLE` \| `wr_cmd` → `LD_MODE` → `S_VALIDATE`                                                                                                                                                          |
| `0001 S_VALIDATE`     | `BUSY=1, CS_N=1`                  | `~addr_ok` → `SET_ERR` → `S_IDLE` \| `addr_ok` → `INIT` → `S_CS_ASSERT`                                                                                                                                              |
| `0010 S_CS_ASSERT`    | `BUSY=1, MOSI_EN=1` (`CS_N=0`)    | Unconditional → `S_TX_CMD_ADDR` _(asserts `CS#=0` for `20 ns >= t_SLCH` before `SCLK ↑`)_                                                                                                                            |
| `0011 S_TX_CMD_ADDR`  | `BUSY=1, SCLK_EN=1, MOSI_EN=1`    | `~sclk_fall` → `S_TX_CMD_ADDR` \| `sclk_fall & ~tx_done` → `SH_TX` → `S_TX_CMD_ADDR` \| `sclk_fall & tx_done & fast_mode` → `CLR_TX` → `S_DUMMY` \| `sclk_fall & tx_done & ~fast_mode` → `NEXT_WORD` → `S_RX_STREAM` |
| `0100 S_DUMMY`        | `BUSY=1, SCLK_EN=1` (`MOSI_EN=0`) | `~sclk_fall` → `S_DUMMY` \| `sclk_fall & ~dum_done` → `SH_TX` → `S_DUMMY` \| `sclk_fall & dum_done` → `NEXT_WORD` → `S_RX_STREAM`                                                                                    |
| `0101 S_RX_STREAM`    | `BUSY=1, SCLK_EN=1`               | `sclk_rise` → `CAP_RX` → `S_RX_STREAM` \| `sclk_fall & rx_done` → `LD_LAST` → `S_CS_DESELECT` \| `sclk_fall & ~rx_done & word_full` → `S_WORD_RDY` \| else → `S_RX_STREAM`                                           |
| `0110 S_WORD_RDY`     | `BUSY=1, WORD_RDY=1`              | `~rd_data` → `S_WORD_RDY` \| `rd_data` → `NEXT_WORD` → `S_RX_STREAM`                                                                                                                                                 |
| `0111 S_CS_DESELECT`  | `BUSY=1, CS_N=1`                  | `~hold_tc` → `INC_HOLD` → `S_CS_DESELECT` \| `hold_tc` → `S_LAST_RDY`                                                                                                                                                |
| `1000 S_LAST_RDY`     | `BUSY=1, LAST=1, CS_N=1`          | `~rd_last` → `S_LAST_RDY` \| `rd_last` → `S_IDLE`                                                                                                                                                                    |

### 3.2 SPI Mode 0 Timing Check (`CLK_DIV = 8'd0`, `f_sys = 50 MHz`, `T_clk = 20 ns`)

| Phase                        | State(s)                     | `CS#` / `SCLK` | Verified W25Q128JV Margin                                                                                           |
| ---------------------------- | ---------------------------- | -------------- | ------------------------------------------------------------------------------------------------------------------- |
| Preload & `CS#` Assert       | `S_VALIDATE` → `S_CS_ASSERT` | `1 → 0` / `0`  | `tx_sr[31]` (`0x03`/`0x0B`) & `CS#=0` stable `20 ns` before 1st `SCLK ↑` (`t_SLCH >= 5 ns`, `t_DVCH >= 2 ns`)       |
| TX Shift (`32 bits`)         | `S_TX_CMD_ADDR`              | `0` / `0 ↔ 1`  | Shifts `MOSI` on `sclk_fall`; Flash samples on `SCLK ↑` (`25 MHz`)                                                  |
| Dummy Wait (`8 clk`, `0x0B`) | `S_DUMMY`                    | `0` / `0 ↔ 1`  | Counts `0..7` on `sclk_fall` (`MOSI=0`, `CAP_RX=0`); 40th `SCLK ↓` launches `DataByte0[7]` (`t_CLQV <= 6 ns`)       |
| RX Sample (`1..N*8`)         | `S_RX_STREAM`                | `0` / `0 → 1`  | `20 ns` settle after prior `SCLK ↓` (bit 31 for `0x03`, dummy clk 7 for `0x0B`) before `MISO` sample on `sclk_rise` |
| Safe `SCLK=0` Pause/Stop     | `S_RX_STREAM` (`sclk_fall`)  | `0` / `1 → 0`  | Leaves `S_RX_STREAM` only on `sclk_fall`, guaranteeing `SCLK = 0` without half-pulses                               |
| `CS#` Deselect Hold          | `S_CS_DESELECT`              | `0 → 1` / `0`  | `t_CLSH = 20 ns (>= 5 ns)`; `HOLD_CYC = 3` keeps `CS#=1` for `60 ns (>= t_SHSL2 = 50 ns)`                           |

---

## 4. `ERASE (0x20 / 0xD8 / 0xC7)` Controller Sub-Datapath & Circular FSM

Unlike a read, erasing Flash requires hardware to automatically chain **three separate `CS#` frames**: (1) `WREN (0x06)` (`8` bits) so the Flash unlocks writes, (2) the Erase instruction (`0xC7` 8 bits for Chip Erase, or `{0x20/0xD8, START_ADDR}` 32 bits for Sector/Block Erase), and (3) continuous `RDSR1 (0x05)` polling until `WIP == 0` or the `clk`-driven millisecond watchdog expires (`500 ms` / `2.5 s` / `110 s`).

![ERASE controller sub-datapath](../diagrams/design/datapath_erase_ctrl.svg)

_Figure 4 — `spi_flash_ctrl` datapath extensions for `ERASE` reusing `spi_master` (`TX_SR`, `RX_SR`, `CLK_DIV`, `SCLK_GEN`, `MUX_MOSI`)._

### 4.1 Erase Datapath Extensions & Grouped Signals

| Block / Signal                                       | Dir / Width | Reset  | Operation / Atomic Transfer (`posedge clk`)                                                                                                                                                                                                         |
| ---------------------------------------------------- | ----------- | ------ | --------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------- |
| `ER_TYPE` (`2b` Reg)                                 | Ctrl        | `2'd0` | `LD_ER`: `00` (`0x003C` → `0x20`, `500 ms`), `01` (`0x0040` → `0xD8`, `2.5 s`), `10` (`0x0044` → `0xC7`, `110 s`); flags `chip_mode = (er_type == 2'b10)`                                                                                           |
| `PRESC_CNT` (`16b`), `TIMEOUT_CNT` (`17b`), `CMP_TO` | Ctrl        | `0`    | Driven by system `clk` whenever `TO_EN = 1`: `PRESC_CNT` asserts `ms_tick` every `MS_DIV + 1` cycles (`49999` → `1 ms` at `50 MHz`); `TIMEOUT_CNT` increments on `ms_tick`; `timeout_hit = (timeout_cnt >= timeout_lim)`                            |
| `CNT_TX` (`6b`), `CNT_WORD` (`6b`)                   | Ctrl        | `0`    | `tx8 = (cnt_tx == 6'd7)`, `tx32 = (cnt_tx == 6'd31)`, `er_tx_done = chip_mode ? tx8 : tx32`; `byte_done = (word_cnt == 6'd8)`; `wip = rx_dout[0]`                                                                                                   |
| `LD_ER`, `LD_ER_CMD`, `LD_RDSR`                      | Ctrl→DP     | Mealy  | `LD_ER`: latch `ER_TYPE`, `err_reg <= 0`, load `{0x06, 24'd0}` into `TX_SR`, clear `cnt_tx`/`clk_div` \| `LD_ER_CMD`: `{er_cmd, START}` into `TX_SR`, clear `cnt_tx`/`clk_div` \| `LD_RDSR`: `{0x05, 24'd0}` into `TX_SR`, clear `cnt_tx`/`clk_div` |
| `CLR_TO`, `CLR_HOLD`, `SET_ERR`                      | Ctrl→DP     | Mealy  | `CLR_TO`: clear `presc_cnt`, `timeout_cnt`, `hold_cnt` \| `CLR_HOLD`: clear `hold_cnt` \| `SET_ERR`: `err_reg <= 1'b1`, clear `hold_cnt`                                                                                                            |

![ERASE 11-state circular FSM](../diagrams/design/asm_erase.svg)

_Figure 5 — 11-state `ERASE` Control FSM (`state[3:0]`, unused `1011..1111` default to `S_IDLE`) sequencing `WREN`, `ERASE`, and continuous `RDSR1` polling._

### 4.2 Erase FSM States & Timing Verification

| State (`4b`)          | Active Moore (`0` rest)                 | Condition → Mealy → Next State                                                                                                                                                                                                               | W25Q128JV Timing / Protocol Invariant                                          |
| --------------------- | --------------------------------------- | -------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------- | ------------------------------------------------------------------------------ |
| `0000 S_IDLE` _(rst)_ | `CS_N=1`                                | `~wr_er` → `S_IDLE` \| `wr_er` → `LD_ER` → `S_WREN_CS`                                                                                                                                                                                       | `wr_er = wr_strobe & (addr[15:0] == 16'h003C \|\| 16'h0040 \|\| 16'h0044)`     |
| `0001 S_WREN_CS`      | `BUSY=1, MOSI_EN=1`                     | `1 clk` → `S_WREN_TX`                                                                                                                                                                                                                        | `t_SLCH = 20 ns >= 5 ns` before `0x06` bit 7                                   |
| `0010 S_WREN_TX`      | `BUSY=1, SCLK_EN=1, MOSI_EN=1`          | `sclk_fall & ~tx8` → `SH_TX` \| `sclk_fall & tx8` → `CLR_HOLD` → `S_WREN_HOLD`                                                                                                                                                               | Shifts `0x06` (`8` clocks), stops `SCLK = 0`                                   |
| `0011 S_WREN_HOLD`    | `BUSY=1, CS_N=1`                        | `~hold_tc` → `INC_HOLD` \| `hold_tc` → `LD_ER_CMD` → `S_ER_CS`                                                                                                                                                                               | `CS#=1` for `60 ns >= t_SHSL2 (50 ns)` latches `WEL = 1`                       |
| `0100 S_ER_CS`        | `BUSY=1, MOSI_EN=1`                     | `1 clk` → `S_ER_TX`                                                                                                                                                                                                                          | `t_SLCH = 20 ns` before Erase opcode MSB                                       |
| `0101 S_ER_TX`        | `BUSY=1, SCLK_EN=1, MOSI_EN=1`          | `sclk_fall & ~er_tx_done` → `SH_TX` \| `sclk_fall & er_tx_done` → `CLR_TO` → `S_ER_HOLD`                                                                                                                                                     | `8` clocks (`0xC7`) or `32` clocks (`0x20`/`0xD8`), stops `SCLK = 0`           |
| `0110 S_ER_HOLD`      | `BUSY=1, CS_N=1, TO_EN=1`               | `~hold_tc` → `INC_HOLD` \| `hold_tc` → `LD_RDSR` → `S_POLL_CS`                                                                                                                                                                               | `CS#=1` `>= 50 ns` starts internal erase & `clk` timeout                       |
| `0111 S_POLL_CS`      | `BUSY=1, MOSI_EN=1, TO_EN=1`            | `1 clk` → `S_POLL_TX`                                                                                                                                                                                                                        | `t_SLCH = 20 ns` before `0x05` MSB                                             |
| `1000 S_POLL_TX`      | `BUSY=1, SCLK_EN=1, MOSI_EN=1, TO_EN=1` | `sclk_fall & ~tx8` → `SH_TX` \| `sclk_fall & tx8` → `NEXT_WORD` → `S_POLL_RX`                                                                                                                                                                | Sends `0x05` once; clears `word_cnt`/`rx_sr`                                   |
| `1001 S_POLL_RX`      | `BUSY=1, SCLK_EN=1, TO_EN=1`            | `sclk_rise` → `CAP_RX` \| `sclk_fall & byte_done & ~wip` → `CLR_HOLD` → `S_DONE_HOLD` \| `sclk_fall & byte_done & wip & timeout_hit` → `SET_ERR` → `S_DONE_HOLD` \| `sclk_fall & byte_done & wip & ~timeout_hit` → `NEXT_WORD` → `S_POLL_RX` | Continuous `RDSR1` (`MOSI=0`); evaluates `wip = rx_dout[0]` every 8th `SCLK ↓` |
| `1010 S_DONE_HOLD`    | `BUSY=1, CS_N=1`                        | `~hold_tc` → `INC_HOLD` \| `hold_tc` → `S_IDLE`                                                                                                                                                                                              | `CS#=1` `60 ns >= t_SHSL2`; releases `BUSY = 0` (`ERR` preserved if timeout)   |

---

## 5. `WRITE (PAGE_PROGRAM 0x02)` Controller Sub-Datapath & Circular FSM

Writing follows the same 3-frame `WREN` → Operation → `RDSR1` chain, adding two hardware safeguards: (1) before ever sending `WREN`, `CMP_VAL_SIZE` rejects any range where `END < START` or `START[23:8] != END[23:8]` so writes can never wrap inside a 256-byte page; and (2) after shifting `{0x02, START_ADDR}`, hardware pauses `SCLK = 0` (`S_WR_REQ`, `DATA_REQ = 1`) whenever it needs the next 32-bit word from `0x0034 TX_DATA`, halting cleanly on the exact last payload bit (`all_tx_done`).

![WRITE controller sub-datapath](../diagrams/design/datapath_write_ctrl.svg)

_Figure 6 — `spi_flash_ctrl` datapath extensions for `WRITE` (`0x02`) reusing `spi_master` (`TX_SR`, `RX_SR`, `CLK_DIV`, `SCLK_GEN`, `MUX_MOSI`)._

### 5.1 Write Datapath Extensions & Grouped Signals

| Block / Signal                                           | Dir / Width | Reset  | Operation / Atomic Transfer (`posedge clk`)                                                                                                                                                                                                                                                         |
| -------------------------------------------------------- | ----------- | ------ | --------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------- |
| `CMP_VAL_SIZE`                                           | Comb        | —      | Computes `wr_valid = (end_addr >= start_addr) & (start_addr[23:8] == end_addr[23:8])` (`1..256` B single page), `total_bytes = end_addr[8:0] - start_addr[8:0] + 9'd1`, and `total_bits = {total_bytes, 3'b000}` (`8..2048` bits)                                                                   |
| `WR_EDGE` (`1b` Reg)                                     | Ctrl        | `1'b0` | `wr_prev <= CSC & wr`; single-cycle pulse `wr_tx_data = (CSC & wr) & ~wr_prev & (addr[15:0] == 16'h0034)` atomically captures big-endian `TX_DATA` word while `SCLK = 0`                                                                                                                            |
| `CNT_TX` (`6b`), `CNT_WORD` (`6b`), `CNT_TX_TOT` (`12b`) | Ctrl        | `0`    | `tx8 = (cnt_tx == 6'd7)`, `tx32 = (cnt_tx == 6'd31)`; `word_tx_done = (word_cnt == 6'd31)` (evaluated on 32nd `sclk_fall` before `SH_DATA`), `byte_done = (word_cnt == 6'd8)` (`RDSR1`, post-`sclk_rise`), `all_tx_done = ((tx_total_cnt + 12'd1) == total_bits)`                                   |
| `PRESC_CNT` (`16b`), `TO_CNT` (`17b`), `WIP`             | Ctrl        | `0`    | Shared `clk`-driven timer (`MS_DIV = 49999` → `1 ms` at `50 MHz`) compared against **`TIMEOUT_LIM_PP = 17'd10` (`10 ms` > $t_{PP\text{ max}} = 3\text{ ms}$)** → `timeout_hit`; `wip = rx_dout[0]`                                                                                                  |
| `WR_VAL`, `INIT_WREN`, `LD_PP_HDR`                       | Ctrl→DP     | Mealy  | `WR_VAL`: `err_reg <= 1'b0` (`total_bits` driven combinationally by `CMP_VAL_SIZE` while `BUSY = 1` protects `START`/`END`); `INIT_WREN`: load `{0x06, 24'd0}` into `TX_SR`, clear `cnt_tx`/`clk_div`; `LD_PP_HDR`: load `{0x02, START_ADDR}` into `TX_SR`, clear `cnt_tx`/`clk_div`                |
| `CLR_TX_TOT`, `LD_TX_WORD`, `SH_DATA`, `INC_TX_TOT`      | Ctrl→DP     | Mealy  | `CLR_TX_TOT`: clear `tx_total_cnt`/`word_cnt`/`clk_div`; `LD_TX_WORD`: load `d_in[31:0]` into `TX_SR`, clear `word_cnt`/`clk_div` (1 `clk` settling gives `20 ns >= t_DVCH`); `SH_DATA`: `SH_TX` + increment `tx_total_cnt` & `word_cnt`; `INC_TX_TOT`: increment `tx_total_cnt` & clear `word_cnt` |
| `CLR_TO`, `LD_RDSR`, `CLR_HOLD`, `SET_ERR`               | Ctrl→DP     | Mealy  | `CLR_TO`: clear `presc_cnt`, `timeout_cnt`, `hold_cnt`; `LD_RDSR`: load `{0x05, 24'd0}` into `TX_SR`, clear `cnt_tx`/`clk_div`; `CLR_HOLD`: clear `hold_cnt`; `SET_ERR`: `err_reg <= 1'b1`, clear `hold_cnt`                                                                                        |

![WRITE 14-state circular FSM](../diagrams/design/asm_write.svg)

_Figure 7 — 14-state `WRITE` Control FSM (`state[3:0]`, unused `1110..1111` default to `S_IDLE`) sequencing validation, `WREN`, `PAGE_PROGRAM` handshake, and `RDSR1` polling._

### 5.2 Write FSM States & Timing Verification

| State (`4b`)          | Active Moore (`0` rest)                 | Condition → Mealy → Next State                                                                                                                                                                                                               | W25Q128JV Timing / Protocol Invariant                                                             |
| --------------------- | --------------------------------------- | -------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------- | ------------------------------------------------------------------------------------------------- |
| `0000 S_IDLE` _(rst)_ | `CS_N=1`                                | `~wr_write` → `S_IDLE` \| `wr_write` → `WR_VAL` → `S_WR_VAL`                                                                                                                                                                                 | `wr_write = wr_strobe & (addr[15:0] == 16'h0008)`; clears `ERR` on valid trigger                  |
| `0001 S_WR_VAL`       | `BUSY=1, CS_N=1`                        | `~wr_valid` → `SET_ERR` → `S_IDLE` \| `wr_valid` → `INIT_WREN` → `S_WREN_CS`                                                                                                                                                                 | Rejects cross-page / invalid range before issuing `WREN` (`BUSY -> 0`, `CS#=1`)                   |
| `0010 S_WREN_CS`      | `BUSY=1, MOSI_EN=1`                     | `1 clk` → `S_WREN_TX`                                                                                                                                                                                                                        | `t_SLCH = 20 ns >= 5 ns` before `0x06` bit 7                                                      |
| `0011 S_WREN_TX`      | `BUSY=1, SCLK_EN=1, MOSI_EN=1`          | `sclk_fall & ~tx8` → `SH_TX` \| `sclk_fall & tx8` → `CLR_HOLD` → `S_WREN_HOLD`                                                                                                                                                               | Shifts `0x06` (`8` clocks), stops `SCLK = 0`                                                      |
| `0100 S_WREN_HOLD`    | `BUSY=1, CS_N=1`                        | `~hold_tc` → `INC_HOLD` \| `hold_tc` → `LD_PP_HDR` → `S_PP_CS`                                                                                                                                                                               | `CS#=1` for `60 ns >= t_SHSL2 (50 ns)` latches `WEL = 1`                                          |
| `0101 S_PP_CS`        | `BUSY=1, MOSI_EN=1`                     | `1 clk` → `S_PP_CMD_TX`                                                                                                                                                                                                                      | `t_SLCH = 20 ns` before `0x02` opcode MSB                                                         |
| `0110 S_PP_CMD_TX`    | `BUSY=1, SCLK_EN=1, MOSI_EN=1`          | `sclk_fall & ~tx32` → `SH_TX` \| `sclk_fall & tx32` → `CLR_TX_TOT` → `S_WR_REQ`                                                                                                                                                              | Shifts `{0x02, START}` (`32` clocks), pauses `SCLK = 0` with `CS# = 0`                            |
| `0111 S_WR_REQ`       | `BUSY=1, DATA_REQ=1`                    | `~wr_tx_data` → `S_WR_REQ` \| `wr_tx_data` → `LD_TX_WORD` → `S_WR_DATA_TX`                                                                                                                                                                   | Exposes `DATA_REQ = 1` (`0x001C`); captures `TX_DATA` (`0x0034`); `1 clk` gives `20 ns >= t_DVCH` |
| `1000 S_WR_DATA_TX`   | `BUSY=1, SCLK_EN=1, MOSI_EN=1`          | `sclk_fall & all_tx_done` → `CLR_TO` → `S_PGM_HOLD` \| `sclk_fall & ~all_tx_done & word_tx_done` → `INC_TX_TOT` → `S_WR_REQ` \| `sclk_fall & ~all_tx_done & ~word_tx_done` → `SH_DATA` → `S_WR_DATA_TX`                                      | `all_tx_done` takes priority on exact final bit; handles partial last words (`1..3` B) cleanly    |
| `1001 S_PGM_HOLD`     | `BUSY=1, CS_N=1, TO_EN=1`               | `~hold_tc` → `INC_HOLD` \| `hold_tc` → `LD_RDSR` → `S_POLL_CS`                                                                                                                                                                               | `CS#=1` `>= 50 ns` triggers Flash `t_PP` (`WIP = 1`) and `10 ms` `clk` timeout                    |
| `1010 S_POLL_CS`      | `BUSY=1, MOSI_EN=1, TO_EN=1`            | `1 clk` → `S_POLL_TX`                                                                                                                                                                                                                        | `t_SLCH = 20 ns` before `0x05` MSB                                                                |
| `1011 S_POLL_TX`      | `BUSY=1, SCLK_EN=1, MOSI_EN=1, TO_EN=1` | `sclk_fall & ~tx8` → `SH_TX` \| `sclk_fall & tx8` → `NEXT_WORD` → `S_POLL_RX`                                                                                                                                                                | Sends `0x05` once; clears `word_cnt`/`rx_sr`                                                      |
| `1100 S_POLL_RX`      | `BUSY=1, SCLK_EN=1, TO_EN=1`            | `sclk_rise` → `CAP_RX` \| `sclk_fall & byte_done & ~wip` → `CLR_HOLD` → `S_DONE_HOLD` \| `sclk_fall & byte_done & wip & timeout_hit` → `SET_ERR` → `S_DONE_HOLD` \| `sclk_fall & byte_done & wip & ~timeout_hit` → `NEXT_WORD` → `S_POLL_RX` | Continuous `RDSR1` (`MOSI = 0`); evaluates `wip = rx_dout[0]` every 8th `SCLK ↓`                  |
| `1101 S_DONE_HOLD`    | `BUSY=1, CS_N=1`                        | `~hold_tc` → `INC_HOLD` \| `hold_tc` → `S_IDLE`                                                                                                                                                                                              | `CS#=1` `60 ns >= t_SHSL2`; releases `BUSY = 0` (`ERR` preserved if timeout)                      |

---

## 6. RTL Code Walkthrough & 1:1 Design Mapping

All hardware lives in three strictly **Verilog-2001** modules (`rtl/perip_spiflash.v`, `rtl/spi_master.v`, `rtl/spi_flash_ctrl.v`) clocked solely by system `clk` with asynchronous active-high `rst`.

### 6.1 What Each File Does

| File | Role | Lines | Quick Mental Model |
|---|---|---:|---|
| [`rtl/perip_spiflash.v`](../rtl/perip_spiflash.v) | SoC Bus Wrapper | `105` | Top black-box module exposing the course ports (`cs`, `addr`, `rd`, `wr`, `d_in`, `d_out`, `sclk`, `mosi`, `miso`, `cs_n`); wires `spi_flash_ctrl` and `spi_master` together and forwards timing parameters. |
| [`rtl/spi_master.v`](../rtl/spi_master.v) | SPI Mode 0 Engine | `107` | Dumb bit-level shifter: divides `clk` into `sclk`, outputs `mosi = tx_sr[31]` on falling edges, and shifts `miso` into `rx_sr` on rising edges. |
| [`rtl/spi_flash_ctrl.v`](../rtl/spi_flash_ctrl.v) | Controller Brain & MMIO | `786` | Holds MMIO config registers (`0x0004`–`0x0044`), validation comparators, bit/hold/timeout counters, `cs_n`, registered `MUX_DOUT`, and the unified 25-state FSM running `READ`, `FAST_READ`, `WRITE`, and `ERASE`. |

### 6.2 How `spi_master.v` Generates Mode 0 SPI Signals ([`L57–L86`](../rtl/spi_master.v#L57-L86))

Instead of gating `clk` with combinational logic, `spi_master` registers `sclk` on `posedge clk` and pulses single-cycle strobes (`sclk_rise` / `sclk_fall`) when `clk_div == clk_div_cfg`. Meanwhile, `MUX_MOSI` forces `mosi = 0` whenever `mosi_en = 0` (idle, dummy wait, or reading Flash).

```verilog
    assign sclk_rise = sclk_en & (~sclk) & div_tc;
    assign sclk_fall = sclk_en &   sclk  & div_tc;

    always @(posedge clk or posedge rst) begin
        if (rst)          sclk <= 1'b0;
        else if (!sclk_en) sclk <= 1'b0;
        else if (div_tc)   sclk <= ~sclk;
    end
...
    assign mosi = mosi_en ? tx_sr[31] : 1'b0;
```

### 6.3 Where Each Operation Executes in [`rtl/spi_flash_ctrl.v`](../rtl/spi_flash_ctrl.v)

#### CPU Trigger Decode & Status Readback ([`L166–L194`](../rtl/spi_flash_ctrl.v#L166-L194), [`L417–L433`](../rtl/spi_flash_ctrl.v#L417-L433))

Writes to `0x0008`–`0x0044` trigger the FSM only on a clean rising write strobe (`wr_strobe`), while configuration registers (`CLK_DIV_CFG`, `END_ADDR`, `START_ADDR`) lock whenever `busy == 1`. Reads pass synchronously through registered `MUX_DOUT` on `posedge clk` (1-cycle read timing matching `perip_test.v`) and clear to `0` when `csc = 0`.

```verilog
    assign rd_data    = rd_strobe & (addr == 16'h0020); // RX_DATA
    assign rd_last    = rd_strobe & (addr == 16'h002C); // RX_LAST
    assign wr_tx_data = wr_strobe & (addr == 16'h0034); // TX_DATA
    assign wr_write   = wr_strobe & (addr == 16'h0008); // WRITE (0x02)
    assign wr_cmd     = wr_strobe & ((addr == 16'h000C) || (addr == 16'h0010)); // FAST_READ / READ
    assign wr_er      = wr_strobe & ((addr == 16'h003C) || (addr == 16'h0040) || (addr == 16'h0044)); // ERASE
```

#### `READ (0x03)` & `FAST_READ (0x0B)` ([`L522–L568`](../rtl/spi_flash_ctrl.v#L522-L568))

Both commands share the exact same FSM path: after shifting 32 header bits (`{0x03/0x0B, start_addr}`), `fast_mode == 1` detours through `S_DUMMY` for 8 clocks (`mosi_en = 0`, `cap_rx_bit = 0`), whereas `READ (0x03)` enters `S_RX_STREAM` directly, stalling `SCLK = 0` in `S_WORD_RDY` after every 32 received bits.

```verilog
            if (sclk_fall) begin
                if (!tx_done)          sh_tx_cmd = 1'b1;
                else if (fast_mode)  begin clr_tx = 1'b1;    next_state = S_DUMMY;     end
                else                 begin next_word = 1'b1; next_state = S_RX_STREAM; end
            end
...
            S_RX_STREAM: begin
                sclk_en = 1'b1;
                if (sclk_rise) cap_rx_bit = 1'b1;
                else if (sclk_fall) begin
                    if (rx_done)        begin ld_last = 1'b1; next_state = S_CS_DESELECT; end
                    else if (word_full) next_state = S_WORD_RDY;
                end
            end
```

#### `WRITE / PAGE_PROGRAM (0x02)` ([`L263–L267`](../rtl/spi_flash_ctrl.v#L263-L267), [`L656–L678`](../rtl/spi_flash_ctrl.v#L656-L678))

In `S_WR_VAL`, `wr_valid` confirms both `end >= start` and matching upper page bits (`start_addr[23:8] == end_addr[23:8]`) before asserting `CS#` for `WREN`. During payload transmission (`S_WR_REQ` ↔ `S_WR_DATA_TX`), `SCLK` pauses safely at `0` while waiting for `wr_tx_data`, and `all_tx_done` takes priority over `word_tx_done` on the exact final bit.

```verilog
    assign addr_ok  = (end_addr >= start_addr);
    assign wr_valid = addr_ok && (start_addr[23:8] == end_addr[23:8]);
...
            S_WR_REQ: begin
                data_req = 1'b1; // pauses SCLK = 0 (CS# = 0) until CPU writes 0x0034
                if (wr_tx_data) begin ld_tx_word = 1'b1; next_state = S_WR_DATA_TX; end
            end
            S_WR_DATA_TX: begin
                sclk_en = 1'b1; mosi_en = 1'b1;
                if (sclk_fall) begin
                    if (all_tx_done)       begin clr_to = 1'b1;     next_state = S_PGM_HOLD; end
                    else if (word_tx_done) begin inc_tx_tot = 1'b1; next_state = S_WR_REQ;   end
                    else                   sh_data = 1'b1;
                end
            end
```

#### `ERASE (0x20 / 0xD8 / 0xC7)` & Shared `RDSR1` Poll ([`L699–L762`](../rtl/spi_flash_ctrl.v#L699-L762))

`ERASE` shares `S_WREN_*` with `WRITE`, then shifts either `8` bits (`0xC7`) or `32` bits (`{0x20/0xD8, start_addr}`) in `S_ER_TX`. Both `WRITE` and `ERASE` converge into `S_POLL_TX` → `S_POLL_RX`, where `wip = rx_dout[0]` is checked every 8th `sclk_fall` until Flash finishes (`!wip`) or the `clk`-driven millisecond watchdog hits (`timeout_hit`).

```verilog
            S_ER_TX: begin
                sclk_en = 1'b1; mosi_en = 1'b1;
                if (sclk_fall) begin
                    if (!er_tx_done) sh_tx_cmd = 1'b1; // 8b for 0xC7, 32b for 0x20/0xD8
                    else begin clr_to = 1'b1; next_state = S_ER_HOLD; end
                end
            end
...
            S_POLL_RX: begin
                sclk_en = 1'b1; to_en = 1'b1;
                if (sclk_rise) cap_rx_bit = 1'b1;
                else if (sclk_fall && byte_done) begin
                    if (!wip)             begin clr_hold = 1'b1; next_state = S_DONE_HOLD; end
                    else if (timeout_hit) begin set_err = 1'b1;  next_state = S_DONE_HOLD; end
                    else                  next_word = 1'b1; // keep polling continuous SR1
                end
            end
```

### 6.4 Quick Reference: Design-to-RTL Line Map

All three modules (`rtl/spi_master.v`, `rtl/spi_flash_ctrl.v`, `rtl/perip_spiflash.v`) use strict IEEE 1364-2001 (`default_nettype none`, single system `clk`, asynchronous active-high `rst`) with 1:1 structural correspondence to Sections 1–5:

| Design Artifact (Block / Register / State / Control Signal) | Verilog File | RTL Symbol | Line Range | Notes |
|---|---|---|---|---|
| **Top Wrapper (`perip_spiflash`)** | `rtl/perip_spiflash.v` | `perip_spiflash`, `u_spi_flash_ctrl`, `u_spi_master` | `L13–L103` | Maps SoC `cs` (`CSC`), `addr[15:0]`, `rd`, `wr`, `d_in`, `d_out` & SPI Mode 0 pins; passes timing parameters |
| **`CLK_DIV` (`8b` Counter)** | `rtl/spi_master.v` | `clk_div[7:0]`, `div_tc` | `L39–L52` | Reset `8'd0`; clears on `clr_div \| div_tc`; increments on `sclk_en` |
| **`SCLK_GEN` (`1b` Reg + Edges)** | `rtl/spi_master.v` | `sclk`, `sclk_rise`, `sclk_fall` | `L57–L68` | Reset `1'b0`; clears when `!sclk_en`; toggles on `div_tc` (never used as an internal clock, `RNF-03`) |
| **`TX_SR` (`32b`) & `MUX_MOSI`** | `rtl/spi_master.v` | `tx_sr[31:0]`, `mosi` | `L74–L86` | Reset `32'd0`; loads `tx_din` on `ld_tx`, shifts MSB-first on `sh_tx`; `mosi = mosi_en ? tx_sr[31] : 1'b0` (`RNF-12`) |
| **`RX_SR` (`32b` Shift Reg)** | `rtl/spi_master.v` | `rx_sr[31:0]`, `rx_dout[31:0]` | `L91–L103` | Reset `32'd0`; clears on `clr_rx`, shifts `{rx_sr[30:0], miso}` on `cap_rx` (`sclk_rise`) |
| **`RD_EDGE` & `WR_EDGE`** | `rtl/spi_flash_ctrl.v` | `rd_prev`, `wr_prev`, `rd_strobe`, `wr_strobe` | `L147–L163` | 1-`clk` rising-edge detectors isolating multi-cycle FemtoRV32 MMIO accesses (`RF-14`) |
| **`ADDR_DEC` (Trigger & Handshake)** | `rtl/spi_flash_ctrl.v` | `rd_data`, `rd_last`, `wr_tx_data`, `wr_write`, `wr_cmd`, `wr_er` | `L166–L172` | Decodes `0x0008`, `0x000C`, `0x0010`, `0x0020`, `0x002C`, `0x0034`, `0x003C`, `0x0040`, `0x0044` |
| **`CLK_DIV_CFG`, `START`, `END`** | `rtl/spi_flash_ctrl.v` | `clk_div_cfg[7:0]`, `end_addr[23:0]`, `start_addr[23:0]` | `L175–L194` | Offsets `0x0004`, `0x0014`, `0x0018`; reset `0`; write-protected when `busy == 1` (`RF-03`, `RF-04`) |
| **`CS_REG` (`1b` Reg)** | `rtl/spi_flash_ctrl.v` | `cs_n`, `fsm_cs_n` | `L212–L218` | Async `rst` forces `cs_n <= 1'b1` (`RNF-12`); registers Moore `fsm_cs_n` |
| **Mode, `VALID_B` & `ERR_REG`** | `rtl/spi_flash_ctrl.v` | `fast_mode`, `wr_mode`, `er_type[1:0]`, `valid_b[2:0]`, `err_reg` | `L199–L201`, `L221–L256` | Latches command variant, `word_cnt[5:3]` (`1..4` B), and sticky validation/timeout `ERR` |
| **`CMP_ADDR`, `LEN_CALC`, `CMP_VAL_SIZE`** | `rtl/spi_flash_ctrl.v` | `addr_ok`, `len_bits[27:0]`, `total_bits[27:0]`, `wr_valid`, `wr_total_bits[11:0]` | `L259–L275` | Range/single-page checks & exact bit-length computation (`READ`/`FAST_READ` `28b`, `WRITE` `8..2048b`) |
| **`CNT_TX`, `CNT_WORD`, `CNT_RX`, `CNT_TX_TOT`** | `rtl/spi_flash_ctrl.v` | `cnt_tx[5:0]`, `word_cnt[5:0]`, `cnt_rx[27:0]`, `tx_total_cnt[11:0]` | `L278–L319` | Header/dummy (`8`/`32`), word/byte (`8`/`31`/`32`), RX payload (`28b`), and TX payload (`12b`) counters |
| **`CNT_HOLD` (`3b` Counter)** | `rtl/spi_flash_ctrl.v` | `hold_cnt[2:0]`, `hold_tc` | `L322–L330`, `L390` | Enforces `CS# = 1` deselect hold `HOLD_CYC = 3'd3` (`>= 60 ns >= t_SHSL2 = 50 ns`, `RF-07`) |
| **`PRESC_CNT`, `TIMEOUT_CNT`, `CMP_TO`** | `rtl/spi_flash_ctrl.v` | `presc_cnt[15:0]`, `timeout_cnt[16:0]`, `timeout_lim[16:0]`, `timeout_hit` | `L333–L369` | `clk`-driven `1 ms` tick (`MS_DIV = 49999`) with saturating counter & parameterized PP/SE/BE/CE limits |
| **Comparator Flags & `WIP`** | `rtl/spi_flash_ctrl.v` | `tx8`, `tx32`, `er_tx_done`, `word_full`, `rx_done`, `word_tx_done`, `all_tx_done`, `byte_done`, `wip` | `L372–L390` | Named Datapath → Control status flags (`wip = rx_dout[0]`, `all_tx_done` priority on last TX bit) |
| **`MUX_TX_DIN` & `spi_master` Glue** | `rtl/spi_flash_ctrl.v` | `tx_din[31:0]`, `ld_tx`, `sh_tx`, `clr_div`, `cap_rx`, `clr_rx` | `L393–L414` | Selects `{0x03/0x0B, START}`, `{0x06, 0}`, `{er_op, START}`, `{0x02, START}`, `d_in`, or `{0x05, 0}` |
| **`MUX_DOUT` (`32b` Sync. Reg)** | `rtl/spi_flash_ctrl.v` | `d_out[31:0]` | `L417–L433` | 1-cycle synchronous `rd_strobe` read register (`0x001C`, `0x0020`, `0x0024`, `0x0028`, `0x002C`, `0x0030`, `0x0038`; `32'd0` otherwise / `!csc`, `RF-02`, `RNF-08`) |
| **Grouped Control Signals (Moore/Mealy)** | `rtl/spi_flash_ctrl.v` | `busy`, `word_rdy`, `last_rdy`, `data_req`, `init_rd`, `sh_tx_cmd`, `cap_rx_bit`, `next_word`, `ld_last`, `sh_data`, ... | `L89–L117`, `L449–L480` | Camargo grouped Control → Datapath interface; 100% defaulted at top of `always @(*)` |
| **Unified 25-State ASM/FSM (`state[4:0]`)** | `rtl/spi_flash_ctrl.v` | `S_IDLE` (`0`), `S_VALIDATE`..`S_LAST_RDY` (`1..8`), `S_WR_VAL` (`9`), `S_WREN_*` (`10..12`), `S_PP_*` (`13..17`), `S_ER_*` (`18..20`), `S_POLL_*`/`S_DONE_HOLD` (`21..24`) | `L53–L83`, `L436–L779` | Unifies `READ`, `FAST_READ`, `WRITE`, and `ERASE` while sharing `WREN (0x06)` and continuous `RDSR1 (0x05)` |

---

[← Previous: 02 — Architecture](02_architecture.md) · [↑ Project README](../README.md) · [Next: 04 — Verification →](04_verification.md)
