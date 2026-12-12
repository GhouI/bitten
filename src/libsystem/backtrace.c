/* Read-only x86-64 frame-pointer backtrace diagnostics for Darwin:
 * _Unwind_Backtrace, _Unwind_GetIP, _Unwind_GetIPInfo, _Unwind_GetCFA,
 * backtrace, backtrace_symbols, and backtrace_symbols_fd.
 *
 * This is a diagnostic walker, not a Mach-O exception unwinder: it relies on
 * frame pointers and verifies stack bounds and page residency via mincore so
 * frameless functions cannot fault the walker. */
#define _GNU_SOURCE
#include <dlfcn.h>
#include <errno.h>
#include <pthread.h>
#include <stdint.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <sys/mman.h>
#include <unistd.h>

#include "dx.h"

enum {
    DX_URC_NO_REASON = 0,
    DX_URC_END_OF_STACK = 5,
    DX_BACKTRACE_MAX = 512,
};

struct dx_unwind_context {
    uintptr_t ip;
    uintptr_t cfa;
};

struct dx_stack_frame {
    uintptr_t older;
    uintptr_t return_ip;
};

typedef int (*dx_unwind_visitor)(struct dx_unwind_context *, void *);

static int readable_frame(uintptr_t addr) {
    static const uintptr_t pg = 4096;
    uintptr_t a = addr & ~(pg - 1);
    uintptr_t e = addr + sizeof(struct dx_stack_frame);
    if (e < addr) return 0;
    unsigned char v;
    for (; a < e; a += pg)
        if (mincore((void *)a, (size_t)pg, &v) != 0) return 0;
    return 1;
}

static int get_stack_bounds(uintptr_t *low_out, uintptr_t *last_out) {
    pthread_attr_t attr;
    if (pthread_getattr_np(pthread_self(), &attr) != 0) return 0;
    void *stack = NULL;
    size_t size = 0;
    int err = pthread_attr_getstack(&attr, &stack, &size);
    pthread_attr_destroy(&attr);
    if (err != 0 || size < sizeof(struct dx_stack_frame)) return 0;
    uintptr_t low = (uintptr_t)stack;
    *low_out = low;
    *last_out = low + size - sizeof(struct dx_stack_frame);
    return 1;
}

static int valid_frame_ptr(uintptr_t addr, uintptr_t low, uintptr_t last) {
    return addr >= low && addr <= last &&
           (addr % _Alignof(struct dx_stack_frame)) == 0 &&
           readable_frame(addr);
}

static int d_unwind_backtrace(dx_unwind_visitor visit, void *arg) {
    if (!visit) return DX_URC_END_OF_STACK;
    uintptr_t prior = (uintptr_t)__builtin_frame_address(0);
    struct dx_unwind_context context = {
        .ip = (uintptr_t)__builtin_return_address(0),
        .cfa = prior + sizeof(struct dx_stack_frame),
    };
    if (!context.ip) return DX_URC_END_OF_STACK;
    int result = visit(&context, arg);
    if (result) return result;

    uintptr_t low = 0, last = 0;
    if (!get_stack_bounds(&low, &last) || !valid_frame_ptr(prior, low, last))
        return DX_URC_END_OF_STACK;

    uintptr_t frame = ((const struct dx_stack_frame *)prior)->older;
    for (int depth = 0; depth < DX_BACKTRACE_MAX && frame > prior &&
                        valid_frame_ptr(frame, low, last);
         depth++) {
        const struct dx_stack_frame *fp = (const struct dx_stack_frame *)frame;
        if (!fp->return_ip) break;
        context.ip = fp->return_ip;
        context.cfa = frame + sizeof(struct dx_stack_frame);
        result = visit(&context, arg);
        if (result) return result;
        prior = frame;
        frame = fp->older;
    }
    return DX_URC_END_OF_STACK;
}
DX_EXPORT("__Unwind_Backtrace", d_unwind_backtrace);

static uintptr_t d_unwind_get_ip(const struct dx_unwind_context *context) {
    return context ? context->ip : 0;
}
DX_EXPORT("__Unwind_GetIP", d_unwind_get_ip);

static uintptr_t d_unwind_get_ip_info(const struct dx_unwind_context *context, int *ip_before_insn) {
    if (ip_before_insn) *ip_before_insn = 0;
    return context ? context->ip : 0;
}
DX_EXPORT("__Unwind_GetIPInfo", d_unwind_get_ip_info);

static uintptr_t d_unwind_get_cfa(const struct dx_unwind_context *context) {
    return context ? context->cfa : 0;
}
DX_EXPORT("__Unwind_GetCFA", d_unwind_get_cfa);

static int d_backtrace(void **array, int size) {
    if (!array || size <= 0) return 0;
    int count = 0;
    uintptr_t ret0 = (uintptr_t)__builtin_return_address(0);
    if (!ret0) return 0;
    array[count++] = (void *)ret0;
    if (count >= size) return count;

    uintptr_t low = 0, last = 0;
    uintptr_t prior = (uintptr_t)__builtin_frame_address(0);
    if (!get_stack_bounds(&low, &last) || !valid_frame_ptr(prior, low, last))
        return count;

    uintptr_t frame = ((const struct dx_stack_frame *)prior)->older;
    int limit = size < DX_BACKTRACE_MAX ? size : DX_BACKTRACE_MAX;
    while (count < limit && frame > prior && valid_frame_ptr(frame, low, last)) {
        const struct dx_stack_frame *fp = (const struct dx_stack_frame *)frame;
        if (!fp->return_ip) break;
        array[count++] = (void *)fp->return_ip;
        prior = frame;
        frame = fp->older;
    }
    return count;
}
DX_FN(backtrace);

static const char *base_name(const char *path) {
    if (!path || !*path) return "???";
    const char *slash = strrchr(path, '/');
    return slash && slash[1] ? slash + 1 : path;
}

static int format_frame(int idx, const void *addr, char *buf, size_t cap) {
    uintptr_t pc = (uintptr_t)addr;
    const char *img = NULL;
    uintptr_t base = 0;
    if (dx_image_for_address(addr, &img, &base)) {
        uintptr_t sym_addr = 0;
        const char *sym = dx_symbol_for_address(addr, &sym_addr);
        if (sym) {
            if (sym[0] == '_') sym++;
            return snprintf(buf, cap, "%-4d%-35s 0x%016lx %s + %lu", idx, base_name(img),
                            (unsigned long)pc, sym, (unsigned long)(pc - sym_addr));
        }
        return snprintf(buf, cap, "%-4d%-35s 0x%016lx 0x%lx + %lu", idx, base_name(img),
                        (unsigned long)pc, (unsigned long)base, (unsigned long)(pc - base));
    }
    Dl_info dli;
    if (dladdr(addr, &dli) && dli.dli_fname) {
        if (dli.dli_sname) {
            return snprintf(buf, cap, "%-4d%-35s 0x%016lx %s + %lu", idx, base_name(dli.dli_fname),
                            (unsigned long)pc, dli.dli_sname,
                            (unsigned long)(pc - (uintptr_t)dli.dli_saddr));
        }
        return snprintf(buf, cap, "%-4d%-35s 0x%016lx 0x%lx + %lu", idx, base_name(dli.dli_fname),
                        (unsigned long)pc, (unsigned long)(uintptr_t)dli.dli_fbase,
                        (unsigned long)(pc - (uintptr_t)dli.dli_fbase));
    }
    return snprintf(buf, cap, "%-4d%-35s 0x%016lx 0x0 + %lu", idx, "???",
                    (unsigned long)pc, (unsigned long)pc);
}

static char **d_backtrace_symbols(void *const *array, int size) {
    if (size < 0 || (size > 0 && !array)) return NULL;
    if (size == 0) return calloc(1, sizeof(char *));

    size_t total_str = 0;
    for (int i = 0; i < size; i++) {
        int need = format_frame(i, array[i], NULL, 0);
        if (need < 0) return NULL;
        total_str += (size_t)need + 1;
    }
    size_t table_bytes = (size_t)size * sizeof(char *);
    if (table_bytes > SIZE_MAX - total_str) return NULL;
    char *block = malloc(table_bytes + total_str);
    if (!block) return NULL;

    char **out = (char **)block;
    char *cursor = block + table_bytes;
    size_t rem = total_str;
    for (int i = 0; i < size; i++) {
        out[i] = cursor;
        int n = format_frame(i, array[i], cursor, rem);
        size_t adv = (n >= 0 && (size_t)n < rem) ? (size_t)n + 1 : rem;
        cursor += adv;
        rem -= adv;
    }
    return out;
}
DX_FN(backtrace_symbols);

static void d_backtrace_symbols_fd(void *const *array, int size, int fd) {
    if (!array || size <= 0 || fd < 0) return;
    char line[512];
    for (int i = 0; i < size; i++) {
        int n = format_frame(i, array[i], line, sizeof line - 1);
        if (n < 0) continue;
        size_t len = (size_t)n;
        if (len >= sizeof line - 1) len = sizeof line - 2;
        line[len++] = '\n';
        const char *p = line;
        while (len > 0) {
            ssize_t w = write(fd, p, len);
            if (w < 0) {
                if (errno == EINTR) continue;
                return;
            }
            p += w;
            len -= (size_t)w;
        }
    }
}
DX_FN(backtrace_symbols_fd);
