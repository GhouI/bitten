/* The transforms behind vDSP's FFTs, computed in double precision. */
#ifndef BITTEN_ACCELERATE_FFT_H
#define BITTEN_ACCELERATE_FFT_H
#include <stddef.h>

typedef long vDSP_Stride;
typedef unsigned long vDSP_Length;
typedef struct { float *realp, *imagp; } DSPSplitComplex;
typedef struct { double *realp, *imagp; } DSPDoubleSplitComplex;

struct fft_setup *bitten_fft_create(vDSP_Length log2n);
void bitten_fft_destroy(struct fft_setup *s);
/* A real transform in place on split complex values of `size` bytes each. */
void bitten_fft_real(const struct fft_setup *s, void *real, void *imag, size_t size, vDSP_Stride stride, vDSP_Length log2n,
                     int direction);
#endif
