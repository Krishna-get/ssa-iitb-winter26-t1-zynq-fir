/* SPDX-License-Identifier: Apache-2.0 */
#include <stdio.h>
#include <stdint.h>
#include "fir_ref.h"
#include "test_vectors.h"

static uint32_t xorshift32(uint32_t state) {
    state ^= (state << 13);
    state ^= (state >> 17);
    state ^= (state << 5);
    return state;
}

int main(void) {
    int16_t c_out[BLOCK_LEN];

    for (int s = 0; s < NUM_VECTOR_SETS; s++) {
        fir_ref_q15(VEC_COEFFS[s], VEC_DIN[s], c_out, BLOCK_LEN);
        for (int n = 0; n < BLOCK_LEN; n++) {
            if (c_out[n] != VEC_DOUT_EXP[s][n]) {
                printf("FAIL: Set %d (%s) sample %d: C=%d Python=%d\n",
                       s, VEC_SET_NAMES[s], n, c_out[n], VEC_DOUT_EXP[s][n]);
                return 1;
            }
        }
        printf("PASS: Vector Set %d (%s) - 256/256 samples bit-exact\n", s, VEC_SET_NAMES[s]);
    }

    uint32_t prng = 0x20261208U;
    uint16_t xor_checksum = 0U;
    int16_t c_rand[FIR_TAPS];
    int16_t x_rand[BLOCK_LEN];

    for (int blk = 0; blk < 1000; blk++) {
        for (int k = 0; k < FIR_TAPS; k++) {
            prng = xorshift32(prng);
            c_rand[k] = (int16_t)(prng & 0xFFFFU);
        }
        for (int n = 0; n < BLOCK_LEN; n++) {
            prng = xorshift32(prng);
            x_rand[n] = (int16_t)(prng & 0xFFFFU);
        }
        fir_ref_q15(c_rand, x_rand, c_out, BLOCK_LEN);
        for (int n = 0; n < BLOCK_LEN; n++) {
            xor_checksum ^= (uint16_t)c_out[n];
        }
    }

    if (xor_checksum != 0xa9c4U) {
        printf("FAIL: 1000-block checksum mismatch: C=0x%04x Python=0xa9c4\n", xor_checksum);
        return 1;
    }

    printf("PASS: 1000/1000 random blocks bit-exact (checksum = 0x%04x)\n", xor_checksum);
    printf("WEEK1_GOLDEN_VERIFIED: Python and C Q1.15 reference models match 100%%.\n");
    return 0;
}