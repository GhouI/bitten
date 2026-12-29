/* Accelerate's LAPACK, the Fortran interface. The methods are in
 * lapack_factor.h, lapack_svd.h and lapack_eigen.h, the entry points in
 * lapack_api.h, each compiled for the four scalar types. */
#include "dx.h"

#define KIND 1
#include "scalar.h"
#include "blas.h"
#include "lapack_factor.h"
#include "lapack_svd.h"
#include "lapack_eigen.h"
#include "lapack_api.h"
#undef KIND
#define KIND 2
#include "scalar.h"
#include "blas.h"
#include "lapack_factor.h"
#include "lapack_svd.h"
#include "lapack_eigen.h"
#include "lapack_api.h"
#undef KIND
#define KIND 3
#include "scalar.h"
#include "blas.h"
#include "lapack_factor.h"
#include "lapack_svd.h"
#include "lapack_eigen.h"
#include "lapack_api.h"
#undef KIND
#define KIND 4
#include "scalar.h"
#include "blas.h"
#include "lapack_factor.h"
#include "lapack_svd.h"
#include "lapack_eigen.h"
#include "lapack_api.h"
