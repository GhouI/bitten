#include "darwin.h"

struct nx_arch_info {
    const char *name;
    int cpu_type, cpu_subtype, byte_order;
    const char *description;
};
extern const struct nx_arch_info *NXGetLocalArchInfo(void);

int main(void) {
    const struct nx_arch_info *info = NXGetLocalArchInfo();
    return !info || strcmp(info->name, "x86_64") ||
        info->cpu_type != 0x01000007 || info->cpu_subtype != 3 ||
        info->byte_order != 1 || !info->description || !info->description[0] ||
        info != NXGetLocalArchInfo();
}
