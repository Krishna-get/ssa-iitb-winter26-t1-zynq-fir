// SPDX-License-Identifier: Apache-2.0
// T-1 Simulation Driver Testbench (tests unmodified sw/fir_driver.h)

#include <stdio.h>
#include <stdint.h>
#include <stdlib.h>
#include <string.h>

#define FIR_SIM_MODE
#include "fir_driver.h"

/* =========================================================================
 * Golden Q1.15 16-tap FIR Reference (matches docs/register_map.md)
 * ========================================================================= */
static void fir_golden_block(const int16_t h[FIR_NUM_TAPS],
                             const int16_t *x,
                             int16_t *y,
                             uint32_t len) {
    for (uint32_t n = 0; n < len; n++) {
        int64_t acc = 0;
        for (uint32_t k = 0; k < FIR_NUM_TAPS; k++) {
            int16_t x_val = (n >= k) ? x[n - k] : 0;
            acc += (int64_t)h[k] * (int64_t)x_val;
        }
        int64_t scaled = (acc + 16384LL) >> 15;
        if (scaled > 32767LL)  scaled = 32767LL;
        if (scaled < -32768LL) scaled = -32768LL;
        y[n] = (int16_t)scaled;
    }
}

/* =========================================================================
 * Behavioral AXI4-Lite FIR Slave Mock (matches docs/register_map.md)
 * ========================================================================= */
typedef struct {
    uint32_t len;
    uint32_t busy;
    uint32_t done;
    uint32_t cycle_count;
    int16_t  coeff[FIR_NUM_TAPS];
    int16_t  din[FIR_MAX_BLOCK_LEN];
    int16_t  dout[FIR_MAX_BLOCK_LEN];
} fir_hw_mock_t;

static fir_hw_mock_t g_hw = { .len = 256U };

static uint32_t sign_ext16(int16_t v) {
    return (uint32_t)(int32_t)v;
}

void fir_sim_write32(uintptr_t addr, uint32_t val) {
    uint32_t off = (uint32_t)(addr - FIR_DEFAULT_BASE_ADDR);

    if (off == FIR_REG_CTRL) {
        if (val & FIR_CTRL_SOFT_RESET_BIT) {
            g_hw.busy = 0;
            g_hw.done = 0;
            g_hw.cycle_count = 0;
            return;
        }
        if (val & FIR_CTRL_DONE_BIT) {
            g_hw.done = 0; /* W1C */
        }
        if ((val & FIR_CTRL_START_BIT) && !g_hw.busy) {
            g_hw.done = 0;
            g_hw.busy = 1;
            fir_golden_block(g_hw.coeff, g_hw.din, g_hw.dout, g_hw.len);
            g_hw.cycle_count = g_hw.len + 2U; /* N + 2 pipeline cycles */
            g_hw.busy = 0;
            g_hw.done = 1;
        }
    } else if (off == FIR_REG_LEN) {
        if (!g_hw.busy) {
            uint32_t n = val & 0x1FFU;
            g_hw.len = (n == 0U || n > 256U) ? 256U : n;
        }
    } else if (off >= FIR_REG_COEFF_BASE && off < FIR_REG_COEFF_BASE + 4U * FIR_NUM_TAPS) {
        if (!g_hw.busy) {
            uint32_t k = (off - FIR_REG_COEFF_BASE) / 4U;
            g_hw.coeff[k] = (int16_t)(val & 0xFFFFU);
        }
    } else if (off >= FIR_REG_DIN_BASE && off < FIR_REG_DIN_BASE + 4U * FIR_MAX_BLOCK_LEN) {
        if (!g_hw.busy) {
            uint32_t n = (off - FIR_REG_DIN_BASE) / 4U;
            g_hw.din[n] = (int16_t)(val & 0xFFFFU);
        }
    }
}

uint32_t fir_sim_read32(uintptr_t addr) {
    uint32_t off = (uint32_t)(addr - FIR_DEFAULT_BASE_ADDR);

    if (off == FIR_REG_CTRL) {
        return (g_hw.busy ? FIR_CTRL_BUSY_BIT : 0U) |
               (g_hw.done ? FIR_CTRL_DONE_BIT : 0U);
    } else if (off == FIR_REG_LEN) {
        return g_hw.len;
    } else if (off == FIR_REG_STATUS) {
        return g_hw.cycle_count;
    } else if (off == FIR_REG_ID_VER) {
        return FIR_EXPECTED_ID_VER;
    } else if (off >= FIR_REG_COEFF_BASE && off < FIR_REG_COEFF_BASE + 4U * FIR_NUM_TAPS) {
        uint32_t k = (off - FIR_REG_COEFF_BASE) / 4U;
        return sign_ext16(g_hw.coeff[k]);
    } else if (off >= FIR_REG_DIN_BASE && off < FIR_REG_DIN_BASE + 4U * FIR_MAX_BLOCK_LEN) {
        uint32_t n = (off - FIR_REG_DIN_BASE) / 4U;
        return sign_ext16(g_hw.din[n]);
    } else if (off >= FIR_REG_DOUT_BASE && off < FIR_REG_DOUT_BASE + 4U * FIR_MAX_BLOCK_LEN) {
        uint32_t n = (off - FIR_REG_DOUT_BASE) / 4U;
        return sign_ext16(g_hw.dout[n]);
    }
    return 0U;
}

/* =========================================================================
 * Test Runner Across All 5 Vector Sets
 * ========================================================================= */
static int run_block_test(fir_dev_t *dev,
                          const char *name,
                          const int16_t h[FIR_NUM_TAPS],
                          const int16_t *x,
                          uint32_t len,
                          int verbose) {
    int16_t expected[FIR_MAX_BLOCK_LEN];
    int16_t actual[FIR_MAX_BLOCK_LEN];

    fir_golden_block(h, x, expected, len);

    if (fir_configure(dev, h, len) != FIR_OK) return 1;
    if (fir_load(dev, x, len)      != FIR_OK) return 1;
    if (fir_start(dev)             != FIR_OK) return 1;
    if (fir_wait_done(dev, 10000U) != FIR_OK) return 1;
    if (fir_read(dev, actual, len) != FIR_OK) return 1;

    uint32_t cycles = fir_get_cycles(dev);
    if (cycles != len + 2U) {
        printf("[FAIL] %s: expected %u cycles, got %u\n", name, len + 2U, cycles);
        return 1;
    }

    for (uint32_t n = 0; n < len; n++) {
        if (actual[n] != expected[n]) {
            printf("[FAIL] %s: mismatch at n=%u (got %d, exp %d)\n",
                   name, n, actual[n], expected[n]);
            return 1;
        }
    }

    fir_clear_done(dev);
    if (fir_is_done(dev)) {
        printf("[FAIL] %s: DONE did not clear on W1C\n", name);
        return 1;
    }

    if (verbose) {
        printf("[PASS] %-22s (len=%3u, cycles=%3u)\n", name, len, cycles);
    }
    return 0;
}

static uint32_t lcg_state = 0x12345678U;
static int16_t next_rand_q15(void) {
    lcg_state = lcg_state * 1664525U + 1013904223U;
    return (int16_t)(lcg_state >> 16);
}

int main(void) {
    fir_dev_t dev;
    int fails = 0;

    printf("=== T-1 Unmodified Driver Simulation Tests ===\n");

    if (fir_init(&dev, FIR_DEFAULT_BASE_ADDR) != FIR_OK) {
        printf("[FAIL] fir_init failed (ID_VER mismatch)\n");
        return 1;
    }
    printf("[PASS] fir_init               (ID_VER=0x%08X)\n", FIR_EXPECTED_ID_VER);

    int16_t h[FIR_NUM_TAPS];
    int16_t x[FIR_MAX_BLOCK_LEN];

    /* 1. Zeros */
    memset(h, 0, sizeof(h));
    memset(x, 0, sizeof(x));
    fails += run_block_test(&dev, "1. Zeros", h, x, 256, 1);

    /* 2. Impulse */
    for (int k = 0; k < 16; k++) h[k] = (int16_t)((k + 1) * 1000);
    memset(x, 0, sizeof(x));
    x[0] = 32767;
    fails += run_block_test(&dev, "2. Impulse", h, x, 256, 1);

    /* 3. Max Saturation */
    for (int k = 0; k < 16; k++) h[k] = -32768;
    for (int n = 0; n < 256; n++) x[n] = -32768;
    fails += run_block_test(&dev, "3. Max Saturation", h, x, 256, 1);

    /* 4. Alternating Max/Min */
    for (int k = 0; k < 16; k++) h[k] = (k & 1) ? -32768 : 32767;
    for (int n = 0; n < 256; n++) x[n] = (n & 1) ? -32768 : 32767;
    fails += run_block_test(&dev, "4. Alternating Max/Min", h, x, 256, 1);

    /* 5. 100 Random Blocks */
    int rand_fails = 0;
    for (int b = 0; b < 100; b++) {
        for (int k = 0; k < 16; k++) h[k] = next_rand_q15();
        for (int n = 0; n < 256; n++) x[n] = next_rand_q15();
        rand_fails += run_block_test(&dev, "5. Random Block", h, x, 256, 0);
    }
    if (rand_fails == 0) {
        printf("[PASS] 5. 100 Random Blocks   (100/100 bit-exact)\n");
    }
    fails += rand_fails;

    printf("----------------------------------------------\n");
    printf("RESULT: %s (failures=%d)\n", fails == 0 ? "ALL TESTS PASSED" : "FAILED", fails);
    return fails ? 1 : 0;
}