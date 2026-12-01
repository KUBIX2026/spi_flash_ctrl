#include "spiflash.h"

#ifndef SPIFLASH_MMIO_CUSTOM
/* Matches course FemtoRV32 template (hwmath.c): 32-bit word indexing base[offset >> 2] */
static inline void spiflash_mmio_write32(uint32_t addr, uint32_t val)
{
    volatile uint32_t *base = (volatile uint32_t *)(uintptr_t)SPIFLASH_BASE;
    base[(addr - SPIFLASH_BASE) >> 2] = val;
}

static inline uint32_t spiflash_mmio_read32(uint32_t addr)
{
    volatile uint32_t *base = (volatile uint32_t *)(uintptr_t)SPIFLASH_BASE;
    return base[(addr - SPIFLASH_BASE) >> 2];
}
#endif

static void spiflash_wait_idle(void)
{
    while (spiflash_is_busy()) {
    }
}

static int spiflash_read_internal(uint32_t cmd_reg, uint32_t start_addr,
                                  void *dst, size_t len)
{
    uint8_t *out;
    uint32_t end_addr;
    size_t offset;

    if ((dst == NULL) || (len == 0u) || (start_addr >= SPIFLASH_SIZE_BYTES)) {
        return SPIFLASH_ERR_PARAM;
    }
    if (len > (size_t)(SPIFLASH_SIZE_BYTES - start_addr)) {
        return SPIFLASH_ERR_PARAM;
    }

    end_addr = start_addr + (uint32_t)(len - 1u);
    out = (uint8_t *)dst;
    offset = 0u;

    spiflash_wait_idle();

    spiflash_mmio_write32(SPIFLASH_REG_START_ADDR, start_addr & SPIFLASH_ADDR_MASK);
    spiflash_mmio_write32(SPIFLASH_REG_END_ADDR, end_addr & SPIFLASH_ADDR_MASK);
    spiflash_mmio_write32(cmd_reg, 1u);

    while (spiflash_is_busy()) {
        if ((spiflash_mmio_read32(SPIFLASH_REG_STAT_RDY) & 1u) != 0u) {
            uint32_t w = spiflash_mmio_read32(SPIFLASH_REG_RX_DATA);
            if ((offset + 4u) <= len) {
                out[offset++] = (uint8_t)((w >> 24) & 0xFFu);
                out[offset++] = (uint8_t)((w >> 16) & 0xFFu);
                out[offset++] = (uint8_t)((w >>  8) & 0xFFu);
                out[offset++] = (uint8_t)( w        & 0xFFu);
            }
        }
        if ((spiflash_mmio_read32(SPIFLASH_REG_STAT_LAST) & 1u) != 0u) {
            uint32_t valid = spiflash_mmio_read32(SPIFLASH_REG_VALID_BYTES) & 0x7u;
            uint32_t last = spiflash_mmio_read32(SPIFLASH_REG_RX_LAST);
            if ((valid >= 1u) && (valid <= 4u)) {
                uint32_t i;
                for (i = 0u; (i < valid) && (offset < len); i++) {
                    uint32_t shift = (valid - 1u - i) * 8u;
                    out[offset++] = (uint8_t)((last >> shift) & 0xFFu);
                }
            }
            break;
        }
    }

    spiflash_wait_idle();

    if (spiflash_has_err() || (offset != len)) {
        return SPIFLASH_ERR_HW;
    }
    return SPIFLASH_OK;
}

static int spiflash_erase_internal(uint32_t cmd_reg, uint32_t addr, bool use_addr)
{
    if (use_addr && (addr >= SPIFLASH_SIZE_BYTES)) {
        return SPIFLASH_ERR_PARAM;
    }

    spiflash_wait_idle();

    if (use_addr) {
        spiflash_mmio_write32(SPIFLASH_REG_START_ADDR, addr & SPIFLASH_ADDR_MASK);
    }
    spiflash_mmio_write32(cmd_reg, 1u);

    spiflash_wait_idle();

    if (spiflash_has_err()) {
        return SPIFLASH_ERR_HW;
    }
    return SPIFLASH_OK;
}

int spiflash_set_clk_div(uint8_t div)
{
    spiflash_wait_idle();
    spiflash_mmio_write32(SPIFLASH_REG_CLK_DIV_CFG, (uint32_t)div);
    return SPIFLASH_OK;
}

bool spiflash_is_busy(void)
{
    return (spiflash_mmio_read32(SPIFLASH_REG_STAT_BUSY) & 1u) != 0u;
}

bool spiflash_has_err(void)
{
    return (spiflash_mmio_read32(SPIFLASH_REG_STAT_ERR) & 1u) != 0u;
}

int spiflash_read(uint32_t start_addr, void *dst, size_t len)
{
    return spiflash_read_internal(SPIFLASH_REG_READ_CMD, start_addr, dst, len);
}

int spiflash_fast_read(uint32_t start_addr, void *dst, size_t len)
{
    return spiflash_read_internal(SPIFLASH_REG_FAST_READ_CMD, start_addr, dst, len);
}

int spiflash_write_page(uint32_t start_addr, const void *src, size_t len)
{
    const uint8_t *in;
    uint32_t end_addr;
    size_t offset;

    if ((src == NULL) || (len == 0u) || (len > SPIFLASH_PAGE_SIZE) ||
        (start_addr >= SPIFLASH_SIZE_BYTES)) {
        return SPIFLASH_ERR_PARAM;
    }
    if (len > (size_t)(SPIFLASH_SIZE_BYTES - start_addr)) {
        return SPIFLASH_ERR_PARAM;
    }

    end_addr = start_addr + (uint32_t)(len - 1u);
    if ((start_addr & SPIFLASH_PAGE_MASK) != (end_addr & SPIFLASH_PAGE_MASK)) {
        return SPIFLASH_ERR_PARAM;
    }

    in = (const uint8_t *)src;
    offset = 0u;

    spiflash_wait_idle();

    spiflash_mmio_write32(SPIFLASH_REG_START_ADDR, start_addr & SPIFLASH_ADDR_MASK);
    spiflash_mmio_write32(SPIFLASH_REG_END_ADDR, end_addr & SPIFLASH_ADDR_MASK);
    spiflash_mmio_write32(SPIFLASH_REG_WRITE_CMD, 1u);

    while (spiflash_is_busy()) {
        if ((offset < len) &&
            ((spiflash_mmio_read32(SPIFLASH_REG_DATA_REQ) & 1u) != 0u)) {
            uint32_t word = 0u;
            size_t rem = len - offset;
            size_t chunk = (rem >= 4u) ? 4u : rem;
            size_t i;
            for (i = 0u; i < chunk; i++) {
                word |= ((uint32_t)in[offset + i]) << (24u - (uint32_t)(i * 8u));
            }
            spiflash_mmio_write32(SPIFLASH_REG_TX_DATA, word);
            offset += chunk;
        }
    }

    spiflash_wait_idle();

    if (spiflash_has_err() || (offset != len)) {
        return SPIFLASH_ERR_HW;
    }
    return SPIFLASH_OK;
}

int spiflash_write(uint32_t start_addr, const void *src, size_t len)
{
    const uint8_t *in;
    uint32_t cur_addr;
    size_t remaining;

    if ((src == NULL) || (len == 0u) || (start_addr >= SPIFLASH_SIZE_BYTES)) {
        return SPIFLASH_ERR_PARAM;
    }
    if (len > (size_t)(SPIFLASH_SIZE_BYTES - start_addr)) {
        return SPIFLASH_ERR_PARAM;
    }

    in = (const uint8_t *)src;
    cur_addr = start_addr;
    remaining = len;

    while (remaining > 0u) {
        uint32_t page_off = cur_addr & 0xFFu;
        size_t page_room = (size_t)(SPIFLASH_PAGE_SIZE - page_off);
        size_t chunk = (remaining < page_room) ? remaining : page_room;
        int rc = spiflash_write_page(cur_addr, in, chunk);
        if (rc != SPIFLASH_OK) {
            return rc;
        }
        cur_addr += (uint32_t)chunk;
        in += chunk;
        remaining -= chunk;
    }

    return SPIFLASH_OK;
}

int spiflash_erase_sector(uint32_t addr)
{
    return spiflash_erase_internal(SPIFLASH_REG_SECTOR_ERASE_CMD, addr, true);
}

int spiflash_erase_block(uint32_t addr)
{
    return spiflash_erase_internal(SPIFLASH_REG_BLOCK_ERASE_CMD, addr, true);
}

int spiflash_erase_chip(void)
{
    return spiflash_erase_internal(SPIFLASH_REG_CHIP_ERASE_CMD, 0u, false);
}
