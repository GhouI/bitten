#include "darwin.h"
typedef __WCHAR_TYPE__ Wide;

Wide *wcsncpy(Wide *, const Wide *, size_t);
Wide *wcsdup(const Wide *);
Wide *wcschr(const Wide *, Wide);
int wcscasecmp(const Wide *, const Wide *);
double wcstod(const Wide *, Wide **);
unsigned long wcstoul(const Wide *, Wide **, int);

int main(void) {
    Wide buffer[5] = {1, 2, 3, 4, 5};
    CHECK(wcsncpy(buffer, L"Åx", 4) == buffer);
    CHECK(buffer[0] == 0xc5 && buffer[1] == 'x' && !buffer[2] && !buffer[3] && buffer[4] == 5);
    Wide *duplicate = wcsdup(buffer);
    CHECK(duplicate && wcschr(duplicate, L'x') == duplicate + 1);
    free(duplicate);
    CHECK(wcscasecmp(L"WAV", L"wav") == 0);
    Wide *end;
    CHECK(wcstod(L"12.5x", &end) == 12.5 && *end == L'x');
    CHECK(wcstoul(L"ff!", &end, 16) == 255 && *end == L'!');
    puts("wide libc routines ok");
    return 0;
}
