/* SPDX-License-Identifier: Apache-2.0 */
#ifndef FIR_REF_H
#define FIR_REF_H

#include <stdint.h>

void fir_ref_q15(const int16_t coeffs[16],
                 const int16_t *din,
                 int16_t *dout,
                 uint32_t len);

#endif /* FIR_REF_H */