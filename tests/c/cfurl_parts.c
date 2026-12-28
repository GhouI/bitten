/* CoreFoundation URL components, percent escapes, and URLs from bytes. */
#include "darwin.h"

typedef long CFIndex;
typedef const void *CFRef;
enum { UTF8 = 0x08000100 };

CFRef CFStringCreateWithCString(CFRef, const char *, unsigned);
unsigned char CFStringGetCString(CFRef, char *, CFIndex, unsigned);
CFRef CFURLCreateWithBytes(CFRef, const uint8_t *, CFIndex, unsigned, CFRef);
CFRef CFURLCreateData(CFRef, CFRef, unsigned, unsigned char);
CFIndex CFDataGetLength(CFRef);
CFRef CFURLGetString(CFRef);
unsigned char CFURLCanBeDecomposed(CFRef);
CFRef CFURLCopyScheme(CFRef);
CFRef CFURLCopyNetLocation(CFRef);
CFRef CFURLCopyHostName(CFRef);
int CFURLGetPortNumber(CFRef);
CFRef CFURLCopyUserName(CFRef);
CFRef CFURLCopyPassword(CFRef);
CFRef CFURLCopyPath(CFRef);
CFRef CFURLCopyStrictPath(CFRef, unsigned char *);
unsigned char CFURLHasDirectoryPath(CFRef);
CFRef CFURLCopyResourceSpecifier(CFRef);
CFRef CFURLCopyQueryString(CFRef, CFRef);
CFRef CFURLCopyFragment(CFRef, CFRef);
CFRef CFURLCopyPathExtension(CFRef);
CFRef CFURLCreateCopyDeletingPathExtension(CFRef, CFRef);
CFRef CFURLCreateCopyAppendingPathExtension(CFRef, CFRef, CFRef);
CFRef CFURLCreateStringByAddingPercentEscapes(CFRef, CFRef, CFRef, CFRef, unsigned);
CFRef CFURLCreateStringByReplacingPercentEscapes(CFRef, CFRef, CFRef);

static CFRef str(const char *s) { return CFStringCreateWithCString(0, s, UTF8); }
static CFRef url(const char *s) { return CFURLCreateWithBytes(0, (const uint8_t *)s, (CFIndex)strlen(s), UTF8, 0); }
static int is(CFRef s, const char *want) {
    char got[256] = "";
    if (!s || !CFStringGetCString(s, got, sizeof got, UTF8) || strcmp(got, want)) {
        printf("got \"%s\", want \"%s\"\n", s ? got : "(null)", want);
        return 0;
    }
    return 1;
}

int main(void) {
    CFRef none = str("");
    CFRef u = url("https://me:p%40ss@example.com:8080/a%20b/file.tar.gz?q=1%262#end");
    CHECK(u && CFURLCanBeDecomposed(u));
    CHECK(is(CFURLCopyScheme(u), "https"));
    CHECK(is(CFURLCopyNetLocation(u), "me:p%40ss@example.com:8080"));
    CHECK(is(CFURLCopyHostName(u), "example.com"));
    CHECK(CFURLGetPortNumber(u) == 8080);
    CHECK(is(CFURLCopyUserName(u), "me") && is(CFURLCopyPassword(u), "p@ss"));
    CHECK(is(CFURLCopyPath(u), "/a%20b/file.tar.gz"));
    unsigned char absolute = 0;
    CHECK(is(CFURLCopyStrictPath(u, &absolute), "a%20b/file.tar.gz") && absolute);
    CHECK(!CFURLHasDirectoryPath(u));
    CHECK(is(CFURLCopyQueryString(u, 0), "q=1%262") && is(CFURLCopyQueryString(u, none), "q=1&2"));
    CHECK(is(CFURLCopyFragment(u, 0), "end"));
    CHECK(is(CFURLCopyResourceSpecifier(u), "?q=1%262#end"));
    CHECK(is(CFURLCopyPathExtension(u), "gz"));
    CHECK(is(CFURLGetString(CFURLCreateCopyDeletingPathExtension(0, u)),
             "https://me:p%40ss@example.com:8080/a%20b/file.tar?q=1%262#end"));
    CHECK(is(CFURLGetString(CFURLCreateCopyAppendingPathExtension(0, url("file:///tmp/dir/"), str("app"))), "file:///tmp/dir.app/"));
    CHECK(CFDataGetLength(CFURLCreateData(0, url("http://a/"), UTF8, 1)) == 9);

    CFRef six = url("http://[::1]:99/");
    CHECK(is(CFURLCopyHostName(six), "::1") && CFURLGetPortNumber(six) == 99 && CFURLHasDirectoryPath(six));
    CFRef bare = url("http://host");
    CHECK(CFURLGetPortNumber(bare) == -1 && !CFURLCopyUserName(bare) && !CFURLCopyQueryString(bare, 0));
    CFRef mail = url("mailto:a@b.c");
    CHECK(!CFURLCanBeDecomposed(mail) && !CFURLCopyPath(mail) && is(CFURLCopyResourceSpecifier(mail), "a@b.c"));

    CFRef raw = str("a b/\xc3\xa9&c#%");
    CHECK(is(CFURLCreateStringByAddingPercentEscapes(0, raw, 0, 0, UTF8), "a%20b/%C3%A9&c%23%25"));
    CHECK(is(CFURLCreateStringByAddingPercentEscapes(0, raw, str("#"), str("&/"), UTF8), "a%20b%2F%C3%A9%26c#%25"));
    CFRef esc = str("a%20b%2F%C3%A9%");
    CHECK(is(CFURLCreateStringByReplacingPercentEscapes(0, esc, none), "a b/\xc3\xa9%"));
    CHECK(is(CFURLCreateStringByReplacingPercentEscapes(0, esc, str("/")), "a b%2F\xc3\xa9%"));
    CHECK(is(CFURLCreateStringByReplacingPercentEscapes(0, esc, 0), "a%20b%2F%C3%A9%"));
    puts("cfurl parts: ok");
    return 0;
}
