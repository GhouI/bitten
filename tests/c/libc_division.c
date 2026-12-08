/* The VLC clock uses lldiv to split Linux-hosted Darwin time values. */
#include "darwin.h"

typedef struct { int quot, rem; } div_result;
typedef struct { long quot, rem; } ldiv_result;
typedef struct { long long quot, rem; } lldiv_result;
div_result div(int, int);
ldiv_result ldiv(long, long);
lldiv_result lldiv(long long, long long);

int main(void) {
    div_result i = div(-29, 4);
    CHECK(i.quot == -7 && i.rem == -1);
    ldiv_result l = ldiv(10000000001L, 7);
    CHECK(l.quot == 1428571428L && l.rem == 5);
    lldiv_result ll = lldiv(1000000000000000001LL, 1000);
    CHECK(ll.quot == 1000000000000000LL && ll.rem == 1);
    return 0;
}
