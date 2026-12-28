/* Mach-O architecture query API (<mach-o/arch.h>). */
#include <stddef.h>
#include <stdint.h>
#include <string.h>

#include "dx.h"
#include "macho.h"

/* Darwin <mach/machine.h> CPU type and subtype constants. */
enum {
    DX_CPU_ARCH_ABI64            = 0x01000000,
    DX_CPU_ARCH_ABI64_32         = 0x02000000,

    DX_CPU_TYPE_ANY              = -1,
    DX_CPU_TYPE_I386             = 7,
    DX_CPU_TYPE_X86_64           = CPU_TYPE_X86_64,
    DX_CPU_TYPE_ARM              = 12,
    DX_CPU_TYPE_ARM64            = 12 | DX_CPU_ARCH_ABI64,
    DX_CPU_TYPE_ARM64_32         = 12 | DX_CPU_ARCH_ABI64_32,
    DX_CPU_TYPE_POWERPC          = 18,
    DX_CPU_TYPE_POWERPC64        = 18 | DX_CPU_ARCH_ABI64,

    DX_CPU_SUBTYPE_MULTIPLE      = -1,
    DX_CPU_SUBTYPE_LITTLE_ENDIAN = 0,
    DX_CPU_SUBTYPE_BIG_ENDIAN    = 1,

    DX_CPU_SUBTYPE_I386_ALL      = 3,
    DX_CPU_SUBTYPE_X86_64_ALL    = 3,
    DX_CPU_SUBTYPE_X86_64_H      = 8,

    DX_CPU_SUBTYPE_ARM_ALL       = 0,
    DX_CPU_SUBTYPE_ARM_V7        = 9,
    DX_CPU_SUBTYPE_ARM_V7S       = 11,
    DX_CPU_SUBTYPE_ARM_V7K       = 12,
    DX_CPU_SUBTYPE_ARM64_ALL     = 0,
    DX_CPU_SUBTYPE_ARM64_V8      = 1,
    DX_CPU_SUBTYPE_ARM64E        = 2,
    DX_CPU_SUBTYPE_ARM64_32_V8   = 1,

    DX_CPU_SUBTYPE_POWERPC_ALL   = 0,
};

#define DX_CPU_SUBTYPE_MASK 0xff000000u

/* Darwin <architecture/byte_order.h>. */
enum dx_nx_byte_order {
    DX_NX_UnknownByteOrder = 0,
    DX_NX_LittleEndian     = 1,
    DX_NX_BigEndian        = 2,
};

/* Darwin <mach-o/arch.h>: exact x86-64 ABI layout of NXArchInfo. */
struct dx_nx_arch_info {
    const char *name;
    int32_t cputype;
    int32_t cpusubtype;
    enum dx_nx_byte_order byteorder;
    const char *description;
};

_Static_assert(sizeof(struct dx_nx_arch_info) == 32, "NXArchInfo size");
_Static_assert(offsetof(struct dx_nx_arch_info, name) == 0, "NXArchInfo.name offset");
_Static_assert(offsetof(struct dx_nx_arch_info, cputype) == 8, "NXArchInfo.cputype offset");
_Static_assert(offsetof(struct dx_nx_arch_info, cpusubtype) == 12, "NXArchInfo.cpusubtype offset");
_Static_assert(offsetof(struct dx_nx_arch_info, byteorder) == 16, "NXArchInfo.byteorder offset");
_Static_assert(offsetof(struct dx_nx_arch_info, description) == 24, "NXArchInfo.description offset");

/* Canonical table terminated by a NULL-name sentinel. Each architecture
 * family's generic entry precedes specific subtypes so CPU_SUBTYPE_MULTIPLE
 * resolves to the family entry. */
static const struct dx_nx_arch_info arch_info_table[] = {
    /* Architecture families */
    { "any",      DX_CPU_TYPE_ANY,       DX_CPU_SUBTYPE_MULTIPLE,      DX_NX_UnknownByteOrder, "Architecture Independent" },
    { "little",   DX_CPU_TYPE_ANY,       DX_CPU_SUBTYPE_LITTLE_ENDIAN, DX_NX_LittleEndian,     "Little Endian" },
    { "big",      DX_CPU_TYPE_ANY,       DX_CPU_SUBTYPE_BIG_ENDIAN,    DX_NX_BigEndian,        "Big Endian" },
    { "x86_64",   DX_CPU_TYPE_X86_64,    DX_CPU_SUBTYPE_X86_64_ALL,    DX_NX_LittleEndian,     "Intel x86-64" },
    { "i386",     DX_CPU_TYPE_I386,      DX_CPU_SUBTYPE_I386_ALL,      DX_NX_LittleEndian,     "Intel 80x86" },
    { "arm64",    DX_CPU_TYPE_ARM64,     DX_CPU_SUBTYPE_ARM64_ALL,     DX_NX_LittleEndian,     "ARM64" },
    { "arm64_32", DX_CPU_TYPE_ARM64_32,  DX_CPU_SUBTYPE_ARM64_32_V8,   DX_NX_LittleEndian,     "ARM64_32" },
    { "arm",      DX_CPU_TYPE_ARM,       DX_CPU_SUBTYPE_ARM_ALL,       DX_NX_LittleEndian,     "ARM" },
    { "ppc",      DX_CPU_TYPE_POWERPC,   DX_CPU_SUBTYPE_POWERPC_ALL,   DX_NX_BigEndian,        "PowerPC" },
    { "ppc64",    DX_CPU_TYPE_POWERPC64, DX_CPU_SUBTYPE_POWERPC_ALL,   DX_NX_BigEndian,        "PowerPC 64-bit" },
    /* Specific subtypes */
    { "x86_64h",  DX_CPU_TYPE_X86_64,    DX_CPU_SUBTYPE_X86_64_H,      DX_NX_LittleEndian,     "Intel x86-64h Haswell" },
    { "arm64e",   DX_CPU_TYPE_ARM64,     DX_CPU_SUBTYPE_ARM64E,        DX_NX_LittleEndian,     "ARM64e" },
    { "arm64v8",  DX_CPU_TYPE_ARM64,     DX_CPU_SUBTYPE_ARM64_V8,      DX_NX_LittleEndian,     "ARM64v8" },
    { "armv7",    DX_CPU_TYPE_ARM,       DX_CPU_SUBTYPE_ARM_V7,        DX_NX_LittleEndian,     "arm v7" },
    { "armv7s",   DX_CPU_TYPE_ARM,       DX_CPU_SUBTYPE_ARM_V7S,       DX_NX_LittleEndian,     "arm v7s" },
    { "armv7k",   DX_CPU_TYPE_ARM,       DX_CPU_SUBTYPE_ARM_V7K,       DX_NX_LittleEndian,     "arm v7k" },
    { NULL,       0,                     0,                            DX_NX_UnknownByteOrder, NULL },
};

static const struct dx_nx_arch_info *d_NXGetAllArchInfos(void) {
    return arch_info_table;
}
DX_FN(NXGetAllArchInfos);

static const struct dx_nx_arch_info *d_NXGetArchInfoFromName(const char *name) {
    if (!name) return NULL;
    for (const struct dx_nx_arch_info *ai = arch_info_table; ai->name; ai++) {
        if (!strcmp(ai->name, name)) return ai;
    }
    return NULL;
}
DX_FN(NXGetArchInfoFromName);

static const struct dx_nx_arch_info *d_NXGetArchInfoFromCpuType(int32_t cputype,
                                                                 int32_t cpusubtype) {
    for (const struct dx_nx_arch_info *ai = arch_info_table; ai->name; ai++) {
        if (ai->cputype != cputype) continue;
        if (cpusubtype == DX_CPU_SUBTYPE_MULTIPLE) return ai;
        if (ai->cpusubtype != DX_CPU_SUBTYPE_MULTIPLE &&
            ((uint32_t)ai->cpusubtype & ~DX_CPU_SUBTYPE_MASK) ==
                ((uint32_t)cpusubtype & ~DX_CPU_SUBTYPE_MASK))
            return ai;
    }
    return NULL;
}
DX_FN(NXGetArchInfoFromCpuType);

static const struct dx_nx_arch_info *d_NXGetLocalArchInfo(void) {
    return d_NXGetArchInfoFromCpuType(DX_CPU_TYPE_X86_64, DX_CPU_SUBTYPE_X86_64_ALL);
}
DX_FN(NXGetLocalArchInfo);
