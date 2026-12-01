`timescale 1ns/1ps
`default_nettype none

// =============================================================================
// Module: w25q128jv_model
// Project: SPI-Flash Controller Peripheral (perip_spiflash) — Gate G5
// Standard: Strict IEEE 1364-2001 (Verilog-2001) Behavioral Model
// Description:
//   Behavioral Winbond W25Q128JV SPI Mode 0 (CPOL = 0, CPHA = 0, MSB-first)
//   NOR Flash slave model (128 KB array = two 64 KB blocks = 32 sectors =
//   512 pages) with built-in AC timing & protocol monitor.
//
//   Supported Opcodes (all 11 specification commands):
//     0x06 WREN          — Write Enable (sets WEL = 1)
//     0x04 WRDI          — Write Disable (clears WEL = 0)
//     0x05 RDSR1         — Read Status Register-1 ({sr1_bp, WEL, WIP}, cont.)
//     0x35 RDSR2         — Read Status Register-2 (sr2_reg, continuous)
//     0x01 WRSR          — Write Status Register (1 or 2 data bytes)
//     0x03 READ          — Standard Read Data (24b addr, continuous stream)
//     0x0B FAST_READ     — Fast Read Data (24b addr + 8 dummy clocks, MOSI=0)
//     0x02 PAGE_PROGRAM  — 256B page buffer, 0->1 bit-AND rule, intra-page wrap
//     0x20 SECTOR_ERASE  — 4 KB sector erase (0xFF)
//     0xD8 BLOCK_ERASE   — 64 KB block erase (0xFF)
//     0xC7 CHIP_ERASE    — Full backing-array erase (0xFF)
// =============================================================================

module w25q128jv_model (
    input  wire        cs_n,
    input  wire        sclk,
    input  wire        mosi,
    output wire        miso,
    input  wire [7:0]  cfg_busy_polls,
    input  wire        cfg_force_wip_stuck,
    output reg  [31:0] spi_err_count,
    output reg  [31:0] spi_frame_count,
    output reg         status_wel,
    output reg         status_wip,
    output reg  [7:0]  last_opcode,
    output reg  [23:0] last_addr,
    output reg         dummy_mosi_zero_ok
);

    localparam MEM_BYTES = 131072; // 128 KB (addr[16:0])

    // Backing NOR Flash array (erased state = 0xFF) and 256-byte page buffer
    reg [7:0]  mem      [0:MEM_BYTES-1];
    reg [7:0]  page_buf [0:255];

    // Non-volatile / status state
    reg [5:0]  sr1_bp;
    reg [7:0]  sr2_reg;
    reg [7:0]  busy_rem;

    // Active SPI frame state
    reg        frame_active;
    integer    bit_cnt;
    reg [7:0]  rx_shift;
    reg [7:0]  next_rx;
    reg [7:0]  opcode;
    reg [23:0] cmd_addr;
    reg [23:0] cur_addr;
    reg [7:0]  pp_col;
    reg        pp_has_data;
    reg [7:0]  wrsr_b0;
    reg [7:0]  wrsr_b1;

    // MISO output shift register (launched on SCLK falling edge)
    reg        miso_oe;
    reg        miso_bit;
    reg [7:0]  miso_shift;
    reg [7:0]  tx_byte_tmp;

    // Mode 0 AC timing monitor timestamps (ns)
    real       t_cs_fall;
    real       t_last_cs_rise;
    real       t_last_sclk_fall;
    reg        has_prev_frame;
    reg        seen_sclk_in_frame;
    reg        seen_fall_in_frame;

    integer    idx;
    reg [16:0] base_mask;

    // Idle high (1'b1) models PCB pull-up on Hi-Z MISO, preventing X/Z into gate-level LUTs
    assign miso = ((!cs_n) && miso_oe) ? miso_bit : 1'b1;

    // Power-on initialization
    initial begin
        for (idx = 0; idx < MEM_BYTES; idx = idx + 1) begin
            mem[idx] = 8'hFF;
        end
        for (idx = 0; idx < 256; idx = idx + 1) begin
            page_buf[idx] = 8'hFF;
        end
        sr1_bp             = 6'd0;
        sr2_reg            = 8'd0;
        busy_rem           = 8'd0;
        status_wel         = 1'b0;
        status_wip         = 1'b0;
        spi_err_count      = 32'd0;
        spi_frame_count    = 32'd0;
        last_opcode        = 8'h00;
        last_addr          = 24'h000000;
        dummy_mosi_zero_ok = 1'b1;

        frame_active       = 1'b0;
        bit_cnt            = 0;
        rx_shift           = 8'd0;
        next_rx            = 8'd0;
        opcode             = 8'd0;
        cmd_addr           = 24'd0;
        cur_addr           = 24'd0;
        pp_col             = 8'd0;
        pp_has_data        = 1'b0;
        wrsr_b0            = 8'd0;
        wrsr_b1            = 8'd0;
        miso_oe            = 1'b0;
        miso_bit           = 1'b0;
        miso_shift         = 8'd0;
        tx_byte_tmp        = 8'd0;

        t_cs_fall          = 0.0;
        t_last_cs_rise     = 0.0;
        t_last_sclk_fall   = 0.0;
        has_prev_frame     = 1'b0;
        seen_sclk_in_frame = 1'b0;
        seen_fall_in_frame = 1'b0;
        base_mask          = 17'd0;
    end

    // Release injected WIP fault cleanly when TB deasserts cfg_force_wip_stuck
    always @(negedge cfg_force_wip_stuck) begin
        status_wip = 1'b0;
        status_wel = 1'b0;
        busy_rem   = 8'd0;
    end

    // Helper task: arm internal WIP cycle on valid program / erase / wrsr
    task start_internal_wip;
        begin
            if (cfg_force_wip_stuck) begin
                status_wip = 1'b1;
                busy_rem   = cfg_busy_polls;
            end else if (cfg_busy_polls > 8'd0) begin
                status_wip = 1'b1;
                busy_rem   = cfg_busy_polls;
            end else begin
                status_wip = 1'b0;
                status_wel = 1'b0;
                busy_rem   = 8'd0;
            end
        end
    endtask

    // -------------------------------------------------------------------------
    // CS# Falling Edge: Frame Start & CPOL=0 / t_SHSL2 Protocol Checks
    // -------------------------------------------------------------------------
    always @(negedge cs_n) begin
        if ($realtime > 0.1) begin
            if (sclk !== 1'b0) begin
                spi_err_count = spi_err_count + 32'd1;
                $display("[SPI_MON][FAIL] t=%0t ns: SCLK (%b) != 0 on CS# falling edge (CPOL=0)",
                         $time, sclk);
            end
            if (has_prev_frame && (($realtime - t_last_cs_rise) < 49.9)) begin
                spi_err_count = spi_err_count + 32'd1;
                $display("[SPI_MON][FAIL] t=%0t ns: t_SHSL2 violation (%0.2f ns < 50 ns)",
                         $time, ($realtime - t_last_cs_rise));
            end

            t_cs_fall          = $realtime;
            frame_active       = 1'b1;
            seen_sclk_in_frame = 1'b0;
            seen_fall_in_frame = 1'b0;
            bit_cnt            = 0;
            rx_shift           = 8'd0;
            opcode             = 8'd0;
            pp_has_data        = 1'b0;
            miso_oe            <= 1'b0;
            miso_bit           <= 1'b0;
            spi_frame_count    = spi_frame_count + 32'd1;
        end
    end

    // -------------------------------------------------------------------------
    // SCLK Rising Edge: Mode 0 Master->Slave Sample & t_SLCH Check
    // -------------------------------------------------------------------------
    always @(posedge sclk) begin
        if ((cs_n === 1'b0) && frame_active) begin
            if (!seen_sclk_in_frame) begin
                seen_sclk_in_frame = 1'b1;
                if (($realtime - t_cs_fall) < 4.99) begin
                    spi_err_count = spi_err_count + 32'd1;
                    $display("[SPI_MON][FAIL] t=%0t ns: t_SLCH violation (%0.2f ns < 5 ns)",
                             $time, ($realtime - t_cs_fall));
                end
            end

            if ((mosi !== 1'b0) && (mosi !== 1'b1)) begin
                spi_err_count = spi_err_count + 32'd1;
                $display("[SPI_MON][FAIL] t=%0t ns: MOSI is X/Z (%b) on SCLK rising edge",
                         $time, mosi);
            end

            next_rx  = {rx_shift[6:0], (mosi === 1'b1) ? 1'b1 : 1'b0};
            rx_shift = next_rx;
            bit_cnt  = bit_cnt + 1;

            // Opcode latch (bit 8)
            if (bit_cnt == 8) begin
                opcode      = next_rx;
                last_opcode = next_rx;
            end

            // 24-bit Address / WRSR parameter latch
            if (bit_cnt == 16) begin
                if (opcode == 8'h01) begin
                    wrsr_b0 = next_rx;
                end else begin
                    cmd_addr[23:16] = next_rx;
                end
            end else if (bit_cnt == 24) begin
                if (opcode == 8'h01) begin
                    wrsr_b1 = next_rx;
                end else begin
                    cmd_addr[15:8] = next_rx;
                end
            end else if (bit_cnt == 32) begin
                cmd_addr[7:0] = next_rx;
                if ((opcode == 8'h03) || (opcode == 8'h0B) ||
                    (opcode == 8'h02) || (opcode == 8'h20) || (opcode == 8'hD8)) begin
                    last_addr = {cmd_addr[23:8], next_rx};
                end
                if ((opcode == 8'h03) || (opcode == 8'h0B)) begin
                    cur_addr = {cmd_addr[23:8], next_rx};
                    if (opcode == 8'h0B) begin
                        dummy_mosi_zero_ok = 1'b1;
                    end
                end else if (opcode == 8'h02) begin
                    base_mask = {cmd_addr[16:8], 8'h00};
                    for (idx = 0; idx < 256; idx = idx + 1) begin
                        page_buf[idx] = mem[{15'd0, base_mask} + idx];
                    end
                    pp_col      = next_rx;
                    pp_has_data = 1'b0;
                end
            end

            // Verify MOSI == 0 during 8 dummy clocks of FAST_READ (0x0B)
            if ((opcode == 8'h0B) && (bit_cnt > 32) && (bit_cnt <= 40)) begin
                if (mosi !== 1'b0) begin
                    dummy_mosi_zero_ok = 1'b0;
                    spi_err_count      = spi_err_count + 32'd1;
                    $display("[SPI_MON][FAIL] t=%0t ns: FAST_READ dummy bit %0d MOSI != 0 (%b)",
                             $time, bit_cnt - 32, mosi);
                end
            end

            // PAGE_PROGRAM (0x02) payload byte capture into 256-byte page buffer
            if ((opcode == 8'h02) && (bit_cnt >= 40) && ((bit_cnt % 8) == 0)) begin
                page_buf[pp_col] = page_buf[pp_col] & next_rx;
                pp_col           = pp_col + 8'd1;
                pp_has_data      = 1'b1;
            end
        end
    end

    // -------------------------------------------------------------------------
    // SCLK Falling Edge: Mode 0 Slave->Master Launch (MISO)
    // -------------------------------------------------------------------------
    always @(negedge sclk) begin
        if ((cs_n === 1'b0) && frame_active) begin
            t_last_sclk_fall   = $realtime;
            seen_fall_in_frame = 1'b1;

            // RDSR1 (0x05): continuous status register-1 stream after bit 8
            if ((opcode == 8'h05) && (bit_cnt >= 8)) begin
                if ((bit_cnt % 8) == 0) begin
                    if (cfg_force_wip_stuck) begin
                        status_wip  = 1'b1;
                        tx_byte_tmp = {sr1_bp, status_wel, 1'b1};
                    end else if (status_wip) begin
                        if (busy_rem > 8'd0) begin
                            busy_rem    = busy_rem - 8'd1;
                            tx_byte_tmp = {sr1_bp, status_wel, 1'b1};
                        end else begin
                            status_wip  = 1'b0;
                            status_wel  = 1'b0;
                            tx_byte_tmp = {sr1_bp, 1'b0, 1'b0};
                        end
                    end else begin
                        tx_byte_tmp = {sr1_bp, status_wel, 1'b0};
                    end
                    miso_oe    <= 1'b1;
                    miso_bit   <= tx_byte_tmp[7];
                    miso_shift <= {tx_byte_tmp[6:0], 1'b0};
                end else begin
                    miso_bit   <= miso_shift[7];
                    miso_shift <= {miso_shift[6:0], 1'b0};
                end
            end

            // RDSR2 (0x35): continuous status register-2 stream after bit 8
            else if ((opcode == 8'h35) && (bit_cnt >= 8)) begin
                if ((bit_cnt % 8) == 0) begin
                    miso_oe    <= 1'b1;
                    miso_bit   <= sr2_reg[7];
                    miso_shift <= {sr2_reg[6:0], 1'b0};
                end else begin
                    miso_bit   <= miso_shift[7];
                    miso_shift <= {miso_shift[6:0], 1'b0};
                end
            end

            // READ (0x03): continuous array read starting at bit 32
            else if ((opcode == 8'h03) && (!status_wip) && (bit_cnt >= 32)) begin
                if ((bit_cnt % 8) == 0) begin
                    tx_byte_tmp = mem[cur_addr[16:0]];
                    cur_addr    = cur_addr + 24'd1;
                    miso_oe    <= 1'b1;
                    miso_bit   <= tx_byte_tmp[7];
                    miso_shift <= {tx_byte_tmp[6:0], 1'b0};
                end else begin
                    miso_bit   <= miso_shift[7];
                    miso_shift <= {miso_shift[6:0], 1'b0};
                end
            end

            // FAST_READ (0x0B): continuous array read starting at bit 40
            else if ((opcode == 8'h0B) && (!status_wip) && (bit_cnt >= 40)) begin
                if ((bit_cnt % 8) == 0) begin
                    tx_byte_tmp = mem[cur_addr[16:0]];
                    cur_addr    = cur_addr + 24'd1;
                    miso_oe    <= 1'b1;
                    miso_bit   <= tx_byte_tmp[7];
                    miso_shift <= {tx_byte_tmp[6:0], 1'b0};
                end else begin
                    miso_bit   <= miso_shift[7];
                    miso_shift <= {miso_shift[6:0], 1'b0};
                end
            end
        end
    end

    // -------------------------------------------------------------------------
    // CS# Rising Edge: Frame Completion, Protocol Verification & NVM Commit
    // -------------------------------------------------------------------------
    always @(posedge cs_n) begin
        if (frame_active) begin
            frame_active   = 1'b0;
            miso_oe        <= 1'b0;
            miso_bit       <= 1'b0;
            t_last_cs_rise = $realtime;
            has_prev_frame = 1'b1;

            if (sclk !== 1'b0) begin
                spi_err_count = spi_err_count + 32'd1;
                $display("[SPI_MON][FAIL] t=%0t ns: SCLK (%b) != 0 on CS# rising edge (CPOL=0)",
                         $time, sclk);
            end
            if (seen_fall_in_frame && (($realtime - t_last_sclk_fall) < 4.99)) begin
                spi_err_count = spi_err_count + 32'd1;
                $display("[SPI_MON][FAIL] t=%0t ns: t_CLSH violation (%0.2f ns < 5 ns)",
                         $time, ($realtime - t_last_sclk_fall));
            end
            if ((bit_cnt == 0) || ((bit_cnt % 8) != 0)) begin
                spi_err_count = spi_err_count + 32'd1;
                $display("[SPI_MON][FAIL] t=%0t ns: Non-byte-aligned frame (opcode=0x%02x, bit_cnt=%0d)",
                         $time, opcode, bit_cnt);
            end

            // Execute command side effects on clean CS# rising edge
            case (opcode)
                8'h06: begin // WREN
                    if (bit_cnt != 8) begin
                        spi_err_count = spi_err_count + 32'd1;
                        $display("[SPI_MON][FAIL] t=%0t ns: WREN bit_cnt=%0d != 8", $time, bit_cnt);
                    end else if (!status_wip) begin
                        status_wel = 1'b1;
                    end
                end

                8'h04: begin // WRDI
                    if (bit_cnt != 8) begin
                        spi_err_count = spi_err_count + 32'd1;
                        $display("[SPI_MON][FAIL] t=%0t ns: WRDI bit_cnt=%0d != 8", $time, bit_cnt);
                    end else if (!status_wip) begin
                        status_wel = 1'b0;
                    end
                end

                8'h01: begin // WRSR
                    if ((bit_cnt != 16) && (bit_cnt != 24)) begin
                        spi_err_count = spi_err_count + 32'd1;
                        $display("[SPI_MON][FAIL] t=%0t ns: WRSR invalid bit_cnt=%0d", $time, bit_cnt);
                    end else if ((!status_wip) && status_wel) begin
                        sr1_bp = wrsr_b0[7:2];
                        if (bit_cnt == 24) begin
                            sr2_reg = wrsr_b1;
                        end
                        start_internal_wip;
                    end
                end

                8'h02: begin // PAGE_PROGRAM
                    if ((bit_cnt < 40) || ((bit_cnt % 8) != 0)) begin
                        spi_err_count = spi_err_count + 32'd1;
                        $display("[SPI_MON][FAIL] t=%0t ns: PAGE_PROGRAM invalid bit_cnt=%0d",
                                 $time, bit_cnt);
                    end else if ((!status_wip) && status_wel && pp_has_data) begin
                        base_mask = {cmd_addr[16:8], 8'h00};
                        for (idx = 0; idx < 256; idx = idx + 1) begin
                            mem[{15'd0, base_mask} + idx] = page_buf[idx];
                        end
                        start_internal_wip;
                    end
                end

                8'h20: begin // SECTOR_ERASE (4 KB)
                    if (bit_cnt != 32) begin
                        spi_err_count = spi_err_count + 32'd1;
                        $display("[SPI_MON][FAIL] t=%0t ns: SECTOR_ERASE bit_cnt=%0d != 32",
                                 $time, bit_cnt);
                    end else if ((!status_wip) && status_wel) begin
                        base_mask = {cmd_addr[16:12], 12'h000};
                        for (idx = 0; idx < 4096; idx = idx + 1) begin
                            mem[{15'd0, base_mask} + idx] = 8'hFF;
                        end
                        start_internal_wip;
                    end
                end

                8'hD8: begin // BLOCK_ERASE (64 KB)
                    if (bit_cnt != 32) begin
                        spi_err_count = spi_err_count + 32'd1;
                        $display("[SPI_MON][FAIL] t=%0t ns: BLOCK_ERASE bit_cnt=%0d != 32",
                                 $time, bit_cnt);
                    end else if ((!status_wip) && status_wel) begin
                        base_mask = {cmd_addr[16], 16'h0000};
                        for (idx = 0; idx < 65536; idx = idx + 1) begin
                            mem[{15'd0, base_mask} + idx] = 8'hFF;
                        end
                        start_internal_wip;
                    end
                end

                8'hC7: begin // CHIP_ERASE (Full 128 KB Array)
                    if (bit_cnt != 8) begin
                        spi_err_count = spi_err_count + 32'd1;
                        $display("[SPI_MON][FAIL] t=%0t ns: CHIP_ERASE bit_cnt=%0d != 8",
                                 $time, bit_cnt);
                    end else if ((!status_wip) && status_wel) begin
                        for (idx = 0; idx < MEM_BYTES; idx = idx + 1) begin
                            mem[idx] = 8'hFF;
                        end
                        start_internal_wip;
                    end
                end

                8'h05, 8'h35, 8'h03, 8'h0B: begin
                    // Read-only commands: no NVM mutation on CS# high
                end

                default: begin
                    spi_err_count = spi_err_count + 32'd1;
                    $display("[SPI_MON][FAIL] t=%0t ns: Unsupported SPI opcode 0x%02x",
                             $time, opcode);
                end
            endcase
        end
    end

endmodule

`default_nettype wire
