/* Accelerate's BLAS: the CBLAS functions and the Fortran ones, which take
 * every argument by address. The loops are in blas_ops.h, the entry points
 * in blas_api.h; both are compiled for each of the four scalar types.
 *
 * Fortran functions that return a float or a complex number (sdot_,
 * cdotu_) are not here: Accelerate's follow the conventions of f2c, which
 * a program cannot rely on without its header. */
#include "dx.h"

/* CBLAS's enumerations. */
enum { RowMajor = 101, ColMajor = 102, NoTrans = 111, Trans = 112, ConjTrans = 113, Upper = 121, Lower = 122,
       NonUnit = 131, Unit = 132, Left = 141, Right = 142 };

#define KIND 1
#include "scalar.h"
#include "blas.h"
#include "blas_ops.h"
#include "blas_api.h"
#undef KIND
#define KIND 2
#include "scalar.h"
#include "blas.h"
#include "blas_ops.h"
#include "blas_api.h"
#undef KIND
#define KIND 3
#include "scalar.h"
#include "blas.h"
#include "blas_ops.h"
#include "blas_api.h"
#undef KIND
#define KIND 4
#include "scalar.h"
#include "blas.h"
#include "blas_ops.h"
#include "blas_api.h"

/* The mixed precision dot products. */
static double d_cblas_dsdot(int n, const float *x, int incx, const float *y, int incy) {
    double s = 0;
    x += incx < 0 ? (dim)(1 - n) * incx : 0;
    y += incy < 0 ? (dim)(1 - n) * incy : 0;
    for (dim i = 0; i < n; i++) s += (double)x[i * incx] * y[i * incy];
    return s;
}
ACC_EXPORT("_cblas_dsdot", d_cblas_dsdot);
static float d_cblas_sdsdot(int n, float b, const float *x, int incx, const float *y, int incy) {
    return (float)(b + d_cblas_dsdot(n, x, incx, y, incy));
}
ACC_EXPORT("_cblas_sdsdot", d_cblas_sdsdot);
