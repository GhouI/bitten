/* CFURLEnumerator over a directory: its files, all below it, in either order. */
#include "darwin.h"

typedef const void *Ref;
int sprintf(char *, const char *, ...), mkdir(const char *, uint16_t), open(const char *, int, ...), close(int);
int unlink(const char *), rmdir(const char *);
char *strcpy(char *, const char *), *strrchr(const char *, int), *strstr(const char *, const char *), *mkdtemp(char *);
enum { O_WRONLY = 1, O_CREAT = 0x200 };
Ref CFURLCreateFromFileSystemRepresentation(Ref, const uint8_t *, long, uint8_t);
Ref CFURLEnumeratorCreateForDirectoryURL(Ref, Ref, unsigned long, Ref);
long CFURLEnumeratorGetNextURL(Ref, Ref *, Ref *), CFURLEnumeratorGetDescendentLevel(Ref);
void CFURLEnumeratorSkipDescendents(Ref), CFRelease(Ref);
uint8_t CFURLEnumeratorGetSourceDidChange(Ref), CFURLGetFileSystemRepresentation(Ref, uint8_t, uint8_t *, long);
uint8_t CFURLHasDirectoryPath(Ref), CFEqual(Ref, Ref);
Ref CFErrorGetDomain(Ref), CFErrorCopyUserInfo(Ref), CFDictionaryGetValue(Ref, Ref), CFURLGetBaseURL(Ref);
long CFErrorGetCode(Ref);
extern const Ref kCFErrorDomainCocoa, kCFErrorUnderlyingErrorKey, kCFErrorURLKey, kCFErrorFilePathKey;

enum { DESCEND = 1, NO_HIDDEN = 2, NO_PACKAGES = 8, PRE = 16, POST = 32, RELATIVE = 64 };

static char root[64];
static Ref start(const char *path, unsigned long options) {
    Ref url = CFURLCreateFromFileSystemRepresentation(NULL, (const uint8_t *)path, (long)strlen(path), 1);
    Ref e = CFURLEnumeratorCreateForDirectoryURL(NULL, url, options, NULL);
    CFRelease(url);
    CHECK(e != NULL && !CFURLEnumeratorGetSourceDidChange(e));
    return e;
}
/* What comes, as "level:name" with + after a directory in post order; in no
 * order within a directory, so each directory here holds one thing of a kind. */
static void walk(unsigned long options, const char *skip, char *out) {
    Ref e = start(root, options), url, error;
    long result;
    out[0] = 0;
    while ((result = CFURLEnumeratorGetNextURL(e, &url, &error)) != 2) {
        uint8_t path[1024];
        CHECK((result == 1 || result == 4) && !error && url);
        CHECK(CFURLGetFileSystemRepresentation(url, 1, path, sizeof path));
        const char *name = strrchr((char *)path, '/') + 1;
        CHECK((CFURLGetBaseURL(url) != NULL) == ((options & RELATIVE) != 0));
        sprintf(out + strlen(out), "%ld:%s%s%s ", CFURLEnumeratorGetDescendentLevel(e), name, CFURLHasDirectoryPath(url) ? "/" : "",
                result == 4 ? "+" : "");
        if (skip && !strcmp(name, skip)) CFURLEnumeratorSkipDescendents(e);
    }
    CHECK(url == NULL && CFURLEnumeratorGetNextURL(e, &url, NULL) == 2);
    CFRelease(e);
}
static void make(const char *name, int directory) {
    char path[128];
    sprintf(path, "%s/%s", root, name);
    if (directory) CHECK(!mkdir(path, 0755));
    else close(open(path, O_CREAT | O_WRONLY, 0644));
}

int main(void) {
    char out[512];
    strcpy(root, "/tmp/cfenumXXXXXX");
    CHECK(mkdtemp(root));
    make("a", 1);
    make("a/b.app", 1);
    make("a/b.app/c", 0);
    walk(0, NULL, out);
    CHECK(!strcmp(out, "1:a/ "));
    walk(DESCEND | PRE, NULL, out);
    CHECK(!strcmp(out, "1:a/ 2:b.app/ 3:c "));
    walk(DESCEND | POST, NULL, out);
    CHECK(!strcmp(out, "3:c 2:b.app/+ 1:a/+ "));
    walk(DESCEND | PRE | POST | RELATIVE, NULL, out);
    CHECK(!strcmp(out, "1:a/ 2:b.app/ 3:c 2:b.app/+ 1:a/+ "));
    walk(DESCEND | PRE | NO_PACKAGES, NULL, out);
    CHECK(!strcmp(out, "1:a/ 2:b.app/ "));
    walk(DESCEND | PRE, "a", out);
    CHECK(!strcmp(out, "1:a/ "));
    walk(PRE, "a", out);
    CHECK(!strcmp(out, "1:a/ "));
    make(".hidden", 0);
    walk(NO_HIDDEN, NULL, out);
    CHECK(!strcmp(out, "1:a/ "));
    walk(0, NULL, out);
    CHECK(strstr(out, "1:.hidden ") && strstr(out, "1:a/ "));

    /* what cannot be read says so, and is the end of it */
    Ref e = start("/tmp/no/such/place", 0), url, error;
    CHECK(CFURLEnumeratorGetNextURL(e, &url, &error) == 3 && !url && error);
    CHECK(CFEqual(CFErrorGetDomain(error), kCFErrorDomainCocoa) && CFErrorGetCode(error) == 260);
    Ref info = CFErrorCopyUserInfo(error);
    CHECK(CFErrorGetCode(CFDictionaryGetValue(info, kCFErrorUnderlyingErrorKey)) == 2);
    CHECK(CFDictionaryGetValue(info, kCFErrorURLKey) && CFDictionaryGetValue(info, kCFErrorFilePathKey));
    CFRelease(info);
    CFRelease(error);
    CHECK(CFURLEnumeratorGetNextURL(e, &url, &error) == 2);
    CFRelease(e);

    sprintf(out, "%s/a/b.app/c", root); unlink(out);
    sprintf(out, "%s/a/b.app", root); rmdir(out);
    sprintf(out, "%s/a", root); rmdir(out);
    sprintf(out, "%s/.hidden", root); unlink(out);
    rmdir(root);
    printf("cfurl enumerator: ok\n");
    return 0;
}
