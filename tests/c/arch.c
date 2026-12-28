/* Verify Darwin <mach-o/arch.h> NXArchInfo layout and query APIs. */
#include "darwin.h"

enum NXByteOrder {
    NX_UnknownByteOrder = 0,
    NX_LittleEndian = 1,
    NX_BigEndian = 2,
};

typedef struct {
    const char *name;
    int32_t cputype;
    int32_t cpusubtype;
    enum NXByteOrder byteorder;
    const char *description;
} NXArchInfo;

extern const NXArchInfo *NXGetLocalArchInfo(void);
extern const NXArchInfo *NXGetAllArchInfos(void);
extern const NXArchInfo *NXGetArchInfoFromName(const char *name);
extern const NXArchInfo *NXGetArchInfoFromCpuType(int32_t cputype, int32_t cpusubtype);

int main(void) {
    CHECK(sizeof(NXArchInfo) == 32);
    CHECK(__builtin_offsetof(NXArchInfo, name) == 0);
    CHECK(__builtin_offsetof(NXArchInfo, cputype) == 8);
    CHECK(__builtin_offsetof(NXArchInfo, cpusubtype) == 12);
    CHECK(__builtin_offsetof(NXArchInfo, byteorder) == 16);
    CHECK(__builtin_offsetof(NXArchInfo, description) == 24);

    /* NXGetLocalArchInfo */
    const NXArchInfo *local = NXGetLocalArchInfo();
    CHECK(local != NULL);
    CHECK(local == NXGetLocalArchInfo());
    CHECK(strcmp(local->name, "x86_64") == 0);
    CHECK(local->cputype == 0x01000007);
    CHECK(local->cpusubtype == 3);
    CHECK(local->byteorder == NX_LittleEndian);
    CHECK(local->description != NULL && local->description[0] != '\0');

    /* NXGetAllArchInfos */
    const NXArchInfo *all = NXGetAllArchInfos();
    CHECK(all != NULL);
    int count = 0;
    int saw_local = 0;
    for (const NXArchInfo *ai = all; ai->name != NULL; ai++) {
        CHECK(ai->name[0] != '\0');
        CHECK(ai->description != NULL && ai->description[0] != '\0');
        CHECK(ai->byteorder == NX_UnknownByteOrder ||
              ai->byteorder == NX_LittleEndian ||
              ai->byteorder == NX_BigEndian);
        if (ai == local) saw_local = 1;
        count++;
    }
    CHECK(count >= 10);
    CHECK(saw_local);

    /* NXGetArchInfoFromName */
    CHECK(NXGetArchInfoFromName("x86_64") == local);

    const NXArchInfo *x86_64h = NXGetArchInfoFromName("x86_64h");
    CHECK(x86_64h != NULL && x86_64h->cputype == 0x01000007 &&
          x86_64h->cpusubtype == 8 && x86_64h->byteorder == NX_LittleEndian);

    const NXArchInfo *i386 = NXGetArchInfoFromName("i386");
    CHECK(i386 != NULL && i386->cputype == 7 && i386->cpusubtype == 3 &&
          i386->byteorder == NX_LittleEndian);

    const NXArchInfo *arm64 = NXGetArchInfoFromName("arm64");
    CHECK(arm64 != NULL && arm64->cputype == 0x0100000c &&
          arm64->cpusubtype == 0 && arm64->byteorder == NX_LittleEndian);

    const NXArchInfo *arm64e = NXGetArchInfoFromName("arm64e");
    CHECK(arm64e != NULL && arm64e->cputype == 0x0100000c &&
          arm64e->cpusubtype == 2 && arm64e->byteorder == NX_LittleEndian);

    const NXArchInfo *arm64_32 = NXGetArchInfoFromName("arm64_32");
    CHECK(arm64_32 != NULL && arm64_32->cputype == 0x0200000c &&
          arm64_32->cpusubtype == 1 && arm64_32->byteorder == NX_LittleEndian);

    const NXArchInfo *ppc = NXGetArchInfoFromName("ppc");
    CHECK(ppc != NULL && ppc->cputype == 18 && ppc->cpusubtype == 0 &&
          ppc->byteorder == NX_BigEndian);

    const NXArchInfo *ppc64 = NXGetArchInfoFromName("ppc64");
    CHECK(ppc64 != NULL && ppc64->cputype == 0x01000012 &&
          ppc64->cpusubtype == 0 && ppc64->byteorder == NX_BigEndian);

    const NXArchInfo *any = NXGetArchInfoFromName("any");
    CHECK(any != NULL && any->cputype == -1 && any->cpusubtype == -1 &&
          any->byteorder == NX_UnknownByteOrder);

    const NXArchInfo *little = NXGetArchInfoFromName("little");
    CHECK(little != NULL && little->cputype == -1 && little->cpusubtype == 0 &&
          little->byteorder == NX_LittleEndian);

    const NXArchInfo *big = NXGetArchInfoFromName("big");
    CHECK(big != NULL && big->cputype == -1 && big->cpusubtype == 1 &&
          big->byteorder == NX_BigEndian);

    CHECK(NXGetArchInfoFromName(NULL) == NULL);
    CHECK(NXGetArchInfoFromName("") == NULL);
    CHECK(NXGetArchInfoFromName("unknown_arch") == NULL);

    /* NXGetArchInfoFromCpuType: exact, family (CPU_SUBTYPE_MULTIPLE), and capability-masked */
    CHECK(NXGetArchInfoFromCpuType(0x01000007, 3) == local);
    CHECK(NXGetArchInfoFromCpuType(0x01000007, -1) == local);
    CHECK(NXGetArchInfoFromCpuType(0x01000007, (int32_t)0x80000003u) == local);
    CHECK(NXGetArchInfoFromCpuType(0x01000007, 8) == x86_64h);
    CHECK(NXGetArchInfoFromCpuType(0x01000007, (int32_t)0x80000008u) == x86_64h);
    CHECK(NXGetArchInfoFromCpuType(0x0100000c, -1) == arm64);
    CHECK(NXGetArchInfoFromCpuType(0x0100000c, (int32_t)0x80000002u) == arm64e);
    CHECK(NXGetArchInfoFromCpuType(-1, -1) == any);
    CHECK(NXGetArchInfoFromCpuType(-1, 0) == little);
    CHECK(NXGetArchInfoFromCpuType(-1, 1) == big);
    CHECK(NXGetArchInfoFromCpuType(-1, 0x00ffffff) == NULL);
    CHECK(NXGetArchInfoFromCpuType(0x01000007, 99) == NULL);
    CHECK(NXGetArchInfoFromCpuType(0x12345678, 0) == NULL);

    puts("NXArchInfo ok");
    return 0;
}
