// Driver for appkititems.swift.
#include "darwin.h"

long swl_items_paths(void);
long swl_items_views(void);
long swl_items_types(void);

static int check(const char *what, long bad) {
    if (bad) printf("%s: failed checks %#lx\n", what, bad);
    return bad == 0;
}

int main(void) {
    int ok = check("index paths", swl_items_paths());
    ok &= check("views", swl_items_views());
    ok &= check("types", swl_items_types());
    CHECK(ok);
    puts("appkititems ok");
    return 0;
}
