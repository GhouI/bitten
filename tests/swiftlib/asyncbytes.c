// Driver for asyncbytes.swift: start the cases' task, run the main queue.
#include "darwin.h"

void swl_asyncbytes_start(void);
void dispatch_main(void) __attribute__((noreturn));

void swl_asyncbytes_finish(long bad) {
    if (bad) printf("asyncbytes: %ld mismatches\n", bad);
    CHECK(bad == 0);
    puts("asyncbytes: scalars, characters and lines of async bytes");
    exit(0);
}

int main(void) {
    swl_asyncbytes_start();
    dispatch_main();
}
