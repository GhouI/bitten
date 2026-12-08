/* Carbon Pasteboard Manager references to Bitten's existing AppKit boards. */
#include <stdbool.h>

#include "../corefoundation/cf.h"
#include "dx_objc.h"

typedef void *id;

struct pasteboard {
    struct cf_object base;
    const void *name;
    id native;
    long last_change;
    bool owner;
};

static void (*msg)(void);
#define SEND(ret, ...) ((ret (*)(__VA_ARGS__))msg)

static void destroy_pasteboard(void *object) {
    struct pasteboard *board = object;
    d_CFRelease(board->name);
    d_CFRelease(board->native);
}
static const struct cf_ops pasteboard_ops = {.destroy = destroy_pasteboard};
CF_TYPE_ID(Pasteboard, CF_PASTEBOARD);

static long change_count(const struct pasteboard *board) {
    return SEND(long, id, dx_sel)(board->native, dx_sel_register("changeCount"));
}

static int d_PasteboardCreate(const struct cf_string *name, struct pasteboard **out) {
    if (!out) return -50;
    *out = NULL;
    if (name && d_CFGetTypeID(name) != CF_STRING) return -50;
    if (!msg) msg = dx_registry_lookup("_objc_msgSend");
    id cls = (id)dx_objc_lookup_class("NSPasteboard");
    if (!msg || !cls) return -4;
    const void *clipboard = d___CFStringMakeConstantString("com.apple.pasteboard.clipboard");
    const void *find = d___CFStringMakeConstantString("com.apple.pasteboard.find");
    const void *drag = d___CFStringMakeConstantString("com.apple.pasteboard.drag");
    id native;
    if (!name) native = SEND(id, id, dx_sel)(cls, dx_sel_register("pasteboardWithUniqueName"));
    else if (d_CFEqual(name, clipboard)) native = SEND(id, id, dx_sel)(cls, dx_sel_register("generalPasteboard"));
    else {
        const void *cocoa = name;
        if (d_CFEqual(name, find)) cocoa = d___CFStringMakeConstantString("Apple CFPasteboard find");
        else if (d_CFEqual(name, drag)) cocoa = d___CFStringMakeConstantString("Apple CFPasteboard drag");
        native = SEND(id, id, dx_sel, id)(cls, dx_sel_register("pasteboardWithName:"), (id)cocoa);
    }
    if (!native) return -4;
    struct pasteboard *board = cf_alloc(NULL, sizeof *board, CF_PASTEBOARD, &pasteboard_ops);
    if (!board) return -108;
    board->native = (id)d_CFRetain(native);
    board->name = d_CFRetain(name ? (const void *)name : SEND(id, id, dx_sel)(native, dx_sel_register("name")));
    board->last_change = change_count(board);
    *out = board;
    return 0;
}
DX_FN(PasteboardCreate);

static int d_PasteboardCopyName(const struct pasteboard *board, const void **out) {
    if (!out) return -50;
    *out = NULL;
    if (d_CFGetTypeID(board) != CF_PASTEBOARD) return -50;
    *out = d_CFRetain(board->name);
    return 0;
}
DX_FN(PasteboardCopyName);

static int d_PasteboardClear(struct pasteboard *board) {
    if (d_CFGetTypeID(board) != CF_PASTEBOARD) return -50;
    board->last_change = SEND(long, id, dx_sel)(board->native, dx_sel_register("clearContents"));
    board->owner = true;
    return 0;
}
DX_FN(PasteboardClear);

static uint32_t d_PasteboardSynchronize(struct pasteboard *board) {
    if (d_CFGetTypeID(board) != CF_PASTEBOARD) return 0;
    /* Ask AppKit to read items first so any explicitly configured clipboard
     * backing is synchronized before querying its change counter. */
    SEND(id, id, dx_sel)(board->native, dx_sel_register("pasteboardItems"));
    long now = change_count(board);
    if (now != board->last_change) {
        board->last_change = now;
        board->owner = false;
        return 1; /* kPasteboardModified */
    }
    return board->owner ? 2 : 0;
}
DX_FN(PasteboardSynchronize);

static int d_PasteboardGetItemCount(const struct pasteboard *board, uint32_t *out) {
    if (!out || d_CFGetTypeID(board) != CF_PASTEBOARD) return -50;
    id items = SEND(id, id, dx_sel)(board->native, dx_sel_register("pasteboardItems"));
    *out = items ? (uint32_t)SEND(unsigned long, id, dx_sel)(items, dx_sel_register("count")) : 0;
    return 0;
}
DX_FN(PasteboardGetItemCount);

typedef int (*promise_keeper)(struct pasteboard *, const void *, const struct cf_string *, void *);
static int d_PasteboardSetPromiseKeeper(struct pasteboard *board, promise_keeper callback, void *context) {
    if (d_CFGetTypeID(board) != CF_PASTEBOARD) return -50;
    /* Delayed flavor providers are not present in the AppKit backing store.
     * Report the real limitation rather than silently dropping a callback. */
    (void)callback;
    (void)context;
    return -4;
}
DX_FN(PasteboardSetPromiseKeeper);
