// Driver for oslog.swift.
#include "darwin.h"

long swl_oslog_all(void);

int main(void) {
    long bad = swl_oslog_all();
    if (bad) printf("oslog: failed checks 0x%lx\n", bad);
    CHECK(bad == 0);
    puts("oslog ok");
    return 0;
}
