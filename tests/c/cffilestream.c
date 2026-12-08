/* Synchronous local-file reads used during VLC/Breakpad startup. */
#include "darwin.h"
typedef const void *Ref;
Ref CFStringCreateWithCString(Ref, const char *, unsigned);
Ref CFURLCreateWithFileSystemPath(Ref, Ref, long, uint8_t);
Ref CFReadStreamCreateWithFile(Ref, Ref);
unsigned long CFGetTypeID(Ref), CFReadStreamGetTypeID(void);
uint8_t CFReadStreamOpen(Ref);
long CFReadStreamRead(Ref, uint8_t *, long), CFReadStreamGetStatus(Ref);
void CFReadStreamClose(Ref), CFRelease(Ref);
int getpid(void);
int open(const char *, int, ...), close(int), unlink(const char *);
long write(int, const void *, size_t);

int main(void) {
    char path[128];
    snprintf(path, sizeof path, "/tmp/bitten-cffilestream-%d", getpid());
    int fd = open(path, 0xA01, 0600); /* Darwin O_CREAT | O_EXCL | O_WRONLY */
    CHECK(fd >= 0 && write(fd, "abcde", 5) == 5 && close(fd) == 0);
    Ref string = CFStringCreateWithCString(0, path, 0x08000100);
    Ref url = CFURLCreateWithFileSystemPath(0, string, 0, 0);
    Ref stream = CFReadStreamCreateWithFile(0, url);
    CFRelease(string);
    CHECK(stream && CFGetTypeID(stream) == CFReadStreamGetTypeID());
    CHECK(CFReadStreamGetStatus(stream) == 0 && CFReadStreamOpen(stream));
    CHECK(CFReadStreamGetStatus(stream) == 2);
    uint8_t bytes[5];
    CHECK(CFReadStreamRead(stream, bytes, 3) == 3);
    CHECK(CFReadStreamRead(stream, bytes + 3, 2) == 2);
    CHECK(!memcmp(bytes, "abcde", 5));
    CHECK(CFReadStreamRead(stream, bytes, 5) == 0 && CFReadStreamGetStatus(stream) == 5);
    CFReadStreamClose(stream);
    CFReadStreamClose(stream);
    CHECK(CFReadStreamGetStatus(stream) == 6);
    CFRelease(stream);

    CHECK(unlink(path) == 0);
    stream = CFReadStreamCreateWithFile(0, url);
    CHECK(stream && !CFReadStreamOpen(stream) && CFReadStreamGetStatus(stream) == 7);
    CFRelease(stream);
    CFRelease(url);
    return 0;
}
