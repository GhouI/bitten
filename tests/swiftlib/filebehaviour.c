// Driver for filebehaviour.swift.
#include "darwin.h"

long swl_filebehaviour_all(void);

int main(void) {
    long bad = swl_filebehaviour_all();
    if (bad) printf("filebehaviour: %ld mismatches\n", bad);
    CHECK(bad == 0);
    puts("swift file behaviour ok");
    return 0;
}
