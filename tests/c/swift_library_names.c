/* Conformances programs link by name whose names do not say that they also
 * cover types that cannot be copied. */
#include "darwin.h"


void *dlopen(const char *, int);
void *dlsym(void *, const char *);

int main(void) {
    static const char *const names[] = {"$sxSgs23ExpressibleByNilLiteralsMc", "$sxSgSQsSQRzlMc"};
    if (!dlopen("/usr/lib/swift/libswiftCore.dylib", 2)) { puts("swift_library_names skipped, no library"); return 0; }
    for (int i = 0; i < 2; i++) CHECK(dlsym((void *)-2l, names[i]));
    puts("swift_library_names ok");
    return 0;
}
