`default_nettype none

// =============================================================================
// Module: perip_spiflash
// Project: SPI-Flash Controller Peripheral — FemtoRV32 SoC (KUBIX)
// Standard: Synthesizable IEEE 1364-2001 (Verilog-2001)
// Integration Target: cores/spi_flash/perip_spiflash.v (Window 0x420000-0x42FFFF)
// Description:
//   Course SoC peripheral top-level structural wrapper instantiating
//   spi_flash_ctrl (MMIO + Datapath + ASM Control) and spi_master (Mode 0 PHY).
// =============================================================================

module perip_spiflash #(
    parameter [2:0]  HOLD_CYC       = 3'd3,
    parameter [15:0] MS_DIV         = 16'd49999,
    parameter [16:0] TIMEOUT_LIM_PP = 17'd10,
    parameter [16:0] TIMEOUT_LIM_SE = 17'd500,
    parameter [16:0] TIMEOUT_LIM_BE = 17'd2500,
    parameter [16:0] TIMEOUT_LIM_CE = 17'd110000
) (
    // Channel 1 — FemtoRV32 SoC MMIO Bus (cs3 / CSC)
    input  wire        clk,
    input  wire        rst,
    input  wire [31:0] d_in,
    input  wire        cs,
    input  wire [15:0] addr,
    input  wire        rd,
    input  wire        wr,
    output wire [31:0] d_out,

    // Channel 2 — External 4-wire Standard SPI Mode 0 Flash Interface
    output wire        sclk,
    output wire        mosi,
    input  wire        miso,
    output wire        cs_n
);

    // Internal control/datapath interconnect between spi_flash_ctrl & spi_master
    wire [7:0]  clk_div_cfg;
    wire        sclk_en;
    wire        mosi_en;
    wire        clr_div;
    wire        ld_tx;
    wire        sh_tx;
    wire [31:0] tx_din;
    wire        cap_rx;
    wire        clr_rx;
    wire        sclk_rise;
    wire        sclk_fall;
    wire [31:0] rx_dout;

    spi_flash_ctrl #(
        .HOLD_CYC       (HOLD_CYC),
        .MS_DIV         (MS_DIV),
        .TIMEOUT_LIM_PP (TIMEOUT_LIM_PP),
        .TIMEOUT_LIM_SE (TIMEOUT_LIM_SE),
        .TIMEOUT_LIM_BE (TIMEOUT_LIM_BE),
        .TIMEOUT_LIM_CE (TIMEOUT_LIM_CE)
    ) u_spi_flash_ctrl (
        .clk         (clk),
        .rst         (rst),
        .d_in        (d_in),
        .csc         (cs),
        .addr        (addr),
        .rd          (rd),
        .wr          (wr),
        .d_out       (d_out),
        .cs_n        (cs_n),
        .clk_div_cfg (clk_div_cfg),
        .sclk_en     (sclk_en),
        .mosi_en     (mosi_en),
        .clr_div     (clr_div),
        .ld_tx       (ld_tx),
        .sh_tx       (sh_tx),
        .tx_din      (tx_din),
        .cap_rx      (cap_rx),
        .clr_rx      (clr_rx),
        .sclk_rise   (sclk_rise),
        .sclk_fall   (sclk_fall),
        .rx_dout     (rx_dout)
    );

    spi_master u_spi_master (
        .clk         (clk),
        .rst         (rst),
        .clk_div_cfg (clk_div_cfg),
        .sclk_en     (sclk_en),
        .mosi_en     (mosi_en),
        .clr_div     (clr_div),
        .ld_tx       (ld_tx),
        .sh_tx       (sh_tx),
        .tx_din      (tx_din),
        .cap_rx      (cap_rx),
        .clr_rx      (clr_rx),
        .sclk        (sclk),
        .mosi        (mosi),
        .miso        (miso),
        .sclk_rise   (sclk_rise),
        .sclk_fall   (sclk_fall),
        .rx_dout     (rx_dout)
    );

endmodule

`default_nettype wire
