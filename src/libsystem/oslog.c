/* Unified logging (os_log) and signposts.
 *
 * Log handles are Objective-C objects of class OS_os_log, as Swift expects
 * (it sees them as the class OSLog). Messages are formatted from the format
 * string and the encoded argument buffer compiled code builds, and written
 * to stderr: errors and faults always, other levels with BITTEN_LOG=1. */
#include <pthread.h>
#include <stdarg.h>
#include <stdbool.h>
#include <stdint.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>

#include "dx.h"
#include "dx_objc.h"

struct os_log_s {
    void *isa;
    char *subsystem;
    char *category;
    int disabled;
};

struct os_log_s d_os_log_default = {NULL, "", "", 0};
struct os_log_s d_os_log_disabled = {NULL, "", "", 1};
DX_EXPORT("__os_log_default", &d_os_log_default);
DX_EXPORT("__os_log_disabled", &d_os_log_disabled);

static void *log_retain(void *o) { return o; }   /* log handles live forever, as on macOS */
static void log_release(void *o) {}

/* The class lives in exported storage: Swift code refers to
 * _OBJC_CLASS_$_OS_os_log (OSLog) by symbol. Built right after the
 * Objective-C runtime starts. */
static struct { void *w[5]; } os_log_cls, os_log_meta;
DX_EXPORT("_OBJC_CLASS_$_OS_os_log", &os_log_cls);
DX_EXPORT("_OBJC_METACLASS_$_OS_os_log", &os_log_meta);
static void *cls;
__attribute__((constructor(110))) static void log_class_init(void) {
    if (dx_os_object_class_in)
        cls = dx_os_object_class_in(&os_log_cls, &os_log_meta, "OS_os_log", log_retain, log_release);
    d_os_log_default.isa = cls;
    d_os_log_disabled.isa = cls;
}
static void *log_class(void) { return cls; }

static struct os_log_s *d_os_log_create(const char *subsystem, const char *category) {
    struct os_log_s *l = calloc(1, sizeof *l);
    l->isa = log_class();
    l->subsystem = strdup(subsystem ? subsystem : "");
    l->category = strdup(category ? category : "");
    return l;
}
DX_FN(os_log_create);
/* What <os/log.h> called before macOS 10.12's release: Sparkle 1 still does. */
static struct os_log_s *d__os_log_create(void *dso, const char *subsystem, const char *category) {
    (void)dso;
    return d_os_log_create(subsystem, category);
}
DX_FN(_os_log_create);
/* os_log_create as Swift's OSLog(__subsystem:category:), which the overlay's
 * OSLog(subsystem:category:) delegates to. */
static struct os_log_s *d__bitten_os_log_init(const char *subsystem, const char *category) {
    return d_os_log_create(subsystem, category);
}
DX_FN(_bitten_os_log_init);
static struct os_log_s *d__bitten_os_log_default(void) { log_class(); return &d_os_log_default; }
DX_FN(_bitten_os_log_default);
static struct os_log_s *d__bitten_os_log_disabled(void) { log_class(); return &d_os_log_disabled; }
DX_FN(_bitten_os_log_disabled);

static int verbose_logs(void) {
    static int v = -1;
    if (v < 0) {
        const char *e = getenv("BITTEN_LOG");
        v = e && *e && strcmp(e, "0") != 0;
    }
    return v;
}

enum { TYPE_DEFAULT = 0, TYPE_INFO = 1, TYPE_DEBUG = 2, TYPE_ERROR = 0x10, TYPE_FAULT = 0x11 };

static bool d_os_log_type_enabled(struct os_log_s *log, uint8_t type) {
    log_class();
    if (log && log->disabled) return false;
    return type >= TYPE_ERROR || verbose_logs();
}
DX_FN(os_log_type_enabled);

/* An Objective-C object's -description as UTF-8. */
static const char *describe(void *obj) {
    if (!obj) return "(null)";
    dx_sel desc = dx_sel_register("description"), utf8 = dx_sel_register("UTF8String");
    void *(*msg)(void *, dx_sel) = dx_registry_lookup("_objc_msgSend");
    if (!msg) return "<object>";
    void *s = msg(obj, desc);
    const char *c = s ? (const char *)msg(s, utf8) : NULL;
    return c ? c : "<object>";
}

/* The argument buffer: [summary][count] then per argument
 * [descriptor: type << 4 | flags][size][data]. Types: 0 scalar,
 * 2 C string, 3 pointer/data, 4 Objective-C object. */
static void format_message(char *out, size_t cap, const char *fmt, const uint8_t *buf, uint32_t size) {
    size_t n = 0;
    const uint8_t *p = buf ? buf + 2 : NULL, *end = buf ? buf + size : NULL;
    unsigned remaining = buf && size >= 2 ? buf[1] : 0;
#define PUT(c) do { if (n + 1 < cap) out[n++] = (c); } while (0)
    for (const char *f = fmt; f && *f; f++) {
        if (*f != '%') {
            PUT(*f);
            continue;
        }
        f++;
        if (*f == '%') {
            PUT('%');
            continue;
        }
        if (*f == '{') { /* {public}, {private}, {bool}... */
            while (*f && *f != '}') f++;
            if (*f) f++;
        }
        while (*f && strchr("-+ #0123456789.*lhqjztL", *f)) f++;
        char conv = *f;
        if (!conv) break;
        char text[256] = "<redacted>";
        if (remaining && p && p + 2 <= end) {
            uint8_t desc = p[0], sz = p[1];
            const uint8_t *data = p + 2;
            if (data + sz > end) break;
            int type = desc >> 4;
            uint64_t v = 0;
            memcpy(&v, data, sz < 8 ? sz : 8);
            if (type == 2) {
                if (sz == sizeof(const char *)) {
                    const char *s;
                    memcpy(&s, data, sizeof s);
                    snprintf(text, sizeof text, "%s", s ? s : "(null)");
                }
            } else if (type == 4) {
                if (sz == sizeof(void *)) {
                    void *o;
                    memcpy(&o, data, sizeof o);
                    snprintf(text, sizeof text, "%s", describe(o));
                }
            } else if (conv == 'f' || conv == 'g' || conv == 'e') {
                if (sz == sizeof(double)) {
                    double d;
                    memcpy(&d, data, sizeof d);
                    snprintf(text, sizeof text, "%g", d);
                } else if (sz == sizeof(float)) {
                    float fl;
                    memcpy(&fl, data, sizeof fl);
                    snprintf(text, sizeof text, "%g", (double)fl);
                }
            } else if (conv == 'u' || conv == 'x' || conv == 'X' || conv == 'p') {
                if (sz == 4) v &= 0xffffffffu;
                snprintf(text, sizeof text, conv == 'u' ? "%llu" : "0x%llx", (unsigned long long)v);
            } else if (conv == 'c') {
                snprintf(text, sizeof text, "%c", (char)v);
            } else {
                long long s = sz == 4 ? (long long)(int32_t)v : sz == 2 ? (int16_t)v : sz == 1 ? (int8_t)v : (long long)v;
                snprintf(text, sizeof text, "%lld", s);
            }
            p = data + sz;
            remaining--;
        }
        for (const char *t = text; *t; t++) PUT(*t);
    }
#undef PUT
    out[n] = 0;
}

static void log_impl(struct os_log_s *log, uint8_t type, const char *format, uint8_t *buf, uint32_t size) {
    if (!d_os_log_type_enabled(log, type)) return;
    char msg[4096];
    format_message(msg, sizeof msg, format, buf, size);
    const char *level = type == TYPE_FAULT ? "fault" : type == TYPE_ERROR ? "error" : type == TYPE_DEBUG ? "debug"
                        : type == TYPE_INFO ? "info" : "default";
    if (log && log->subsystem && *log->subsystem)
        fprintf(stderr, "[%s:%s] %s: %s\n", log->subsystem, log->category, level, msg);
    else
        fprintf(stderr, "%s: %s\n", level, msg);
}

static void d__os_log_impl(void *dso, struct os_log_s *log, uint8_t type, const char *fmt, uint8_t *buf, uint32_t size) {
    log_impl(log, type, fmt, buf, size);
}
DX_EXPORT("__os_log_impl", d__os_log_impl);
DX_EXPORT("__os_log_error_impl", d__os_log_impl);
DX_EXPORT("__os_log_fault_impl", d__os_log_impl);
DX_EXPORT("__os_log_debug_impl", d__os_log_impl);

/* The variadic form of the same: its format may have {public} and %@. */
static void d__os_log_internal(void *dso, struct os_log_s *log, uint8_t type, const char *fmt, ...) {
    (void)dso;
    if (!fmt || !d_os_log_type_enabled(log, type)) return;
    char plain[1024];
    size_t n = 0;
    for (const char *f = fmt; *f && n + 1 < sizeof plain; f++) {
        plain[n++] = *f;
        if (*f != '%') continue;
        if (f[1] == '%' && n + 1 < sizeof plain) plain[n++] = *++f;
        else if (f[1] == '{' && strchr(f, '}')) f = strchr(f, '}');
    }
    plain[n] = 0;
    void *(*make)(void *, const char *, uint32_t) = dx_registry_lookup("_CFStringCreateWithCString");
    void *(*format)(void *, void *, void *, void *) = dx_registry_lookup("_CFStringCreateWithFormatAndArguments");
    if (!make || !format) return;
    va_list ap;
    va_start(ap, fmt);
    void *message = format(NULL, NULL, make(NULL, plain, 0x08000100 /* UTF-8 */), ap);
    va_end(ap);
    fprintf(stderr, "%s\n", describe(message));
}
DX_FN(_os_log_internal);

/* ---- signposts: accepted and dropped ------------------------------------------ */
static bool d_os_signpost_enabled(struct os_log_s *log) { return false; }
DX_FN(os_signpost_enabled);
static uint64_t d_os_signpost_id_generate(struct os_log_s *log) {
    static uint64_t next = 1;
    return __atomic_fetch_add(&next, 1, __ATOMIC_RELAXED);
}
DX_FN(os_signpost_id_generate);
static void d__os_signpost_emit_with_name_impl(void *dso, struct os_log_s *log, uint8_t type, uint64_t id,
                                              const char *name, const char *fmt, uint8_t *buf, uint32_t size) {}
DX_EXPORT("__os_signpost_emit_with_name_impl", d__os_signpost_emit_with_name_impl);

/* ---- os_activity / os_trace ---- */
struct dx_block_literal {
    void *isa;
    int flags;
    int reserved;
    void (*invoke)(void *);
};

static void d__os_activity_initiate(void *dso, const char *desc, uint32_t flags, void *block) {
    (void)dso; (void)desc; (void)flags;
    if (block) {
        struct dx_block_literal *b = block;
        if (b->invoke) b->invoke(b);
    }
}
DX_EXPORT("__os_activity_initiate", d__os_activity_initiate);

static void d__os_activity_initiate_f(void *dso, const char *desc, uint32_t flags, void *ctx, void (*fn)(void *)) {
    (void)dso; (void)desc; (void)flags;
    if (fn) fn(ctx);
}
DX_EXPORT("__os_activity_initiate_f", d__os_activity_initiate_f);

static void *d__os_activity_create(void *dso, const char *desc, void *parent, uint32_t flags) {
    (void)dso; (void)desc; (void)parent; (void)flags;
    return NULL;
}
DX_EXPORT("__os_activity_create", d__os_activity_create);

/* What stands for "the activity at hand" and "none" when one is created. */
static struct { void *isa; } activity_current, activity_none;
DX_EXPORT("__os_activity_current", &activity_current);
DX_EXPORT("__os_activity_none", &activity_none);
static void *activity_retain(void *activity) { return activity; }
static void activity_release(void *activity) { (void)activity; }
__attribute__((constructor(110))) static void activity_init(void) {
    if (dx_os_object_class)
        activity_current.isa = activity_none.isa = dx_os_object_class("OS_os_activity", NULL, activity_retain, activity_release);
}

static void d_os_activity_scope_enter(void *act, void *state) { (void)act; (void)state; }
DX_FN(os_activity_scope_enter);
static void d_os_activity_scope_leave(void *state) { (void)state; }
DX_FN(os_activity_scope_leave);

static void d__os_trace_with_buffer(void *dso, const char *msg, uint8_t type, const void *buf, size_t sz, void *cb) {
    (void)dso; (void)msg; (void)type; (void)buf; (void)sz; (void)cb;
}
DX_EXPORT("__os_trace_with_buffer", d__os_trace_with_buffer);

static bool d_os_trace_debug_enabled(void) { return false; }
DX_FN(os_trace_debug_enabled);
static bool d_os_trace_info_enabled(void) { return false; }
DX_FN(os_trace_info_enabled);
static bool d_os_trace_error_enabled(void) { return false; }
DX_FN(os_trace_error_enabled);
static bool d_os_trace_fault_enabled(void) { return false; }
DX_FN(os_trace_fault_enabled);
static void d__os_trace_set_mode(uint64_t mode) { (void)mode; }
DX_EXPORT("__os_trace_set_mode", d__os_trace_set_mode);
