// Driver for scrollbars.swift.
#include "darwin.h"

long swl_bars_overlay(void);
long swl_bars_legacy(void);
long swl_bars_visibility(void);
long swl_bars_containers(void);
long swl_bars_changes(void);

static int check(const char *what, long bad) {
    if (bad) printf("%s: failed checks %#lx\n", what, bad);
    return bad == 0;
}

int main(void) {
    int ok = check("overlay", swl_bars_overlay());
    ok &= check("legacy", swl_bars_legacy());
    ok &= check("visibility", swl_bars_visibility());
    ok &= check("containers", swl_bars_containers());
    ok &= check("changes", swl_bars_changes());
    CHECK(ok);
    puts("scrollbars ok");
    return 0;
}
