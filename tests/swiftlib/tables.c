// Driver for tables.swift, whose checks run in the app's run loop.
#include "darwin.h"

void swl_tables(void (*)(long));

static void finish(long bad) {
    if (bad) printf("tables: failed checks %#lx\n", bad);
    CHECK(bad == 0);
    puts("tables ok");
    exit(0);
}

int main(void) {
    swl_tables(finish);
    return 1;
}
