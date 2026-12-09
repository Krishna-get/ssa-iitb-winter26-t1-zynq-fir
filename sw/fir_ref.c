/* SPDX-License-Identifier: Apache-2.0 */
#include "fir_ref.h"

static inline int16_t sat_q15(int64_t val) {
    if (val > 32767)  return 32767;
    if (val < -32768) return -32768;
    return (int16_t)val;
}

void fir_ref_q15(const int16_t coeffs[16],
                 const int16_t *din,
                 int16_t *dout,
                 uint32_t len) {
    int16_t delay[16] = {0};
    for (uint32_t n = 0; n < len; n++) {
        for (int k = 15; k > 0; k--) {
            delay[k] = delay[k - 1];
        }
        delay[0] = din[n];

        int64_t acc = 0;
        for (int k = 0; k < 16; k++) {
            acc += (int64_t)coeffs[k] * (int64_t)delay[k];
        }
        int64_t scaled = (acc + 16384LL) >> 15;
        dout[n] = sat_q15(scaled);
    }
}