#!/usr/bin/env python3
"""ICU and expat, which programs find in macOS's libraries and bitten in the host's."""
import ctypes.util
import subprocess
import sys
import tempfile
from pathlib import Path

LIBRARIES = {
    "icucore": ("/usr/lib/libicucore.A.dylib", ["_ucol_open", "_ucol_strcoll", "_ucol_close", "_u_strlen", "_uloc_getDefault"]),
    "expat": ("/usr/lib/libexpat.1.dylib", ["_XML_ParserCreate", "_XML_SetElementHandler", "_XML_Parse", "_XML_ParserFree"]),
}
MAIN = """
typedef unsigned short UChar;
int printf(const char *, ...);
void *ucol_open(const char *, int *);
int ucol_strcoll(void *, const UChar *, int, const UChar *, int);
void ucol_close(void *);
int u_strlen(const UChar *);
void *XML_ParserCreate(const char *);
void XML_SetElementHandler(void *, void (*)(void *, const char *, const char **), void (*)(void *, const char *));
int XML_Parse(void *, const char *, int, int);
void XML_ParserFree(void *);
static int elements;
static void start(void *context, const char *name, const char **attributes) { elements += attributes[0] ? 10 : 1; }
static void end(void *context, const char *name) {}
int main(void) {
    int error = 0;
    static const UChar a[] = {'c', 0xF4, 't', 'e', 0}, b[] = {'c', 'o', 't', 0xE9, 0}, c[] = {'d', 0};
    void *order = ucol_open("fr", &error);
    printf("%d %d %d\\n", error <= 0, u_strlen(a), ucol_strcoll(order, a, -1, c, -1));
    printf("%d\\n", ucol_strcoll(order, b, -1, a, -1));
    ucol_close(order);
    void *parser = XML_ParserCreate(0);
    XML_SetElementHandler(parser, start, end);
    printf("%d %d\\n", XML_Parse(parser, "<a><b c='d'/></a>", 17, 1), elements);
    XML_ParserFree(parser);
    return 0;
}
"""


def main():
    mrun, cc, ld, sdk = sys.argv[1], sys.argv[2].split(), sys.argv[3].split(), sys.argv[4]
    if not ctypes.util.find_library("icui18n") or not ctypes.util.find_library("expat"):
        print("host libraries: skipped, no ICU or expat here")
        return
    with tempfile.TemporaryDirectory() as tmp:
        tmp = Path(tmp)
        for name, (path, symbols) in LIBRARIES.items():
            (tmp / f"lib{name}.tbd").write_text(
                "--- !tapi-tbd\ntbd-version: 4\ntargets: [ x86_64-macos ]\n"
                f"install-name: '{path}'\nexports:\n  - targets: [ x86_64-macos ]\n    symbols: [ {', '.join(symbols)} ]\n...\n")
        (tmp / "main.c").write_text(MAIN)
        subprocess.run([*cc, "-target", "x86_64-apple-macos11", "-O1", "-w", "-c", "-o", tmp / "main.o", tmp / "main.c"], check=True)
        subprocess.run([*ld, "-arch", "x86_64", "-platform_version", "macos", "11.0", "11.0", "-e", "_main", "-L", sdk, "-L", tmp,
                        "-lSystem", "-licucore", "-lexpat", "-o", tmp / "main", tmp / "main.o"], check=True)
        out = subprocess.run([mrun, tmp / "main"], capture_output=True, text=True, timeout=60)
        expected = "1 4 -1\n-1\n1 11\n"
        if out.stdout != expected or out.returncode:
            sys.exit(f"host libraries: got {out.stdout!r}, expected {expected!r}\n{out.stderr}")
    print("host libraries: ok")


main()
