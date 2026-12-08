/* The guest architecture reported by the legacy Mach-O NXArchInfo API. */
#include <stdint.h>

#include "dx.h"
#include "macho.h"

struct dx_nx_arch_info {
    const char *name;
    int32_t cpu_type;
    int32_t cpu_subtype;
    int byte_order;
    const char *description;
};

static const struct dx_nx_arch_info *d_NXGetLocalArchInfo(void) {
    enum { cpu_subtype_x86_64_all = 3, nx_little_endian = 1 };
    static const struct dx_nx_arch_info x86_64 = {
        "x86_64", CPU_TYPE_X86_64, cpu_subtype_x86_64_all, nx_little_endian, "Intel x86-64",
    };
    return &x86_64;
}
DX_EXPORT("_NXGetLocalArchInfo", d_NXGetLocalArchInfo);
