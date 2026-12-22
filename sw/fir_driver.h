// SPDX-License-Identifier: Apache-2.0
// T-1 Zynq FIR Accelerator — Header-Only C Driver (Unmodified for Sim & Vitis)

#ifndef FIR_DRIVER_H
#define FIR_DRIVER_H

#include <stdint.h>
#include <stddef.h>

/* =========================================================================
 * AXI4-Lite Register Map (matches docs/register_map.md)
 * ========================================================================= */
#define FIR_DEFAULT_BASE_ADDR   0x43C00000U

#define FIR_REG_CTRL            0x000U
#define FIR_REG_LEN             0x004U
#define FIR_REG_STATUS          0x008U
#define FIR_REG_ID_VER          0x00CU
#define FIR_REG_COEFF_BASE      0x010U  /* 0x040 + 4*k, k = 0..15  */
#define FIR_REG_DIN_BASE        0x400U  /* 0x400 + 4*n, n = 0..255 */
#define FIR_REG_DOUT_BASE       0x800U  /* 0x800 + 4*n, n = 0..255 */

/* CTRL (0x000) Bitfields */
#define FIR_CTRL_START_BIT      (1U << 0)  /* W1P */
#define FIR_CTRL_SOFT_RESET_BIT (1U << 1)  /* W1P */
#define FIR_CTRL_BUSY_BIT       (1U << 8)  /* RO  */
#define FIR_CTRL_DONE_BIT       (1U << 9)  /* RO / W1C */

/* Constants */
#define FIR_EXPECTED_ID_VER     0x54310100U /* "T1" v1.0 */
#define FIR_NUM_TAPS            16U
#define FIR_MAX_BLOCK_LEN       256U

/* =========================================================================
 * MMIO Abstraction (Vitis Hardware vs. Host Simulation)
 * ========================================================================= */
#ifdef FIR_SIM_MODE
    /* Provided by the simulation testbench */
    extern void     fir_sim_write32(uintptr_t addr, uint32_t val);
    extern uint32_t fir_sim_read32(uintptr_t addr);
    #define FIR_MMIO_WRITE(addr, val) fir_sim_write32((addr), (val))
    #define FIR_MMIO_READ(addr)       fir_sim_read32((addr))
#else
    /* Real Zynq-7000 Vitis bare-metal MMIO */
    #include "xil_io.h"
    #define FIR_MMIO_WRITE(addr, val) Xil_Out32((UINTPTR)(addr), (u32)(val))
    #define FIR_MMIO_READ(addr)       ((uint32_t)Xil_In32((UINTPTR)(addr)))
#endif

/* =========================================================================
 * Driver Handle & Status Codes
 * ========================================================================= */
typedef enum {
    FIR_OK           =  0,
    FIR_ERR_NULL     = -1,
    FIR_ERR_BAD_ID   = -2,
    FIR_ERR_BAD_LEN  = -3,
    FIR_ERR_BUSY     = -4,
    FIR_ERR_TIMEOUT  = -5
} fir_status_t;

typedef struct {
    uintptr_t base_addr;
    uint32_t  block_len;
} fir_dev_t;

/* =========================================================================
 * Driver API (DIF-style: init, configure, load, start, poll/wait, read)
 * ========================================================================= */

static inline fir_status_t fir_soft_reset(fir_dev_t *dev) {
    if (!dev) return FIR_ERR_NULL;
    FIR_MMIO_WRITE(dev->base_addr + FIR_REG_CTRL, FIR_CTRL_SOFT_RESET_BIT);
    return FIR_OK;
}

static inline fir_status_t fir_init(fir_dev_t *dev, uintptr_t base_addr) {
    if (!dev) return FIR_ERR_NULL;
    dev->base_addr = base_addr;
    dev->block_len = FIR_MAX_BLOCK_LEN;

    uint32_t id = FIR_MMIO_READ(dev->base_addr + FIR_REG_ID_VER);
    if (id != FIR_EXPECTED_ID_VER) {
        return FIR_ERR_BAD_ID;
    }

    fir_soft_reset(dev);
    return FIR_OK;
}

static inline int fir_is_busy(const fir_dev_t *dev) {
    uint32_t ctrl = FIR_MMIO_READ(dev->base_addr + FIR_REG_CTRL);
    return (ctrl & FIR_CTRL_BUSY_BIT) ? 1 : 0;
}

static inline int fir_is_done(const fir_dev_t *dev) {
    uint32_t ctrl = FIR_MMIO_READ(dev->base_addr + FIR_REG_CTRL);
    return (ctrl & FIR_CTRL_DONE_BIT) ? 1 : 0;
}

static inline void fir_clear_done(const fir_dev_t *dev) {
    FIR_MMIO_WRITE(dev->base_addr + FIR_REG_CTRL, FIR_CTRL_DONE_BIT);
}

static inline fir_status_t fir_configure(fir_dev_t *dev,
                                         const int16_t coeffs[FIR_NUM_TAPS],
                                         uint32_t block_len) {
    if (!dev || !coeffs) return FIR_ERR_NULL;
    if (block_len == 0U || block_len > FIR_MAX_BLOCK_LEN) return FIR_ERR_BAD_LEN;
    if (fir_is_busy(dev)) return FIR_ERR_BUSY;

    FIR_MMIO_WRITE(dev->base_addr + FIR_REG_LEN, block_len);
    dev->block_len = block_len;

    for (uint32_t k = 0; k < FIR_NUM_TAPS; k++) {
        uint32_t val = (uint32_t)(uint16_t)coeffs[k];
        FIR_MMIO_WRITE(dev->base_addr + FIR_REG_COEFF_BASE + (4U * k), val);
    }
    return FIR_OK;
}

static inline fir_status_t fir_load(const fir_dev_t *dev,
                                    const int16_t *din,
                                    uint32_t len) {
    if (!dev || !din) return FIR_ERR_NULL;
    if (len == 0U || len > FIR_MAX_BLOCK_LEN) return FIR_ERR_BAD_LEN;
    if (fir_is_busy(dev)) return FIR_ERR_BUSY;

    for (uint32_t n = 0; n < len; n++) {
        uint32_t val = (uint32_t)(uint16_t)din[n];
        FIR_MMIO_WRITE(dev->base_addr + FIR_REG_DIN_BASE + (4U * n), val);
    }
    return FIR_OK;
}

static inline fir_status_t fir_start(const fir_dev_t *dev) {
    if (!dev) return FIR_ERR_NULL;
    if (fir_is_busy(dev)) return FIR_ERR_BUSY;

    FIR_MMIO_WRITE(dev->base_addr + FIR_REG_CTRL, FIR_CTRL_START_BIT);
    return FIR_OK;
}

static inline fir_status_t fir_wait_done(const fir_dev_t *dev, uint32_t max_polls) {
    if (!dev) return FIR_ERR_NULL;
    for (uint32_t i = 0; i < max_polls; i++) {
        if (fir_is_done(dev)) {
            return FIR_OK;
        }
    }
    return FIR_ERR_TIMEOUT;
}

static inline fir_status_t fir_read(const fir_dev_t *dev,
                                    int16_t *dout,
                                    uint32_t len) {
    if (!dev || !dout) return FIR_ERR_NULL;
    if (len == 0U || len > FIR_MAX_BLOCK_LEN) return FIR_ERR_BAD_LEN;

    for (uint32_t n = 0; n < len; n++) {
        uint32_t raw = FIR_MMIO_READ(dev->base_addr + FIR_REG_DOUT_BASE + (4U * n));
        dout[n] = (int16_t)(raw & 0xFFFFU);
    }
    return FIR_OK;
}

static inline uint32_t fir_get_cycles(const fir_dev_t *dev) {
    if (!dev) return 0U;
    return FIR_MMIO_READ(dev->base_addr + FIR_REG_STATUS);
}

#endif /* FIR_DRIVER_H */