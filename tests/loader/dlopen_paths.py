#!/usr/bin/env python3
"""dlopen's search for libraries, and what dlsym finds through the handle it returns."""
import os
import struct
import subprocess
import sys
import tempfile
from pathlib import Path

LEAF = "int leaf_value(void) { return 7; }\nint which(void) { return %d; }\n"
PLUGIN = """
int leaf_value(void); void *dlopen(const char *, int); void *dlsym(void *, const char *);
int which(void) { return 100; }
int plugin_value(void) { return leaf_value() * 6; }
/* a run path of this library, not of the program */
int plugin_loads(void) { return dlopen("libhidden.dylib", 2) != 0; }
int next_which(void) { return ((int (*)(void))dlsym((void *)-1, "which"))(); }
/* a library that finds its own dependency only along this library's run paths */
int chained(void) {
    void *h = dlopen("@loader_path/../chained/libchained.dylib", 2);
    return h ? ((int (*)(void))dlsym(h, "chained_value"))() : -1;
}
int self_leaf(void) { return dlsym((void *)-3, "leaf_value") != 0; }
"""
MAIN = """
void *dlopen(const char *, int); void *dlsym(void *, const char *); char *dlerror(void);
int printf(const char *, ...);
static int call(void *h, const char *name) {
    int (*fn)(void) = (int (*)(void))dlsym(h, name);
    return fn ? fn() : -1;
}
/* a name libz has too, and one it has not */
const char *zlibVersion(void) { return "the program's"; }
int only_here(void) { return 1; }
int main(int argc, char **argv) {
    if (argc > 1) {
        void *h = dlopen(argv[1], 2);
        printf("%d\\n", h ? call(h, "which") : -2);
        return 0;
    }
    dlopen("libleaf.dylib", 2);    /* loaded before the plugin that needs it */
    printf("noload %d\\n", dlopen("libplugin.dylib", 2 | 0x10) != 0);
    void *h = dlopen("libplugin.dylib", 2);
    if (!h) { printf("%s\\n", dlerror()); return 1; }
    printf("loaded %d\\n", dlopen("libplugin.dylib", 2 | 0x10) == h);
    printf("plugin %d\\n", call(h, "plugin_value"));
    printf("own %d dependency %d next %d\\n", call(h, "which"), call(h, "leaf_value"), call(h, "next_which"));
    void *first = dlopen("libplugin.dylib", 2 | 0x100);
    printf("self %d first %d %d\\n", call(h, "self_leaf"), call(first, "which"), dlsym(first, "leaf_value") != 0);
    printf("caller %d program %d\\n", call(h, "plugin_loads"), dlopen("libhidden.dylib", 2 | 0x10) != 0);
    printf("chained %d\\n", call(h, "chained"));
    printf("system %d %d\\n", dlopen("libz.dylib", 2) != 0, dlopen("/usr/lib/libobjc.A.dylib", 2) != 0);
    printf("extension %d\\n", dlopen("/System/Library/Java/Extensions/libx.dylib", 2) != 0);
    void *z = dlopen("/usr/lib/libz.1.dylib", 2), *version = dlsym(z, "zlibVersion");
    printf("system's own %d %d\\n", version && version != (void *)zlibVersion, dlsym(z, "only_here") != 0);
    printf("anyone's %d %d\\n", dlsym((void *)-2, "zlibVersion") == (void *)zlibVersion, dlsym((void *)-2, "only_here") != 0);
    /* names that BLAS libraries and Accelerate share: this library was linked with neither */
    printf("others' %d %d %d\\n", dlsym(h, "cblas_dgemm") != 0, dlsym(h, "getpid") != 0,
           dlsym(dlopen("/System/Library/Frameworks/Accelerate.framework/Accelerate", 2), "cblas_dgemm") != 0);
    void *none = dlopen("libnothing.1.dylib", 2);
    char *why = dlerror();
    printf("missing %d %d\\n", none != 0, why != 0);
    return 0;
}
"""


def main():
    mrun, cc, ld, sdk = Path(sys.argv[1]).resolve(), sys.argv[2], sys.argv[3], Path(sys.argv[4]).resolve()
    with tempfile.TemporaryDirectory(prefix="bitten-dlopen-") as tmp:
        tmp = Path(tmp).resolve()

        def build(name, source, out, *flags):
            out = tmp / out
            out.parent.mkdir(parents=True, exist_ok=True)
            (tmp / f"{name}.c").write_text(source)
            subprocess.run([cc, "-target", "x86_64-apple-macos11", "-ffreestanding", "-fno-builtin", "-nostdinc",
                            "-fno-stack-protector", "-c", "-o", tmp / f"{name}.o", tmp / f"{name}.c"], check=True)
            subprocess.run([ld, "-arch", "x86_64", "-platform_version", "macos", "11.0", "11.0", f"-L{sdk}", "-lSystem",
                            *flags, "-o", out, tmp / f"{name}.o"], check=True)
            return out

        def dylib(name, source, out, *flags):
            return build(name, source, out, "-dylib", "-install_name", f"@rpath/{Path(out).name}", *flags)

        leaf = dylib("leaf", LEAF % 1, "app/lib/libleaf.dylib")
        dylib("hidden", LEAF % 2, "app/private/libhidden.dylib")
        hidden = tmp / "app/private/libhidden.dylib"
        dylib("chained", "int which(void); int chained_value(void) { return which(); }\n", "app/chained/libchained.dylib", hidden)
        dylib("plugin", PLUGIN, "app/lib/libplugin.dylib", leaf, "-rpath", "@loader_path/", "-rpath", "@loader_path/../private")
        dylib("other", LEAF % 3, "other/libleaf.dylib")
        dylib("here", LEAF % 4, "cwd/libhere.dylib")
        dylib("part", LEAF % 5, "app/lib/Part.framework/Versions/A/Part")
        (tmp / "app/lib/Part.framework/Part").symlink_to("Versions/A/Part")
        arm = tmp / "arm" / "libleaf.dylib"
        arm.parent.mkdir()
        arm.write_bytes(struct.pack("<IIIIIIII", 0xFEEDFACF, 0x0100000C, 0, 6, 0, 0, 0, 0))
        app = build("main", MAIN, "app/bin/main", "-e", "_main", "-rpath", "@executable_path/../lib")

        def run(*args, **env):
            clean = {k: v for k, v in os.environ.items() if not k.startswith("DYLD_")}
            r = subprocess.run([mrun, app, *args], cwd=tmp / "cwd", env={**clean, **env}, text=True,
                               capture_output=True, timeout=60)
            assert r.returncode == 0, r
            return r.stdout

        got = run()
        expected = ("noload 0\nloaded 1\nplugin 42\nown 100 dependency 7 next 1\nself 1 first 100 0\ncaller 1 program 0\nchained 2\n"
                    "system 1 1\nextension 0\nsystem's own 1 0\nanyone's 1 1\nothers' 0 1 1\nmissing 0 1\n")
        assert got == expected, got
        cases = [
            (["libleaf.dylib"], {}, "1"),                                              # the program's run path
            (["@executable_path/../private/libhidden.dylib"], {}, "2"),
            (["@rpath/libleaf.dylib"], {}, "1"),
            (["Part.framework/Part"], {}, "5"),                                        # a relative path along the run paths
            (["libhere.dylib"], {}, "4"),                                              # the current directory
            (["libleaf.dylib"], {"DYLD_LIBRARY_PATH": f"/nowhere:{tmp}/other"}, "3"),
            ([f"{tmp}/app/lib/libleaf.dylib"], {"DYLD_LIBRARY_PATH": f"{tmp}/other"}, "3"),
            (["libleaf.dylib"], {"DYLD_LIBRARY_PATH": f"{tmp}/arm"}, "1"),              # no x86-64 code there
            (["libhidden.dylib"], {"DYLD_FALLBACK_LIBRARY_PATH": f"{tmp}/app/private"}, "2"),
            (["libleaf.dylib"], {"DYLD_FALLBACK_LIBRARY_PATH": f"{tmp}/other"}, "1"),
            ([f"{tmp}/none/libleaf.dylib"], {}, "-2"),
            (["/usr/lib/java/libz.dylib"], {}, "-2"),  # not a library of the system's
        ]
        for args, env, want in cases:
            got = run(*args, **env).strip()
            assert got == want, (args, env, got)
    print("dlopen search paths: ok")


if __name__ == "__main__":
    main()
