#!/usr/bin/env python3
"""The libraries that programs find in macOS and bitten in the host: ICU,
expat, libffi, ncurses, libedit and CUPS, with the places where they differ."""
import ctypes.util
import os
import pty
import subprocess
import sys
import tempfile
from pathlib import Path

LIBRARIES = {
    "icucore": ("/usr/lib/libicucore.A.dylib", ["_ucol_open", "_ucol_strcoll", "_ucol_close", "_u_strlen", "_uloc_getDefault"]),
    "ffi": ("/usr/lib/libffi.dylib", ["_ffi_prep_cif", "_ffi_call", "_ffi_closure_alloc", "_ffi_closure_free", "_ffi_prep_closure_loc",
                                      "_ffi_type_pointer", "_ffi_type_double", "_ffi_type_sint32", "_ffi_type_uint8"]),
    "expat": ("/usr/lib/libexpat.1.dylib", ["_XML_ParserCreate", "_XML_SetElementHandler", "_XML_Parse", "_XML_ParserFree"]),
}
SCREEN_LIBRARIES = {
    "ncurses": ("/usr/lib/libncurses.5.4.dylib",
                ["_newterm", "_initscr", "_endwin", "_LINES", "_COLS", "_stdscr", "_acs_map", "_mvwadd_wch", "_mvwin_wch", "_setcchar",
                 "_getcchar", "_mousemask", "_ungetmouse", "_getmouse", "_cur_term", "_newwin", "_wprintw", "_mvwinnstr", "_wgetch", "_keypad"]),
    "panel": ("/usr/lib/libpanel.5.4.dylib", ["_new_panel", "_panel_above", "_hide_panel", "_update_panels", "_set_panel_userptr", "_panel_userptr"]),
    "edit": ("/usr/lib/libedit.3.dylib",
             ["_readline", "_add_history", "_history_get", "_using_history", "_history_length", "_rl_instream", "_rl_outstream", "_rl_readline_name"]),
    "cups": ("/usr/lib/libcups.2.dylib",
             ["_cupsAddOption", "_cupsGetOption", "_cupsParseOptions", "_cupsFreeOptions", "_ippNewRequest", "_ippAddString",
              "_ippFindAttribute", "_ippGetString", "_ippGetOperation", "_ippDelete", "_httpError", "_httpConnect2", "_cupsLastError"]),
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
/* The structures as Apple's ffi.h has them: a closure's trampoline is 24 bytes. */
typedef struct type { unsigned long size; unsigned short alignment, type; struct type **elements; } ffi_type;
typedef struct { int abi; unsigned nargs; ffi_type **args; ffi_type *result; unsigned bytes, flags; } ffi_cif;
typedef struct { char trampoline[24]; ffi_cif *cif; void (*fun)(void); void *user_data; } ffi_closure;
int ffi_prep_cif(ffi_cif *, int, unsigned, ffi_type *, ffi_type **);
void ffi_call(ffi_cif *, void (*)(void), void *, void **);
ffi_closure *ffi_closure_alloc(unsigned long, void **);
void ffi_closure_free(void *);
int ffi_prep_closure_loc(ffi_closure *, ffi_cif *, void (*)(ffi_cif *, void *, void **, void *), void *, void *);
extern ffi_type ffi_type_pointer, ffi_type_double, ffi_type_sint32, ffi_type_uint8;
static double mixed(int a, double b, unsigned char c, double *d) { return a * b + c + *d; }
static void called(ffi_cif *cif, void *result, void **args, void *extra) {
    *(double *)result = *(int *)args[0] - *(double *)args[1] + *(unsigned char *)args[2] * *(double *)extra + **(double **)args[3];
}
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
    ffi_type *types[] = {&ffi_type_sint32, &ffi_type_double, &ffi_type_uint8, &ffi_type_pointer};
    ffi_cif cif;
    int n = -3, made = ffi_prep_cif(&cif, 2, 4, &ffi_type_double, types);
    double x = 2.5, y = 100, z = 0, *py = &y, ten = 10;
    unsigned char k = 200;
    void *values[] = {&n, &x, &k, &py}, *code[3];
    ffi_call(&cif, (void (*)(void))mixed, &z, values);
    printf("%d %d %g\\n", made, cif.nargs, z);
    ffi_closure *closures[3];
    for (int i = 0; i < 3; i++) {
        closures[i] = ffi_closure_alloc(sizeof(ffi_closure), &code[i]);
        made |= ffi_prep_closure_loc(closures[i], &cif, called, &ten, code[i]);
    }
    for (int i = 0; i < 3; i++) z = ((double (*)(int, double, unsigned char, double *))code[i])(i, x, k, &y);
    for (int i = 0; i < 3; i++) ffi_closure_free(closures[i]);
    printf("%d %g\\n", made, z);
    return 0;
}
"""
SCREEN = """
#define NULL ((void *)0)
typedef unsigned uint32_t;
typedef int wchar_t;
typedef struct file FILE;
extern FILE *__stdinp, *__stdoutp, *__stderrp, *tmpfile(void);
int fprintf(FILE *, const char *, ...), fputs(const char *, FILE *), strcmp(const char *, const char *);
char *setlocale(int, const char *);
void rewind(FILE *), *memset(void *, int, unsigned long);
typedef struct window WINDOW;
typedef struct { uint32_t attributes; wchar_t text[5]; } cchar_t;      /* 24 bytes: no colour of its own */
typedef struct { short id; int x, y, z; unsigned long state; } MEVENT;
typedef struct { const char *line; void *data; } HIST_ENTRY;
typedef struct { char *name, *value; } cups_option_t;
void *newterm(const char *, FILE *, FILE *), *new_panel(WINDOW *), *panel_above(void *);
extern void *cur_term;
WINDOW *newwin(int, int, int, int);
extern WINDOW *stdscr;
extern int LINES, COLS, history_length;
int endwin(void), mvwadd_wch(WINDOW *, int, int, const cchar_t *), mvwin_wch(WINDOW *, int, int, cchar_t *);
int setcchar(cchar_t *, const wchar_t *, uint32_t, short, const void *), getcchar(const cchar_t *, wchar_t *, uint32_t *, short *, void *);
unsigned long mousemask(unsigned long, unsigned long *);
int ungetmouse(MEVENT *), getmouse(MEVENT *), wprintw(WINDOW *, const char *, ...), mvwinnstr(WINDOW *, int, int, char *, int);
int wgetch(WINDOW *), keypad(WINDOW *, _Bool), hide_panel(void *), set_panel_userptr(void *, const void *);
const void *panel_userptr(void *);
void update_panels(void);
extern uint32_t acs_map[];
char *readline(const char *);
int add_history(const char *);
HIST_ENTRY *history_get(int);
void using_history(void);
extern FILE *rl_instream, *rl_outstream;
extern const char *rl_readline_name;
int cupsAddOption(const char *, const char *, int, cups_option_t **), cupsParseOptions(const char *, int, cups_option_t **);
const char *cupsGetOption(const char *, int, cups_option_t *), *ippGetString(void *, int, const char **);
void cupsFreeOptions(int, cups_option_t *), *ippNewRequest(int), ippDelete(void *);
void *ippAddString(void *, int, int, const char *, const char *, const char *), *ippFindAttribute(void *, const char *, int);
int ippGetOperation(void *), cupsLastError(void);
#define CHECK(x) do { if (!(x)) fprintf(__stderrp, "line %d: %s\\n", __LINE__, #x); } while (0)

static void screen(void) {
    setlocale(0, "");
    CHECK(newterm("xterm", __stdoutp, __stdinp) && cur_term && stdscr && LINES == 24 && COLS == 80);
    CHECK((acs_map['q'] & 0xff) && (acs_map['q'] & 1u << 22)); /* A_ALTCHARSET */
    cchar_t list[3], one;
    memset(list, 0x55, sizeof list);
    uint32_t attributes = 0;
    short pair = 9;
    wchar_t text[6] = {0};
    CHECK(!setcchar(&list[1], L"\\u00e9", 1u << 21, 0, NULL)); /* A_BOLD */
    CHECK(list[2].attributes == 0x55555555 && list[0].text[4] == 0x55555555);
    CHECK(!mvwadd_wch(stdscr, 3, 4, &list[1]) && !mvwin_wch(stdscr, 3, 4, &one));
    CHECK(!getcchar(&one, text, &attributes, &pair, NULL) && text[0] == 0xe9 && attributes == 1u << 21 && pair == 0);
    /* the fourth button's bits are at 18 here, and the modifiers' at 24 */
    unsigned long all = 0x80000ul | 0x2 | 0x1000000, old = 1;
    CHECK(mousemask(all, &old) == all && old == 0 && mousemask(all, &old) == all && old == all);
    MEVENT in = {0, 5, 6, 0, 0x80000ul}, out;
    memset(&out, 0x55, sizeof out);
    CHECK(!ungetmouse(&in) && !getmouse(&out) && out.x == 5 && out.y == 6 && out.state == 0x80000ul);
    WINDOW *w = newwin(3, 20, 1, 1);
    char line[21] = "";
    CHECK(!wprintw(w, "%s-%d", "text", 42) && mvwinnstr(w, 0, 0, line, 7) == 7 && !strcmp(line, "text-42"));
    void *a = new_panel(w), *b = new_panel(newwin(3, 20, 2, 2));
    CHECK(a && panel_above(a) == b && !set_panel_userptr(a, line) && panel_userptr(a) == line);
    CHECK(!hide_panel(b) && !panel_above(a));
    update_panels();
    endwin();
}
static void lines(void) {
    CHECK(rl_readline_name != NULL);
    FILE *in = tmpfile(), *out = tmpfile();
    fputs("first line\\nsecond\\n", in);
    rewind(in);
    rl_instream = in;
    rl_outstream = out;
    char *line = readline("? ");
    CHECK(line && !strcmp(line, "first line"));
    using_history();
    add_history("one");
    add_history("two");
    CHECK(history_length == 2 && !strcmp(history_get(2)->line, "two"));
}
static void printing(void) {
    cups_option_t *options = NULL;
    int n = cupsParseOptions("media=a4 sides=one-sided", 0, &options);
    n = cupsAddOption("copies", "2", n, &options);
    CHECK(n == 3 && !strcmp(cupsGetOption("copies", n, options), "2") && !strcmp(cupsGetOption("media", n, options), "a4"));
    CHECK(!strcmp(options[0].name, "copies"));
    cupsFreeOptions(n, options);
    void *request = ippNewRequest(0x4002); /* CUPS-Get-Printers */
    ippAddString(request, 1, 0x42, "requesting-user-name", NULL, "someone");
    void *name = ippFindAttribute(request, "requesting-user-name", 0x42);
    CHECK(ippGetOperation(request) == 0x4002 && name && !strcmp(ippGetString(name, 0, NULL), "someone"));
    ippDelete(request);
}
int main(void) {
    screen();
    lines();
    printing();
    fputs("done\\n", __stderrp);
    return 0;
}
"""


def build(tmp, name, source, libraries, cc, ld, sdk):
    for library, (path, symbols) in libraries.items():
        (tmp / f"lib{library}.tbd").write_text(
            "--- !tapi-tbd\ntbd-version: 4\ntargets: [ x86_64-macos ]\n"
            f"install-name: '{path}'\nexports:\n  - targets: [ x86_64-macos ]\n    symbols: [ {', '.join(symbols)} ]\n...\n")
    (tmp / f"{name}.c").write_text(source)
    subprocess.run([*cc, "-target", "x86_64-apple-macos11", "-O1", "-w", "-c", "-o", tmp / f"{name}.o", tmp / f"{name}.c"], check=True)
    subprocess.run([*ld, "-arch", "x86_64", "-platform_version", "macos", "11.0", "11.0", "-e", "_main", "-L", sdk, "-L", tmp,
                    "-lSystem", *(f"-l{library}" for library in libraries), "-o", tmp / name, tmp / f"{name}.o"], check=True)
    return tmp / name


def on_terminal(command):
    """What the command writes to standard error, with a terminal of 80 by 24 for the rest."""
    ours, theirs = pty.openpty()
    env = {**os.environ, "TERM": "xterm", "LINES": "24", "COLUMNS": "80", "LC_ALL": "C.UTF-8"}
    p = subprocess.Popen(command, stdin=theirs, stdout=theirs, stderr=subprocess.PIPE, text=True, env=env, start_new_session=True)
    os.close(theirs)
    os.set_blocking(ours, False)
    try:
        error = p.communicate(timeout=60)[1]
    finally:
        p.kill()
        os.close(ours)
    return p.returncode, error


def main():
    mrun, cc, ld, sdk = sys.argv[1], sys.argv[2].split(), sys.argv[3].split(), sys.argv[4]
    if not ctypes.util.find_library("icui18n") or not ctypes.util.find_library("expat") or not ctypes.util.find_library("ffi"):
        print("host libraries: skipped, no ICU, expat or libffi here")
        return
    with tempfile.TemporaryDirectory() as tmp:
        program = build(Path(tmp), "main", MAIN, LIBRARIES, cc, ld, sdk)
        out = subprocess.run([mrun, program], capture_output=True, text=True, timeout=60)
        expected = "1 4 -1\n-1\n1 11\n0 4 292.5\n0 2099.5\n"
        if out.stdout != expected or out.returncode:
            sys.exit(f"host libraries: got {out.stdout!r}, expected {expected!r}\n{out.stderr}")
        absent = [name for name in ("ncursesw", "panelw", "edit", "cups") if not ctypes.util.find_library(name)]
        if absent:
            print(f"host libraries: the terminal's and CUPS are skipped, no {' or '.join(absent)} here")
        else:
            status, error = on_terminal([mrun, build(Path(tmp), "screen", SCREEN, SCREEN_LIBRARIES, cc, ld, sdk)])
            if status or error != "done\n":
                sys.exit(f"host libraries: exit {status}\n{error}")
    print("host libraries: ok")


main()
