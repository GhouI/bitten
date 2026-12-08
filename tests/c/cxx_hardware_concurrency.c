/* libc++ std::__1::thread::hardware_concurrency() matches Darwin sysconf. */
#include "darwin.h"

extern long sysconf(int);
extern unsigned hardware_concurrency(void) __asm__("__ZNSt3__16thread20hardware_concurrencyEv");

int main(void) {
    enum { DARWIN_SC_NPROCESSORS_ONLN = 58 };
    long online = sysconf(DARWIN_SC_NPROCESSORS_ONLN);
    CHECK(online >= 1);
    CHECK(hardware_concurrency() == (unsigned)online);
    puts("cxx hardware_concurrency ok");
    return 0;
}
