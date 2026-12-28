/* CoreFoundation CFReadStream: local file I/O, status transitions, properties, and errors. */
#include "darwin.h"

typedef const void *Ref;
typedef struct { long domain; int32_t error; } CFStreamError;

extern const Ref kCFAllocatorNull, kCFErrorDomainPOSIX, kCFStreamPropertyFileCurrentOffset;

Ref CFStringCreateWithCString(Ref, const char *, unsigned);
Ref CFURLCreateWithFileSystemPath(Ref, Ref, long, uint8_t);
Ref CFNumberCreate(Ref, long, const void *);
uint8_t CFNumberGetValue(Ref, long, void *);
Ref CFReadStreamCreateWithFile(Ref, Ref);
unsigned long CFGetTypeID(Ref), CFReadStreamGetTypeID(void);
uint8_t CFReadStreamOpen(Ref), CFReadStreamHasBytesAvailable(Ref);
long CFReadStreamRead(Ref, uint8_t *, long), CFReadStreamGetStatus(Ref);
Ref CFReadStreamCopyError(Ref), CFReadStreamCopyProperty(Ref, Ref);
CFStreamError CFReadStreamGetError(Ref);
uint8_t CFReadStreamSetProperty(Ref, Ref, Ref);
long CFErrorGetCode(Ref);
Ref CFErrorGetDomain(Ref);
uint8_t CFEqual(Ref, Ref);
void CFReadStreamClose(Ref), CFRelease(Ref);
int getpid(void);
int open(const char *, int, ...), close(int), unlink(const char *);
long write(int, const void *, size_t);

int main(void) {
    enum {
        STATUS_NOT_OPEN = 0,
        STATUS_OPEN = 2,
        STATUS_AT_END = 5,
        STATUS_CLOSED = 6,
        STATUS_ERROR = 7,
        UTF8 = 0x08000100,
    };

    char path[128];
    snprintf(path, sizeof path, "/tmp/bitten-cffilestream-%d", getpid());
    int fd = open(path, 0xA01, 0600); /* Darwin O_CREAT | O_EXCL | O_WRONLY */
    CHECK(fd >= 0 && write(fd, "abcde", 5) == 5 && close(fd) == 0);

    Ref string = CFStringCreateWithCString(0, path, UTF8);
    Ref url = CFURLCreateWithFileSystemPath(0, string, 0, 0);
    CHECK(!CFReadStreamCreateWithFile(0, 0));
    CHECK(!CFReadStreamCreateWithFile(0, string));
    CHECK(!CFReadStreamCreateWithFile(kCFAllocatorNull, url));
    CFRelease(string);

    Ref stream = CFReadStreamCreateWithFile(0, url);
    CHECK(stream && CFGetTypeID(stream) == CFReadStreamGetTypeID());
    CHECK(CFReadStreamGetStatus(stream) == STATUS_NOT_OPEN);
    CHECK(!CFReadStreamHasBytesAvailable(stream));
    CHECK(CFReadStreamCopyError(stream) == 0);
    CFStreamError se = CFReadStreamGetError(stream);
    CHECK(se.domain == 0 && se.error == 0);

    /* Open and verify double-open returns false without mutating status. */
    CHECK(CFReadStreamOpen(stream));
    CHECK(CFReadStreamGetStatus(stream) == STATUS_OPEN);
    CHECK(!CFReadStreamOpen(stream));
    CHECK(CFReadStreamGetStatus(stream) == STATUS_OPEN);
    CHECK(CFReadStreamHasBytesAvailable(stream));

    /* Invalid reads do not corrupt the stream. */
    uint8_t bytes[5] = {0};
    CHECK(CFReadStreamRead(stream, 0, 3) == -1);
    CHECK(CFReadStreamRead(stream, bytes, -1) == -1);
    CHECK(CFReadStreamRead(stream, bytes, 0) == 0);

    /* Chunked reads and file offset property. */
    CHECK(CFReadStreamRead(stream, bytes, 3) == 3);
    CHECK(CFReadStreamHasBytesAvailable(stream));
    Ref off_num = CFReadStreamCopyProperty(stream, kCFStreamPropertyFileCurrentOffset);
    int64_t off = -1;
    CHECK(off_num && CFNumberGetValue(off_num, 4, &off) && off == 3);
    CFRelease(off_num);

    CHECK(CFReadStreamRead(stream, bytes + 3, 2) == 2);
    CHECK(!memcmp(bytes, "abcde", 5));
    CHECK(!CFReadStreamHasBytesAvailable(stream));
    CHECK(CFReadStreamRead(stream, bytes, 5) == 0 && CFReadStreamGetStatus(stream) == STATUS_AT_END);
    CHECK(CFReadStreamRead(stream, bytes, 5) == 0);

    /* Seek back from AtEnd via kCFStreamPropertyFileCurrentOffset. */
    int64_t seek_pos = 2;
    Ref seek_num = CFNumberCreate(0, 4, &seek_pos);
    CHECK(CFReadStreamSetProperty(stream, kCFStreamPropertyFileCurrentOffset, seek_num));
    CFRelease(seek_num);
    CHECK(CFReadStreamGetStatus(stream) == STATUS_OPEN && CFReadStreamHasBytesAvailable(stream));
    memset(bytes, 0, sizeof bytes);
    CHECK(CFReadStreamRead(stream, bytes, 3) == 3 && !memcmp(bytes, "cde", 3));

    /* Close is idempotent and prevents further opens or reads. */
    CFReadStreamClose(stream);
    CFReadStreamClose(stream);
    CHECK(CFReadStreamGetStatus(stream) == STATUS_CLOSED);
    CHECK(!CFReadStreamHasBytesAvailable(stream));
    CHECK(!CFReadStreamOpen(stream));
    CHECK(CFReadStreamRead(stream, bytes, 1) == -1);
    CFRelease(stream);

    /* Pre-open offset property and destroy without explicit close. */
    stream = CFReadStreamCreateWithFile(0, url);
    int64_t start_off = 3;
    seek_num = CFNumberCreate(0, 4, &start_off);
    CHECK(CFReadStreamSetProperty(stream, kCFStreamPropertyFileCurrentOffset, seek_num));
    CFRelease(seek_num);
    CHECK(CFReadStreamOpen(stream));
    memset(bytes, 0, sizeof bytes);
    CHECK(CFReadStreamRead(stream, bytes, 5) == 2 && !memcmp(bytes, "de", 2));
    CFRelease(stream);

    /* Opening a directory fails with EISDIR (Darwin 21). */
    Ref dir_str = CFStringCreateWithCString(0, "/tmp", UTF8);
    Ref dir_url = CFURLCreateWithFileSystemPath(0, dir_str, 0, 1);
    CFRelease(dir_str);
    stream = CFReadStreamCreateWithFile(0, dir_url);
    CHECK(stream && !CFReadStreamOpen(stream) && CFReadStreamGetStatus(stream) == STATUS_ERROR);
    Ref err = CFReadStreamCopyError(stream);
    CHECK(err && CFEqual(CFErrorGetDomain(err), kCFErrorDomainPOSIX) && CFErrorGetCode(err) == 21);
    se = CFReadStreamGetError(stream);
    CHECK(se.domain == 1 && se.error == 21);
    CFRelease(err);
    CFRelease(stream);
    CFRelease(dir_url);

    /* Opening a deleted file fails with ENOENT (Darwin 2). */
    CHECK(unlink(path) == 0);
    stream = CFReadStreamCreateWithFile(0, url);
    CHECK(stream && !CFReadStreamOpen(stream) && CFReadStreamGetStatus(stream) == STATUS_ERROR);
    err = CFReadStreamCopyError(stream);
    CHECK(err && CFEqual(CFErrorGetDomain(err), kCFErrorDomainPOSIX) && CFErrorGetCode(err) == 2);
    CFRelease(err);
    CFRelease(stream);
    CFRelease(url);

    /* NULL stream guards. */
    CHECK(CFReadStreamGetStatus(0) == STATUS_ERROR);
    CHECK(!CFReadStreamOpen(0) && !CFReadStreamHasBytesAvailable(0));
    CHECK(CFReadStreamRead(0, bytes, 1) == -1 && CFReadStreamCopyError(0) == 0);
    CFReadStreamClose(0);

    puts("CFReadStream ok");
    return 0;
}
