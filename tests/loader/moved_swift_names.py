#!/usr/bin/env python3
"""A Swift name that macOS has moved to another library, imported weakly from the one a program was linked with."""
import subprocess
import sys
import tempfile
from pathlib import Path

NAME = "$s12CoreGraphics7CGFloatVN"
LIBRARY = f'__attribute__((visibility("default"))) long moved asm("_{NAME}") = 1;\n'
MAIN = f"""
extern long moved asm("_{NAME}") __attribute__((weak_import));
int printf(const char *, ...);
int main(void) {{ printf("%s\\n", &moved ? "there" : "absent"); return 0; }}
"""


def main():
    mrun, cc, ld, sdk = Path(sys.argv[1]).resolve(), sys.argv[2], sys.argv[3], Path(sys.argv[4]).resolve()
    if not (mrun.parent / "root/usr/lib/swift/libswiftCoreGraphics.dylib").exists():
        print("moved Swift names: skipped, no Swift libraries")
        return
    with tempfile.TemporaryDirectory(prefix="bitten-moved-") as tmp:
        tmp = Path(tmp)

        def build(name, source, *flags):
            (tmp / f"{name}.c").write_text(source)
            subprocess.run([cc, "-target", "x86_64-apple-macos11", "-ffreestanding", "-fno-builtin", "-nostdinc", "-fno-stack-protector",
                            "-c", "-o", tmp / f"{name}.o", tmp / f"{name}.c"], check=True)
            subprocess.run([ld, "-arch", "x86_64", "-platform_version", "macos", "11.0", "11.0", f"-L{sdk}", "-lSystem", *flags,
                            "-o", tmp / name, tmp / f"{name}.o"], check=True)
            return tmp / name

        library = build("library", LIBRARY, "-dylib", "-install_name", "@rpath/libswiftCoreGraphics.dylib")
        program = build("program", MAIN, library, "-e", "_main", "-rpath", "/usr/lib/swift")
        r = subprocess.run([mrun, program], text=True, capture_output=True, timeout=60)
        assert r.returncode == 0 and r.stdout == "there\n", r
    print("moved Swift names: ok")


if __name__ == "__main__":
    main()
