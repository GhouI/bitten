/* POSIX/C99 integer quotient-remainder family (div, ldiv, lldiv, imaxdiv, imaxabs). */
#include "darwin.h"

typedef struct { int quot, rem; } div_result;
typedef struct { long quot, rem; } ldiv_result;
typedef struct { long long quot, rem; } lldiv_result;
typedef struct { long quot, rem; } imaxdiv_result;

div_result div(int, int);
ldiv_result ldiv(long, long);
lldiv_result lldiv(long long, long long);
imaxdiv_result imaxdiv(long, long);
long imaxabs(long);

int main(void) {
    div_result i = div(-29, 4);
    CHECK(i.quot == -7 && i.rem == -1);
    ldiv_result l = ldiv(10000000001L, 7);
    CHECK(l.quot == 1428571428L && l.rem == 5);
    lldiv_result ll = lldiv(1000000000000000001LL, 1000);
    CHECK(ll.quot == 1000000000000000LL && ll.rem == 1);
    imaxdiv_result im = imaxdiv(-1000000000000000003L, 1000L);
    CHECK(im.quot == -1000000000000000L && im.rem == -3L);
    CHECK(imaxabs(-9876543210123L) == 9876543210123L);
    puts("libc division ok");
    return 0;
}
