#!/usr/bin/env python3
"""A program that links CoreFoundation and nothing above it, as small starter
programs do: its bundle, run loop, preferences and formatters are all there."""
import os
import plistlib
import shlex
import subprocess
import sys
import tempfile
from pathlib import Path

LIBRARY = "/System/Library/Frameworks/CoreFoundation.framework/Versions/A/CoreFoundation"
MAIN = r"""
#include <CoreFoundation/CoreFoundation.h>
typedef const void *CFPropertyListRef;
extern const CFStringRef kCFPreferencesCurrentApplication;
CFTypeID CFBundleGetTypeID(void);
void CFPreferencesSetAppValue(CFStringRef, CFTypeRef, CFStringRef);
CFTypeRef CFPreferencesCopyAppValue(CFStringRef, CFStringRef);
Boolean CFPreferencesAppSynchronize(CFStringRef);
CFDataRef CFPropertyListCreateData(CFAllocatorRef, CFPropertyListRef, CFIndex, CFOptionFlags, void *);
CFPropertyListRef CFPropertyListCreateWithData(CFAllocatorRef, CFDataRef, CFOptionFlags, CFIndex *, void *);
CFStringRef CFStringCreateWithFormat(CFAllocatorRef, CFDictionaryRef, CFStringRef, ...);
Boolean CFURLGetFileSystemRepresentation(CFURLRef, Boolean, unsigned char *, CFIndex);
int printf(const char *, ...);
void *dlopen(const char *, int);
void *dlsym(void *, const char *);
#define CHECK(c) do { if (!(c)) { printf("FAIL line %d: %s\n", __LINE__, #c); return 1; } } while (0)
static int fired, observed, performed;
static void on_timer(CFRunLoopTimerRef timer, void *info) {
    ++*(int *)info;
    /* found by name only, in the library the program links */
    void (*stop)(CFRunLoopRef) = (void (*)(CFRunLoopRef))dlsym((void *)-2, "CFRunLoopStop");
    if (fired == 2 && stop) stop(CFRunLoopGetCurrent());
}
static void on_observer(CFRunLoopObserverRef observer, CFRunLoopActivity activity, void *info) { observed++; }
static void on_source(void *info) { performed++; }
int main(void) {
    CFBundleRef bundle = CFBundleGetMainBundle();
    CHECK(bundle);
    CHECK(CFGetTypeID(bundle) == CFBundleGetTypeID());
    CHECK(CFEqual(CFBundleGetIdentifier(bundle), CFSTR("org.bitten.test.alone")));
    CHECK(CFEqual(CFBundleGetValueForInfoDictionaryKey(bundle, CFSTR("Answer")), CFSTR("42")));
    unsigned char path[1024];
    CFURLRef url = CFBundleCopyExecutableURL(bundle);
    CHECK(url && CFURLGetFileSystemRepresentation(url, 1, path, sizeof path));
    printf("%s\n", path);
    url = CFBundleCopyResourceURL(bundle, CFSTR("note"), CFSTR("txt"), 0);
    CHECK(url && CFURLGetFileSystemRepresentation(url, 1, path, sizeof path));
    printf("%s\n", path);

    CFRunLoopTimerContext context = {0, &fired, 0, 0, 0};
    CFRunLoopTimerRef timer = CFRunLoopTimerCreate(0, CFAbsoluteTimeGetCurrent() + .01, .01, 0, 0, on_timer, &context);
    CFRunLoopObserverRef observer = CFRunLoopObserverCreate(0, kCFRunLoopAllActivities, 1, 0, on_observer, 0);
    CFRunLoopSourceContext source_context = {.perform = on_source};
    CFRunLoopSourceRef source = CFRunLoopSourceCreate(0, 0, &source_context);
    CHECK(timer && observer && source);
    CFRunLoopAddTimer(CFRunLoopGetCurrent(), timer, kCFRunLoopDefaultMode);
    CFRunLoopAddObserver(CFRunLoopGetCurrent(), observer, kCFRunLoopCommonModes);
    CFRunLoopAddSource(CFRunLoopGetCurrent(), source, kCFRunLoopDefaultMode);
    CFRunLoopSourceSignal(source);
    CFRunLoopRun();
    CHECK(fired == 2 && observed && performed == 1);

    CFPreferencesSetAppValue(CFSTR("colour"), CFSTR("green"), kCFPreferencesCurrentApplication);
    CHECK(CFPreferencesAppSynchronize(kCFPreferencesCurrentApplication));
    CFTypeRef colour = CFPreferencesCopyAppValue(CFSTR("colour"), kCFPreferencesCurrentApplication);
    CHECK(colour && CFEqual(colour, CFSTR("green")));

    int number = 7;
    const void *keys[] = {CFSTR("seven")}, *values[] = {CFNumberCreate(0, kCFNumberIntType, &number)};
    CFDictionaryRef dictionary = CFDictionaryCreate(0, keys, values, 1, &kCFTypeDictionaryKeyCallBacks, &kCFTypeDictionaryValueCallBacks);
    CFDataRef data = CFPropertyListCreateData(0, dictionary, 100, 0, 0);
    CHECK(data);
    CFPropertyListRef again = CFPropertyListCreateWithData(0, data, 0, 0, 0);
    CHECK(again && CFEqual(again, dictionary));
    CFStringRef text = CFStringCreateWithFormat(0, 0, CFSTR("%d %@"), 3, CFSTR("four"));
    CHECK(CFEqual(text, CFSTR("3 four")));

    void *library = dlopen("LIBRARY", 1);
    CHECK(library && dlsym(library, "CFRunLoopWakeUp") && dlsym(library, "CFNotificationCenterGetLocalCenter"));
    CHECK(!dlsym(library, "CFNoSuchFunction"));
    printf("ok\n");
    return 0;
}
"""


def main():
    mrun, cc, ld, sdk = Path(sys.argv[1]).resolve(), shlex.split(sys.argv[2]), shlex.split(sys.argv[3]), sys.argv[4]
    include = Path(__file__).resolve().parent.parent.parent / "sdk/include"
    with tempfile.TemporaryDirectory() as folder:
        contents = Path(folder).resolve() / "Alone.app/Contents"
        (contents / "MacOS").mkdir(parents=True)
        (contents / "Resources").mkdir()
        (contents / "Resources/note.txt").write_text("a note")
        (contents / "Info.plist").write_bytes(plistlib.dumps({
            "CFBundleExecutable": "Alone", "CFBundleIdentifier": "org.bitten.test.alone", "Answer": "42"}))
        source, program = Path(folder, "main.c"), contents / "MacOS/Alone"
        source.write_text(MAIN.replace("LIBRARY", LIBRARY))
        subprocess.run([*cc, "-target", "x86_64-apple-macos11", "-O1", "-fblocks", f"-I{include}", "-ffreestanding", "-nostdlibinc",
                        "-fno-stack-protector", "-w", "-c", "-o", f"{source}.o", source], check=True)
        names = subprocess.run(["strings", "-a", f"{source}.o"], capture_output=True, text=True).stdout.split()
        names = sorted({n for n in names if n.startswith(("_CF", "_kCF", "___CF"))})
        Path(folder, "CoreFoundation.tbd").write_text(
            f"--- !tapi-tbd\ntbd-version: 4\ntargets: [ x86_64-macos ]\ninstall-name: '{LIBRARY}'\n"
            f"exports:\n  - targets: [ x86_64-macos ]\n    symbols: [ {', '.join(names)} ]\n...\n")
        subprocess.run([*ld, "-arch", "x86_64", "-platform_version", "macos", "11.0", "11.0", "-e", "_main", "-o", program, f"{source}.o",
                        Path(folder, "CoreFoundation.tbd"), "-L", sdk, "-lSystem"], check=True)
        out = subprocess.run([mrun, program], capture_output=True, text=True, timeout=60, env={**os.environ, "HOME": folder, "TMPDIR": folder})
        if out.stdout != f"{program}\n{contents}/Resources/note.txt\nok\n" or out.returncode:
            sys.exit(f"corefoundation_alone: exit {out.returncode}\n{out.stdout}{out.stderr}")
    print("corefoundation_alone: ok")


main()
