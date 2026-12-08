/* Guests such as Boost.Python register primitives by their type_info names. */
#include "darwin.h"

struct type_info {
    const void *vptr;
    const char *name;
};
struct pointer_info {
    struct type_info base;
    unsigned flags;
    const struct type_info *pointee;
};

extern const struct type_info bool_info __asm__("__ZTIb");
extern const struct type_info double_info __asm__("__ZTId");
extern const struct type_info int_info __asm__("__ZTIi");
extern const struct type_info void_info __asm__("__ZTIv");
extern const struct pointer_info void_pointer_info __asm__("__ZTIPv");

int main(void) {
    if (strcmp(bool_info.name, "b") || strcmp(double_info.name, "d") ||
        strcmp(int_info.name, "i") || strcmp(void_info.name, "v")) return 1;
    if (strcmp(void_pointer_info.base.name, "Pv") || void_pointer_info.flags ||
        void_pointer_info.pointee != &void_info) return 2;
    return 0;
}
