/* Launch Services by file reference: one item's attributes, applications for a
 * URL or MIME type, and opening several items at once. */
#include "darwin.h"

typedef const void *Ref;
typedef struct { unsigned char hidden[80]; } FSRef;
struct spec { const FSRef *app; unsigned long count; const FSRef *items; const void *params; unsigned flags; void *async; };
Ref CFStringCreateWithCString(Ref, const char *, unsigned), CFDictionaryGetValue(Ref, Ref), CFArrayCreate(Ref, Ref *, long, Ref);
unsigned char CFStringGetCString(Ref, char *, long, unsigned), CFBooleanGetValue(Ref);
long CFDictionaryGetCount(Ref);
int FSPathMakeRef(const char *, FSRef *, unsigned char *);
int LSCopyItemAttribute(const FSRef *, unsigned, Ref, Ref *), LSCopyItemAttributes(const FSRef *, unsigned, Ref, Ref *);
int LSCopyApplicationForMIMEType(Ref, unsigned, Ref *), LSOpenFromRefSpec(const struct spec *, FSRef *);
Ref LSCopyApplicationURLsForURL(Ref, unsigned);
extern Ref kLSItemContentType, kLSItemExtension, kLSItemDisplayName, kLSItemIsInvisible, kLSItemFileType;
extern const char kCFTypeArrayCallBacks[];
int unlink(const char *), open(const char *, int, ...), close(int);

static int is(Ref s, const char *want) {
    char got[256] = "";
    if (s && CFStringGetCString(s, got, sizeof got, 0x08000100) && !strcmp(got, want)) return 1;
    printf("got \"%s\", want \"%s\"\n", s ? got : "(null)", want);
    return 0;
}

int main(void) {
    const char *path = "/tmp/bitten-launch.txt";
    FSRef ref, none = {{0}};
    Ref value = 0;
    close(open(path, 0x201, 0644));
    CHECK(!FSPathMakeRef(path, &ref, 0));
    CHECK(!LSCopyItemAttribute(&ref, ~0u, kLSItemContentType, &value) && is(value, "public.plain-text"));
    CHECK(!LSCopyItemAttribute(&ref, ~0u, kLSItemExtension, &value) && is(value, "txt"));
    CHECK(!LSCopyItemAttribute(&ref, ~0u, kLSItemDisplayName, &value) && is(value, "bitten-launch.txt"));
    CHECK(!LSCopyItemAttribute(&ref, ~0u, kLSItemIsInvisible, &value) && !CFBooleanGetValue(value));
    CHECK(LSCopyItemAttribute(&ref, ~0u, kLSItemFileType, &value) == -10662 && !value);
    CHECK(LSCopyItemAttribute(&none, ~0u, kLSItemExtension, &value) == -43 && LSCopyItemAttribute(&ref, ~0u, 0, &value) == -50);
    Ref names[] = {kLSItemExtension, kLSItemFileType};
    CHECK(!LSCopyItemAttributes(&ref, ~0u, CFArrayCreate(0, names, 2, kCFTypeArrayCallBacks), &value));
    CHECK(CFDictionaryGetCount(value) == 1 && is(CFDictionaryGetValue(value, kLSItemExtension), "txt"));

    CHECK(LSCopyApplicationForMIMEType(CFStringCreateWithCString(0, "text/x-none", 0x08000100), ~0u, &value) == -10814 && !value);
    CHECK(LSCopyApplicationForMIMEType(0, ~0u, &value) == -50 && !LSCopyApplicationURLsForURL(0, ~0u));
    struct spec missing = {0, 1, &none, 0, 0, 0}, empty = {0};
    CHECK(LSOpenFromRefSpec(&missing, 0) == -43 && LSOpenFromRefSpec(&empty, 0) == -50 && LSOpenFromRefSpec(0, 0) == -50);
    unlink(path);
    puts("launch services: ok");
    return 0;
}
