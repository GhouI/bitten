/* CoreServices and Carbon with things to show for it: Apple event records and
 * events sent home, Carbon events and handlers, forks, listings, aliases and
 * copies of files, components, shared lists, host names, text markers. */
#include "darwin.h"

int getpid(void), open(const char *, int, ...), close(int), mkdir(const char *, unsigned short), access(const char *, int), unlink(const char *), rename(const char *, const char *), system(const char *);
ssize_t write(int, const void *, size_t);
char *mkdtemp(char *), *strrchr(const char *, int);
int setenv(const char *, const char *, int);
enum { F_OK = 0, O_WRONLY = 1, O_CREAT = 0x200, O_TRUNC = 0x400 };

typedef const void *CFRef;
typedef long CFIndex;
typedef short OSErr;
typedef int OSStatus;
#define FOUR(s) ((uint32_t)(s)[0] << 24 | (uint32_t)(s)[1] << 16 | (uint32_t)(s)[2] << 8 | (uint32_t)(s)[3])
CFRef __CFStringMakeConstantString(const char *);
#define S(s) __CFStringMakeConstantString(s)
void CFRelease(CFRef);
unsigned char CFEqual(CFRef, CFRef), CFStringGetCString(CFRef, char *, CFIndex, unsigned);
CFIndex CFArrayGetCount(CFRef), CFDataGetLength(CFRef);
CFRef CFArrayGetValueAtIndex(CFRef, CFIndex), CFURLCreateFromFileSystemRepresentation(CFRef, const char *, CFIndex, unsigned char), CFURLGetString(CFRef);
const unsigned char *CFDataGetBytePtr(CFRef);
CFRef CFDataCreate(CFRef, const void *, CFIndex), CFDictionaryCreate(CFRef, const void **, const void **, CFIndex, const void *, const void *);
CFRef CFDictionaryGetValue(CFRef, CFRef);
extern const char kCFTypeDictionaryKeyCallBacks, kCFTypeDictionaryValueCallBacks;
extern const CFRef kCFBooleanTrue;

/* ---- Apple events ---- */

#pragma pack(push, 2)
typedef struct { uint32_t type; void *data; } AEDesc;
#pragma pack(pop)
OSErr AECreateDesc(uint32_t, const void *, CFIndex, AEDesc *), AEDisposeDesc(AEDesc *), AEDuplicateDesc(const AEDesc *, AEDesc *);
OSErr AECoerceDesc(const AEDesc *, uint32_t, AEDesc *), AEGetDescData(const AEDesc *, void *, CFIndex);
CFIndex AEGetDescDataSize(const AEDesc *);
OSErr AECreateList(const void *, CFIndex, unsigned char, AEDesc *), AECountItems(const AEDesc *, long *);
OSErr AEPutPtr(AEDesc *, long, uint32_t, const void *, CFIndex), AEPutDesc(AEDesc *, long, const AEDesc *);
OSErr AEGetNthPtr(const AEDesc *, long, uint32_t, uint32_t *, uint32_t *, void *, CFIndex, CFIndex *);
OSErr AEGetNthDesc(const AEDesc *, long, uint32_t, uint32_t *, AEDesc *);
OSErr AECreateAppleEvent(uint32_t, uint32_t, const AEDesc *, short, int, AEDesc *);
OSErr AEPutParamPtr(AEDesc *, uint32_t, uint32_t, const void *, CFIndex), AEPutParamDesc(AEDesc *, uint32_t, const AEDesc *);
OSErr AEGetParamPtr(const AEDesc *, uint32_t, uint32_t, uint32_t *, void *, CFIndex, CFIndex *), AEGetParamDesc(const AEDesc *, uint32_t, uint32_t, AEDesc *);
OSErr AEGetAttributePtr(const AEDesc *, uint32_t, uint32_t, uint32_t *, void *, CFIndex, CFIndex *);
OSErr AEInstallEventHandler(uint32_t, uint32_t, void *, void *, unsigned char), AERemoveEventHandler(uint32_t, uint32_t, void *, unsigned char);
OSErr AESend(const AEDesc *, AEDesc *, int, short, int, void *, void *);
OSStatus AESendMessage(const AEDesc *, AEDesc *, int, long);
void *AEStreamCreateEvent(uint32_t, uint32_t, uint32_t, const void *, CFIndex, short, int);
OSStatus AEStreamWriteKeyDesc(void *, uint32_t, uint32_t, const void *, CFIndex), AEStreamClose(void *, AEDesc *);

static int handled;
static OSErr on_event(const AEDesc *event, AEDesc *reply, void *context) {
    int n = 0;
    handled++;
    if (AEGetParamPtr(event, FOUR("numb"), FOUR("long"), NULL, &n, 4, NULL)) return -1701;
    n = n * 2 + *(int *)context;
    AEPutParamPtr(reply, FOUR("----"), FOUR("long"), &n, 4);
    return n > 100 ? -50 : 0;
}
static void apple_events(void) {
    AEDesc text, number, list, again, target, event, reply;
    int n = 0;
    double d = 0;
    long count = 0;
    uint32_t type = 0, key = 0;
    CFIndex size = 0;
    char out[32] = "";
    CHECK(AECreateDesc(FOUR("TEXT"), "42", 2, &text) == 0);
    CHECK(AECoerceDesc(&text, FOUR("long"), &number) == 0 && number.type == FOUR("long") && AEGetDescDataSize(&number) == 4);
    CHECK(AEGetDescData(&number, &n, 4) == 0 && n == 42);
    AEDisposeDesc(&number);
    CHECK(AECoerceDesc(&text, FOUR("doub"), &number) == 0 && AEGetDescData(&number, &d, 8) == 0 && d == 42);
    AEDisposeDesc(&number);
    CHECK(AECoerceDesc(&text, FOUR("reco"), &number) == -1700 && number.type == FOUR("null"));

    CHECK(AECreateList(NULL, 0, 0, &list) == 0);
    n = 7;
    CHECK(AEPutPtr(&list, 0, FOUR("long"), &n, 4) == 0 && AEPutDesc(&list, 0, &text) == 0 && AEPutPtr(&list, 9, FOUR("long"), &n, 4) == -1719);
    CHECK(AEDuplicateDesc(&list, &again) == 0 && AEDisposeDesc(&list) == 0);
    CHECK(AECountItems(&again, &count) == 0 && count == 2);
    CHECK(AEGetNthPtr(&again, 1, FOUR("utf8"), &key, &type, out, sizeof out, &size) == 0 && size == 1 && out[0] == '7' && type == FOUR("utf8"));
    CHECK(AEGetNthPtr(&again, 2, FOUR("****"), NULL, &type, out, sizeof out, &size) == 0 && type == FOUR("TEXT") && !memcmp(out, "42", 2));
    CHECK(AEGetNthDesc(&again, 3, FOUR("****"), &key, &number) == -1701);

    int pid = getpid(), context = 5, sent = 10;
    CHECK(AECreateDesc(FOUR("kpid"), &pid, 4, &target) == 0);
    CHECK(AECreateAppleEvent(FOUR("Test"), FOUR("Doub"), &target, -1, 0, &event) == 0);
    CHECK(AEPutParamPtr(&event, FOUR("numb"), FOUR("long"), &sent, 4) == 0 && AEPutParamDesc(&event, FOUR("list"), &again) == 0);
    CHECK(AEGetAttributePtr(&event, FOUR("evid"), FOUR("type"), NULL, &type, 4, NULL) == 0 && type == FOUR("Doub"));
    CHECK(AEGetParamDesc(&event, FOUR("list"), FOUR("list"), &list) == 0 && AECountItems(&list, &count) == 0 && count == 2);
    CHECK(AEGetParamPtr(&event, FOUR("none"), FOUR("long"), NULL, &n, 4, NULL) == -1701);
    CHECK(AESend(&event, &reply, 3, 0, -1, NULL, NULL) == -1708);
    AEDisposeDesc(&reply);
    CHECK(AEInstallEventHandler(FOUR("Test"), FOUR("Doub"), (void *)on_event, &context, 0) == 0);
    CHECK(AESend(&event, &reply, 3, 0, -1, NULL, NULL) == 0 && handled == 1);
    CHECK(AEGetParamPtr(&reply, FOUR("----"), FOUR("long"), NULL, &n, 4, NULL) == 0 && n == 25);
    CHECK(AEGetParamPtr(&reply, FOUR("errn"), FOUR("long"), NULL, &n, 4, NULL) == -1701);
    AEDisposeDesc(&reply);
    sent = 100;
    AEPutParamPtr(&event, FOUR("numb"), FOUR("long"), &sent, 4);
    CHECK(AESendMessage(&event, &reply, 3, -1) == 0 && AEGetParamPtr(&reply, FOUR("errn"), FOUR("long"), NULL, &n, 4, NULL) == 0 && n == -50);
    AEDisposeDesc(&reply);
    AEDisposeDesc(&event);

    void *s = AEStreamCreateEvent(FOUR("Test"), FOUR("Doub"), FOUR("kpid"), &pid, 4, -1, 0);
    CHECK(s && AEStreamWriteKeyDesc(s, FOUR("numb"), FOUR("long"), &context, 4) == 0 && AEStreamClose(s, &event) == 0);
    CHECK(AESendMessage(&event, NULL, 1, -1) == 0 && handled == 3);
    AEDisposeDesc(&event);
    CHECK(AERemoveEventHandler(FOUR("Test"), FOUR("Doub"), (void *)on_event, 0) == 0 && AERemoveEventHandler(FOUR("Test"), FOUR("Doub"), NULL, 0) == -1717);
    pid = 1;
    CHECK(AECreateAppleEvent(FOUR("Test"), FOUR("Doub"), NULL, -1, 0, &event) == 0 && AESendMessage(&event, NULL, 1, -1) == -1716);
    AEDisposeDesc(&event);
    s = AEStreamCreateEvent(FOUR("aevt"), FOUR("quit"), FOUR("kpid"), &pid, 4, -1, 0);
    CHECK(AEStreamClose(s, &event) == 0 && AESendMessage(&event, NULL, 1, -1) == -600);
    AEDisposeDesc(&event), AEDisposeDesc(&target), AEDisposeDesc(&again), AEDisposeDesc(&list), AEDisposeDesc(&text);
}

/* ---- Carbon events ---- */

typedef struct { uint32_t class, kind; } EventTypeSpec;
OSStatus CreateEvent(CFRef, uint32_t, uint32_t, double, uint32_t, void **), PostEventToQueue(void *, void *, short), SetEventTime(void *, double);
OSStatus SetEventParameter(void *, uint32_t, uint32_t, unsigned long, const void *);
OSStatus GetEventParameter(void *, uint32_t, uint32_t, uint32_t *, unsigned long, unsigned long *, void *);
OSStatus ReceiveNextEvent(unsigned long, const EventTypeSpec *, double, unsigned char, void **);
OSStatus SendEventToEventTarget(void *, void *), SendEventToEventTargetWithOptions(void *, void *, uint32_t), CallNextEventHandler(void *, void *);
OSStatus InstallEventHandler(void *, void *, unsigned long, const EventTypeSpec *, void *, void **), RemoveEventHandler(void *);
void *GetMainEventQueue(void), *GetApplicationEventTarget(void), *GetEventMonitorTarget(void), *GetEventDispatcherTarget(void), *CopyEvent(void *), *RetainEvent(void *), *GetCurrentEvent(void);
void ReleaseEvent(void *);
uint32_t GetEventKind(void *), GetEventRetainCount(void *);
double GetEventTime(void *);
OSStatus AEProcessEvent(void *);

static int order;
static OSStatus first(void *next, void *event, void *user) {
    order = order * 10 + 1;
    CHECK(GetCurrentEvent() == event);
    return CallNextEventHandler(next, event);
}
static OSStatus second(void *next, void *event, void *user) {
    order = order * 10 + 2;
    *(uint32_t *)user = GetEventKind(event);
    return 0;
}
static void carbon_events(void) {
    void *a, *b, *got, *h1, *h2;
    int n = 77, out = 0;
    unsigned long size = 0;
    uint32_t type = 0, seen = 0;
    EventTypeSpec three = {FOUR("Mine"), 3};
    CHECK(CreateEvent(NULL, FOUR("Mine"), 3, 0, 0, &a) == 0 && CreateEvent(NULL, FOUR("Mine"), 4, 1.5, 0, &b) == 0);
    CHECK(GetEventTime(a) > 0 && GetEventTime(b) == 1.5 && SetEventTime(b, 2.5) == 0 && GetEventTime(b) == 2.5);
    CHECK(SetEventParameter(a, FOUR("numb"), FOUR("long"), 4, &n) == 0);
    CHECK(GetEventParameter(a, FOUR("numb"), FOUR("long"), &type, 4, &size, &out) == 0 && out == 77 && size == 4 && type == FOUR("long"));
    CHECK(GetEventParameter(a, FOUR("numb"), FOUR("TEXT"), NULL, 4, NULL, &out) == -9870);
    void *copy = CopyEvent(a);
    CHECK(copy != a && GetEventParameter(copy, FOUR("numb"), FOUR("****"), NULL, 4, NULL, &out) == 0);
    ReleaseEvent(copy);
    CHECK(ReceiveNextEvent(0, NULL, 0, 1, &got) == -9875);
    CHECK(PostEventToQueue(GetMainEventQueue(), a, 1) == 0 && PostEventToQueue(GetMainEventQueue(), b, 2) == 0 && PostEventToQueue(GetMainEventQueue(), b, 2) == -9860);
    CHECK(ReceiveNextEvent(1, &three, 0, 1, &got) == 0 && got == a);
    ReleaseEvent(got);
    CHECK(ReceiveNextEvent(0, NULL, 0.01, 0, &got) == 0 && got == b && ReceiveNextEvent(0, NULL, 0, 1, &got) == 0 && got == b);
    ReleaseEvent(got);
    CHECK(GetEventRetainCount(a) == 1 && RetainEvent(a) == a && GetEventRetainCount(a) == 2);
    ReleaseEvent(a);
    void *app = GetApplicationEventTarget();
    CHECK(SendEventToEventTarget(a, app) == -9874);
    CHECK(InstallEventHandler(app, (void *)second, 1, &three, &seen, &h2) == 0 && InstallEventHandler(app, (void *)first, 1, &three, NULL, &h1) == 0);
    CHECK(SendEventToEventTarget(a, app) == 0 && order == 12 && seen == 3 && GetCurrentEvent() == NULL);
    CHECK(SendEventToEventTargetWithOptions(b, app, 0) == -9874);
    CHECK(RemoveEventHandler(h2) == 0 && SendEventToEventTarget(a, GetEventDispatcherTarget()) == -9874 && order == 121);
    CHECK(RemoveEventHandler(h1) == 0 && GetEventMonitorTarget() != app && AEProcessEvent(a) == -1708);
    ReleaseEvent(a), ReleaseEvent(b);
}

/* ---- files ---- */

typedef struct { uint8_t opaque[80]; } FSRef;
typedef struct { uint16_t length, unicode[255]; } HFSUniStr255;
OSStatus FSPathMakeRef(const char *, FSRef *, unsigned char *), FSRefMakePath(const FSRef *, char *, uint32_t);
OSErr FSGetDataForkName(HFSUniStr255 *), FSOpenFork(const FSRef *, unsigned long, const uint16_t *, signed char, int *), FSCloseFork(int);
OSErr FSReadFork(int, uint16_t, int64_t, unsigned long, void *, unsigned long *), FSGetForkSize(int, int64_t *), FSGetForkPosition(int, int64_t *), FSSetForkPosition(int, uint16_t, int64_t);
OSErr FSOpenIterator(const FSRef *, uint32_t, void **), FSCloseIterator(void *);
OSErr FSGetCatalogInfoBulk(void *, unsigned long, unsigned long *, unsigned char *, uint32_t, void *, FSRef *, void *, HFSUniStr255 *);
OSErr FSNewAlias(const FSRef *, const FSRef *, void **), PBMakeFSRefUnicodeSync(void *);
OSStatus FSCopyAliasInfo(void *, HFSUniStr255 *, HFSUniStr255 *, CFRef *, uint32_t *, void *), FSCopyObjectSync(const FSRef *, const FSRef *, CFRef, FSRef *, uint32_t), FSEjectVolumeSync(short, uint32_t, int *);
OSErr FSResolveAlias(const FSRef *, void *, FSRef *, unsigned char *), FSCompareFSRefs(const FSRef *, const FSRef *);
void DisposeHandle(void *);

static void write_file(const char *path, const char *text) {
    int fd = open(path, O_WRONLY | O_CREAT | O_TRUNC, 0644);
    CHECK(fd >= 0 && write(fd, text, strlen(text)) == (ssize_t)strlen(text) && close(fd) == 0);
}
static void files(void) {
    char dir[] = "/tmp/bitten-files-XXXXXX", path[256], back[1024], *top;
    CHECK((top = mkdtemp(dir)) != NULL);
    snprintf(path, sizeof path, "%s/in", top), mkdir(path, 0755);
    snprintf(path, sizeof path, "%s/in/sub", top), mkdir(path, 0755);
    snprintf(path, sizeof path, "%s/in/sub/b.txt", top), write_file(path, "deep");
    snprintf(path, sizeof path, "%s/in/a.txt", top), write_file(path, "0123456789");
    FSRef folder, file, made, refs[4];
    CHECK(FSPathMakeRef(path, &file, NULL) == 0);
    snprintf(path, sizeof path, "%s/in", top);
    CHECK(FSPathMakeRef(path, &folder, NULL) == 0);

    HFSUniStr255 name = {9, {0}}, names[4], volume;
    int fork = 0;
    int64_t at = 0;
    unsigned long n = 0;
    char bytes[16] = "";
    CHECK(FSGetDataForkName(&name) == 0 && name.length == 0);
    CHECK(FSOpenFork(&file, name.length, name.unicode, 1, &fork) == 0 && fork > 0);
    CHECK(FSGetForkSize(fork, &at) == 0 && at == 10);
    CHECK(FSReadFork(fork, 1, 4, 3, bytes, &n) == 0 && n == 3 && !memcmp(bytes, "456", 3));
    CHECK(FSReadFork(fork, 0, 0, 2, bytes, &n) == 0 && !memcmp(bytes, "78", 2) && FSGetForkPosition(fork, &at) == 0 && at == 9);
    CHECK(FSSetForkPosition(fork, 2, -4) == 0 && FSReadFork(fork, 0, 0, 16, bytes, &n) == -39 && n == 4 && !memcmp(bytes, "6789", 4));
    CHECK(FSCloseFork(fork) == 0 && FSCloseFork(fork) == -1404 && FSOpenFork(&folder, 0, NULL, 1, &fork) == -1302);

    void *iterator;
    int found = 0;
    CHECK(FSOpenIterator(&file, 0, &iterator) == -1407 && FSOpenIterator(&folder, 0, &iterator) == 0);
    CHECK(FSGetCatalogInfoBulk(iterator, 4, &n, NULL, 0, NULL, refs, NULL, names) == -1417 && n == 2);
    for (unsigned long i = 0; i < n; i++) if (FSCompareFSRefs(&refs[i], &file) == 0) found += names[i].length == 5 && names[i].unicode[0] == 'a';
    CHECK(found == 1 && FSGetCatalogInfoBulk(iterator, 4, &n, NULL, 0, NULL, refs, NULL, names) == -1417 && n == 0 && FSCloseIterator(iterator) == 0);
    CHECK(FSOpenIterator(&folder, 1, &iterator) == 0 && FSGetCatalogInfoBulk(iterator, 3, &n, NULL, 0, NULL, NULL, NULL, NULL) == 0 && n == 3 && FSCloseIterator(iterator) == 0);

    /* FSRefParam: ref at 44, name's length at 64, name at 72, new reference at 100 */
    uint8_t block[120] = {0};
    const void *from = &folder, *to = &made, *letters = (const uint16_t[]){'a', '.', 't', 'x', 't'};
    unsigned long length = 5;
    memcpy(block + 44, &from, 8), memcpy(block + 64, &length, 8), memcpy(block + 72, &letters, 8), memcpy(block + 100, &to, 8);
    CHECK(PBMakeFSRefUnicodeSync(block) == 0 && FSCompareFSRefs(&made, &file) == 0);
    length = 4, memcpy(block + 64, &length, 8);
    CHECK(PBMakeFSRefUnicodeSync(block) == -43);

    void *alias;
    CFRef where = NULL;
    uint32_t which = 0;
    uint8_t info[48];
    unsigned char changed = 1;
    CHECK(FSNewAlias(NULL, &file, &alias) == 0 && FSCopyAliasInfo(alias, &name, &volume, &where, &which, info) == 0);
    FSRefMakePath(&file, path, sizeof path);
    CHECK(name.length == 5 && volume.length > 0 && which == 8 && !info[40] && CFStringGetCString(where, back, sizeof back, 0x08000100) && !strcmp(back, path));
    CHECK(FSResolveAlias(NULL, alias, &made, &changed) == 0 && !changed && FSCompareFSRefs(&made, &file) == 0);
    CFRelease(where), DisposeHandle(alias);

    FSRef outside;
    CHECK(FSPathMakeRef(top, &outside, NULL) == 0);
    CHECK(FSCopyObjectSync(&folder, &outside, S("copy"), &made, 0) == 0 && FSRefMakePath(&made, back, sizeof back) == 0 && !strcmp(strrchr(back, '/'), "/copy"));
    snprintf(path, sizeof path, "%s/copy/sub/b.txt", top);
    CHECK(access(path, F_OK) == 0 && FSCopyObjectSync(&folder, &outside, S("copy"), NULL, 0) == -48);
    unlink(path);
    CHECK(FSCopyObjectSync(&folder, &outside, S("copy"), NULL, 1) == 0 && access(path, F_OK) == 0);
    CHECK(FSCopyObjectSync(&folder, &folder, NULL, NULL, 0) == -50);
    int who = 1;
    CHECK(FSEjectVolumeSync(-100, 0, &who) == -47 && who == 0 && FSEjectVolumeSync(5, 0, NULL) == -35);
    snprintf(path, sizeof path, "%s/away", top), snprintf(back, sizeof back, "%s/in", top);
    CHECK(rename(back, path) == 0);
    snprintf(back, sizeof back, "rm -rf %s", top);
    system(back);
}

/* ---- components, lists, hosts, markers, processes ---- */

void *FindNextComponent(void *, const uint32_t *), *OpenDefaultComponent(uint32_t, uint32_t), **NewHandle(long);
OSErr GetComponentInfo(void *, uint32_t *, void *, void *, void *), OpenAComponent(void *, void **), CloseComponent(void *);
extern CFRef kLSSharedFileListFavoriteItems, kLSSharedFileListItemBeforeFirst, kLSSharedFileListItemLast, kLSSharedFileListLoginItemHidden, kCFStreamSSLPeerName;
CFRef LSSharedFileListCreate(CFRef, CFRef, CFRef), LSSharedFileListCopySnapshot(CFRef, uint32_t *), LSSharedFileListItemCopyProperty(CFRef, CFRef), LSSharedFileListItemCopyDisplayName(CFRef);
CFRef LSSharedFileListInsertItemURL(CFRef, CFRef, CFRef, void *, CFRef, CFRef, CFRef);
OSStatus LSSharedFileListItemRemove(CFRef, CFRef), LSSharedFileListItemResolve(CFRef, uint32_t, CFRef *, FSRef *), LSSharedFileListRemoveAllItems(CFRef);
CFRef CFHostCreateWithName(CFRef, CFRef), CFHostGetAddressing(CFRef, unsigned char *);
unsigned char CFHostStartInfoResolution(CFRef, int, void *);
CFRef AXTextMarkerCreate(CFRef, const void *, CFIndex), AXTextMarkerRangeCreate(CFRef, CFRef, CFRef), AXTextMarkerRangeCopyStartMarker(CFRef), AXTextMarkerRangeCopyEndMarker(CFRef);
const unsigned char *AXTextMarkerGetBytePtr(CFRef);
CFIndex AXTextMarkerGetLength(CFRef);
unsigned long AXTextMarkerGetTypeID(void), AXTextMarkerRangeGetTypeID(void), CFGetTypeID(CFRef);
OSErr GetNextProcess(uint32_t *);
CFRef ProcessInformationCopyDictionary(const uint32_t *, uint32_t);
OSStatus LocaleStringToLangAndRegionCodes(const char *, short *, short *), LSSetDefaultRoleHandlerForContentType(CFRef, uint32_t, CFRef);

static void others(void) {
    uint32_t wanted[5] = {FOUR("auou"), 0, 0, 0, 0}, got[5] = {0};
    void *c = FindNextComponent(NULL, wanted), *unit = NULL, **name = NewHandle(0);
    CHECK(c && GetComponentInfo(c, got, name, NULL, NULL) == 0 && got[0] == FOUR("auou") && got[1] && ((char *)*name)[0] > 5);
    CHECK(OpenAComponent(c, &unit) == 0 && unit && CloseComponent(unit) == 0 && CloseComponent(unit) == -3000);
    CHECK(OpenDefaultComponent(FOUR("none"), FOUR("none")) == NULL && OpenAComponent(NULL, &unit) == -3000);
    DisposeHandle(name);

    char home[] = "/tmp/bitten-home-XXXXXX";
    CHECK(mkdtemp(home) && setenv("HOME", home, 1) == 0);
    CFRef list = LSSharedFileListCreate(NULL, kLSSharedFileListFavoriteItems, NULL), url = CFURLCreateFromFileSystemRepresentation(NULL, "/tmp", 4, 1), root = CFURLCreateFromFileSystemRepresentation(NULL, "/", 1, 1);
    const void *keys[] = {kLSSharedFileListLoginItemHidden}, *values[] = {kCFBooleanTrue};
    CFRef hidden = CFDictionaryCreate(NULL, keys, values, 1, &kCFTypeDictionaryKeyCallBacks, &kCFTypeDictionaryValueCallBacks);
    uint32_t seed = 0, later = 0;
    CFRef snap = LSSharedFileListCopySnapshot(list, &seed);
    CHECK(CFArrayGetCount(snap) == 0);
    CFRelease(snap);
    CFRef one = LSSharedFileListInsertItemURL(list, kLSSharedFileListItemLast, S("Temporary"), NULL, url, hidden, NULL);
    CFRef two = LSSharedFileListInsertItemURL(list, kLSSharedFileListItemBeforeFirst, NULL, NULL, root, NULL, NULL);
    CHECK(one && two);
    CFRef other = LSSharedFileListCreate(NULL, kLSSharedFileListFavoriteItems, NULL);
    snap = LSSharedFileListCopySnapshot(other, &later);
    CHECK(CFArrayGetCount(snap) == 2 && later != seed);
    CFRef item = CFArrayGetValueAtIndex(snap, 1), title = LSSharedFileListItemCopyDisplayName(item), is_hidden = LSSharedFileListItemCopyProperty(item, kLSSharedFileListLoginItemHidden), there = NULL;
    CHECK(CFEqual(title, S("Temporary")) && is_hidden && CFEqual(is_hidden, kCFBooleanTrue) && LSSharedFileListItemCopyProperty(CFArrayGetValueAtIndex(snap, 0), kLSSharedFileListLoginItemHidden) == NULL);
    FSRef ref;
    CHECK(LSSharedFileListItemResolve(item, 0, &there, &ref) == 0 && CFEqual(CFURLGetString(there), CFURLGetString(url)));
    CHECK(LSSharedFileListItemRemove(list, item) == 0 && LSSharedFileListItemRemove(list, item) == -50);
    CFRelease(snap);
    snap = LSSharedFileListCopySnapshot(list, NULL);
    CHECK(CFArrayGetCount(snap) == 1 && LSSharedFileListRemoveAllItems(list) == 0);
    CFRelease(snap);

    struct { CFIndex domain; int code; } error = {9, 9};
    unsigned char resolved = 1;
    CFRef host = CFHostCreateWithName(NULL, S("127.0.0.1"));
    CHECK(CFHostGetAddressing(host, &resolved) == NULL && !resolved);
    CHECK(CFHostStartInfoResolution(host, 0, &error) == 1 && error.code == 0);
    CFRef all = CFHostGetAddressing(host, &resolved);
    CHECK(resolved && CFArrayGetCount(all) == 1);
    const unsigned char *a = CFDataGetBytePtr(CFArrayGetValueAtIndex(all, 0));
    CHECK(CFDataGetLength(CFArrayGetValueAtIndex(all, 0)) == 16 && a[0] == 16 && a[1] == 2 && a[4] == 127 && a[7] == 1);      /* a Darwin sockaddr_in */
    CFRelease(host);
    CHECK(CFEqual(kCFStreamSSLPeerName, S("kCFStreamSSLPeerName")));

    CFRef m = AXTextMarkerCreate(NULL, "abc", 3), same = AXTextMarkerCreate(NULL, "abc", 3), end = AXTextMarkerCreate(NULL, "xy", 2), range = AXTextMarkerRangeCreate(NULL, m, end);
    CHECK(AXTextMarkerGetLength(m) == 3 && !memcmp(AXTextMarkerGetBytePtr(m), "abc", 3) && CFEqual(m, same) && !CFEqual(m, end));
    CHECK(CFGetTypeID(m) == AXTextMarkerGetTypeID() && CFGetTypeID(range) == AXTextMarkerRangeGetTypeID());
    CHECK(CFEqual(AXTextMarkerRangeCopyStartMarker(range), m) && CFEqual(AXTextMarkerRangeCopyEndMarker(range), end) && AXTextMarkerRangeCreate(NULL, m, NULL) == NULL);

    uint32_t process[2] = {0, 0};
    CHECK(GetNextProcess(process) == 0 && process[1] == (uint32_t)getpid());
    CFRef about = ProcessInformationCopyDictionary(process, 0xffffffff);
    CHECK(about && CFDictionaryGetValue(about, S("pid")) && CFDictionaryGetValue(about, S("CFBundleExecutable")) && GetNextProcess(process) == -600 && !process[1]);
    short language = -1, region = -1;
    CHECK(LocaleStringToLangAndRegionCodes("fr_CA.UTF-8", &language, &region) == 0 && language == 1 && region == 11 && LocaleStringToLangAndRegionCodes("xx", &language, &region) != 0);
    CHECK(LSSetDefaultRoleHandlerForContentType(S("public.text"), 1, S("com.example.none")) == -10810);
    char gone[80];
    snprintf(gone, sizeof gone, "rm -rf %s", home);
    system(gone);
}

int main(void) {
    apple_events();
    carbon_events();
    files();
    others();
    puts("carbon services ok");
    return 0;
}
