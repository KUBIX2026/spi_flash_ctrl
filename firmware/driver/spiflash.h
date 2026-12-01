#ifndef SPIFLASH_H
#define SPIFLASH_H

#include <stdbool.h>
#include <stddef.h>
#include <stdint.h>

#ifdef __cplusplus
extern "C" {
#endif

/* =========================================================================
 * Frozen SoC MMIO Base & Geometry Constants (0x420000 - 0x42FFFF)
 * ========================================================================= */
#define SPIFLASH_BASE               0x420000u
#define SPIFLASH_SIZE_BYTES         0x01000000u /* 16 MiB (24-bit address) */
#define SPIFLASH_ADDR_MASK          0x00FFFFFFu
#define SPIFLASH_PAGE_SIZE          256u
#define SPIFLASH_PAGE_MASK          0x00FFFF00u
#define SPIFLASH_SECTOR_SIZE        4096u
#define SPIFLASH_BLOCK_SIZE         65536u

/* =========================================================================
 * 4-Byte-Aligned CSR Register Offsets & CPU Addresses (FemtoRV32 SoC Match)
 * ========================================================================= */
#define SPIFLASH_OFF_CLK_DIV_CFG        0x0004u
#define SPIFLASH_OFF_WRITE_CMD          0x0008u
#define SPIFLASH_OFF_FAST_READ_CMD      0x000Cu
#define SPIFLASH_OFF_READ_CMD           0x0010u
#define SPIFLASH_OFF_END_ADDR           0x0014u
#define SPIFLASH_OFF_START_ADDR         0x0018u
#define SPIFLASH_OFF_STAT_RDY           0x001Cu
#define SPIFLASH_OFF_DATA_REQ           0x001Cu
#define SPIFLASH_OFF_RX_DATA            0x0020u
#define SPIFLASH_OFF_STAT_LAST          0x0024u
#define SPIFLASH_OFF_VALID_BYTES        0x0028u
#define SPIFLASH_OFF_RX_LAST            0x002Cu
#define SPIFLASH_OFF_STAT_BUSY          0x0030u
#define SPIFLASH_OFF_TX_DATA            0x0034u
#define SPIFLASH_OFF_STAT_ERR           0x0038u
#define SPIFLASH_OFF_SECTOR_ERASE_CMD   0x003Cu
#define SPIFLASH_OFF_BLOCK_ERASE_CMD    0x0040u
#define SPIFLASH_OFF_CHIP_ERASE_CMD     0x0044u

#define SPIFLASH_REG_CLK_DIV_CFG        (SPIFLASH_BASE + SPIFLASH_OFF_CLK_DIV_CFG)
#define SPIFLASH_REG_WRITE_CMD          (SPIFLASH_BASE + SPIFLASH_OFF_WRITE_CMD)
#define SPIFLASH_REG_FAST_READ_CMD      (SPIFLASH_BASE + SPIFLASH_OFF_FAST_READ_CMD)
#define SPIFLASH_REG_READ_CMD           (SPIFLASH_BASE + SPIFLASH_OFF_READ_CMD)
#define SPIFLASH_REG_END_ADDR           (SPIFLASH_BASE + SPIFLASH_OFF_END_ADDR)
#define SPIFLASH_REG_START_ADDR         (SPIFLASH_BASE + SPIFLASH_OFF_START_ADDR)
#define SPIFLASH_REG_STAT_RDY           (SPIFLASH_BASE + SPIFLASH_OFF_STAT_RDY)
#define SPIFLASH_REG_DATA_REQ           (SPIFLASH_BASE + SPIFLASH_OFF_DATA_REQ)
#define SPIFLASH_REG_RX_DATA            (SPIFLASH_BASE + SPIFLASH_OFF_RX_DATA)
#define SPIFLASH_REG_STAT_LAST          (SPIFLASH_BASE + SPIFLASH_OFF_STAT_LAST)
#define SPIFLASH_REG_VALID_BYTES        (SPIFLASH_BASE + SPIFLASH_OFF_VALID_BYTES)
#define SPIFLASH_REG_RX_LAST            (SPIFLASH_BASE + SPIFLASH_OFF_RX_LAST)
#define SPIFLASH_REG_STAT_BUSY          (SPIFLASH_BASE + SPIFLASH_OFF_STAT_BUSY)
#define SPIFLASH_REG_TX_DATA            (SPIFLASH_BASE + SPIFLASH_OFF_TX_DATA)
#define SPIFLASH_REG_STAT_ERR           (SPIFLASH_BASE + SPIFLASH_OFF_STAT_ERR)
#define SPIFLASH_REG_SECTOR_ERASE_CMD   (SPIFLASH_BASE + SPIFLASH_OFF_SECTOR_ERASE_CMD)
#define SPIFLASH_REG_BLOCK_ERASE_CMD    (SPIFLASH_BASE + SPIFLASH_OFF_BLOCK_ERASE_CMD)
#define SPIFLASH_REG_CHIP_ERASE_CMD     (SPIFLASH_BASE + SPIFLASH_OFF_CHIP_ERASE_CMD)

/* =========================================================================
 * Driver Return Codes
 * ========================================================================= */
#define SPIFLASH_OK         0
#define SPIFLASH_ERR_PARAM  (-1)
#define SPIFLASH_ERR_HW     (-2)

/* =========================================================================
 * Optional Custom MMIO Backend (Host Unit Tests & VPI Co-Simulation)
 * ========================================================================= */
#ifdef SPIFLASH_MMIO_CUSTOM
extern void spiflash_mmio_write32(uint32_t addr, uint32_t val);
extern uint32_t spiflash_mmio_read32(uint32_t addr);
#endif

/* =========================================================================
 * Public Driver API
 * ========================================================================= */
int spiflash_set_clk_div(uint8_t div);
bool spiflash_is_busy(void);
bool spiflash_has_err(void);

int spiflash_read(uint32_t start_addr, void *dst, size_t len);
int spiflash_fast_read(uint32_t start_addr, void *dst, size_t len);

int spiflash_write_page(uint32_t start_addr, const void *src, size_t len);
int spiflash_write(uint32_t start_addr, const void *src, size_t len);

int spiflash_erase_sector(uint32_t addr);
int spiflash_erase_block(uint32_t addr);
int spiflash_erase_chip(void);

#ifdef __cplusplus
}
#endif

#endif /* SPIFLASH_H */
