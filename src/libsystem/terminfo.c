/* libncurses' terminal descriptions (terminfo and the older termcap calls),
 * from the host's libtinfo, which every Linux system with a shell has. Its
 * TERMINAL begins with the same TERMTYPE as Darwin's ncurses 5.4, so
 * programs may read cur_term's capability arrays. */
#define _GNU_SOURCE
#include <dlfcn.h>
#include <pthread.h>
#include <stdarg.h>
#include <stdlib.h>
#include <string.h>

#include "dx.h"

static void *library;
static void *d_cur_term;
static char *d_BC, *d_UP, d_PC;
static short d_ospeed;
DX_EXPORT("_cur_term", &d_cur_term);
DX_EXPORT("_BC", &d_BC);
DX_EXPORT("_UP", &d_UP);
DX_EXPORT("_PC", &d_PC);
DX_EXPORT("_ospeed", &d_ospeed);

static void open_library(void) {
    static const char *const names[] = {"libtinfo.so.6", "libncursesw.so.6", "libncurses.so.6", "libtinfo.so.5", NULL};
    for (int i = 0; names[i] && !library; i++) library = dlopen(names[i], RTLD_NOW | RTLD_LOCAL);
    if (!library) dx_log(0, "ncurses: the host has no libtinfo; terminal descriptions are unavailable");
}
static void *host(const char *name) {
    static pthread_once_t once = PTHREAD_ONCE_INIT;
    pthread_once(&once, open_library);
    return library ? dlsym(library, name) : NULL;
}

/* The program's copies of the library's variables, both ways. */
static void before(void) {
    char **up = host("UP"), **bc = host("BC"), *pc = host("PC");
    short *speed = host("ospeed");
    if (up && d_UP) *up = d_UP;
    if (bc && d_BC) *bc = d_BC;
    if (pc) *pc = d_PC;
    if (speed) *speed = d_ospeed;
}
static void after(void) {
    void **term = host("cur_term");
    char *pc = host("PC");
    short *speed = host("ospeed");
    if (term) d_cur_term = *term;
    if (pc) d_PC = *pc;
    if (speed) d_ospeed = *speed;
}

/* ncurses has started or changed a terminal by itself. */
void dx_terminfo_changed(void) { after(); }

#define TERM_FN(ret, name, params, args, missing)                            \
    static ret d_##name params {                                             \
        ret(*fn) params = host(#name);                                       \
        if (!fn) return missing;                                             \
        before();                                                            \
        ret r = fn args;                                                     \
        after();                                                             \
        return r;                                                            \
    }                                                                        \
    DX_FN(name)
TERM_FN(int, setupterm, (const char *term, int fd, int *error), (term, fd, error), (error ? (*error = -1) : 0, -1));
TERM_FN(void *, set_curterm, (void *term), (term), NULL);
TERM_FN(int, del_curterm, (void *term), (term), -1);
TERM_FN(int, tigetflag, (const char *name), (name), -1);
TERM_FN(int, tigetnum, (const char *name), (name), -2);
TERM_FN(char *, tigetstr, (const char *name), (name), (char *)-1);
TERM_FN(int, tputs, (const char *s, int lines, int (*put)(int)), (s, lines, put), -1);
TERM_FN(int, putp, (const char *s), (s), -1);
TERM_FN(int, tgetent, (char *buffer, const char *term), (buffer, term), -1);
TERM_FN(int, tgetflag, (const char *id), (id), 0);
TERM_FN(int, tgetnum, (const char *id), (id), -1);
TERM_FN(char *, tgetstr, (const char *id, char **area), (id, area), NULL);
TERM_FN(char *, tgoto, (const char *s, int column, int row), (s, column, row), NULL);

static char *d_tparm(const char *s, ...) {
    char *(*fn)(const char *, ...) = host("tparm");
    long a[9];
    va_list ap;
    va_start(ap, s);
    for (int i = 0; i < 9; i++) a[i] = va_arg(ap, long);
    va_end(ap);
    return fn ? fn(s, a[0], a[1], a[2], a[3], a[4], a[5], a[6], a[7], a[8]) : NULL;
}
DX_FN(tparm);
