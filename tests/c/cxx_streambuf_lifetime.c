#include "darwin.h"

struct streambuf {
    const void **vptr;
    void *state[7];
};
extern void construct(struct streambuf *)
    __asm__("__ZNSt3__115basic_streambufIcNS_11char_traitsIcEEEC2Ev");
extern void destruct(struct streambuf *)
    __asm__("__ZNSt3__115basic_streambufIcNS_11char_traitsIcEEED2Ev");
extern const void *vtable[]
    __asm__("__ZTVNSt3__115basic_streambufIcNS_11char_traitsIcEEEE");

int main(void) {
    struct streambuf sb;
    memset(&sb, 0xff, sizeof(sb));
    construct(&sb);
    if (sb.vptr != vtable + 2) return 1;
    for (int i = 0; i < 7; i++) if (sb.state[i]) return 2;
    long (*xsgetn)(struct streambuf *, char *, long) = (void *)sb.vptr[8];
    char buf[2];
    if (xsgetn(&sb, buf, 2) != 0) return 3;
    destruct(&sb);
    return 0;
}
