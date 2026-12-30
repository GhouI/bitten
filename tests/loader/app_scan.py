#!/usr/bin/env python3
"""tools/app-scan.py finds what a small made-up program asks for that bitten
lacks, and tells a plain use from one the program checks first."""
import json
import shlex
import subprocess
import sys
import tempfile
from pathlib import Path

FOUNDATION = "/System/Library/Frameworks/Foundation.framework/Versions/C/Foundation"
MAIN = r"""
typedef signed char BOOL;
__attribute__((objc_root_class)) @interface NSObject
+ (id)alloc;
- (id)init;
- (BOOL)respondsToSelector:(SEL)selector;
- (id)performSelector:(SEL)selector;
@end
@interface NSDate : NSObject
+ (id)date;
+ (id)objectEnumerator;
+ (id)noSuchClassMethod;
- (id)initNoSuchWay:(int)n;
- (id)noSuchMethod;
- (id)noSuchNewMethod;
- (id)noSuchOptionalMethod;
@end
@interface Own : NSObject
- (id)ownMethod;
@end
@implementation Own
- (id)ownMethod { return 0; }
@end
extern int NoSuchConstant;
extern int NoSuchWeakConstant __attribute__((weak_import));
int NoSuchFunction(void);
int __isPlatformVersionAtLeast(unsigned, unsigned, unsigned, unsigned);
__attribute__((noinline)) static id later(id date) { return [date noSuchMethod]; }
__attribute__((noinline)) static id optional(id date) {
    return [date respondsToSelector:@selector(noSuchOptionalMethod)] ? [date noSuchOptionalMethod] : 0;
}
__attribute__((noinline)) static id newer(id date) {
    if (__isPlatformVersionAtLeast(1, 26, 0, 0)) return [date noSuchNewMethod];
    return 0;
}
id either(id other, int which);
__asm__(".section __TEXT,__objc_methname,cstring_literals\nLcount: .asciz \"count\"\n"
        ".section __DATA,__objc_selrefs,literal_pointers,no_dead_strip\n.p2align 3\nLcount_ref: .quad Lcount\n"
        ".text\n_either:\n testl %esi, %esi\n je 1f\n movq _OBJC_CLASS_$_NSDate@GOTPCREL(%rip), %rdi\n jmp 2f\n"
        "1: movq Lcount_ref(%rip), %rsi\n2: jmp _objc_msgSend\n");
int main(int argc, char **argv) {
    id date = [NSDate date];
    later(date);
    optional(date);
    newer(date);
    either(date, argc);
    [NSDate noSuchClassMethod];
    [NSDate objectEnumerator];
    [[NSDate alloc] initNoSuchWay:NoSuchConstant];
    [[[Own alloc] init] ownMethod];
    return NoSuchFunction() + (&NoSuchWeakConstant ? NoSuchWeakConstant : 0);
}
__attribute__((weak)) int __isPlatformVersionAtLeast(unsigned a, unsigned b, unsigned c, unsigned d) {
    __asm__ volatile("" : "+r"(b));
    return b < 20;
}
"""
TABLE = """--- !tapi-tbd
tbd-version: 4
targets: [ x86_64-macos ]
install-name: '%s'
exports:
  - targets: [ x86_64-macos ]
    symbols: [ _NoSuchConstant, _NoSuchWeakConstant, _NoSuchFunction, __objc_empty_cache ]
    objc-classes: [ NSObject, NSDate ]
...
""" % FOUNDATION


def main():
    mrun, cc, ld, sdk = Path(sys.argv[1]).resolve(), shlex.split(sys.argv[2]), shlex.split(sys.argv[3]), sys.argv[4]
    tool = Path(__file__).resolve().parents[2] / "tools" / "app-scan.py"
    for fixups in ("-fixup_chains", "-no_fixup_chains"):
        with tempfile.TemporaryDirectory() as folder:
            source = Path(folder, "main.m")
            program = Path(folder, "app", "Program.app", "Contents", "MacOS", "Program")
            program.parent.mkdir(parents=True)
            source.write_text(MAIN)
            Path(folder, "Foundation.tbd").write_text(TABLE)
            subprocess.run([*cc, "-target", "x86_64-apple-macos12", "-O1", "-ffreestanding", "-nostdlibinc", "-fno-stack-protector",
                            "-w", "-c", "-o", f"{source}.o", source], check=True)
            subprocess.run([*ld, "-arch", "x86_64", "-platform_version", "macos", "12.0", "12.0", fixups, "-e", "_main", "-o", program,
                            f"{source}.o", Path(folder, "Foundation.tbd"), "-L", sdk, "-lSystem"], check=True)
            out, again, facts = (Path(folder, name) for name in ("found.json", "again.json", "facts.gz"))
            subprocess.run([sys.executable, tool, "scan", Path(folder, "app"), "--facts", facts, "--mrun", mrun, "--out", out], check=True)
            subprocess.run([sys.executable, tool, "scan", facts, "--mrun", mrun, "--out", again], check=True)
            found = json.loads(out.read_text())
            if json.loads(again.read_text()) != found:
                sys.exit(f"app_scan {fixups}: the kept facts give another answer")
            ranked = subprocess.run([sys.executable, tool, "rank", out], check=True, capture_output=True, text=True).stdout
        weak, apart, start = (lambda v: v[0]), (lambda v: v[1]), (lambda v: v[3])
        expect = {
            "imports": {"Foundation\t_NoSuchConstant", "Foundation\t_NoSuchFunction", "Foundation\t_NoSuchWeakConstant"},
            "selectors": {"noSuchMethod", "noSuchClassMethod", "initNoSuchWay:", "noSuchNewMethod", "noSuchOptionalMethod"},
            "typed": {"+[NSDate noSuchClassMethod]", "+[NSDate objectEnumerator]", "-[NSDate initNoSuchWay:]"},
        }
        for what, names in expect.items():
            if set(found[what]) != names:
                sys.exit(f"app_scan {fixups}: {what}: {found[what]}")
        imports, selectors = found["imports"], found["selectors"]
        checks = {
            "a weak import is told apart": [k for k, v in imports.items() if weak(v)] == ["Foundation\t_NoSuchWeakConstant"],
            "a checked or newer method is told apart": {k for k, v in selectors.items() if apart(v)} ==
                                                        {"noSuchNewMethod", "noSuchOptionalMethod"},
            "what main leads to is seen": all(start(v) for v in selectors.values()) and start(imports["Foundation\t_NoSuchFunction"]),
            "the main program is found": found["main"] == "Program.app/Contents/MacOS/Program" and found["files"] == 1,
            "rank lists it": "1\t1\t1\t1\tnoSuchMethod\n" in ranked and "1\t0\t0\t0\tnoSuchNewMethod\n" in ranked,
        }
        for what, held in checks.items():
            if not held:
                sys.exit(f"app_scan {fixups}: not so: {what}\n{json.dumps(found)}\n{ranked}")
    print("app_scan: ok")


main()
