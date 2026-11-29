// Driver for kvo.swift.
#include "darwin.h"

long swl_kvo_all(void);

int main(void) {
    long bad = swl_kvo_all();
    if (bad) printf("kvo: failed checks 0x%lx\n", bad);
    CHECK(bad == 0);
    puts("kvo ok");
    return 0;
}
