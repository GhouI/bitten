// Driver for predall.swift.
#include "darwin.h"

long swl_predall_all(void);

int main(void) {
    CHECK(swl_predall_all() == 0);
    puts("swift predicate all/any ok");
    return 0;
}
