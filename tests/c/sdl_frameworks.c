/* What SDL and other programs with their own event loops ask of CoreVideo,
 * IOKit, CoreGraphics and AudioToolbox: a display link, a HID manager and
 * notification port with nothing attached, display modes and a clock. */
#include "darwin.h"

struct stamp { unsigned version; int scale; long long video; unsigned long long host; double rate; long long period; char smpte[24]; unsigned long long flags, reserved; };
typedef int callback(void *, const struct stamp *, const struct stamp *, unsigned long long, unsigned long long *, void *);
extern int CVDisplayLinkCreateWithActiveCGDisplays(void **);
extern int CVDisplayLinkSetOutputCallback(void *, callback *, void *);
extern int CVDisplayLinkStart(void *);
extern int CVDisplayLinkStop(void *);
extern unsigned char CVDisplayLinkIsRunning(void *);
extern void CVDisplayLinkRelease(void *);
extern int CVDisplayLinkTranslateTime(void *, const struct stamp *, struct stamp *);
extern int usleep(unsigned);

extern void *IOHIDManagerCreate(const void *, unsigned);
extern int IOHIDManagerOpen(void *, unsigned);
extern const void *IOHIDManagerCopyDevices(void *);
extern long CFSetGetCount(const void *);
extern void CFRelease(const void *);
extern void *IONotificationPortCreate(unsigned);
extern unsigned IONotificationPortGetMachPort(void *);
extern void IONotificationPortDestroy(void *);
extern void *IOServiceMatching(const char *);
extern int IOServiceAddMatchingNotification(void *, const char *, void *, void *, void *, unsigned *);
extern unsigned IOIteratorNext(unsigned);
extern int IOObjectRelease(unsigned);
extern void *CGDisplayCopyAllDisplayModes(unsigned, const void *);
extern long CFArrayGetCount(const void *);
extern unsigned CGMainDisplayID(void);
extern unsigned CGOpenGLDisplayMaskToDisplayID(unsigned);
extern unsigned CGDisplayIDToOpenGLDisplayMask(unsigned);

struct clock_time { unsigned format, reserved; union { unsigned long long host; double number; char smpte[24]; } time; };
extern int CAClockNew(unsigned, void **);
extern int CAClockStart(void *);
extern int CAClockStop(void *);
extern int CAClockSetCurrentTime(void *, const struct clock_time *);
extern int CAClockSetPlayRate(void *, double);
extern int CAClockGetStartTime(void *, unsigned, struct clock_time *);
extern int CAClockGetCurrentTime(void *, unsigned, struct clock_time *);
extern int CAClockDispose(void *);

static _Thread_local int own = 7;
static volatile int calls, wrong, stop_result = 1;
static unsigned long long before;

static int count(void *link, const struct stamp *now, const struct stamp *shown, unsigned long long flags, unsigned long long *out, void *context) {
    (void)link, (void)flags, (void)out;
    if (own != 7 + calls || context != &calls || now->host <= before || shown->host <= now->host) wrong++;
    own++;
    before = now->host;
    calls++;
    return 0;
}
static int stop(void *link, const struct stamp *now, const struct stamp *shown, unsigned long long flags, unsigned long long *out, void *context) {
    (void)now, (void)shown, (void)flags, (void)out, (void)context;
    stop_result = CVDisplayLinkStop(link);
    return 0;
}
static int release(void *link, const struct stamp *now, const struct stamp *shown, unsigned long long flags, unsigned long long *out, void *context) {
    (void)now, (void)shown, (void)flags, (void)out, (void)context;
    CVDisplayLinkRelease(link);
    calls = -1;
    return 0;
}
/* Restarts the link, leaves its new thread time to wait for this callback,
 * and then releases it. */
static int restart(void *link, const struct stamp *now, const struct stamp *shown, unsigned long long flags, unsigned long long *out, void *context) {
    (void)now, (void)shown, (void)flags, (void)out, (void)context;
    CVDisplayLinkStop(link);
    CVDisplayLinkStart(link);
    usleep(60000);
    CVDisplayLinkRelease(link);
    calls = -2;
    return 0;
}
static int slow(void *link, const struct stamp *now, const struct stamp *shown, unsigned long long flags, unsigned long long *out, void *context) {
    (void)link, (void)now, (void)shown, (void)flags, (void)out;
    *(volatile int *)context = 1;
    usleep(60000);
    *(volatile int *)context = 2;
    return 0;
}

static void display_link(void) {
    void *link = 0;
    CHECK(CVDisplayLinkCreateWithActiveCGDisplays(&link) == 0 && link);
    CHECK(CVDisplayLinkStart(link) == -6673 && !CVDisplayLinkIsRunning(link));
    CHECK(CVDisplayLinkSetOutputCallback(link, count, (void *)&calls) == 0);
    CHECK(CVDisplayLinkStart(link) == 0 && CVDisplayLinkStart(link) == -6671 && CVDisplayLinkIsRunning(link));
    for (int i = 0; i < 500 && calls < 4; i++) usleep(10000);
    CHECK(CVDisplayLinkStop(link) == 0 && CVDisplayLinkStop(link) == -6672);
    int then = calls;
    CHECK(then >= 4 && !wrong && own == 7);
    usleep(80000);
    CHECK(calls == then);

    /* stopped from its own callback, then started again */
    CHECK(CVDisplayLinkSetOutputCallback(link, stop, 0) == 0 && CVDisplayLinkStart(link) == 0);
    for (int i = 0; i < 500 && stop_result; i++) usleep(10000);
    CHECK(!stop_result && !CVDisplayLinkIsRunning(link));

    /* Stop waits for the callback under way */
    volatile int stage = 0;
    CHECK(CVDisplayLinkSetOutputCallback(link, slow, (void *)&stage) == 0 && CVDisplayLinkStart(link) == 0);
    for (int i = 0; i < 5000 && stage != 1; i++) usleep(1000);
    CHECK(CVDisplayLinkStop(link) == 0 && stage == 2);

    struct stamp in = {.scale = 1000, .video = 2500, .flags = 1}, out;
    CHECK(CVDisplayLinkTranslateTime(link, &in, &out) == 0 && out.host == 2500000000ull && out.video == 2500ll * out.scale / 1000);
    in.flags = 0;
    CHECK(CVDisplayLinkTranslateTime(link, &in, &out) != 0);

    /* releasing a running link ends it */
    calls = 0, own = 7, before = 0;
    CHECK(CVDisplayLinkSetOutputCallback(link, count, (void *)&calls) == 0 && CVDisplayLinkStart(link) == 0);
    for (int i = 0; i < 500 && !calls; i++) usleep(10000);
    CVDisplayLinkRelease(link);
    then = calls;
    usleep(80000);
    CHECK(then && calls == then);
    calls = 0;
    CHECK(CVDisplayLinkCreateWithActiveCGDisplays(&link) == 0 && CVDisplayLinkSetOutputCallback(link, release, 0) == 0);
    CHECK(CVDisplayLinkStart(link) == 0);
    for (int i = 0; i < 500 && !calls; i++) usleep(10000);
    CHECK(calls == -1);
    CHECK(CVDisplayLinkCreateWithActiveCGDisplays(&link) == 0 && CVDisplayLinkSetOutputCallback(link, restart, 0) == 0);
    CHECK(CVDisplayLinkStart(link) == 0);
    for (int i = 0; i < 500 && calls != -2; i++) usleep(10000);
    CHECK(calls == -2);
}

int main(void) {
    display_link();

    void *hid = IOHIDManagerCreate(0, 0);
    CHECK(hid && IOHIDManagerOpen(hid, 0) == 0);
    const void *devices = IOHIDManagerCopyDevices(hid);
    CHECK(!devices || CFSetGetCount(devices) == 0);
    if (devices) CFRelease(devices);
    CFRelease(hid);

    void *port = IONotificationPortCreate(0);
    unsigned found = 0;
    CHECK(port && IONotificationPortGetMachPort(port));
    CHECK(IOServiceAddMatchingNotification(port, "IOServiceMatched", IOServiceMatching("IOPlatformExpertDevice"), 0, 0, &found) == 0);
    CHECK(IOIteratorNext(found) && !IOIteratorNext(found));
    IOObjectRelease(found);
    CHECK(IOServiceAddMatchingNotification(port, "IOServiceTerminate", IOServiceMatching("IOPlatformExpertDevice"), 0, 0, &found) == 0);
    CHECK(!IOIteratorNext(found));
    IOObjectRelease(found);
    IONotificationPortDestroy(port);

    void *modes = CGDisplayCopyAllDisplayModes(CGMainDisplayID(), 0);
    CHECK(modes && CFArrayGetCount(modes) >= 1);
    CFRelease(modes);
    CHECK(CGOpenGLDisplayMaskToDisplayID(CGDisplayIDToOpenGLDisplayMask(CGMainDisplayID())) == CGMainDisplayID());

    void *clock = 0;
    struct clock_time t = {.format = 0x73656373 /* 'secs' */, .time.number = 5};
    CHECK(CAClockNew(0, &clock) == 0 && CAClockSetCurrentTime(clock, &t) == 0);
    CHECK(CAClockGetCurrentTime(clock, t.format, &t) == 0 && t.time.number == 5);
    CHECK(CAClockStart(clock) == 0);
    usleep(30000);
    CHECK(CAClockSetPlayRate(clock, 2) == 0);
    CHECK(CAClockStop(clock) == 0 && CAClockGetCurrentTime(clock, t.format, &t) == 0 && t.time.number >= 5.03);
    CHECK(CAClockGetCurrentTime(clock, 0x73616d70 /* 'samp' */, &t) == 0 && t.time.number >= 5.03 * 44100);
    CHECK(CAClockGetStartTime(clock, 0x73656373, &t) == 0 && t.time.number == 5);
    CAClockDispose(clock);
    puts("sdl frameworks ok");
    return 0;
}
