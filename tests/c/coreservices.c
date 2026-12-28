/* CoreServices from C: uniform types, name extensions, file references, handles, Gestalt. */
#include "darwin.h"

typedef const void *Ref;
typedef struct { unsigned char hidden[80]; } FSRef;
Ref CFStringCreateWithCString(Ref, const char *, unsigned);
unsigned char CFStringGetCString(Ref, char *, long, unsigned);
Ref CFDictionaryGetValue(Ref, Ref);
Ref CFURLCreateFromFSRef(Ref, const FSRef *);
unsigned char CFURLGetFSRef(Ref, FSRef *);
unsigned char UTTypeConformsTo(Ref, Ref), UTTypeIsDynamic(Ref);
Ref UTTypeCreatePreferredIdentifierForTag(Ref, Ref, Ref);
Ref UTTypeCopyPreferredTagWithClass(Ref, Ref);
Ref UTTypeCopyDeclaration(Ref);
extern Ref kUTTypeHTML, kUTTypeText, kUTTypeImage, kUTTypeTIFF, kUTTagClassFilenameExtension, kUTTypeIdentifierKey;
int LSGetExtensionInfo(unsigned long, const unsigned short *, unsigned long *);
int FSPathMakeRef(const char *, FSRef *, unsigned char *), FSRefMakePath(const FSRef *, char *, unsigned);
short FSGetCatalogInfo(const FSRef *, unsigned, void *, unsigned short *, void *, FSRef *);
short FSFindFolder(short, unsigned, unsigned char, FSRef *), FSCompareFSRefs(const FSRef *, const FSRef *);
short FSResolveAliasFile(FSRef *, unsigned char, unsigned char *, unsigned char *);
char **NewHandle(long);
void DisposeHandle(char **), SetHandleSize(char **, long);
long GetHandleSize(char **);
short PtrToHand(const void *, char ***, long), MemError(void), Gestalt(unsigned, int *);
const char *GetMacOSStatusErrorString(int);
char *strstr(const char *, const char *);
int rename(const char *, const char *), symlink(const char *, const char *), unlink(const char *), mkdir(const char *, unsigned short), rmdir(const char *), setenv(const char *, const char *, int);

static Ref str(const char *s) { return CFStringCreateWithCString(0, s, 0x08000100); }
static int is(Ref s, const char *want) {
    char got[256] = "";
    if (!s || !CFStringGetCString(s, got, sizeof got, 0x08000100) || strcmp(got, want)) {
        printf("got \"%s\", want \"%s\"\n", s ? got : "(null)", want);
        return 0;
    }
    return 1;
}

int main(void) {
    CHECK(is(kUTTypeHTML, "public.html") && UTTypeConformsTo(kUTTypeHTML, kUTTypeText) && !UTTypeConformsTo(kUTTypeHTML, kUTTypeImage));
    CHECK(is(UTTypeCreatePreferredIdentifierForTag(kUTTagClassFilenameExtension, str("TIFF"), 0), "public.tiff"));
    CHECK(is(UTTypeCopyPreferredTagWithClass(kUTTypeHTML, kUTTagClassFilenameExtension), "html"));
    Ref odd = UTTypeCreatePreferredIdentifierForTag(kUTTagClassFilenameExtension, str("aup3"), 0);
    CHECK(UTTypeIsDynamic(odd) && is(UTTypeCopyPreferredTagWithClass(odd, kUTTagClassFilenameExtension), "aup3"));
    Ref sound = UTTypeCreatePreferredIdentifierForTag(kUTTagClassFilenameExtension, str("aup3"), str("public.audio"));
    CHECK(UTTypeConformsTo(sound, str("public.audio")) && UTTypeConformsTo(sound, str("public.data")) && !UTTypeConformsTo(odd, str("public.audio")));
    CHECK(is(UTTypeCopyPreferredTagWithClass(sound, kUTTagClassFilenameExtension), "aup3"));
    CHECK(is(CFDictionaryGetValue(UTTypeCopyDeclaration(kUTTypeTIFF), kUTTypeIdentifierKey), "public.tiff"));

    unsigned long at = 0;
    CHECK(!LSGetExtensionInfo(8, (const unsigned short[]){'a', '.', 'b', '.', 'w', 'a', 'v', 'e'}, &at) && at == 4);
    CHECK(!LSGetExtensionInfo(3, (const unsigned short[]){'.', 'r', 'c'}, &at) && at == ~0ul);

    char path[1024];
    unsigned char dir = 0, aliased = 0;
    FSRef ref, again, found;
    unlink("/tmp/bitten-cs/link");
    mkdir("/tmp/bitten-cs", 0755);
    CHECK(!FSPathMakeRef("/tmp/bitten-cs/", &ref, &dir) && dir);
    CHECK(!FSRefMakePath(&ref, path, sizeof path) && strstr(path, "/tmp/bitten-cs"));
    CHECK(CFURLGetFSRef(CFURLCreateFromFSRef(0, &ref), &again) && !FSCompareFSRefs(&ref, &again));
    CHECK(FSPathMakeRef("/tmp/bitten-cs/none", &again, 0) == -43);
    CHECK(!symlink("/tmp/bitten-cs", "/tmp/bitten-cs/link") && !FSPathMakeRef("/tmp/bitten-cs/link", &again, 0));
    CHECK(FSCompareFSRefs(&ref, &again) && !FSResolveAliasFile(&again, 1, &dir, &aliased) && aliased && dir && !FSCompareFSRefs(&ref, &again));
    unlink("/tmp/bitten-cs/link");
    unsigned short name[256], info[74];
    CHECK(!FSGetCatalogInfo(&ref, 2, info, name, 0, &again) && (info[0] & 0x10)); /* a folder */
    CHECK(name[0] == 9 && name[1] == 'b' && name[9] == 's');
    CHECK(!FSRefMakePath(&again, path, sizeof path) && !strcmp(path + strlen(path) - 4, "/tmp"));
    /* A reference is to the file, not to whatever later has its name. */
    FSRef file;
    CHECK(!mkdir("/tmp/bitten-cs/a", 0755) && !FSPathMakeRef("/tmp/bitten-cs/a", &file, 0));
    CHECK(!rename("/tmp/bitten-cs/a", "/tmp/bitten-cs/b") && !mkdir("/tmp/bitten-cs/a", 0755));
    CHECK(FSRefMakePath(&file, path, sizeof path) == -43 && !CFURLCreateFromFSRef(0, &file));
    CHECK(!FSPathMakeRef("/tmp/bitten-cs/a", &again, 0) && FSCompareFSRefs(&file, &again));
    rmdir("/tmp/bitten-cs/a");
    rmdir("/tmp/bitten-cs/b");
    setenv("HOME", "/tmp/bitten-cs", 1);
    CHECK(!FSFindFolder(-32763, 'pref', 1, &found) && !FSRefMakePath(&found, path, sizeof path) && strstr(path, "/bitten-cs/Library/Preferences"));
    CHECK(FSFindFolder(-32763, 'none', 0, &found) == -120);
    rmdir("/tmp/bitten-cs/Library/Preferences");
    rmdir("/tmp/bitten-cs/Library");
    rmdir("/tmp/bitten-cs");

    char **h = NewHandle(4), **copy = 0;
    CHECK(h && *h && GetHandleSize(h) == 4);
    memcpy(*h, "abcd", 4);
    SetHandleSize(h, 5000);
    CHECK(!MemError() && GetHandleSize(h) == 5000 && !memcmp(*h, "abcd", 4));
    CHECK(!PtrToHand(*h, &copy, 4) && !memcmp(*copy, "abcd", 4));
    DisposeHandle(h);
    DisposeHandle(copy);

    int v = 0;
    CHECK(!Gestalt('sys1', &v) && v >= 11 && Gestalt('zzzz', &v) == -5551);
    CHECK(!strcmp(GetMacOSStatusErrorString(-43), "fnfErr"));
    puts("coreservices: ok");
    return 0;
}
