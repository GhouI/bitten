// Driver for webkit.swift.
#include "darwin.h"

long swl_webkit(void);

int main(void) {
    CHECK(swl_webkit() == 3);
    puts("swift webkit ok");
    return 0;
}
