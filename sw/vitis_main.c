// SPDX-License-Identifier: Apache-2.0
// T-1 Zynq FIR Accelerator — Vitis Bare-Metal Verification & Timing Harness

#include <stdio.h>
#include <stdint.h>
#include <string.h>
#include <math.h>

#include "xparameters.h"
#include "xil_printf.h"
#include "xil_cache.h"
#include "xtime_l.h"

#include "fir_driver.h"

/* Use BSP base address if exported, otherwise fall back to register_map.md */
#ifdef XPAR_FIR_ACCEL_0_S00_AXI_BASEADDR
    #define FIR_BASE_ADDR XPAR_FIR_ACCEL_0_S00_AXI_BASEADDR
#else
    #define FIR_BASE_ADDR FIR_DEFAULT_BASE_ADDR
#endif

#define NUM_CORRECTNESS_BLOCKS 1000U
#define NUM_TIMING_REPEATS      100U
#define BLOCK_LEN               256U

/* Bit-exact Q1.15 16-tap FIR C reference (matches docs/register_map.md) */
static void fir_sw_ref(const int16_t h[FIR_NUM_TAPS],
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

/* Deterministic LCG for reproducible 1,000-block testing */
static uint32_t g_lcg = 0x12345678U;
static int16_t next_rand_q15(void) {
    g_lcg = g_lcg * 1664525U + 1013904223U;
    return (int16_t)(g_lcg >> 16);
}

static void calc_stats(const double *vals, uint32_t n, double *mean, double *stddev) {
    double sum = 0.0;
    for (uint32_t i = 0; i < n; i++) sum += vals[i];
    *mean = sum / (double)n;

    double var = 0.0;
    for (uint32_t i = 0; i < n; i++) {
        double d = vals[i] - *mean;
        var += d * d;
    }
    *stddev = sqrt(var / (double)n);
}

int main(void) {
    /* Explicitly enable I-Cache and D-Cache and report state */
    Xil_ICacheEnable();
    Xil_DCacheEnable();

    printf("\n============================================================\n");
    printf("T-1 Zynq FIR Accelerator — Board Verification & Benchmark\n");
    printf("============================================================\n");
    printf("CPU Caches      : I-Cache ENABLED, D-Cache ENABLED\n");
    printf("Global Timer Hz : %llu Hz (from BSP COUNTS_PER_SECOND)\n",
           (unsigned long long)COUNTS_PER_SECOND);
    printf("FIR Base Addr   : 0x%08lX\n", (unsigned long)FIR_BASE_ADDR);

    fir_dev_t dev;
    if (fir_init(&dev, FIR_BASE_ADDR) != FIR_OK) {
        printf("[FAIL] fir_init failed! Check ID_VER / bitstream.\n");
        return -1;
    }
    printf("[PASS] fir_init (ID_VER = 0x%08X)\n", FIR_EXPECTED_ID_VER);

    static int16_t h[FIR_NUM_TAPS];
    static int16_t x[BLOCK_LEN];
    static int16_t y_sw[BLOCK_LEN];
    static int16_t y_hw[BLOCK_LEN];

    /* ---------------------------------------------------------------------
     * 1. 1,000-Block Bit-Exact Correctness Test
     * --------------------------------------------------------------------- */
    uint32_t mismatches = 0;
    for (uint32_t b = 0; b < NUM_CORRECTNESS_BLOCKS; b++) {
        for (uint32_t k = 0; k < FIR_NUM_TAPS; k++) h[k] = next_rand_q15();
        for (uint32_t n = 0; n < BLOCK_LEN; n++)    x[n] = next_rand_q15();

        fir_sw_ref(h, x, y_sw, BLOCK_LEN);

        fir_configure(&dev, h, BLOCK_LEN);
        fir_load(&dev, x, BLOCK_LEN);
        fir_start(&dev);
        if (fir_wait_done(&dev, 1000000U) != FIR_OK) {
            printf("[FAIL] Timeout on block %u\n", b);
            return -1;
        }
        fir_read(&dev, y_hw, BLOCK_LEN);
        fir_clear_done(&dev);

        for (uint32_t n = 0; n < BLOCK_LEN; n++) {
            if (y_hw[n] != y_sw[n]) {
                mismatches++;
                if (mismatches <= 5) {
                    printf("[MISMATCH] blk=%u n=%u hw=%d sw=%d\n",
                           b, n, y_hw[n], y_sw[n]);
                }
            }
        }
    }
    printf("1000-Block Test : %s (%u mismatches across %u samples)\n",
           (mismatches == 0) ? "PASS (1000/1000 bit-exact)" : "FAIL",
           mismatches, NUM_CORRECTNESS_BLOCKS * BLOCK_LEN);

    /* ---------------------------------------------------------------------
     * 2. 100-Repeat Timing Measurements (SW, HW Compute, HW End-to-End)
     * --------------------------------------------------------------------- */
    static double t_sw_us[NUM_TIMING_REPEATS];
    static double t_hw_comp_us[NUM_TIMING_REPEATS];
    static double t_hw_e2e_us[NUM_TIMING_REPEATS];
    static double hw_cycles[NUM_TIMING_REPEATS];

    const double ticks_to_us = 1e6 / (double)COUNTS_PER_SECOND;
    XTime t0, t1;

    /* Pre-configure coefficients once for the benchmark block */
    fir_configure(&dev, h, BLOCK_LEN);

    /* Warm-up run */
    fir_sw_ref(h, x, y_sw, BLOCK_LEN);
    fir_load(&dev, x, BLOCK_LEN);
    fir_start(&dev);
    fir_wait_done(&dev, 1000000U);
    fir_read(&dev, y_hw, BLOCK_LEN);
    fir_clear_done(&dev);

    printf("\n--- RAW_CSV_BEGIN ---\n");
    printf("repeat,sw_us,hw_compute_timer_us,hw_cycles,hw_e2e_us\n");

    for (uint32_t r = 0; r < NUM_TIMING_REPEATS; r++) {
        /* A. Software reference */
        XTime_GetTime(&t0);
        fir_sw_ref(h, x, y_sw, BLOCK_LEN);
        XTime_GetTime(&t1);
        t_sw_us[r] = (double)(t1 - t0) * ticks_to_us;

        /* B. Hardware compute-only (start -> done) */
        fir_load(&dev, x, BLOCK_LEN);
        XTime_GetTime(&t0);
        fir_start(&dev);
        fir_wait_done(&dev, 1000000U);
        XTime_GetTime(&t1);
        t_hw_comp_us[r] = (double)(t1 - t0) * ticks_to_us;
        hw_cycles[r]    = (double)fir_get_cycles(&dev);
        fir_clear_done(&dev);

        /* C. Hardware end-to-end (load + start + wait + read) */
        XTime_GetTime(&t0);
        fir_load(&dev, x, BLOCK_LEN);
        fir_start(&dev);
        fir_wait_done(&dev, 1000000U);
        fir_read(&dev, y_hw, BLOCK_LEN);
        XTime_GetTime(&t1);
        t_hw_e2e_us[r] = (double)(t1 - t0) * ticks_to_us;
        fir_clear_done(&dev);

        printf("%u,%.3f,%.3f,%.0f,%.3f\n",
               r, t_sw_us[r], t_hw_comp_us[r], hw_cycles[r], t_hw_e2e_us[r]);
    }
    printf("--- RAW_CSV_END ---\n\n");

    double sw_mean, sw_std;
    double hwc_mean, hwc_std;
    double cyc_mean, cyc_std;
    double e2e_mean, e2e_std;

    calc_stats(t_sw_us,      NUM_TIMING_REPEATS, &sw_mean,  &sw_std);
    calc_stats(t_hw_comp_us, NUM_TIMING_REPEATS, &hwc_mean, &hwc_std);
    calc_stats(hw_cycles,    NUM_TIMING_REPEATS, &cyc_mean, &cyc_std);
    calc_stats(t_hw_e2e_us,  NUM_TIMING_REPEATS, &e2e_mean, &e2e_std);

    double ip_compute_us = cyc_mean / 100.0; /* 100 MHz PL clock */

    printf("================== SUMMARY (100 Repeats) ==================\n");
    printf("SW Reference         : %8.3f +/- %.3f us\n", sw_mean, sw_std);
    printf("HW Compute (Timer)   : %8.3f +/- %.3f us\n", hwc_mean, hwc_std);
    printf("HW Compute (IP Cyc)  : %8.1f +/- %.1f cycles (%.3f us @ 100 MHz)\n",
           cyc_mean, cyc_std, ip_compute_us);
    printf("HW End-to-End        : %8.3f +/- %.3f us\n", e2e_mean, e2e_std);
    printf("-----------------------------------------------------------\n");
    printf("Speed-up (Compute, IP)    : %.2fx\n", sw_mean / ip_compute_us);
    printf("Speed-up (Compute, Timer) : %.2fx\n", sw_mean / hwc_mean);
    printf("Speed-up (End-to-End)     : %.2fx\n", sw_mean / e2e_mean);
    printf("===========================================================\n");

    return 0;
}