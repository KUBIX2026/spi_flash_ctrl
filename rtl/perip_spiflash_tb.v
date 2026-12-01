`timescale 1ns/1ps
`default_nettype none

// =============================================================================
// Module: perip_spiflash_tb
// Project: SPI-Flash Controller Peripheral (perip_spiflash) — Gate G5
// Standard: Strict IEEE 1364-2001 (Verilog-2001) Self-Checking Testbench
// Clock: 50 MHz system clock (20 ns period)
// Description:
//   End-to-end requirement-driven verification suite exercising RF-01..RF-15
//   and RNF-01..RNF-12 across both behavioral RTL (`make sim_cli` / `make sim`)
//   and Yosys ECP5 gate-level netlist (`make sim_post_syn` with `-DPOS_SYNTH`).
// =============================================================================

module perip_spiflash_tb;

    // -------------------------------------------------------------------------
    // Frozen 4-Byte-Aligned CSR Address Map (docs/01_specification/csr_interface.md)
    // -------------------------------------------------------------------------
    localparam [15:0] REG_CLK_DIV_CFG      = 16'h0004;
    localparam [15:0] REG_WRITE_CMD        = 16'h0008;
    localparam [15:0] REG_FAST_READ_CMD    = 16'h000C;
    localparam [15:0] REG_READ_CMD         = 16'h0010;
    localparam [15:0] REG_END_ADDR         = 16'h0014;
    localparam [15:0] REG_START_ADDR       = 16'h0018;
    localparam [15:0] REG_STAT_RDY         = 16'h001C;
    localparam [15:0] REG_RX_DATA          = 16'h0020;
    localparam [15:0] REG_STAT_LAST        = 16'h0024;
    localparam [15:0] REG_VALID_BYTES      = 16'h0028;
    localparam [15:0] REG_RX_LAST          = 16'h002C;
    localparam [15:0] REG_STAT_BUSY        = 16'h0030;
    localparam [15:0] REG_TX_DATA          = 16'h0034;
    localparam [15:0] REG_STAT_ERR         = 16'h0038;
    localparam [15:0] REG_SECTOR_ERASE_CMD = 16'h003C;
    localparam [15:0] REG_BLOCK_ERASE_CMD  = 16'h0040;
    localparam [15:0] REG_CHIP_ERASE_CMD   = 16'h0044;

    // -------------------------------------------------------------------------
    // SoC MMIO & SPI Signals
    // -------------------------------------------------------------------------
    reg         clk;
    reg         rst;
    reg  [31:0] d_in;
    reg         cs;
    reg  [15:0] addr;
    reg         rd;
    reg         wr;
    wire [31:0] d_out;

    wire        dut_sclk;
    wire        dut_mosi;
    wire        dut_miso;
    wire        dut_cs_n;

    // Auxiliary raw-SPI mux for exercising slave-only opcodes (0x04/0x01/0x35) in TC-09
    reg         tb_raw_spi_en;
    reg         tb_cs_n;
    reg         tb_sclk;
    reg         tb_mosi;

    wire        flash_cs_n;
    wire        flash_sclk;
    wire        flash_mosi;
    wire        flash_miso;

    assign flash_cs_n = tb_raw_spi_en ? tb_cs_n : dut_cs_n;
    assign flash_sclk = tb_raw_spi_en ? tb_sclk : dut_sclk;
    assign flash_mosi = tb_raw_spi_en ? tb_mosi : dut_mosi;
    assign dut_miso   = flash_miso;

    // Flash model control & observability
    reg  [7:0]  cfg_busy_polls;
    reg         cfg_force_wip_stuck;
    wire [31:0] spi_err_count;
    wire [31:0] spi_frame_count;
    wire        status_wel;
    wire        status_wip;
    wire [7:0]  last_opcode;
    wire [23:0] last_addr;
    wire        dummy_mosi_zero_ok;

    // Test bookkeeping
    integer     pass_count;
    integer     fail_count;
    integer     tc_err_start;
    integer     i;
    integer     poll_guard;
    reg  [8:0]  p_idx;

    reg  [31:0] rd_val;
    reg  [31:0] rd_vbytes;
    reg  [31:0] rd_last_val;
    reg  [31:0] exp_word;
    reg  [31:0] rx_buf [0:63];
    reg  [31:0] frame_snap;
    reg  [7:0]  raw_rx_b;

    real        t_edge1;
    real        t_edge2;
    real        sclk_period_ns;

    // -------------------------------------------------------------------------
    // DUT Instantiation (Post-Synthesis Guarded Parameter Overrides)
    // -------------------------------------------------------------------------
`ifdef POS_SYNTH
    perip_spiflash u_dut (
        .clk   (clk),
        .rst   (rst),
        .d_in  (d_in),
        .cs    (cs),
        .addr  (addr),
        .rd    (rd),
        .wr    (wr),
        .d_out (d_out),
        .sclk  (dut_sclk),
        .mosi  (dut_mosi),
        .miso  (dut_miso),
        .cs_n  (dut_cs_n)
    );
`else
    perip_spiflash #(
        .MS_DIV         (16'd49),
        .TIMEOUT_LIM_PP (17'd4),
        .TIMEOUT_LIM_SE (17'd6),
        .TIMEOUT_LIM_BE (17'd8),
        .TIMEOUT_LIM_CE (17'd10)
    ) u_dut (
        .clk   (clk),
        .rst   (rst),
        .d_in  (d_in),
        .cs    (cs),
        .addr  (addr),
        .rd    (rd),
        .wr    (wr),
        .d_out (d_out),
        .sclk  (dut_sclk),
        .mosi  (dut_mosi),
        .miso  (dut_miso),
        .cs_n  (dut_cs_n)
    );
`endif

    // -------------------------------------------------------------------------
    // Behavioral Winbond W25Q128JV SPI Mode 0 Slave + Protocol Monitor
    // -------------------------------------------------------------------------
    w25q128jv_model u_flash (
        .cs_n                (flash_cs_n),
        .sclk                (flash_sclk),
        .mosi                (flash_mosi),
        .miso                (flash_miso),
        .cfg_busy_polls      (cfg_busy_polls),
        .cfg_force_wip_stuck (cfg_force_wip_stuck),
        .spi_err_count       (spi_err_count),
        .spi_frame_count     (spi_frame_count),
        .status_wel          (status_wel),
        .status_wip          (status_wip),
        .last_opcode         (last_opcode),
        .last_addr           (last_addr),
        .dummy_mosi_zero_ok  (dummy_mosi_zero_ok)
    );

    // -------------------------------------------------------------------------
    // 50 MHz System Clock Generator (20 ns Period)
    // -------------------------------------------------------------------------
    initial begin
        clk = 1'b0;
        forever #10 clk = ~clk;
    end

    // -------------------------------------------------------------------------
    // Global Simulation Watchdog Timer (Guards against FSM Hangs)
    // -------------------------------------------------------------------------
    initial begin
        #(6000000); // 6.0 ms simulated time (300,000 clk cycles)
        $display("[WATCHDOG][FAIL] Global simulation timeout expired at t=%0t ns!", $time);
        $display("OVERALL_RESULT: FAIL");
        $finish;
    end

    // =========================================================================
    // Assertion & Bus Helper Tasks (Strict Verilog-2001)
    // =========================================================================

    task check_eq32;
        input [31:0] actual;
        input [31:0] expected;
        input integer tc_id;
        input integer sub_id;
        begin
            if (actual !== expected) begin
                fail_count = fail_count + 1;
                $display("  [FAIL] TC-%02d.%02d at t=%0t ns: got 0x%08x, expected 0x%08x",
                         tc_id, sub_id, $time, actual, expected);
            end else begin
                pass_count = pass_count + 1;
            end
        end
    endtask

    task check_cond;
        input         cond;
        input integer tc_id;
        input integer sub_id;
        begin
            if (cond !== 1'b1) begin
                fail_count = fail_count + 1;
                $display("  [FAIL] TC-%02d.%02d condition failed at t=%0t ns",
                         tc_id, sub_id, $time);
            end else begin
                pass_count = pass_count + 1;
            end
        end
    endtask

    // MMIO Write Task (G4-F01/F02 compliant: clean wr_strobe re-arming)
    task mmio_write;
        input [15:0] w_addr;
        input [31:0] w_data;
        begin
            @(posedge clk);
            #1;
            cs   = 1'b1;
            wr   = 1'b1;
            rd   = 1'b0;
            addr = w_addr;
            d_in = w_data;
            @(posedge clk);
            #1;
            cs   = 1'b0;
            wr   = 1'b0;
            addr = 16'd0;
            d_in = 32'd0;
            @(posedge clk);
        end
    endtask

    // Multi-cycle FemtoRV32 MMIO Write (holds cs & wr for 3 clk cycles — RF-14)
    task mmio_write_multicycle;
        input [15:0] w_addr;
        input [31:0] w_data;
        begin
            @(posedge clk);
            #1;
            cs   = 1'b1;
            wr   = 1'b1;
            rd   = 1'b0;
            addr = w_addr;
            d_in = w_data;
            @(posedge clk);
            @(posedge clk);
            @(posedge clk);
            #1;
            cs   = 1'b0;
            wr   = 1'b0;
            addr = 16'd0;
            d_in = 32'd0;
            @(posedge clk);
        end
    endtask

    // MMIO Read Task (1-cycle synchronous registered d_out after rd_strobe)
    task mmio_read;
        input  [15:0] r_addr;
        output [31:0] r_data;
        begin
            @(posedge clk);
            #1;
            cs   = 1'b1;
            rd   = 1'b1;
            wr   = 1'b0;
            addr = r_addr;
            d_in = 32'd0;
            @(posedge clk);
            #1;
            r_data = d_out;
            cs   = 1'b0;
            rd   = 1'b0;
            addr = 16'd0;
            @(posedge clk);
        end
    endtask

    // Multi-cycle FemtoRV32 MMIO Read (holds cs & rd for 3 clk cycles — RF-14)
    task mmio_read_multicycle;
        input  [15:0] r_addr;
        output [31:0] r_data;
        begin
            @(posedge clk);
            #1;
            cs   = 1'b1;
            rd   = 1'b1;
            wr   = 1'b0;
            addr = r_addr;
            d_in = 32'd0;
            @(posedge clk);
            @(posedge clk);
            @(posedge clk);
            #1;
            r_data = d_out;
            cs   = 1'b0;
            rd   = 1'b0;
            addr = 16'd0;
            @(posedge clk);
        end
    endtask

    // Poll STAT_BUSY (0x0030) until 0 with cycle guard
    task wait_not_busy;
        input integer max_polls;
        reg [31:0] b_val;
        integer    p_cnt;
        begin
            p_cnt = 0;
            b_val = 32'd1;
            while ((b_val[0] === 1'b1) && (p_cnt < max_polls)) begin
                mmio_read(REG_STAT_BUSY, b_val);
                p_cnt = p_cnt + 1;
            end
            if (b_val[0] !== 1'b0) begin
                fail_count = fail_count + 1;
                $display("  [FAIL] wait_not_busy timed out after %0d polls at t=%0t ns",
                         max_polls, $time);
            end
        end
    endtask

    // Drain a 1..4 byte single-word READ/FAST_READ and return RX_LAST + VALID_BYTES
    task finish_short_read;
        output [31:0] out_last;
        output [31:0] out_vbytes;
        reg    [31:0] st_last;
        integer       iter;
        begin
            st_last = 32'd0;
            iter    = 0;
            while ((st_last[0] !== 1'b1) && (iter < 4000)) begin
                mmio_read(REG_STAT_LAST, st_last);
                iter = iter + 1;
            end
            if (st_last[0] !== 1'b1) begin
                fail_count = fail_count + 1;
                $display("  [FAIL] finish_short_read timed out after %0d polls at t=%0t ns",
                         iter, $time);
            end
            mmio_read(REG_VALID_BYTES, out_vbytes);
            mmio_read(REG_RX_LAST, out_last);
        end
    endtask

    // Convenience helper: 4-byte FAST_READ at aligned/arbitrary 24-bit address
    task fast_read_u32;
        input  [23:0] r_start;
        output [31:0] r_word;
        reg    [31:0] vb_tmp;
        begin
            mmio_write(REG_START_ADDR, {8'h00, r_start});
            mmio_write(REG_END_ADDR,   {8'h00, r_start + 24'd3});
            mmio_write(REG_FAST_READ_CMD, 32'd1);
            finish_short_read(r_word, vb_tmp);
        end
    endtask

    // Convenience helper: 4-byte WRITE (PAGE_PROGRAM) at 24-bit address
    task write_u32;
        input [23:0] w_start;
        input [31:0] w_word;
        reg   [31:0] req_st;
        integer      iter;
        begin
            mmio_write(REG_START_ADDR, {8'h00, w_start});
            mmio_write(REG_END_ADDR,   {8'h00, w_start + 24'd3});
            mmio_write(REG_WRITE_CMD,  32'd1);
            req_st = 32'd0;
            iter   = 0;
            while ((req_st[0] !== 1'b1) && (iter < 1000)) begin
                mmio_read(REG_STAT_RDY, req_st);
                iter = iter + 1;
            end
            if (req_st[0] !== 1'b1) begin
                fail_count = fail_count + 1;
                $display("  [FAIL] write_u32 DATA_REQ timed out after %0d polls at t=%0t ns",
                         iter, $time);
            end
            mmio_write(REG_TX_DATA, w_word);
            wait_not_busy(2000);
        end
    endtask

    // Raw Mode 0 byte shift helper for TC-09 slave-only opcodes (0x04, 0x01, 0x35)
    task raw_spi_shift_byte;
        input  [7:0] tx_b;
        output [7:0] rx_b;
        integer      b_idx;
        begin
            rx_b = 8'd0;
            for (b_idx = 7; b_idx >= 0; b_idx = b_idx - 1) begin
                tb_mosi = tx_b[b_idx];
                #20;
                tb_sclk = 1'b1;
                rx_b[b_idx] = flash_miso;
                #20;
                tb_sclk = 1'b0;
            end
            tb_mosi = 1'b0;
        end
    endtask

    // =========================================================================
    // Main Self-Checking Test Sequence (TC-01 .. TC-09)
    // =========================================================================
    initial begin
        $dumpfile("perip_spiflash_tb.vcd");
        $dumpvars(0, perip_spiflash_tb);

        pass_count          = 0;
        fail_count          = 0;
        rst                 = 1'b1;
        cs                  = 1'b0;
        rd                  = 1'b0;
        wr                  = 1'b0;
        addr                = 16'd0;
        d_in                = 32'd0;
        tb_raw_spi_en       = 1'b0;
        tb_cs_n             = 1'b1;
        tb_sclk             = 1'b0;
        tb_mosi             = 1'b0;
        cfg_busy_polls      = 8'd2;
        cfg_force_wip_stuck = 1'b0;

        $display("========================================================================");
        $display(" Gate G5 Self-Checking Verification Suite — perip_spiflash");
        $display("========================================================================");

        // =====================================================================
        // TC-01: Async Reset Safe Levels & cs=0 SoC Bus Isolation
        // =====================================================================
        tc_err_start = fail_count;
        #37; // Verify async reset state at non-clock-aligned timestamp
        check_cond(dut_cs_n === 1'b1, 1, 1);
        check_cond(dut_sclk === 1'b0, 1, 2);
        check_cond(dut_mosi === 1'b0, 1, 3);
        check_eq32(d_out, 32'd0, 1, 4);

        // Preload deterministic read patterns at 0x000000..0x00003F after t=0
        // (avoids time-0 race against u_flash's initial 0xFF array fill)
        for (p_idx = 9'd0; p_idx < 9'd64; p_idx = p_idx + 9'd1) begin
            u_flash.mem[p_idx] = 8'hA0 + p_idx[7:0];
        end

        @(posedge clk);
        #3;
        rst = 1'b0;
        @(posedge clk);

        // Post-reset CSR status checks
        mmio_read(REG_STAT_BUSY,   rd_val); check_eq32(rd_val, 32'd0, 1, 5);
        mmio_read(REG_STAT_ERR,    rd_val); check_eq32(rd_val, 32'd0, 1, 6);
        mmio_read(REG_STAT_RDY,    rd_val); check_eq32(rd_val, 32'd0, 1, 7);
        mmio_read(REG_STAT_LAST,   rd_val); check_eq32(rd_val, 32'd0, 1, 8);
        mmio_read(REG_VALID_BYTES, rd_val); check_eq32(rd_val, 32'd0, 1, 9);
        mmio_read(16'h00FF,        rd_val); check_eq32(rd_val, 32'd0, 1, 10);

        // cs=0 write isolation: attempts to write CLK_DIV_CFG and READ_CMD with cs=0
        frame_snap = spi_frame_count;
        @(posedge clk); #1;
        cs = 1'b0; wr = 1'b1; rd = 1'b0; addr = REG_CLK_DIV_CFG; d_in = 32'h00000077;
        @(posedge clk); #1;
        cs = 1'b0; wr = 1'b1; rd = 1'b0; addr = REG_READ_CMD;    d_in = 32'd1;
        @(posedge clk); #1;
        wr = 1'b0; addr = 16'd0; d_in = 32'd0;
        @(posedge clk);

        mmio_read(REG_STAT_BUSY, rd_val);
        check_eq32(rd_val, 32'd0, 1, 11);
        check_eq32(spi_frame_count, frame_snap, 1, 12);

        // cs=0 / rd=0 read isolation
        @(posedge clk); #1;
        cs = 1'b0; rd = 1'b1; addr = REG_STAT_BUSY;
        @(posedge clk); #1;
        check_eq32(d_out, 32'd0, 1, 13);
        cs = 1'b1; rd = 1'b0; addr = REG_STAT_BUSY;
        @(posedge clk); #1;
        check_eq32(d_out, 32'd0, 1, 14);
        cs = 1'b0; rd = 1'b0; addr = 16'd0;
        @(posedge clk);

        if (fail_count == tc_err_start)
            $display("[PASS] TC-01: Async reset safe idle levels & cs=0 MMIO isolation");
        else
            $display("[FAIL] TC-01: Async reset safe idle levels & cs=0 MMIO isolation");

        // =====================================================================
        // TC-02: CLK_DIV_CFG (0x0004) Divider Sweep & BUSY Write-Ignore Guard
        // =====================================================================
        tc_err_start = fail_count;

        // 2a: Hardware reset default CLK_DIV = 0 -> f_SCLK = 25 MHz (T_sclk = 40 ns)
        //     (Measured BEFORE any write to REG_CLK_DIV_CFG, proving both reset=8'd0
        //      and that TC-01's cs=0 write of 0x77 to REG_CLK_DIV_CFG was ignored!)
        mmio_write(REG_START_ADDR,  32'h00000000);
        mmio_write(REG_END_ADDR,    32'h00000003);

        fork
            begin
                mmio_write(REG_READ_CMD, 32'd1);
            end
            begin
                @(posedge dut_sclk);
                t_edge1 = $realtime;
                @(posedge dut_sclk);
                t_edge2 = $realtime;
            end
        join
        sclk_period_ns = t_edge2 - t_edge1;
        check_cond((sclk_period_ns > 39.5) && (sclk_period_ns < 40.5), 2, 1);

        // Wait until LAST_RDY (BUSY is still 1!), attempt forbidden config writes
        poll_guard = 0;
        rd_val = 32'd0;
        while ((rd_val[0] !== 1'b1) && (poll_guard < 1000)) begin
            mmio_read(REG_STAT_LAST, rd_val);
            poll_guard = poll_guard + 1;
        end
        mmio_read(REG_STAT_BUSY, rd_val);
        check_eq32(rd_val, 32'd1, 2, 2);

        // Attempt to overwrite CLK_DIV_CFG, START_ADDR, END_ADDR while BUSY == 1
        mmio_write(REG_CLK_DIV_CFG, 32'h00000005);
        mmio_write(REG_START_ADDR,  32'h00000010);
        mmio_write(REG_END_ADDR,    32'h00000013);

        // Complete pending read
        mmio_read(REG_RX_LAST, rd_last_val);
        check_eq32(rd_last_val, 32'hA0A1A2A3, 2, 3);
        mmio_read(REG_STAT_BUSY, rd_val);
        check_eq32(rd_val, 32'd0, 2, 4);

        // Re-trigger READ without rewriting config -> proves BUSY=1 writes were ignored!
        fork
            begin
                mmio_write(REG_READ_CMD, 32'd1);
            end
            begin
                @(posedge dut_sclk);
                t_edge1 = $realtime;
                @(posedge dut_sclk);
                t_edge2 = $realtime;
            end
        join
        sclk_period_ns = t_edge2 - t_edge1;
        check_cond((sclk_period_ns > 39.5) && (sclk_period_ns < 40.5), 2, 5);
        finish_short_read(rd_last_val, rd_vbytes);
        check_eq32( {8'h00, last_addr}, 32'h00000000, 2, 6);
        check_eq32(rd_last_val, 32'hA0A1A2A3, 2, 7);

        // 2b: CLK_DIV = 2 -> f_SCLK = 8.333 MHz (T_sclk = 120 ns)
        mmio_write(REG_CLK_DIV_CFG, 32'h00000002);
        fork
            begin
                mmio_write(REG_READ_CMD, 32'd1);
            end
            begin
                @(posedge dut_sclk);
                t_edge1 = $realtime;
                @(posedge dut_sclk);
                t_edge2 = $realtime;
            end
        join
        sclk_period_ns = t_edge2 - t_edge1;
        check_cond((sclk_period_ns > 119.5) && (sclk_period_ns < 120.5), 2, 8);
        finish_short_read(rd_last_val, rd_vbytes);
        check_eq32(rd_last_val, 32'hA0A1A2A3, 2, 9);

        // 2c: CLK_DIV = 255 (max 8-bit divider -> T_sclk = 10240 ns) on 1-byte READ
        mmio_write(REG_CLK_DIV_CFG, 32'h000000FF);
        mmio_write(REG_START_ADDR,  32'h00000000);
        mmio_write(REG_END_ADDR,    32'h00000000);
        fork
            begin
                mmio_write(REG_READ_CMD, 32'd1);
            end
            begin
                @(posedge dut_sclk);
                t_edge1 = $realtime;
                @(posedge dut_sclk);
                t_edge2 = $realtime;
            end
        join
        sclk_period_ns = t_edge2 - t_edge1;
        check_cond((sclk_period_ns > 10239.0) && (sclk_period_ns < 10241.0), 2, 10);
        poll_guard = 0;
        rd_val = 32'd0;
        while ((rd_val[0] !== 1'b1) && (poll_guard < 15000)) begin
            mmio_read(REG_STAT_LAST, rd_val);
            poll_guard = poll_guard + 1;
        end
        mmio_read(REG_RX_LAST, rd_last_val);
        check_eq32(rd_last_val, 32'h000000A0, 2, 11);

        // Restore CLK_DIV = 0 (25 MHz)
        mmio_write(REG_CLK_DIV_CFG, 32'h00000000);

        if (fail_count == tc_err_start)
            $display("[PASS] TC-02: CLK_DIV_CFG (0, 2, 255) SCLK timing & BUSY write protection");
        else
            $display("[FAIL] TC-02: CLK_DIV_CFG (0, 2, 255) SCLK timing & BUSY write protection");

        // =====================================================================
        // TC-03: READ (0x03) — 1B, 2B, 3B, 4B RX_LAST & 13B Multi-Word Stream
        // =====================================================================
        tc_err_start = fail_count;

        // 1B READ at 0x000020 (with upper bits [31:24] non-zero to verify RF-04 masking)
        mmio_write(REG_START_ADDR, 32'hAB000020);
        mmio_write(REG_END_ADDR,   32'hCD000020);
        mmio_write(REG_READ_CMD,   32'd1);
        finish_short_read(rd_last_val, rd_vbytes);
        check_eq32({24'd0, last_opcode}, 32'h00000003, 3, 1);
        check_eq32({8'd0,  last_addr},   32'h00000020, 3, 2);
        check_eq32(rd_vbytes,   32'd1,        3, 3);
        check_eq32(rd_last_val, 32'h000000C0, 3, 4);

        // 2B READ at 0x000020..0x000021
        mmio_write(REG_START_ADDR, 32'h00000020);
        mmio_write(REG_END_ADDR,   32'h00000021);
        mmio_write(REG_READ_CMD,   32'd1);
        finish_short_read(rd_last_val, rd_vbytes);
        check_eq32(rd_vbytes,   32'd2,        3, 5);
        check_eq32(rd_last_val, 32'h0000C0C1, 3, 6);

        // 3B READ at 0x000020..0x000022
        mmio_write(REG_START_ADDR, 32'h00000020);
        mmio_write(REG_END_ADDR,   32'h00000022);
        mmio_write(REG_READ_CMD,   32'd1);
        finish_short_read(rd_last_val, rd_vbytes);
        check_eq32(rd_vbytes,   32'd3,        3, 7);
        check_eq32(rd_last_val, 32'h00C0C1C2, 3, 8);

        // 4B READ at 0x000020..0x000023
        mmio_write(REG_START_ADDR, 32'h00000020);
        mmio_write(REG_END_ADDR,   32'h00000023);
        mmio_write(REG_READ_CMD,   32'd1);
        finish_short_read(rd_last_val, rd_vbytes);
        check_eq32(rd_vbytes,   32'd4,        3, 9);
        check_eq32(rd_last_val, 32'hC0C1C2C3, 3, 10);

        // 13B Multi-word streaming READ at 0x000020..0x00002C (3 full words + 1B last)
        mmio_write(REG_START_ADDR, 32'h00000020);
        mmio_write(REG_END_ADDR,   32'h0000002C);
        mmio_write(REG_READ_CMD,   32'd1);

        for (i = 0; i < 3; i = i + 1) begin
            poll_guard = 0;
            rd_val = 32'd0;
            while ((rd_val[0] !== 1'b1) && (poll_guard < 1000)) begin
                mmio_read(REG_STAT_RDY, rd_val);
                poll_guard = poll_guard + 1;
            end
            // On Word 0, hold CPU idle for 8 clk cycles & verify SCLK=0, CS#=0 pause
            if (i == 0) begin
                repeat (8) begin
                    @(posedge clk);
                    check_cond((dut_sclk === 1'b0) && (dut_cs_n === 1'b0), 3, 11);
                end
                mmio_read(REG_RX_DATA, rx_buf[i]);
            end else if (i == 1) begin
                // On Word 1, use 3-cycle held MMIO read to verify RD_EDGE (RF-14)
                mmio_read_multicycle(REG_RX_DATA, rx_buf[i]);
            end else begin
                mmio_read(REG_RX_DATA, rx_buf[i]);
            end
        end

        finish_short_read(rd_last_val, rd_vbytes);
        check_eq32(rx_buf[0],   32'hC0C1C2C3, 3, 12);
        check_eq32(rx_buf[1],   32'hC4C5C6C7, 3, 13);
        check_eq32(rx_buf[2],   32'hC8C9CACB, 3, 14);
        check_eq32(rd_vbytes,   32'd1,        3, 15);
        check_eq32(rd_last_val, 32'h000000CC, 3, 16);
        mmio_read(REG_STAT_BUSY, rd_val);
        check_eq32(rd_val, 32'd0, 3, 17);

        if (fail_count == tc_err_start)
            $display("[PASS] TC-03: READ (0x03) 1B..4B alignment, 13B stream & SCLK=0 pause");
        else
            $display("[FAIL] TC-03: READ (0x03) 1B..4B alignment, 13B stream & SCLK=0 pause");

        // =====================================================================
        // TC-04: FAST_READ (0x0B) — 1B, 4B, 9B & 8 Dummy Clocks (MOSI=0)
        // =====================================================================
        tc_err_start = fail_count;

        // 1B FAST_READ at 0x000010
        mmio_write(REG_START_ADDR,    32'h00000010);
        mmio_write(REG_END_ADDR,      32'h00000010);
        mmio_write(REG_FAST_READ_CMD, 32'd1);
        finish_short_read(rd_last_val, rd_vbytes);
        check_eq32({24'd0, last_opcode}, 32'h0000000B, 4, 1);
        check_cond(dummy_mosi_zero_ok === 1'b1, 4, 2);
        check_eq32(rd_vbytes,   32'd1,        4, 3);
        check_eq32(rd_last_val, 32'h000000B0, 4, 4);

        // 4B FAST_READ at 0x000010..0x000013
        mmio_write(REG_START_ADDR,    32'h00000010);
        mmio_write(REG_END_ADDR,      32'h00000013);
        mmio_write(REG_FAST_READ_CMD, 32'd1);
        finish_short_read(rd_last_val, rd_vbytes);
        check_cond(dummy_mosi_zero_ok === 1'b1, 4, 5);
        check_eq32(rd_vbytes,   32'd4,        4, 6);
        check_eq32(rd_last_val, 32'hB0B1B2B3, 4, 7);

        // 9B FAST_READ at 0x000010..0x000018 (2 full words + 1B last)
        mmio_write(REG_START_ADDR,    32'h00000010);
        mmio_write(REG_END_ADDR,      32'h00000018);
        mmio_write(REG_FAST_READ_CMD, 32'd1);
        for (i = 0; i < 2; i = i + 1) begin
            poll_guard = 0;
            rd_val = 32'd0;
            while ((rd_val[0] !== 1'b1) && (poll_guard < 1000)) begin
                mmio_read(REG_STAT_RDY, rd_val);
                poll_guard = poll_guard + 1;
            end
            mmio_read(REG_RX_DATA, rx_buf[i]);
        end
        finish_short_read(rd_last_val, rd_vbytes);
        check_cond(dummy_mosi_zero_ok === 1'b1, 4, 8);
        check_eq32(rx_buf[0],   32'hB0B1B2B3, 4, 9);
        check_eq32(rx_buf[1],   32'hB4B5B6B7, 4, 10);
        check_eq32(rd_vbytes,   32'd1,        4, 11);
        check_eq32(rd_last_val, 32'h000000B8, 4, 12);

        if (fail_count == tc_err_start)
            $display("[PASS] TC-04: FAST_READ (0x0B) 1B, 4B, 9B & 8-clock dummy MOSI=0");
        else
            $display("[FAIL] TC-04: FAST_READ (0x0B) 1B, 4B, 9B & 8-clock dummy MOSI=0");

        // =====================================================================
        // TC-05: WRITE / PAGE_PROGRAM (0x02) — 1B, 3B, 8B & Full 256B Page
        // =====================================================================
        tc_err_start   = fail_count;
        cfg_busy_polls = 8'd2;

        // 5a: 1B WRITE at 0x000200..0x000200 (verify trailing 24 bits not shifted)
        mmio_write(REG_START_ADDR, 32'h00000200);
        mmio_write(REG_END_ADDR,   32'h00000200);
        mmio_write(REG_WRITE_CMD,  32'd1);
        poll_guard = 0; rd_val = 32'd0;
        while ((rd_val[0] !== 1'b1) && (poll_guard < 1000)) begin
            mmio_read(REG_STAT_RDY, rd_val);
            poll_guard = poll_guard + 1;
        end
        mmio_write(REG_TX_DATA, 32'h5A00AA11);
        wait_not_busy(2000);
        mmio_read(REG_STAT_ERR, rd_val);
        check_eq32(rd_val, 32'd0, 5, 1);
        fast_read_u32(24'h000200, rd_val);
        check_eq32(rd_val, 32'h5AFFFFFF, 5, 2);

        // 5b: 3B partial-word WRITE at 0x000204..0x000206
        mmio_write(REG_START_ADDR, 32'h00000204);
        mmio_write(REG_END_ADDR,   32'h00000206);
        mmio_write(REG_WRITE_CMD,  32'd1);
        poll_guard = 0; rd_val = 32'd0;
        while ((rd_val[0] !== 1'b1) && (poll_guard < 1000)) begin
            mmio_read(REG_STAT_RDY, rd_val);
            poll_guard = poll_guard + 1;
        end
        mmio_write(REG_TX_DATA, 32'h12345600);
        wait_not_busy(2000);
        fast_read_u32(24'h000204, rd_val);
        check_eq32(rd_val, 32'h123456FF, 5, 3);

        // 5c: 8B two-word streaming WRITE at 0x000210..0x000217 (+ WR_EDGE & SCLK=0 pause)
        mmio_write(REG_START_ADDR, 32'h00000210);
        mmio_write(REG_END_ADDR,   32'h00000217);
        mmio_write(REG_WRITE_CMD,  32'd1);

        // Word 0: verify SCLK=0 & CS#=0 while DATA_REQ=1, then 3-cycle held write
        poll_guard = 0; rd_val = 32'd0;
        while ((rd_val[0] !== 1'b1) && (poll_guard < 1000)) begin
            mmio_read(REG_STAT_RDY, rd_val);
            poll_guard = poll_guard + 1;
        end
        repeat (6) begin
            @(posedge clk);
            check_cond((dut_sclk === 1'b0) && (dut_cs_n === 1'b0), 5, 4);
        end
        mmio_write_multicycle(REG_TX_DATA, 32'hCAFEBABE);

        // Word 1
        poll_guard = 0; rd_val = 32'd0;
        while ((rd_val[0] !== 1'b1) && (poll_guard < 1000)) begin
            mmio_read(REG_STAT_RDY, rd_val);
            poll_guard = poll_guard + 1;
        end
        mmio_write(REG_TX_DATA, 32'hDEADBEEF);
        wait_not_busy(2000);

        fast_read_u32(24'h000210, rd_val); check_eq32(rd_val, 32'hCAFEBABE, 5, 5);
        fast_read_u32(24'h000214, rd_val); check_eq32(rd_val, 32'hDEADBEEF, 5, 6);

        // 5d: Full 256-byte page WRITE at 0x000100..0x0001FF (64 words = 2048 bits)
        mmio_write(REG_START_ADDR, 32'h00000100);
        mmio_write(REG_END_ADDR,   32'h000001FF);
        mmio_write(REG_WRITE_CMD,  32'd1);
        for (p_idx = 9'd0; p_idx < 9'd64; p_idx = p_idx + 9'd1) begin
            poll_guard = 0; rd_val = 32'd0;
            while ((rd_val[0] !== 1'b1) && (poll_guard < 1000)) begin
                mmio_read(REG_STAT_RDY, rd_val);
                poll_guard = poll_guard + 1;
            end
            exp_word = { (8'h10 + p_idx[7:0]), (8'h50 ^ p_idx[7:0]),
                         (8'h90 + p_idx[7:0]), (8'hFF - p_idx[7:0]) };
            mmio_write(REG_TX_DATA, exp_word);
        end
        wait_not_busy(3000);
        mmio_read(REG_STAT_ERR, rd_val);
        check_eq32(rd_val, 32'd0, 5, 7);

        // Verify all 256 bytes via single continuous FAST_READ (0x000100..0x0001FF)
        mmio_write(REG_START_ADDR,    32'h00000100);
        mmio_write(REG_END_ADDR,      32'h000001FF);
        mmio_write(REG_FAST_READ_CMD, 32'd1);
        for (p_idx = 9'd0; p_idx < 9'd63; p_idx = p_idx + 9'd1) begin
            poll_guard = 0; rd_val = 32'd0;
            while ((rd_val[0] !== 1'b1) && (poll_guard < 1000)) begin
                mmio_read(REG_STAT_RDY, rd_val);
                poll_guard = poll_guard + 1;
            end
            mmio_read(REG_RX_DATA, rx_buf[p_idx[5:0]]);
            exp_word = { (8'h10 + p_idx[7:0]), (8'h50 ^ p_idx[7:0]),
                         (8'h90 + p_idx[7:0]), (8'hFF - p_idx[7:0]) };
            check_eq32(rx_buf[p_idx[5:0]], exp_word, 5, 100 + {23'd0, p_idx});
        end
        finish_short_read(rd_last_val, rd_vbytes);
        exp_word = { (8'h10 + 8'd63), (8'h50 ^ 8'd63),
                     (8'h90 + 8'd63), (8'hFF - 8'd63) };
        check_eq32(rd_vbytes,   32'd4,    5, 200);
        check_eq32(rd_last_val, exp_word, 5, 201);

        if (fail_count == tc_err_start)
            $display("[PASS] TC-05: WRITE / PAGE_PROGRAM (0x02) 1B, 3B, 8B & full 256B page");
        else
            $display("[FAIL] TC-05: WRITE / PAGE_PROGRAM (0x02) 1B, 3B, 8B & full 256B page");

        // =====================================================================
        // TC-06: SECTOR_ERASE (0x20, 4 KB) — Sector 0 Erased, Sector 1 Intact
        // =====================================================================
        tc_err_start   = fail_count;
        cfg_busy_polls = 8'd3;

        // Program boundary marker at end of Sector 0 (0x000FFC) & start of Sector 1 (0x001000)
        write_u32(24'h000FFC, 32'h0F0F0F0F);
        write_u32(24'h001000, 32'h55AA33CC);

        // Issue SECTOR_ERASE on Sector 0 (0x000000..0x000FFF)
        frame_snap = spi_frame_count;
        mmio_write(REG_START_ADDR,       32'h00000000);
        mmio_write(REG_SECTOR_ERASE_CMD, 32'd1);
        wait_not_busy(3000);

        mmio_read(REG_STAT_ERR, rd_val);
        check_eq32(rd_val, 32'd0, 6, 1);
        check_eq32(spi_frame_count - frame_snap, 32'd3, 6, 2); // WREN + SE + RDSR1

        fast_read_u32(24'h000000, rd_val); check_eq32(rd_val, 32'hFFFFFFFF, 6, 3);
        fast_read_u32(24'h000100, rd_val); check_eq32(rd_val, 32'hFFFFFFFF, 6, 4);
        fast_read_u32(24'h000FFC, rd_val); check_eq32(rd_val, 32'hFFFFFFFF, 6, 5);
        // Neighbor Sector 1 must remain intact!
        fast_read_u32(24'h001000, rd_val); check_eq32(rd_val, 32'h55AA33CC, 6, 6);

        if (fail_count == tc_err_start)
            $display("[PASS] TC-06: SECTOR_ERASE (0x20, 4 KB) & neighbor sector preservation");
        else
            $display("[FAIL] TC-06: SECTOR_ERASE (0x20, 4 KB) & neighbor sector preservation");

        // =====================================================================
        // TC-07: BLOCK_ERASE (0xD8, 64 KB) & CHIP_ERASE (0xC7)
        // =====================================================================
        tc_err_start   = fail_count;
        cfg_busy_polls = 8'd3;

        // Program markers in Block 0 Sector 15 (0x00F000) & Block 1 (0x010000, 0x01FFFC)
        write_u32(24'h00F000, 32'h11223344);
        write_u32(24'h010000, 32'h99887766);
        write_u32(24'h01FFFC, 32'hAABBCCDD);

        // 7a: BLOCK_ERASE (0xD8) on Block 0 (0x000000..0x00FFFF)
        frame_snap = spi_frame_count;
        mmio_write(REG_START_ADDR,      32'h00000000);
        mmio_write(REG_BLOCK_ERASE_CMD, 32'd1);
        wait_not_busy(3000);
        mmio_read(REG_STAT_ERR, rd_val);
        check_eq32(rd_val, 32'd0, 7, 1);
        check_eq32(spi_frame_count - frame_snap, 32'd3, 7, 2);

        fast_read_u32(24'h001000, rd_val); check_eq32(rd_val, 32'hFFFFFFFF, 7, 3);
        fast_read_u32(24'h00F000, rd_val); check_eq32(rd_val, 32'hFFFFFFFF, 7, 4);
        // Block 1 must still hold programmed markers
        fast_read_u32(24'h010000, rd_val); check_eq32(rd_val, 32'h99887766, 7, 5);
        fast_read_u32(24'h01FFFC, rd_val); check_eq32(rd_val, 32'hAABBCCDD, 7, 6);

        // 7b: CHIP_ERASE (0xC7) across entire array
        frame_snap = spi_frame_count;
        mmio_write(REG_CHIP_ERASE_CMD, 32'd1);
        wait_not_busy(3000);
        mmio_read(REG_STAT_ERR, rd_val);
        check_eq32(rd_val, 32'd0, 7, 7);
        check_eq32(spi_frame_count - frame_snap, 32'd3, 7, 8);

        fast_read_u32(24'h010000, rd_val); check_eq32(rd_val, 32'hFFFFFFFF, 7, 9);
        fast_read_u32(24'h01FFFC, rd_val); check_eq32(rd_val, 32'hFFFFFFFF, 7, 10);

        if (fail_count == tc_err_start)
            $display("[PASS] TC-07: BLOCK_ERASE (0xD8, 64 KB) & CHIP_ERASE (0xC7)");
        else
            $display("[FAIL] TC-07: BLOCK_ERASE (0xD8, 64 KB) & CHIP_ERASE (0xC7)");

        // =====================================================================
        // TC-08: Validation Rejections & Hardware Watchdog Timeout Paths
        // =====================================================================
        tc_err_start = fail_count;

        // TC-08a: READ & FAST_READ with END < START -> ERR=1, BUSY=0, 0 SPI frames
        frame_snap = spi_frame_count;
        mmio_write(REG_START_ADDR, 32'h00000100);
        mmio_write(REG_END_ADDR,   32'h000000FF);
        mmio_write(REG_READ_CMD,   32'd1);
        mmio_read(REG_STAT_BUSY, rd_val); check_eq32(rd_val, 32'd0, 8, 1);
        mmio_read(REG_STAT_ERR,  rd_val); check_eq32(rd_val, 32'd1, 8, 2);
        check_cond(dut_cs_n === 1'b1, 8, 3);
        check_eq32(spi_frame_count, frame_snap, 8, 4);

        mmio_write(REG_FAST_READ_CMD, 32'd1);
        mmio_read(REG_STAT_BUSY, rd_val); check_eq32(rd_val, 32'd0, 8, 5);
        mmio_read(REG_STAT_ERR,  rd_val); check_eq32(rd_val, 32'd1, 8, 6);
        check_eq32(spi_frame_count, frame_snap, 8, 7);

        // Clear sticky ERR with a valid 1B READ before TC-08b
        mmio_write(REG_START_ADDR, 32'h00000000);
        mmio_write(REG_END_ADDR,   32'h00000000);
        mmio_write(REG_READ_CMD,   32'd1);
        finish_short_read(rd_last_val, rd_vbytes);
        mmio_read(REG_STAT_ERR, rd_val);
        check_eq32(rd_val, 32'd0, 8, 8);

        // TC-08b: WRITE crossing 256B page boundary (0x0000FE..0x000102) &
        //         same-page END < START (0x000110..0x00010F) -> ERR=1 before WREN!
        frame_snap = spi_frame_count;
        mmio_write(REG_START_ADDR, 32'h000000FE);
        mmio_write(REG_END_ADDR,   32'h00000102);
        mmio_write(REG_WRITE_CMD,  32'd1);
        mmio_read(REG_STAT_BUSY, rd_val); check_eq32(rd_val, 32'd0, 8, 9);
        mmio_read(REG_STAT_ERR,  rd_val); check_eq32(rd_val, 32'd1, 8, 10);
        check_cond(status_wel === 1'b0, 8, 11);
        check_cond(dut_cs_n === 1'b1,   8, 12);
        check_eq32(spi_frame_count, frame_snap, 8, 13);

        // Clear sticky ERR with a valid 1B READ, then test same-page END < START WRITE
        mmio_write(REG_START_ADDR, 32'h00000000);
        mmio_write(REG_END_ADDR,   32'h00000000);
        mmio_write(REG_READ_CMD,   32'd1);
        finish_short_read(rd_last_val, rd_vbytes);
        mmio_read(REG_STAT_ERR, rd_val);
        check_eq32(rd_val, 32'd0, 8, 14);

        frame_snap = spi_frame_count;
        mmio_write(REG_START_ADDR, 32'h00000110);
        mmio_write(REG_END_ADDR,   32'h0000010F);
        mmio_write(REG_WRITE_CMD,  32'd1);
        mmio_read(REG_STAT_BUSY, rd_val); check_eq32(rd_val, 32'd0, 8, 15);
        mmio_read(REG_STAT_ERR,  rd_val); check_eq32(rd_val, 32'd1, 8, 16);
        check_cond(status_wel === 1'b0, 8, 17);
        check_cond(dut_cs_n === 1'b1,   8, 18);
        check_eq32(spi_frame_count, frame_snap, 8, 19);

`ifdef POS_SYNTH
        // Under gate-level post-synthesis, default MS_DIV=49999 uses real-ms timeouts;
        // verify sticky ERR recovery via valid READ without running multi-ms raw waits.
        mmio_write(REG_START_ADDR, 32'h00000000);
        mmio_write(REG_END_ADDR,   32'h00000000);
        mmio_write(REG_READ_CMD,   32'd1);
        finish_short_read(rd_last_val, rd_vbytes);
        mmio_read(REG_STAT_ERR, rd_val);
        check_eq32(rd_val, 32'd0, 8, 20);
        $display("  [INFO] TC-08c skipped under -DPOS_SYNTH (unscaled gate-level watchdog)");
`else
        // TC-08c: Hardware WIP Watchdog Timeout on WRITE, SE, BE & CE (cfg_force_wip_stuck=1)
        cfg_force_wip_stuck = 1'b1;

        // 1) WRITE (PP) timeout
        mmio_write(REG_START_ADDR, 32'h00000300);
        mmio_write(REG_END_ADDR,   32'h00000300);
        mmio_write(REG_WRITE_CMD,  32'd1);
        poll_guard = 0; rd_val = 32'd0;
        while ((rd_val[0] !== 1'b1) && (poll_guard < 1000)) begin
            mmio_read(REG_STAT_RDY, rd_val);
            poll_guard = poll_guard + 1;
        end
        mmio_write(REG_TX_DATA, 32'hAA000000);
        wait_not_busy(4000);
        check_cond(dut_cs_n === 1'b1, 8, 20);
        mmio_read(REG_STAT_BUSY, rd_val); check_eq32(rd_val, 32'd0, 8, 21);
        mmio_read(REG_STAT_ERR,  rd_val); check_eq32(rd_val, 32'd1, 8, 22);

        // Reset model fault briefly so next WREN+SECTOR_ERASE enters RDSR1 cleanly, then re-stick WIP
        cfg_force_wip_stuck = 1'b0;
        @(posedge clk);
        cfg_force_wip_stuck = 1'b1;

        // 2) SECTOR_ERASE (SE) timeout
        mmio_write(REG_START_ADDR,       32'h00000000);
        mmio_write(REG_SECTOR_ERASE_CMD, 32'd1);
        wait_not_busy(4000);
        check_cond(dut_cs_n === 1'b1, 8, 23);
        mmio_read(REG_STAT_BUSY, rd_val); check_eq32(rd_val, 32'd0, 8, 24);
        mmio_read(REG_STAT_ERR,  rd_val); check_eq32(rd_val, 32'd1, 8, 25);

        // 3) BLOCK_ERASE (BE) timeout
        cfg_force_wip_stuck = 1'b0;
        @(posedge clk);
        cfg_force_wip_stuck = 1'b1;

        mmio_write(REG_START_ADDR,      32'h00000000);
        mmio_write(REG_BLOCK_ERASE_CMD, 32'd1);
        wait_not_busy(5000);
        check_cond(dut_cs_n === 1'b1, 8, 26);
        mmio_read(REG_STAT_BUSY, rd_val); check_eq32(rd_val, 32'd0, 8, 27);
        mmio_read(REG_STAT_ERR,  rd_val); check_eq32(rd_val, 32'd1, 8, 28);

        // 4) CHIP_ERASE (CE) timeout
        cfg_force_wip_stuck = 1'b0;
        @(posedge clk);
        cfg_force_wip_stuck = 1'b1;

        mmio_write(REG_CHIP_ERASE_CMD, 32'd1);
        wait_not_busy(6000);
        check_cond(dut_cs_n === 1'b1, 8, 29);
        mmio_read(REG_STAT_BUSY, rd_val); check_eq32(rd_val, 32'd0, 8, 30);
        mmio_read(REG_STAT_ERR,  rd_val); check_eq32(rd_val, 32'd1, 8, 31);

        // Verify STAT_ERR stays sticky across multiple reads, then clears on next valid READ
        cfg_force_wip_stuck = 1'b0;
        @(posedge clk);
        mmio_read(REG_STAT_ERR, rd_val); check_eq32(rd_val, 32'd1, 8, 32);

        mmio_write(REG_START_ADDR, 32'h00000000);
        mmio_write(REG_END_ADDR,   32'h00000000);
        mmio_write(REG_READ_CMD,   32'd1);
        finish_short_read(rd_last_val, rd_vbytes);
        mmio_read(REG_STAT_ERR, rd_val); check_eq32(rd_val, 32'd0, 8, 33);
`endif

        if (fail_count == tc_err_start)
            $display("[PASS] TC-08: Range/cross-page errors, WIP watchdog timeout & ERR recovery");
        else
            $display("[FAIL] TC-08: Range/cross-page errors, WIP watchdog timeout & ERR recovery");

        // =====================================================================
        // TC-09: Mid-Transaction Reset, Slave Opcodes (04h/01h/35h) & AC Monitor
        // =====================================================================
        tc_err_start = fail_count;

        // 9a: Mid-transaction async reset while paused in S_WORD_RDY (byte-aligned bit 64)
        mmio_write(REG_START_ADDR, 32'h00000000);
        mmio_write(REG_END_ADDR,   32'h00000007);
        mmio_write(REG_READ_CMD,   32'd1);
        poll_guard = 0; rd_val = 32'd0;
        while ((rd_val[0] !== 1'b1) && (poll_guard < 1000)) begin
            mmio_read(REG_STAT_RDY, rd_val);
            poll_guard = poll_guard + 1;
        end
        check_cond(dut_cs_n === 1'b0, 9, 1);

        #3;
        rst = 1'b1; // Async reset assertion mid-transaction
        #5;
        check_cond(dut_cs_n === 1'b1, 9, 2);
        check_cond(dut_sclk === 1'b0, 9, 3);
        check_cond(dut_mosi === 1'b0, 9, 4);
        @(posedge clk); #3;
        rst = 1'b0;
        repeat (5) @(posedge clk); // Respect t_SHSL2 >= 50 ns after CS# high
        mmio_read(REG_STAT_BUSY, rd_val);
        check_eq32(rd_val, 32'd0, 9, 5);

        // 9b: Exercise remaining W25Q128JV model opcodes: WRDI (0x04), WRSR (0x01), RDSR2 (0x35)
        cfg_busy_polls = 8'd0;
        tb_cs_n        = 1'b1;
        tb_sclk        = 1'b0;
        tb_mosi        = 1'b0;
        tb_raw_spi_en  = 1'b1;
        #100;

        // WREN (0x06) -> WEL=1, then WRDI (0x04) -> WEL=0
        tb_cs_n = 1'b0; #20;
        raw_spi_shift_byte(8'h06, raw_rx_b);
        #20; tb_cs_n = 1'b1; #80;
        check_cond(status_wel === 1'b1, 9, 6);

        tb_cs_n = 1'b0; #20;
        raw_spi_shift_byte(8'h04, raw_rx_b);
        #20; tb_cs_n = 1'b1; #80;
        check_cond(status_wel === 1'b0, 9, 7);

        // WREN (0x06) -> WRSR (0x01, SR1=0x1C, SR2=0xA2) -> RDSR1 (0x05) & RDSR2 (0x35)
        tb_cs_n = 1'b0; #20;
        raw_spi_shift_byte(8'h06, raw_rx_b);
        #20; tb_cs_n = 1'b1; #80;

        tb_cs_n = 1'b0; #20;
        raw_spi_shift_byte(8'h01, raw_rx_b);
        raw_spi_shift_byte(8'h1C, raw_rx_b);
        raw_spi_shift_byte(8'hA2, raw_rx_b);
        #20; tb_cs_n = 1'b1; #80;

        tb_cs_n = 1'b0; #20;
        raw_spi_shift_byte(8'h05, raw_rx_b);
        raw_spi_shift_byte(8'h00, raw_rx_b);
        #20; tb_cs_n = 1'b1; #80;
        check_eq32({24'd0, raw_rx_b}, 32'h0000001C, 9, 8);

        tb_cs_n = 1'b0; #20;
        raw_spi_shift_byte(8'h35, raw_rx_b);
        raw_spi_shift_byte(8'h00, raw_rx_b);
        #20; tb_cs_n = 1'b1; #80;
        check_eq32({24'd0, raw_rx_b}, 32'h000000A2, 9, 9);

        // Restore SR1=0x00, SR2=0x00 and return SPI bus ownership to u_dut
        tb_cs_n = 1'b0; #20;
        raw_spi_shift_byte(8'h06, raw_rx_b);
        #20; tb_cs_n = 1'b1; #80;
        tb_cs_n = 1'b0; #20;
        raw_spi_shift_byte(8'h01, raw_rx_b);
        raw_spi_shift_byte(8'h00, raw_rx_b);
        raw_spi_shift_byte(8'h00, raw_rx_b);
        #20; tb_cs_n = 1'b1; #80;
        tb_raw_spi_en = 1'b0;

        // 9c: Final W25Q128JV SPI Mode 0 AC timing & protocol error count must be 0
        check_eq32(spi_err_count, 32'd0, 9, 10);

        if (fail_count == tc_err_start)
            $display("[PASS] TC-09: Mid-op async reset, 11-opcode model check & Mode 0 AC monitor (spi_err_count=0)");
        else
            $display("[FAIL] TC-09: Mid-op async reset, 11-opcode model check & Mode 0 AC monitor");

        // =====================================================================
        // Final Summary & Makefile Pass/Fail Banner
        // =====================================================================
        $display("========================================================================");
        $display(" Summary: %0d checks passed, %0d checks failed, %0d SPI frames, %0d SPI AC errors",
                 pass_count, fail_count, spi_frame_count, spi_err_count);
        if ((fail_count == 0) && (pass_count > 0) && (spi_err_count == 32'd0)) begin
            $display("OVERALL_RESULT: PASS");
        end else begin
            $display("OVERALL_RESULT: FAIL");
        end
        $display("========================================================================");
        $finish;
    end

endmodule

`default_nettype wire
