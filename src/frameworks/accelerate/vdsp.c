/* Accelerate, continued: vDSP's vector functions, from one source for float
 * and double (whose names end in D). */
#include <math.h>
#include <stdlib.h>
#include <string.h>

#include "dx.h"
#include "fft.h"

#define MIN(a, b) ((a) < (b) ? (a) : (b))
#define MAX(a, b) ((a) > (b) ? (a) : (b))

#define T float
#define S DSPSplitComplex
#define F(name) d_vDSP_##name
#define EXPORT(name) DX_EXPORT("_vDSP_" #name, d_vDSP_##name)
#include "vdsp_ops.h"
#undef T
#undef S
#undef F
#undef EXPORT
#define T double
#define S DSPDoubleSplitComplex
#define F(name) d_vDSP_##name##D
#define EXPORT(name) DX_EXPORT("_vDSP_" #name "D", d_vDSP_##name##D)
#include "vdsp_ops.h"
