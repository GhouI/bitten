// Driver for textstyles.swift.
#include "darwin.h"

long swl_textstyles(void);

int main(void) {
    long bad = swl_textstyles();
    if (bad) printf("textstyles: failed checks %#lx\n", bad);
    CHECK(bad == 0);
    puts("text styles ok");
    return 0;
}
