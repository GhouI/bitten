/* Imports nobody provides: a stub that reports its name when it is called,
 * and the lists of what was missing. */
#define _GNU_SOURCE
#include <stdlib.h>
#include <string.h>
#include <sys/mman.h>

#include "loader_internal.h"

struct stub {
    struct stub *next;
    const char *name;
    void *code;
};
static struct stub *stubs;
static uint8_t *stub_arena;
static size_t stub_used, stub_cap;
int dx_stub_mode; /* 0 = abort on call, 1 = log and return 0 */

static uint64_t unimplemented_called(const char *name) {
    if (dx_stub_mode == 1) {
        dx_log(0, "unimplemented Darwin symbol called (returning 0): %s", name);
        return 0;
    }
    dx_fatal("unimplemented Darwin symbol called: %s\n"
             "  (set BITTEN_STUBS=zero to return 0 instead of aborting)",
             name);
}

#define MAX_STUB_ARENAS 64
#define STUB_SIZE 48
static uint8_t *arenas[MAX_STUB_ARENAS];
static int n_arenas;

/* The symbol name when `p` is an unimplemented-import stub, else NULL.
 * Data imports (descriptors, metadata) that nobody provides are bound to
 * stubs too, so runtime code handed one can say what is missing. */
/* The symbol name when `v` is 8 bytes read from a stub as if it were a
 * pointer-sized constant, else NULL. */
const char *dx_stub_value_name(uintptr_t v) {
    if ((v & 0xffff) != 0x08eb) return NULL;
    const char *name = (const char *)(v >> 16);
    for (struct stub *s = stubs; s; s = s->next)
        if (s->name == name) return name;
    return NULL;
}

const char *dx_stub_name(const void *p) {
    const uint8_t *b = p;
    for (int i = 0; i < n_arenas; i++) {
        if (b >= arenas[i] && b < arenas[i] + (1 << 20)) {
            if ((uintptr_t)(b - arenas[i]) % STUB_SIZE != 0) return "(inside a stub)";
            const char *name;
            memcpy(&name, b + 2, sizeof name);
            return name;
        }
    }
    return NULL;
}

void *dx_ldr_make_stub(const char *name) {
    for (struct stub *s = stubs; s; s = s->next)
        if (!strcmp(s->name, name)) return s->code;
    if (!stub_arena || stub_used + STUB_SIZE > stub_cap) {
        stub_cap = 1 << 20;
        stub_arena = mmap(NULL, stub_cap, PROT_READ | PROT_WRITE | PROT_EXEC,
                          MAP_PRIVATE | MAP_ANONYMOUS, -1, 0);
        if (stub_arena == MAP_FAILED) dx_fatal("cannot allocate stub arena");
        stub_used = 0;
        if (n_arenas < MAX_STUB_ARENAS) arenas[n_arenas++] = stub_arena;
    }
    struct stub *s = malloc(sizeof *s);
    s->name = strdup(name);
    uint8_t *c = stub_arena + stub_used;
    stub_used += STUB_SIZE;
    /* A frame of its own with the stack aligned: callers may reach the stub
     * by a tail call (Swift async and tail-calling code), leaving the stack
     * misaligned for the C handler. leave/ret keeps the return path intact
     * for BITTEN_STUBS=zero. */
    uint64_t n = (uint64_t)s->name, h = (uint64_t)unimplemented_called;
    /* The stub starts by jumping over its own name pointer, so a program
     * that reads it as data (an object constant it thinks it imported)
     * gets EB 08 followed by the name's address: dx_stub_value_name()
     * decodes that back. */
    c[0] = 0xeb; c[1] = 0x08; memcpy(c + 2, &n, 8);           /* jmp +8; .quad name */
    c[10] = 0x55;                                            /* push %rbp */
    c[11] = 0x48; c[12] = 0x89; c[13] = 0xe5;                /* mov %rsp, %rbp */
    c[14] = 0x48; c[15] = 0x83; c[16] = 0xe4; c[17] = 0xf0;  /* and $-16, %rsp */
    c[18] = 0x48; c[19] = 0xbf; memcpy(c + 20, &n, 8);       /* movabs $name, %rdi */
    c[28] = 0x48; c[29] = 0xb8; memcpy(c + 30, &h, 8);       /* movabs $handler, %rax */
    c[38] = 0xff; c[39] = 0xd0;                              /* call *%rax */
    c[40] = 0xc9;                                            /* leave */
    c[41] = 0xc3;                                            /* ret */
    s->code = c;
    s->next = stubs;
    stubs = s;
    return c;
}

/* ---- missing-import accounting --------------------------------------- */
struct missing {
    struct missing *next;
    char *sym, *lib, *image;
};
static struct missing *missing_head, *weak_head;
static int missing_count;

static int note_in(struct missing **head, struct dx_image *img, const char *lib, const char *sym) {
    for (struct missing *m = *head; m; m = m->next)
        if (!strcmp(m->sym, sym) && !strcmp(m->image, img->path)) return 0;
    struct missing *m = malloc(sizeof *m);
    m->sym = strdup(sym);
    m->lib = strdup(lib ? lib : "?");
    m->image = img->path;
    m->next = *head;
    *head = m;
    return 1;
}
void dx_ldr_note_missing(struct dx_image *img, const char *lib, const char *sym) {
    missing_count += note_in(&missing_head, img, lib, sym);
}
/* Weak imports of system libraries left unbound: programs test them for
 * NULL only when the OS version check says they may be absent, and we
 * answer as a recent macOS, so they are called. --check lists them. */
void dx_ldr_note_weak_missing(struct dx_image *img, const char *lib, const char *sym) {
    if (lib && (!strncmp(lib, "/System/", 8) || !strncmp(lib, "/usr/lib/", 9))) note_in(&weak_head, img, lib, sym);
}

int dx_missing_count(void) { return missing_count; }
void dx_missing_each(void (*cb)(const char *image, const char *lib, const char *sym, void *ctx),
                     void *ctx) {
    for (struct missing *m = missing_head; m; m = m->next) cb(m->image, m->lib, m->sym, ctx);
}
void dx_weak_missing_each(void (*cb)(const char *image, const char *lib, const char *sym, void *ctx),
                          void *ctx) {
    for (struct missing *m = weak_head; m; m = m->next) cb(m->image, m->lib, m->sym, ctx);
}
