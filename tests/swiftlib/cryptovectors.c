// Driver for cryptovectors.swift.
#include "darwin.h"

long swl_cryptovectors_all(void);

int main(void) {
    long wrong = swl_cryptovectors_all();
    CHECK(wrong == 0);
    puts("cryptokit vectors ok");
    return 0;
}
