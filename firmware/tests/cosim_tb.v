`timescale 1ns/1ps
`default_nettype none

// =============================================================================
// Module: cosim_tb
// Description:
//   HW/SW lockstep co-simulation testbench driving real perip_spiflash RTL +
//   behavioral w25q128jv_model directly from C firmware via VPI ($cosim_*).
// =============================================================================

module cosim_tb;

    reg         clk;
    reg         rst;
    reg  [31:0] d_in;
    reg         cs;
    reg  [15:0] addr;
    reg         rd;
    reg         wr;
    wire [31:0] d_out;

    wire        sclk;
    wire        mosi;
    wire        miso;
    wire        cs_n;

    wire [31:0] spi_err_count;
    wire [31:0] spi_frame_count;
    wire        status_wel;
    wire        status_wip;
    wire [7:0]  last_opcode;
    wire [23:0] last_addr;
    wire        dummy_mosi_zero_ok;

    reg  [31:0] req_cmd;
    reg  [31:0] req_addr;
    reg  [31:0] req_wdata;
    reg  [31:0] cap_rdata;
    reg  [31:0] c_fail_count;

    perip_spiflash #(
        .MS_DIV         (16'd49),
        .TIMEOUT_LIM_PP (17'd20),
        .TIMEOUT_LIM_SE (17'd40),
        .TIMEOUT_LIM_BE (17'd60),
        .TIMEOUT_LIM_CE (17'd80)
    ) u_dut (
        .clk   (clk),
        .rst   (rst),
        .d_in  (d_in),
        .cs    (cs),
        .addr  (addr),
        .rd    (rd),
        .wr    (wr),
        .d_out (d_out),
        .sclk  (sclk),
        .mosi  (mosi),
        .miso  (miso),
        .cs_n  (cs_n)
    );

    w25q128jv_model u_flash (
        .cs_n                (cs_n),
        .sclk                (sclk),
        .mosi                (mosi),
        .miso                (miso),
        .cfg_busy_polls      (8'd3),
        .cfg_force_wip_stuck (1'b0),
        .spi_err_count       (spi_err_count),
        .spi_frame_count     (spi_frame_count),
        .status_wel          (status_wel),
        .status_wip          (status_wip),
        .last_opcode         (last_opcode),
        .last_addr           (last_addr),
        .dummy_mosi_zero_ok  (dummy_mosi_zero_ok)
    );

    // 50 MHz system clock (20 ns period)
    initial begin
        clk = 1'b0;
        forever #10 clk = ~clk;
    end

    // Optional VCD dump (+DUMP_VCD)
    initial begin
        if ($test$plusargs("DUMP_VCD")) begin
            $dumpfile("cosim.vcd");
            $dumpvars(0, cosim_tb);
        end
    end

    // Watchdog guard against C/Verilog deadlock
    initial begin
        #(20000000);
        $display("[COSIM][WATCHDOG] Global co-simulation timeout at t=%0t ns!", $time);
        $display("COSIM_RESULT: FAIL");
        $finish;
    end

    // Lockstep MMIO execution loop driven by C pthread via VPI
    initial begin
        rst          = 1'b1;
        cs           = 1'b0;
        rd           = 1'b0;
        wr           = 1'b0;
        addr         = 16'd0;
        d_in         = 32'd0;
        req_cmd      = 32'd0;
        req_addr     = 32'd0;
        req_wdata    = 32'd0;
        cap_rdata    = 32'd0;
        c_fail_count = 32'd0;

        #100;
        @(negedge clk);
        rst = 1'b0;
        @(posedge clk);

        $cosim_init;

        forever begin
            $cosim_wait_req(req_cmd, req_addr, req_wdata);

            if (req_cmd == 32'd3) begin
                c_fail_count = req_wdata;
                $display("[COSIM] Summary: c_fails=%0d, spi_err_count=%0d, spi_frames=%0d, t=%0t ns",
                         c_fail_count, spi_err_count, spi_frame_count, $time);
                if ((c_fail_count == 32'd0) && (spi_err_count == 32'd0) && (spi_frame_count > 32'd0)) begin
                    $display("COSIM_RESULT: PASS");
                end else begin
                    $display("COSIM_RESULT: FAIL");
                end
                $cosim_ack(32'd0, spi_err_count);
                #20;
                $finish;
            end else if (req_cmd == 32'd2) begin
                // MMIO Write (1 active cycle + 1 idle cycle for edge detector re-arm)
                @(posedge clk);
                #1;
                cs   = 1'b1;
                wr   = 1'b1;
                rd   = 1'b0;
                addr = req_addr[15:0];
                d_in = req_wdata;
                @(posedge clk);
                #1;
                cs   = 1'b0;
                wr   = 1'b0;
                addr = 16'd0;
                d_in = 32'd0;
                @(posedge clk);
                $cosim_ack(32'd0, spi_err_count);
            end else if (req_cmd == 32'd1) begin
                // MMIO Read (combinational d_out sampled before posedge rd_strobe)
                @(posedge clk);
                #1;
                cs   = 1'b1;
                rd   = 1'b1;
                wr   = 1'b0;
                addr = req_addr[15:0];
                d_in = 32'd0;
                #2;
                cap_rdata = d_out;
                @(posedge clk);
                #1;
                cs   = 1'b0;
                rd   = 1'b0;
                addr = 16'd0;
                @(posedge clk);
                $cosim_ack(cap_rdata, spi_err_count);
            end else begin
                $display("[COSIM][ERROR] Unknown req_cmd=%0d", req_cmd);
                $display("COSIM_RESULT: FAIL");
                $cosim_ack(32'd0, spi_err_count);
                $finish;
            end
        end
    end

endmodule

`default_nettype wire
