// Driver for storekit.swift.
#include "darwin.h"

long swl_store_empty(void);
long swl_store_fails(void);
long swl_store_updates(void);
long swl_store_values(void);

static int check(const char *what, long bad) {
    if (bad) printf("%s: failed checks %#lx\n", what, bad);
    return bad == 0;
}

int main(void) {
    int ok = check("nothing bought", swl_store_empty());
    ok &= check("requests", swl_store_fails());
    ok &= check("updates", swl_store_updates());
    ok &= check("values", swl_store_values());
    CHECK(ok);
    puts("storekit ok");
    return 0;
}
