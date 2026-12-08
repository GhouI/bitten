#include "darwin.h"

extern char *demangle(const char *, char *, size_t *, int *) __asm__("___cxa_demangle");

int main(void) {
    int status = 99;
    size_t cap = 1;
    char *buf = malloc(cap);
    if (!buf) return 1;
    char *name = demangle("_ZN3foo3barEi", buf, &cap, &status);
    if (!name) {
        free(buf);
        return 2;
    }
    if (status || strcmp(name, "foo::bar(int)") || cap < strlen(name) + 1) {
        free(name);
        return 3;
    }
    free(name);
    name = demangle("_not_a_C++_name", NULL, NULL, &status);
    if (name || status != -2) return 4;
    return 0;
}
