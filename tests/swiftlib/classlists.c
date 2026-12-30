// Driver for classlists.swift.
#include "darwin.h"

long swl_classlists(void);

int main(void) {
    long bad = swl_classlists();
    if (bad) printf("failed checks %#lx\n", bad);
    CHECK(!bad);
    puts("swift class lists ok");
    return 0;
}
