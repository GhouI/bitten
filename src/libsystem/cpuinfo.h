#ifndef DX_CPUINFO_H
#define DX_CPUINFO_H
#include <stdbool.h>
#include <stddef.h>
#include <stdint.h>

/* The words or the number of a machdep.cpu name, without that prefix; NULL
 * or false when it is not one of these. */
const char *dx_cpu_string(const char *name);
bool dx_cpu_number(const char *name, int64_t *value, size_t *size);
/* hw.optional: 1 or 0, or -1 for a name an Intel Mac does not have. */
int dx_cpu_optional(const char *name);
#endif
