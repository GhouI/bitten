// Driver for objcside.swift.
#include "darwin.h"

long swl_objcside_all(void);

int main(void) {
    long bad = swl_objcside_all();
    if (bad) printf("objcside: failed checks %#lx\n", bad);
    CHECK(bad == 0);
    puts("swift objc side state ok");
    return 0;
}
