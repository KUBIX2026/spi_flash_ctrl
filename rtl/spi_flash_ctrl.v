`default_nettype none

// =============================================================================
// Module: spi_flash_ctrl
// Project: SPI-Flash Controller Peripheral (perip_spiflash) — FemtoRV32 SoC
// Standard: Synthesizable IEEE 1364-2001 (Verilog-2001)
// Description:
//   MMIO CSR interface (0x0004-0x0044, 4-byte aligned), command processing datapath, and
//   unified ASM/FSM Control Unit implementing READ (0x03), FAST_READ (0x0B),
//   WRITE / PAGE_PROGRAM (0x02), and ERASE (0x20 / 0xD8 / 0xC7) with automated
//   WREN (0x06) and continuous RDSR1 (0x05) WIP polling & timeout protection.
// =============================================================================

module spi_flash_ctrl #(
    parameter [2:0]  HOLD_CYC       = 3'd3,       // 60 ns >= t_SHSL2 (50 ns) at 50 MHz
    parameter [15:0] MS_DIV         = 16'd49999,  // 1 ms tick (50,000 clk at 50 MHz)
    parameter [16:0] TIMEOUT_LIM_PP = 17'd10,     // 10 ms Page Program timeout
    parameter [16:0] TIMEOUT_LIM_SE = 17'd500,    // 500 ms Sector Erase timeout
    parameter [16:0] TIMEOUT_LIM_BE = 17'd2500,   // 2500 ms Block Erase timeout
    parameter [16:0] TIMEOUT_LIM_CE = 17'd110000  // 110000 ms Chip Erase timeout
) (
    // Channel 1 — SoC MMIO Bus
    input  wire        clk,
    input  wire        rst,
    input  wire [31:0] d_in,
    input  wire        csc,
    input  wire [15:0] addr,
    input  wire        rd,
    input  wire        wr,
    output reg  [31:0] d_out,

    // Channel 2 — External SPI Chip Select (active-low)
    output reg         cs_n,

    // Control & Status Interface to/from spi_master
    output reg  [7:0]  clk_div_cfg,
    output reg         sclk_en,
    output reg         mosi_en,
    output wire        clr_div,
    output wire        ld_tx,
    output wire        sh_tx,
    output reg  [31:0] tx_din,
    output wire        cap_rx,
    output wire        clr_rx,
    input  wire        sclk_rise,
    input  wire        sclk_fall,
    input  wire [31:0] rx_dout
);

    // =========================================================================
    // Unified 5-bit ASM/FSM State Encodings (25 states; unused -> S_IDLE)
    // =========================================================================
    localparam [4:0] S_IDLE        = 5'd0,
                     // READ (0x03) & FAST_READ (0x0B)
                     S_VALIDATE    = 5'd1,
                     S_CS_ASSERT   = 5'd2,
                     S_TX_CMD_ADDR = 5'd3,
                     S_DUMMY       = 5'd4,
                     S_RX_STREAM   = 5'd5,
                     S_WORD_RDY    = 5'd6,
                     S_CS_DESELECT = 5'd7,
                     S_LAST_RDY    = 5'd8,
                     // WRITE (0x02) pre-WREN validation
                     S_WR_VAL      = 5'd9,
                     // Shared WREN (0x06) sequence (WRITE & ERASE)
                     S_WREN_CS     = 5'd10,
                     S_WREN_TX     = 5'd11,
                     S_WREN_HOLD   = 5'd12,
                     // WRITE / PAGE_PROGRAM (0x02) command & streaming payload
                     S_PP_CS       = 5'd13,
                     S_PP_CMD_TX   = 5'd14,
                     S_WR_REQ      = 5'd15,
                     S_WR_DATA_TX  = 5'd16,
                     S_PGM_HOLD    = 5'd17,
                     // ERASE (0x20 / 0xD8 / 0xC7) command frame
                     S_ER_CS       = 5'd18,
                     S_ER_TX       = 5'd19,
                     S_ER_HOLD     = 5'd20,
                     // Shared continuous RDSR1 (0x05) WIP polling & completion
                     S_POLL_CS     = 5'd21,
                     S_POLL_TX     = 5'd22,
                     S_POLL_RX     = 5'd23,
                     S_DONE_HOLD   = 5'd24;

    // =========================================================================
    // Internal Datapath <-> Control Wires (Strict Camargo Separation)
    // =========================================================================
    // Moore Control Outputs (Control -> Datapath)
    reg        busy;
    reg        word_rdy;
    reg        last_rdy;
    reg        data_req;
    reg        fsm_cs_n;
    reg        to_en;

    // Grouped Mealy Control Signals (Control -> Datapath)
    reg        ld_mode;
    reg        set_err;
    reg        init_rd;
    reg        sh_tx_cmd;
    reg        clr_tx;
    reg        cap_rx_bit;
    reg        next_word;
    reg        ld_last;
    reg        inc_hold;
    reg        clr_hold;
    reg        ld_er;
    reg        ld_er_cmd;
    reg        clr_to;
    reg        ld_rdsr;
    reg        wr_val_clr;
    reg        init_wren;
    reg        ld_pp_hdr;
    reg        clr_tx_tot;
    reg        ld_tx_word;
    reg        sh_data;
    reg        inc_tx_tot;

    // Status Flags (Datapath -> Control)
    wire       wr_cmd;
    wire       wr_write;
    wire       wr_er;
    wire       wr_tx_data;
    wire       rd_data;
    wire       rd_last;
    reg        fast_mode;
    reg        wr_mode;
    wire       addr_ok;
    wire       wr_valid;
    wire       tx8;
    wire       tx32;
    wire       tx_done;
    wire       dum_done;
    wire       er_tx_done;
    wire       word_full;
    wire       rx_done;
    wire       word_tx_done;
    wire       all_tx_done;
    wire       byte_done;
    wire       wip;
    wire       hold_tc;
    wire       timeout_hit;

    // =========================================================================
    // SECTION 1: CPU MMIO Interface Datapath (ADDR_DEC, EDGE, CFG, MUX_DOUT)
    // =========================================================================
    reg        rd_prev;
    reg        wr_prev;
    wire       rd_strobe;
    wire       wr_strobe;

    always @(posedge clk or posedge rst) begin
        if (rst) begin
            rd_prev <= 1'b0;
            wr_prev <= 1'b0;
        end else begin
            rd_prev <= csc & rd;
            wr_prev <= csc & wr;
        end
    end

    assign rd_strobe  = (csc & rd) & (~rd_prev);
    assign wr_strobe  = (csc & wr) & (~wr_prev);

    // MMIO read/write handshake & trigger strobes (ADDR_DEC, 4-byte aligned)
    assign rd_data    = rd_strobe & (addr == 16'h0020);
    assign rd_last    = rd_strobe & (addr == 16'h002C);
    assign wr_tx_data = wr_strobe & (addr == 16'h0034);

    assign wr_write   = wr_strobe & (addr == 16'h0008);
    assign wr_cmd     = wr_strobe & ((addr == 16'h000C) || (addr == 16'h0010));
    assign wr_er      = wr_strobe & ((addr == 16'h003C) || (addr == 16'h0040) || (addr == 16'h0044));

    // Configuration CSRs (protected while BUSY = 1)
    reg [23:0] start_addr;
    reg [23:0] end_addr;

    always @(posedge clk or posedge rst) begin
        if (rst) begin
            clk_div_cfg <= 8'd0;
            end_addr    <= 24'd0;
            start_addr  <= 24'd0;
        end else if (csc && wr && (!busy)) begin
            if (addr == 16'h0004) begin
                clk_div_cfg <= d_in[7:0];
            end
            if (addr == 16'h0014) begin
                end_addr <= d_in[23:0];
            end
            if (addr == 16'h0018) begin
                start_addr <= d_in[23:0];
            end
        end
    end

    // =========================================================================
    // SECTION 2: Command Processing Datapath (Regs, Comparators, Counters, Mux)
    // =========================================================================
    reg [1:0]  er_type;
    reg        err_reg;
    reg [2:0]  valid_b;
    reg [27:0] total_bits;
    reg [5:0]  cnt_tx;
    reg [5:0]  word_cnt;
    reg [27:0] cnt_rx;
    reg [11:0] tx_total_cnt;
    reg [2:0]  hold_cnt;
    reg [15:0] presc_cnt;
    reg [16:0] timeout_cnt;

    // Registered SPI CS# output (enforces CS# = 1 on async rst, RNF-12)
    always @(posedge clk or posedge rst) begin
        if (rst) begin
            cs_n <= 1'b1;
        end else begin
            cs_n <= fsm_cs_n;
        end
    end

    // Mode, Erase-Type, Valid-Bytes, and Sticky Error Registers
    wire [1:0] er_type_dec;
    assign er_type_dec = (addr == 16'h003C) ? 2'b00 :
                         (addr == 16'h0040) ? 2'b01 : 2'b10;

    always @(posedge clk or posedge rst) begin
        if (rst) begin
            fast_mode <= 1'b0;
            wr_mode   <= 1'b0;
            er_type   <= 2'd0;
            err_reg   <= 1'b0;
            valid_b   <= 3'd0;
        end else begin
            if (ld_mode) begin
                fast_mode <= (addr == 16'h000C);
                err_reg   <= 1'b0;
            end
            if (wr_val_clr) begin
                wr_mode <= 1'b1;
                err_reg <= 1'b0;
            end
            if (ld_er) begin
                wr_mode <= 1'b0;
                er_type <= er_type_dec;
                err_reg <= 1'b0;
            end
            if (init_rd) begin
                err_reg <= 1'b0;
            end
            if (set_err) begin
                err_reg <= 1'b1;
            end
            if (ld_last) begin
                valid_b <= word_cnt[5:3];
            end
        end
    end

    // CMP_ADDR, LEN_CALC (READ/FAST_READ) & CMP_VAL_SIZE (WRITE)
    wire [27:0] len_bits;
    wire [8:0]  wr_total_bytes;
    wire [11:0] wr_total_bits;

    assign addr_ok        = (end_addr >= start_addr);
    assign len_bits       = ({4'd0, end_addr} - {4'd0, start_addr} + 28'd1) << 3;
    assign wr_valid       = addr_ok && (start_addr[23:8] == end_addr[23:8]);
    assign wr_total_bytes = {1'b0, end_addr[7:0]} - {1'b0, start_addr[7:0]} + 9'd1;
    assign wr_total_bits  = {wr_total_bytes, 3'b000};

    always @(posedge clk or posedge rst) begin
        if (rst) begin
            total_bits <= 28'd0;
        end else if (init_rd) begin
            total_bits <= len_bits;
        end
    end

    // CNT_TX (6b): 8-bit / 32-bit command & dummy cycle counter
    always @(posedge clk or posedge rst) begin
        if (rst) begin
            cnt_tx <= 6'd0;
        end else if (init_rd || clr_tx || ld_er || ld_er_cmd || init_wren || ld_pp_hdr || ld_rdsr) begin
            cnt_tx <= 6'd0;
        end else if (sh_tx_cmd) begin
            cnt_tx <= cnt_tx + 6'd1;
        end
    end

    // CNT_WORD (6b): 32-bit RX/TX word bit counter & 8-bit RDSR1 byte counter
    always @(posedge clk or posedge rst) begin
        if (rst) begin
            word_cnt <= 6'd0;
        end else if (init_rd || next_word || clr_tx_tot || ld_tx_word || inc_tx_tot) begin
            word_cnt <= 6'd0;
        end else if (cap_rx_bit || sh_data) begin
            word_cnt <= word_cnt + 6'd1;
        end
    end

    // CNT_RX (28b): total received payload bit counter (READ / FAST_READ)
    always @(posedge clk or posedge rst) begin
        if (rst) begin
            cnt_rx <= 28'd0;
        end else if (init_rd) begin
            cnt_rx <= 28'd0;
        end else if (cap_rx_bit) begin
            cnt_rx <= cnt_rx + 28'd1;
        end
    end

    // CNT_TX_TOT (12b): total transmitted payload bit counter (WRITE, 8..2048b)
    always @(posedge clk or posedge rst) begin
        if (rst) begin
            tx_total_cnt <= 12'd0;
        end else if (clr_tx_tot) begin
            tx_total_cnt <= 12'd0;
        end else if (sh_data || inc_tx_tot) begin
            tx_total_cnt <= tx_total_cnt + 12'd1;
        end
    end

    // CNT_HOLD (3b): CS# high deselect hold timer (t_SHSL2 >= 50 ns)
    always @(posedge clk or posedge rst) begin
        if (rst) begin
            hold_cnt <= 3'd0;
        end else if (ld_last || clr_hold || clr_to || set_err) begin
            hold_cnt <= 3'd0;
        end else if (inc_hold) begin
            hold_cnt <= hold_cnt + 3'd1;
        end
    end

    // PRESC_CNT (16b), TIMEOUT_CNT (17b) & CMP_TO (system-clk WIP watchdog)
    wire        ms_tick;
    reg  [16:0] timeout_lim;

    always @(*) begin
        timeout_lim = TIMEOUT_LIM_PP;
        if (wr_mode) begin
            timeout_lim = TIMEOUT_LIM_PP;
        end else begin
            case (er_type)
                2'b00:   timeout_lim = TIMEOUT_LIM_SE;
                2'b01:   timeout_lim = TIMEOUT_LIM_BE;
                default: timeout_lim = TIMEOUT_LIM_CE;
            endcase
        end
    end

    assign ms_tick     = to_en && (presc_cnt == MS_DIV);
    assign timeout_hit = (timeout_cnt >= timeout_lim);

    always @(posedge clk or posedge rst) begin
        if (rst) begin
            presc_cnt   <= 16'd0;
            timeout_cnt <= 17'd0;
        end else if (clr_to) begin
            presc_cnt   <= 16'd0;
            timeout_cnt <= 17'd0;
        end else if (to_en) begin
            if (presc_cnt == MS_DIV) begin
                presc_cnt <= 16'd0;
            end else begin
                presc_cnt <= presc_cnt + 16'd1;
            end
            if (ms_tick && (!timeout_hit)) begin
                timeout_cnt <= timeout_cnt + 17'd1;
            end
        end
    end

    // Datapath Terminal-Count & Status Flags
    wire       chip_mode;
    wire [7:0] er_opcode;

    assign chip_mode    = (er_type == 2'b10);
    assign er_opcode    = (er_type == 2'b00) ? 8'h20 :
                          (er_type == 2'b01) ? 8'hD8 : 8'hC7;

    assign tx8          = (cnt_tx == 6'd7);
    assign tx32         = (cnt_tx == 6'd31);
    assign tx_done      = tx32;
    assign dum_done     = tx8;
    assign er_tx_done   = chip_mode ? tx8 : tx32;
    assign word_full    = (word_cnt == 6'd32);
    assign rx_done      = (cnt_rx == total_bits);
    assign word_tx_done = (word_cnt == 6'd31);
    assign all_tx_done  = ((tx_total_cnt + 12'd1) == wr_total_bits);
    assign byte_done    = (word_cnt == 6'd8);
    assign wip          = rx_dout[0];
    assign hold_tc      = (hold_cnt == HOLD_CYC);

    // MUX_TX_DIN & Grouped Strobe Routing to spi_master
    assign ld_tx   = init_rd | ld_er | init_wren | ld_er_cmd | ld_pp_hdr | ld_tx_word | ld_rdsr;
    assign sh_tx   = sh_tx_cmd | sh_data;
    assign clr_div = init_rd | next_word | ld_er | ld_er_cmd | init_wren | ld_pp_hdr | clr_tx_tot | ld_tx_word | ld_rdsr;
    assign cap_rx  = cap_rx_bit;
    assign clr_rx  = init_rd | next_word;

    always @(*) begin
        tx_din = 32'd0;
        if (init_rd) begin
            tx_din = {(fast_mode ? 8'h0B : 8'h03), start_addr};
        end else if (ld_er || init_wren) begin
            tx_din = {8'h06, 24'd0};
        end else if (ld_er_cmd) begin
            tx_din = {er_opcode, start_addr};
        end else if (ld_pp_hdr) begin
            tx_din = {8'h02, start_addr};
        end else if (ld_tx_word) begin
            tx_din = d_in;
        end else if (ld_rdsr) begin
            tx_din = {8'h05, 24'd0};
        end
    end

    // MUX_DOUT: Registered SoC MMIO Read Multiplexer (1-cycle synchronous read)
    always @(posedge clk or posedge rst) begin
        if (rst) begin
            d_out <= 32'd0;
        end else if (rd_strobe) begin
            case (addr)
                16'h001C: d_out <= {31'd0, (word_rdy | data_req)};
                16'h0020: d_out <= word_rdy ? rx_dout : 32'd0;
                16'h0024: d_out <= {31'd0, last_rdy};
                16'h0028: d_out <= last_rdy ? {29'd0, valid_b} : 32'd0;
                16'h002C: d_out <= last_rdy ? rx_dout : 32'd0;
                16'h0030: d_out <= {31'd0, busy};
                16'h0038: d_out <= {31'd0, err_reg};
                default:  d_out <= 32'd0;
            endcase
        end else if (!csc) begin
            d_out <= 32'd0;
        end
    end

    // =========================================================================
    // CONTROL UNIT: Unified ASM/FSM (State Register + Next-State / Output Logic)
    // =========================================================================
    reg [4:0] state;
    reg [4:0] next_state;

    always @(posedge clk or posedge rst) begin
        if (rst) begin
            state <= S_IDLE;
        end else begin
            state <= next_state;
        end
    end

    always @(*) begin
        // Safe latch-free defaults (unlisted Moore/Mealy outputs default to 0, CS_N=0 unless set)
        next_state = state;

        busy       = 1'b1;
        word_rdy   = 1'b0;
        last_rdy   = 1'b0;
        data_req   = 1'b0;
        fsm_cs_n   = 1'b0;
        sclk_en    = 1'b0;
        mosi_en    = 1'b0;
        to_en      = 1'b0;

        ld_mode    = 1'b0;
        set_err    = 1'b0;
        init_rd    = 1'b0;
        sh_tx_cmd  = 1'b0;
        clr_tx     = 1'b0;
        cap_rx_bit = 1'b0;
        next_word  = 1'b0;
        ld_last    = 1'b0;
        inc_hold   = 1'b0;
        clr_hold   = 1'b0;
        ld_er      = 1'b0;
        ld_er_cmd  = 1'b0;
        clr_to     = 1'b0;
        ld_rdsr    = 1'b0;
        wr_val_clr = 1'b0;
        init_wren  = 1'b0;
        ld_pp_hdr  = 1'b0;
        clr_tx_tot = 1'b0;
        ld_tx_word = 1'b0;
        sh_data    = 1'b0;
        inc_tx_tot = 1'b0;

        case (state)
            // -----------------------------------------------------------------
            // Idle State (CS# = 1, BUSY = 0)
            // -----------------------------------------------------------------
            S_IDLE: begin
                busy     = 1'b0;
                fsm_cs_n = 1'b1;
                if (wr_cmd) begin
                    ld_mode    = 1'b1;
                    next_state = S_VALIDATE;
                end else if (wr_write) begin
                    wr_val_clr = 1'b1;
                    next_state = S_WR_VAL;
                end else if (wr_er) begin
                    ld_er      = 1'b1;
                    next_state = S_WREN_CS;
                end
            end

            // -----------------------------------------------------------------
            // READ (0x03) & FAST_READ (0x0B) Flow
            // -----------------------------------------------------------------
            S_VALIDATE: begin
                fsm_cs_n = 1'b1;
                if (!addr_ok) begin
                    set_err    = 1'b1;
                    next_state = S_IDLE;
                end else begin
                    init_rd    = 1'b1;
                    next_state = S_CS_ASSERT;
                end
            end

            S_CS_ASSERT: begin
                mosi_en    = 1'b1;
                next_state = S_TX_CMD_ADDR;
            end

            S_TX_CMD_ADDR: begin
                sclk_en = 1'b1;
                mosi_en = 1'b1;
                if (sclk_fall) begin
                    if (!tx_done) begin
                        sh_tx_cmd  = 1'b1;
                    end else if (fast_mode) begin
                        clr_tx     = 1'b1;
                        next_state = S_DUMMY;
                    end else begin
                        next_word  = 1'b1;
                        next_state = S_RX_STREAM;
                    end
                end
            end

            S_DUMMY: begin
                sclk_en = 1'b1;
                if (sclk_fall) begin
                    if (!dum_done) begin
                        sh_tx_cmd  = 1'b1;
                    end else begin
                        next_word  = 1'b1;
                        next_state = S_RX_STREAM;
                    end
                end
            end

            S_RX_STREAM: begin
                sclk_en = 1'b1;
                if (sclk_rise) begin
                    cap_rx_bit = 1'b1;
                end else if (sclk_fall) begin
                    if (rx_done) begin
                        ld_last    = 1'b1;
                        next_state = S_CS_DESELECT;
                    end else if (word_full) begin
                        next_state = S_WORD_RDY;
                    end
                end
            end

            S_WORD_RDY: begin
                word_rdy = 1'b1;
                if (rd_data) begin
                    next_word  = 1'b1;
                    next_state = S_RX_STREAM;
                end
            end

            S_CS_DESELECT: begin
                fsm_cs_n = 1'b1;
                if (!hold_tc) begin
                    inc_hold = 1'b1;
                end else begin
                    next_state = S_LAST_RDY;
                end
            end

            S_LAST_RDY: begin
                last_rdy = 1'b1;
                fsm_cs_n = 1'b1;
                if (rd_last) begin
                    next_state = S_IDLE;
                end
            end

            // -----------------------------------------------------------------
            // WRITE (0x02) Range & Single-Page Validation
            // -----------------------------------------------------------------
            S_WR_VAL: begin
                fsm_cs_n = 1'b1;
                if (!wr_valid) begin
                    set_err    = 1'b1;
                    next_state = S_IDLE;
                end else begin
                    init_wren  = 1'b1;
                    next_state = S_WREN_CS;
                end
            end

            // -----------------------------------------------------------------
            // Shared WREN (0x06) Frame (WRITE & ERASE)
            // -----------------------------------------------------------------
            S_WREN_CS: begin
                mosi_en    = 1'b1;
                next_state = S_WREN_TX;
            end

            S_WREN_TX: begin
                sclk_en = 1'b1;
                mosi_en = 1'b1;
                if (sclk_fall) begin
                    if (!tx8) begin
                        sh_tx_cmd  = 1'b1;
                    end else begin
                        clr_hold   = 1'b1;
                        next_state = S_WREN_HOLD;
                    end
                end
            end

            S_WREN_HOLD: begin
                fsm_cs_n = 1'b1;
                if (!hold_tc) begin
                    inc_hold = 1'b1;
                end else if (wr_mode) begin
                    ld_pp_hdr  = 1'b1;
                    next_state = S_PP_CS;
                end else begin
                    ld_er_cmd  = 1'b1;
                    next_state = S_ER_CS;
                end
            end

            // -----------------------------------------------------------------
            // WRITE / PAGE_PROGRAM (0x02) Frame & Payload Handshake
            // -----------------------------------------------------------------
            S_PP_CS: begin
                mosi_en    = 1'b1;
                next_state = S_PP_CMD_TX;
            end

            S_PP_CMD_TX: begin
                sclk_en = 1'b1;
                mosi_en = 1'b1;
                if (sclk_fall) begin
                    if (!tx32) begin
                        sh_tx_cmd  = 1'b1;
                    end else begin
                        clr_tx_tot = 1'b1;
                        next_state = S_WR_REQ;
                    end
                end
            end

            S_WR_REQ: begin
                data_req = 1'b1;
                if (wr_tx_data) begin
                    ld_tx_word = 1'b1;
                    next_state = S_WR_DATA_TX;
                end
            end

            S_WR_DATA_TX: begin
                sclk_en = 1'b1;
                mosi_en = 1'b1;
                if (sclk_fall) begin
                    if (all_tx_done) begin
                        clr_to     = 1'b1;
                        next_state = S_PGM_HOLD;
                    end else if (word_tx_done) begin
                        inc_tx_tot = 1'b1;
                        next_state = S_WR_REQ;
                    end else begin
                        sh_data    = 1'b1;
                    end
                end
            end

            S_PGM_HOLD: begin
                fsm_cs_n = 1'b1;
                to_en    = 1'b1;
                if (!hold_tc) begin
                    inc_hold = 1'b1;
                end else begin
                    ld_rdsr    = 1'b1;
                    next_state = S_POLL_CS;
                end
            end

            // -----------------------------------------------------------------
            // ERASE (0x20 / 0xD8 / 0xC7) Command Frame
            // -----------------------------------------------------------------
            S_ER_CS: begin
                mosi_en    = 1'b1;
                next_state = S_ER_TX;
            end

            S_ER_TX: begin
                sclk_en = 1'b1;
                mosi_en = 1'b1;
                if (sclk_fall) begin
                    if (!er_tx_done) begin
                        sh_tx_cmd  = 1'b1;
                    end else begin
                        clr_to     = 1'b1;
                        next_state = S_ER_HOLD;
                    end
                end
            end

            S_ER_HOLD: begin
                fsm_cs_n = 1'b1;
                to_en    = 1'b1;
                if (!hold_tc) begin
                    inc_hold = 1'b1;
                end else begin
                    ld_rdsr    = 1'b1;
                    next_state = S_POLL_CS;
                end
            end

            // -----------------------------------------------------------------
            // Shared Continuous RDSR1 (0x05) Polling & Final Hold
            // -----------------------------------------------------------------
            S_POLL_CS: begin
                mosi_en    = 1'b1;
                to_en      = 1'b1;
                next_state = S_POLL_TX;
            end

            S_POLL_TX: begin
                sclk_en = 1'b1;
                mosi_en = 1'b1;
                to_en   = 1'b1;
                if (sclk_fall) begin
                    if (!tx8) begin
                        sh_tx_cmd  = 1'b1;
                    end else begin
                        next_word  = 1'b1;
                        next_state = S_POLL_RX;
                    end
                end
            end

            S_POLL_RX: begin
                sclk_en = 1'b1;
                to_en   = 1'b1;
                if (sclk_rise) begin
                    cap_rx_bit = 1'b1;
                end else if (sclk_fall && byte_done) begin
                    if (!wip) begin
                        clr_hold   = 1'b1;
                        next_state = S_DONE_HOLD;
                    end else if (timeout_hit) begin
                        set_err    = 1'b1;
                        next_state = S_DONE_HOLD;
                    end else begin
                        next_word  = 1'b1;
                    end
                end
            end

            S_DONE_HOLD: begin
                fsm_cs_n = 1'b1;
                if (!hold_tc) begin
                    inc_hold = 1'b1;
                end else begin
                    next_state = S_IDLE;
                end
            end

            default: begin
                busy       = 1'b0;
                fsm_cs_n   = 1'b1;
                next_state = S_IDLE;
            end
        endcase
    end

endmodule

`default_nettype wire
