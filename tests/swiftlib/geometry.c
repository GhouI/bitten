// Driver for geometry.swift.
#include "darwin.h"

long swl_geometry(void);

int main(void) {
    CHECK(swl_geometry() == 0);
    puts("geometry ok");
    return 0;
}
