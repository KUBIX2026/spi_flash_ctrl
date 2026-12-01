`default_nettype none

// =============================================================================
// Module: spi_master
// Project: SPI-Flash Controller Peripheral (perip_spiflash) — FemtoRV32 SoC
// Standard: Synthesizable IEEE 1364-2001 (Verilog-2001)
// Description:
//   Shared Standard SPI Mode 0 (CPOL = 0, CPHA = 0, MSB-first) physical serial
//   engine reused across READ (0x03), FAST_READ (0x0B), WRITE (0x02), and
//   ERASE (0x20 / 0xD8 / 0xC7) + WREN (0x06) / RDSR1 (0x05).
//   All sequential elements are clocked solely by system clk with asynchronous
//   active-high rst (RNF-03, RNF-12).
// =============================================================================

module spi_master (
    input  wire        clk,
    input  wire        rst,
    input  wire [7:0]  clk_div_cfg,
    input  wire        sclk_en,
    input  wire        mosi_en,
    input  wire        clr_div,
    input  wire        ld_tx,
    input  wire        sh_tx,
    input  wire [31:0] tx_din,
    input  wire        cap_rx,
    input  wire        clr_rx,
    output reg         sclk,
    output wire        mosi,
    input  wire        miso,
    output wire        sclk_rise,
    output wire        sclk_fall,
    output wire [31:0] rx_dout
);

    // -------------------------------------------------------------------------
    // 1. CLK_DIV: 8-bit programmable clock divider
    //    f_SCLK = f_sys / (2 * (clk_div_cfg + 1))
    // -------------------------------------------------------------------------
    reg  [7:0] clk_div;
    wire       div_tc;

    assign div_tc = (clk_div == clk_div_cfg);

    always @(posedge clk or posedge rst) begin
        if (rst) begin
            clk_div <= 8'd0;
        end else if (clr_div || div_tc) begin
            clk_div <= 8'd0;
        end else if (sclk_en) begin
            clk_div <= clk_div + 8'd1;
        end
    end

    // -------------------------------------------------------------------------
    // 2. SCLK_GEN: Mode 0 serial clock register (CPOL = 0) & edge strobes
    // -------------------------------------------------------------------------
    assign sclk_rise = sclk_en & (~sclk) & div_tc;
    assign sclk_fall = sclk_en &   sclk  & div_tc;

    always @(posedge clk or posedge rst) begin
        if (rst) begin
            sclk <= 1'b0;
        end else if (!sclk_en) begin
            sclk <= 1'b0;
        end else if (div_tc) begin
            sclk <= ~sclk;
        end
    end

    // -------------------------------------------------------------------------
    // 3. TX_SR & MUX_MOSI: 32-bit MSB-first shift register & gated MOSI mux
    //    Guarantees MOSI = 0 during reset, idle, FAST_READ dummy, and RX.
    // -------------------------------------------------------------------------
    reg [31:0] tx_sr;

    always @(posedge clk or posedge rst) begin
        if (rst) begin
            tx_sr <= 32'd0;
        end else if (ld_tx) begin
            tx_sr <= tx_din;
        end else if (sh_tx) begin
            tx_sr <= {tx_sr[30:0], 1'b0};
        end
    end

    assign mosi = mosi_en ? tx_sr[31] : 1'b0;

    // -------------------------------------------------------------------------
    // 4. RX_SR: 32-bit MSB-first receive shift register (samples on sclk_rise)
    // -------------------------------------------------------------------------
    reg [31:0] rx_sr;

    always @(posedge clk or posedge rst) begin
        if (rst) begin
            rx_sr <= 32'd0;
        end else if (clr_rx) begin
            rx_sr <= 32'd0;
        end else if (cap_rx) begin
            rx_sr <= {rx_sr[30:0], miso};
        end
    end

    assign rx_dout = rx_sr;

endmodule

`default_nettype wire
