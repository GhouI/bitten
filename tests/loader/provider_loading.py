#!/usr/bin/env python3
"""Part of CoreFoundation is written in Foundation here, which a program that
links only CoreFoundation gets with it: once however many threads ask, before
the program's own libraries start, and not for a name that does not exist."""
import shlex
import subprocess
import sys
import tempfile
from pathlib import Path

LIBRARY = "/System/Library/Frameworks/CoreFoundation.framework/Versions/A/CoreFoundation"
SERVICES = "/System/Library/Frameworks/ApplicationServices.framework/Versions/A/ApplicationServices"
COMMON = """
int printf(const char *, ...);
int strcmp(const char *, const char *);
void *dlsym(void *, const char *);
const char *_dyld_get_image_name(unsigned);
unsigned _dyld_image_count(void);
unsigned long CFArrayGetTypeID(void);
void *CFNotificationCenterGetLocalCenter(void);
void *objc_setUncaughtExceptionHandler(void *);
"""
THREADS = """
typedef void *pthread_t;
int pthread_create(pthread_t *, void *, void *(*)(void *), void *);
int pthread_join(pthread_t, void **);
static volatile int go;
static void *found[8], *loops[8];
static void *look(void *n) {
    while (!go) {}
    void *(*get)(void) = (void *(*)(void))dlsym((void *)-2, "CFRunLoopGetMain");
    found[(long)n] = (void *)get;
    loops[(long)n] = get ? get() : 0;
    return 0;
}
int main(void) {
    pthread_t threads[8];
    int twice = 0, differ = 0;
    CFArrayGetTypeID();
    if (dlsym((void *)-2, "CFNoSuchFunction") || _dyld_image_count() != 1) return 2;
    for (long i = 0; i < 8; i++) pthread_create(&threads[i], 0, look, (void *)i);
    go = 1;
    for (int i = 0; i < 8; i++) pthread_join(threads[i], 0);
    for (unsigned i = 0; i < _dyld_image_count(); i++)
        for (unsigned k = i + 1; k < _dyld_image_count(); k++) twice += !strcmp(_dyld_get_image_name(i), _dyld_get_image_name(k));
    for (int i = 0; i < 8; i++) differ += !found[i] || !loops[i] || found[i] != found[0] || loops[i] != loops[0];
    printf("%d twice, %d differ\\n", twice, differ);
    return 0;
}
"""
FIRST = """
static void mine(void *e) {}
__attribute__((constructor)) static void start(void) {
    /* Foundation's constructor sets a handler */
    printf("%d %d\\n", CFNotificationCenterGetLocalCenter() != 0, objc_setUncaughtExceptionHandler(mine) != 0);
}
int first(void) { return 1; }
"""
ORDER = "int first(void); int main(void) { return !first() || !CFNotificationCenterGetLocalCenter(); }"
MISSING = """
extern int BNNotThere(void) __attribute__((weak_import));
int main(void) { printf("%d %u\\n", BNNotThere != 0, _dyld_image_count()); return 0; }
"""


def main():
    mrun, cc, ld, sdk = Path(sys.argv[1]).resolve(), shlex.split(sys.argv[2]), shlex.split(sys.argv[3]), sys.argv[4]
    with tempfile.TemporaryDirectory() as folder:
        folder = Path(folder).resolve()

        def stub(name, library, symbols):
            (folder / name).write_text(f"--- !tapi-tbd\ntbd-version: 4\ntargets: [ x86_64-macos ]\ninstall-name: '{library}'\n"
                                       f"exports:\n  - targets: [ x86_64-macos ]\n    symbols: [ {symbols} ]\n...\n")
            return folder / name

        def build(name, source, *libraries, options=("-e", "_main")):
            (folder / f"{name}.c").write_text(COMMON + source)
            subprocess.run([*cc, "-target", "x86_64-apple-macos11", "-O1", "-ffreestanding", "-nostdlibinc", "-fno-stack-protector", "-w",
                            "-c", "-o", folder / f"{name}.o", folder / f"{name}.c"], check=True)
            subprocess.run([*ld, "-arch", "x86_64", "-platform_version", "macos", "11.0", "11.0", *options, "-o", folder / name,
                            folder / f"{name}.o", *libraries, "-L", sdk, "-lSystem"], check=True)
            return folder / name

        def expect(program, wanted, times=1):
            for _ in range(times):
                out = subprocess.run([mrun, program], capture_output=True, text=True, timeout=60)
                if out.stdout != wanted or out.returncode:
                    sys.exit(f"provider_loading: {program.name}: exit {out.returncode}\n{out.stdout}{out.stderr}")

        cf = stub("CoreFoundation.tbd", LIBRARY, "_CFArrayGetTypeID, _CFNotificationCenterGetLocalCenter, _BNNotThere")
        services = stub("ApplicationServices.tbd", SERVICES, "_BNNotThere")
        expect(build("missing", MISSING, cf), "0 1\n")
        expect(build("missing_services", MISSING, services), "0 1\n")
        first = build("libfirst.dylib", FIRST, cf, options=("-dylib", "-install_name", folder / "libfirst.dylib"))
        expect(build("order", ORDER, first, cf), "1 1\n")
        expect(build("threads", THREADS, cf), "0 twice, 0 differ\n", times=15)
    print("provider_loading: ok")


main()
