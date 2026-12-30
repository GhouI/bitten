// Driver for text_encodings.swift.
#include "darwin.h"

long te_run(void);

int main(void) {
    long r = te_run();
    if (r != 255) printf("text encodings: got %#lx\n", r);
    CHECK(r == 255);
    puts("swift text encodings ok");
    return 0;
}
