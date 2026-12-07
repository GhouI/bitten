// Driver for dispatch.swift.
#include "darwin.h"

long swl_dispatch_queues(void);
long swl_dispatch_times(void);
long swl_dispatch_sources(void);
long swl_dispatch_misc(void);
// Verify DispatchTimeoutResult is @frozen (passed directly in registers, not indirect pointers).
unsigned char dispatch_timeout_eq(unsigned char, unsigned char) __asm__("_$s8Dispatch0A13TimeoutResultO2eeoiySbAC_ACtFZ");

static int check(const char *what, long bad) {
    if (bad) printf("%s: failed checks %#lx\n", what, bad);
    return bad == 0;
}

int main(void) {
    int ok = check("queues", swl_dispatch_queues());
    ok &= check("times", swl_dispatch_times());
    ok &= check("sources", swl_dispatch_sources());
    ok &= check("misc", swl_dispatch_misc());
    CHECK(dispatch_timeout_eq(0, 0) == 1 && dispatch_timeout_eq(1, 1) == 1 && dispatch_timeout_eq(0, 1) == 0);
    CHECK(ok);
    puts("swift dispatch ok");
    return 0;
}
