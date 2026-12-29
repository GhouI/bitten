/* Carbon Pasteboard Manager (HIServices / ApplicationServices).
 *
 * Bridges PasteboardRef objects directly to AppKit's NSPasteboard when AppKit
 * is loaded so Carbon and Cocoa callers share the same named pasteboards,
 * change counts, items, flavors, and $BITTEN_CLIPBOARD synchronization. Falls
 * back to an in-process named store when AppKit is not loaded. */
#include <pthread.h>
#include <stdbool.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>

#include "../corefoundation/cf.h"
#include "dx_objc.h"

typedef void *id;
typedef int32_t OSStatus;
typedef unsigned long ItemCount;
typedef void *PasteboardItemID;
typedef uint32_t PasteboardSyncFlags;
typedef uint32_t PasteboardFlavorFlags;

enum {
    noErr = 0,
    unimpErr = -4,
    paramErr = -50,
    memFullErr = -108,
    badPasteboardSyncErr = -25130,
    badPasteboardIndexErr = -25131,
    badPasteboardItemErr = -25132,
    badPasteboardFlavorErr = -25133,
    duplicatePasteboardFlavorErr = -25134,
    notPasteboardOwnerErr = -25135,
    noPasteboardPromiseKeeperErr = -25136,
};

enum {
    kPasteboardModified = 1u << 0,
    kPasteboardClientIsOwner = 1u << 1,
};

/* ---- pure-C fallback backing store (when AppKit is not loaded) ---------- */

struct c_flavor {
    struct cf_string *type;
    struct cf_data *data;
    PasteboardFlavorFlags flags;
};

struct c_item {
    PasteboardItemID id;
    struct c_flavor *flavors;
    size_t flavor_count;
};

struct c_board {
    struct cf_string *name;
    long change_count;
    struct c_item *items;
    size_t item_count;
    struct c_board *next;
};

static pthread_mutex_t c_board_lock = PTHREAD_MUTEX_INITIALIZER;
static struct c_board *c_boards;
static unsigned long c_unique_seq;

static void c_items_free(struct c_item *items, size_t count) {
    for (size_t i = 0; i < count; i++) {
        for (size_t j = 0; j < items[i].flavor_count; j++) {
            d_CFRelease(items[i].flavors[j].type);
            d_CFRelease(items[i].flavors[j].data);
        }
        free(items[i].flavors);
    }
    free(items);
}

static struct c_item *c_items_clone(const struct c_item *src, size_t count) {
    if (!count) return NULL;
    struct c_item *dst = calloc(count, sizeof *dst);
    if (!dst) return NULL;
    for (size_t i = 0; i < count; i++) {
        dst[i].id = src[i].id;
        if (src[i].flavor_count) {
            dst[i].flavors = calloc(src[i].flavor_count, sizeof *dst[i].flavors);
            if (!dst[i].flavors) {
                c_items_free(dst, i);
                return NULL;
            }
            dst[i].flavor_count = src[i].flavor_count;
            for (size_t j = 0; j < src[i].flavor_count; j++) {
                dst[i].flavors[j].type = (struct cf_string *)d_CFRetain(src[i].flavors[j].type);
                dst[i].flavors[j].data = (struct cf_data *)d_CFRetain(src[i].flavors[j].data);
                dst[i].flavors[j].flags = src[i].flavors[j].flags;
            }
        }
    }
    return dst;
}

static struct c_board *c_board_find_or_create(const struct cf_string *name, struct cf_string **out_name) {
    struct cf_string *resolved = NULL;
    if (name) {
        resolved = d_CFStringCreateCopy(NULL, name);
    } else {
        char buf[64];
        pthread_mutex_lock(&c_board_lock);
        unsigned long seq = ++c_unique_seq;
        pthread_mutex_unlock(&c_board_lock);
        snprintf(buf, sizeof buf, "org.bitten.pasteboard.%lu", seq);
        resolved = d_CFStringCreateWithCString(NULL, buf, CF_UTF8);
    }
    if (!resolved) return NULL;

    pthread_mutex_lock(&c_board_lock);
    for (struct c_board *b = c_boards; b; b = b->next) {
        if (d_CFEqual(b->name, resolved)) {
            pthread_mutex_unlock(&c_board_lock);
            *out_name = resolved;
            return b;
        }
    }
    struct c_board *b = calloc(1, sizeof *b);
    if (!b) {
        pthread_mutex_unlock(&c_board_lock);
        d_CFRelease(resolved);
        return NULL;
    }
    b->name = (struct cf_string *)d_CFRetain(resolved);
    b->next = c_boards;
    c_boards = b;
    pthread_mutex_unlock(&c_board_lock);
    *out_name = resolved;
    return b;
}

/* ---- PasteboardRef CF object -------------------------------------------- */

struct pb_flavor_flag {
    struct cf_string *type;
    PasteboardFlavorFlags flags;
};

struct pb_native_item {
    PasteboardItemID id;
    id ns_item; /* +1 retained NSPasteboardItem */
    struct pb_flavor_flag *flags;
    size_t flag_count;
};

struct pasteboard {
    struct cf_object base;
    struct cf_string *name;
    const void *paste_location; /* where a promised file is to go, a CFURL */
    /* AppKit-bridged path (preferred when NSPasteboard is loaded): */
    id native;
    struct pb_native_item *native_items;
    size_t native_count;
    /* Pure-C fallback path (when AppKit is absent): */
    struct c_board *c_board;
    struct c_item *c_snapshot;
    size_t c_snapshot_count;
    long last_change;
    bool owner;
};

static void (*msg)(void);
#define SEND(ret, ...) ((ret (*)(__VA_ARGS__))msg)

static void native_items_clear(struct pasteboard *board) {
    for (size_t i = 0; i < board->native_count; i++) {
        d_CFRelease(board->native_items[i].ns_item);
        for (size_t j = 0; j < board->native_items[i].flag_count; j++)
            d_CFRelease(board->native_items[i].flags[j].type);
        free(board->native_items[i].flags);
    }
    free(board->native_items);
    board->native_items = NULL;
    board->native_count = 0;
}

static void destroy_pasteboard(void *object) {
    struct pasteboard *board = object;
    native_items_clear(board);
    c_items_free(board->c_snapshot, board->c_snapshot_count);
    d_CFRelease(board->name);
    d_CFRelease(board->native);
    if (board->paste_location) d_CFRelease(board->paste_location);
}
static const struct cf_ops pasteboard_ops = {.destroy = destroy_pasteboard};
CF_TYPE_ID(Pasteboard, CF_PASTEBOARD);

static long native_change_count(const struct pasteboard *board) {
    return SEND(long, id, dx_sel)(board->native, dx_sel_register("changeCount"));
}

static void snapshot_from_native_array(struct pasteboard *board, id items) {
    native_items_clear(board);
    if (!items) return;
    unsigned long n = SEND(unsigned long, id, dx_sel)(items, dx_sel_register("count"));
    if (!n) return;
    struct pb_native_item *arr = calloc(n, sizeof *arr);
    if (!arr) return;
    dx_sel sel_at = dx_sel_register("objectAtIndex:");
    for (unsigned long i = 0; i < n; i++) {
        id item = SEND(id, id, dx_sel, unsigned long)(items, sel_at, i);
        arr[i].id = (PasteboardItemID)(uintptr_t)(i + 1);
        arr[i].ns_item = (id)d_CFRetain(item);
    }
    board->native_items = arr;
    board->native_count = n;
}

static void snapshot_from_native(struct pasteboard *board) {
    id items = SEND(id, id, dx_sel)(board->native, dx_sel_register("pasteboardItems"));
    snapshot_from_native_array(board, items);
}

static void snapshot_from_c_board_locked(struct pasteboard *board) {
    c_items_free(board->c_snapshot, board->c_snapshot_count);
    board->c_snapshot = c_items_clone(board->c_board->items, board->c_board->item_count);
    board->c_snapshot_count = board->c_snapshot ? board->c_board->item_count : 0;
}

static struct pb_native_item *find_native_item(struct pasteboard *board, PasteboardItemID item_id) {
    for (size_t i = 0; i < board->native_count; i++) {
        if (board->native_items[i].id == item_id) return &board->native_items[i];
    }
    return NULL;
}

static struct c_item *find_c_item(struct c_item *items, size_t count, PasteboardItemID item_id) {
    for (size_t i = 0; i < count; i++) {
        if (items[i].id == item_id) return &items[i];
    }
    return NULL;
}

static OSStatus record_native_flag(struct pb_native_item *entry, const struct cf_string *flavor,
                                   PasteboardFlavorFlags flags) {
    struct pb_flavor_flag *nf = realloc(entry->flags, (entry->flag_count + 1) * sizeof *nf);
    if (!nf) return memFullErr;
    entry->flags = nf;
    entry->flags[entry->flag_count].type = (struct cf_string *)d_CFRetain(flavor);
    entry->flags[entry->flag_count].flags = flags;
    entry->flag_count++;
    return noErr;
}

/* ---- public Carbon Pasteboard Manager API ------------------------------- */

static OSStatus d_PasteboardCreate(const struct cf_string *name, struct pasteboard **out) {
    if (!out) return paramErr;
    *out = NULL;
    if (name && d_CFGetTypeID(name) != CF_STRING) return paramErr;

    if (!msg) msg = dx_registry_lookup("_objc_msgSend");
    id cls = msg ? (id)dx_objc_lookup_class("NSPasteboard") : NULL;

    struct pasteboard *board = cf_alloc(NULL, sizeof *board, CF_PASTEBOARD, &pasteboard_ops);
    if (!board) return memFullErr;

    if (cls) {
        const void *clipboard = d___CFStringMakeConstantString("com.apple.pasteboard.clipboard");
        const void *find = d___CFStringMakeConstantString("com.apple.pasteboard.find");
        const void *drag = d___CFStringMakeConstantString("com.apple.pasteboard.drag");
        id native;
        if (!name) {
            native = SEND(id, id, dx_sel)(cls, dx_sel_register("pasteboardWithUniqueName"));
        } else if (d_CFEqual(name, clipboard)) {
            native = SEND(id, id, dx_sel)(cls, dx_sel_register("generalPasteboard"));
        } else {
            const void *cocoa = name;
            if (d_CFEqual(name, find)) cocoa = d___CFStringMakeConstantString("Apple CFPasteboard find");
            else if (d_CFEqual(name, drag)) cocoa = d___CFStringMakeConstantString("Apple CFPasteboard drag");
            native = SEND(id, id, dx_sel, id)(cls, dx_sel_register("pasteboardWithName:"), (id)cocoa);
        }
        if (!native) {
            d_CFRelease(board);
            return unimpErr;
        }
        board->native = (id)d_CFRetain(native);
        const void *src_name = name ? (const void *)name : SEND(id, id, dx_sel)(native, dx_sel_register("name"));
        board->name = d_CFStringCreateCopy(NULL, (const struct cf_string *)src_name);
        if (!board->name) {
            d_CFRelease(board);
            return memFullErr;
        }
        snapshot_from_native(board);
        board->last_change = native_change_count(board);
    } else {
        struct cf_string *resolved = NULL;
        struct c_board *cb = c_board_find_or_create(name, &resolved);
        if (!cb) {
            d_CFRelease(board);
            return memFullErr;
        }
        board->c_board = cb;
        board->name = resolved;
        pthread_mutex_lock(&c_board_lock);
        snapshot_from_c_board_locked(board);
        board->last_change = cb->change_count;
        pthread_mutex_unlock(&c_board_lock);
    }

    *out = board;
    return noErr;
}
DX_FN(PasteboardCreate);

static OSStatus d_PasteboardCopyName(const struct pasteboard *board, const void **out) {
    if (!out) return paramErr;
    *out = NULL;
    if (d_CFGetTypeID(board) != CF_PASTEBOARD) return paramErr;
    *out = d_CFStringCreateCopy(NULL, board->name);
    return *out ? noErr : memFullErr;
}
DX_FN(PasteboardCopyName);

static OSStatus d_PasteboardClear(struct pasteboard *board) {
    if (d_CFGetTypeID(board) != CF_PASTEBOARD) return paramErr;
    if (board->native) {
        board->last_change = SEND(long, id, dx_sel)(board->native, dx_sel_register("clearContents"));
        native_items_clear(board);
    } else {
        pthread_mutex_lock(&c_board_lock);
        c_items_free(board->c_board->items, board->c_board->item_count);
        board->c_board->items = NULL;
        board->c_board->item_count = 0;
        board->last_change = ++board->c_board->change_count;
        pthread_mutex_unlock(&c_board_lock);
        c_items_free(board->c_snapshot, board->c_snapshot_count);
        board->c_snapshot = NULL;
        board->c_snapshot_count = 0;
    }
    board->owner = true;
    return noErr;
}
DX_FN(PasteboardClear);

static PasteboardSyncFlags d_PasteboardSynchronize(struct pasteboard *board) {
    if (d_CFGetTypeID(board) != CF_PASTEBOARD) return 0;
    if (board->native) {
        /* Read pasteboardItems first so AppKit synchronizes any configured
         * clipboard file before inspecting changeCount. */
        id items = SEND(id, id, dx_sel)(board->native, dx_sel_register("pasteboardItems"));
        long now = native_change_count(board);
        if (now != board->last_change) {
            board->last_change = now;
            board->owner = false;
            snapshot_from_native_array(board, items);
            return kPasteboardModified;
        }
        return board->owner ? kPasteboardClientIsOwner : 0;
    }
    pthread_mutex_lock(&c_board_lock);
    long now = board->c_board->change_count;
    if (now != board->last_change) {
        board->last_change = now;
        board->owner = false;
        snapshot_from_c_board_locked(board);
        pthread_mutex_unlock(&c_board_lock);
        return kPasteboardModified;
    }
    pthread_mutex_unlock(&c_board_lock);
    return board->owner ? kPasteboardClientIsOwner : 0;
}
DX_FN(PasteboardSynchronize);

static OSStatus d_PasteboardGetItemCount(const struct pasteboard *board, ItemCount *out) {
    if (!out) return paramErr;
    *out = 0;
    if (d_CFGetTypeID(board) != CF_PASTEBOARD) return paramErr;
    *out = board->native ? (ItemCount)board->native_count : (ItemCount)board->c_snapshot_count;
    return noErr;
}
DX_FN(PasteboardGetItemCount);

static OSStatus d_PasteboardGetItemIdentifier(const struct pasteboard *board, CFIndex index,
                                              PasteboardItemID *out) {
    if (!out) return paramErr;
    *out = NULL;
    if (d_CFGetTypeID(board) != CF_PASTEBOARD) return paramErr;
    size_t count = board->native ? board->native_count : board->c_snapshot_count;
    if (index < 1 || (size_t)index > count) return badPasteboardIndexErr;
    *out = board->native ? board->native_items[index - 1].id : board->c_snapshot[index - 1].id;
    return noErr;
}
DX_FN(PasteboardGetItemIdentifier);

static OSStatus d_PasteboardCopyItemFlavors(const struct pasteboard *board, PasteboardItemID item_id,
                                            struct cf_array **out) {
    if (!out) return paramErr;
    *out = NULL;
    if (d_CFGetTypeID(board) != CF_PASTEBOARD) return paramErr;

    if (board->native) {
        struct pb_native_item *entry = find_native_item((struct pasteboard *)board, item_id);
        if (!entry) return badPasteboardItemErr;
        id types = SEND(id, id, dx_sel)(entry->ns_item, dx_sel_register("types"));
        if (!types) {
            *out = d_CFArrayCreate(NULL, NULL, 0, &d_kCFTypeArrayCallBacks);
        } else {
            *out = d_CFArrayCreateCopy(NULL, (const struct cf_array *)types);
        }
        return *out ? noErr : memFullErr;
    }

    struct c_item *item = find_c_item(board->c_snapshot, board->c_snapshot_count, item_id);
    if (!item) return badPasteboardItemErr;
    const void **types = item->flavor_count ? calloc(item->flavor_count, sizeof *types) : NULL;
    if (item->flavor_count && !types) return memFullErr;
    for (size_t i = 0; i < item->flavor_count; i++) types[i] = item->flavors[i].type;
    *out = d_CFArrayCreate(NULL, types, (CFIndex)item->flavor_count, &d_kCFTypeArrayCallBacks);
    free(types);
    return *out ? noErr : memFullErr;
}
DX_FN(PasteboardCopyItemFlavors);

static OSStatus d_PasteboardGetItemFlavorFlags(const struct pasteboard *board, PasteboardItemID item_id,
                                               const struct cf_string *flavor_type,
                                               PasteboardFlavorFlags *out) {
    if (!out) return paramErr;
    *out = 0;
    if (d_CFGetTypeID(board) != CF_PASTEBOARD || !flavor_type || d_CFGetTypeID(flavor_type) != CF_STRING)
        return paramErr;

    if (board->native) {
        struct pb_native_item *entry = find_native_item((struct pasteboard *)board, item_id);
        if (!entry) return badPasteboardItemErr;
        id data = SEND(id, id, dx_sel, id)(entry->ns_item, dx_sel_register("dataForType:"),
                                           (id)CF_STR(flavor_type));
        if (!data) return badPasteboardFlavorErr;
        for (size_t i = 0; i < entry->flag_count; i++) {
            if (d_CFEqual(entry->flags[i].type, flavor_type)) {
                *out = entry->flags[i].flags;
                break;
            }
        }
        return noErr;
    }

    struct c_item *item = find_c_item(board->c_snapshot, board->c_snapshot_count, item_id);
    if (!item) return badPasteboardItemErr;
    for (size_t i = 0; i < item->flavor_count; i++) {
        if (d_CFEqual(item->flavors[i].type, flavor_type)) {
            *out = item->flavors[i].flags;
            return noErr;
        }
    }
    return badPasteboardFlavorErr;
}
DX_FN(PasteboardGetItemFlavorFlags);

static OSStatus d_PasteboardCopyItemFlavorData(const struct pasteboard *board, PasteboardItemID item_id,
                                               const struct cf_string *flavor_type, struct cf_data **out) {
    if (!out) return paramErr;
    *out = NULL;
    if (d_CFGetTypeID(board) != CF_PASTEBOARD || !flavor_type || d_CFGetTypeID(flavor_type) != CF_STRING)
        return paramErr;

    if (board->native) {
        struct pb_native_item *entry = find_native_item((struct pasteboard *)board, item_id);
        if (!entry) return badPasteboardItemErr;
        id data = SEND(id, id, dx_sel, id)(entry->ns_item, dx_sel_register("dataForType:"),
                                           (id)CF_STR(flavor_type));
        if (!data) return badPasteboardFlavorErr;
        const struct cf_data *cfd = (const struct cf_data *)data;
        *out = d_CFDataCreate(NULL, d_CFDataGetBytePtr(cfd), d_CFDataGetLength(cfd));
        return *out ? noErr : memFullErr;
    }

    struct c_item *item = find_c_item(board->c_snapshot, board->c_snapshot_count, item_id);
    if (!item) return badPasteboardItemErr;
    for (size_t i = 0; i < item->flavor_count; i++) {
        if (d_CFEqual(item->flavors[i].type, flavor_type)) {
            struct cf_data *d = item->flavors[i].data;
            *out = d_CFDataCreate(NULL, d_CFDataGetBytePtr(d), d_CFDataGetLength(d));
            return *out ? noErr : memFullErr;
        }
    }
    return badPasteboardFlavorErr;
}
DX_FN(PasteboardCopyItemFlavorData);

static OSStatus c_item_put_flavor(struct c_item **items_p, size_t *count_p, PasteboardItemID item_id,
                                  struct cf_string *flavor, struct cf_data *data,
                                  PasteboardFlavorFlags flags) {
    struct c_item *item = find_c_item(*items_p, *count_p, item_id);
    if (item) {
        for (size_t i = 0; i < item->flavor_count; i++) {
            if (d_CFEqual(item->flavors[i].type, flavor)) return duplicatePasteboardFlavorErr;
        }
    } else {
        struct c_item *ni = realloc(*items_p, (*count_p + 1) * sizeof *ni);
        if (!ni) return memFullErr;
        *items_p = ni;
        item = &ni[*count_p];
        memset(item, 0, sizeof *item);
        item->id = item_id;
        (*count_p)++;
    }
    struct c_flavor *nf = realloc(item->flavors, (item->flavor_count + 1) * sizeof *nf);
    if (!nf) return memFullErr;
    item->flavors = nf;
    item->flavors[item->flavor_count].type = (struct cf_string *)d_CFRetain(flavor);
    item->flavors[item->flavor_count].data = (struct cf_data *)d_CFRetain(data);
    item->flavors[item->flavor_count].flags = flags;
    item->flavor_count++;
    return noErr;
}

static OSStatus d_PasteboardPutItemFlavor(struct pasteboard *board, PasteboardItemID item_id,
                                          const struct cf_string *flavor_type,
                                          const struct cf_data *data, PasteboardFlavorFlags flags) {
    if (d_CFGetTypeID(board) != CF_PASTEBOARD || !flavor_type || d_CFGetTypeID(flavor_type) != CF_STRING)
        return paramErr;
    if (data && d_CFGetTypeID(data) != CF_DATA) return paramErr;

    if (board->native) {
        if (native_change_count(board) != board->last_change) return badPasteboardSyncErr;
        if (!board->owner) return notPasteboardOwnerErr;
        if (!data) return noPasteboardPromiseKeeperErr;

        struct cf_string *flavor_copy = d_CFStringCreateCopy(NULL, flavor_type);
        struct cf_data *data_copy = d_CFDataCreate(NULL, d_CFDataGetBytePtr(data), d_CFDataGetLength(data));
        if (!flavor_copy || !data_copy) {
            d_CFRelease(flavor_copy);
            d_CFRelease(data_copy);
            return memFullErr;
        }

        struct pb_native_item *entry = find_native_item(board, item_id);
        if (entry) {
            if (SEND(id, id, dx_sel, id)(entry->ns_item, dx_sel_register("dataForType:"), (id)flavor_copy)) {
                d_CFRelease(flavor_copy);
                d_CFRelease(data_copy);
                return duplicatePasteboardFlavorErr;
            }
            SEND(signed char, id, dx_sel, id, id)(entry->ns_item, dx_sel_register("setData:forType:"),
                                                  (id)data_copy, (id)flavor_copy);
            OSStatus st = record_native_flag(entry, flavor_copy, flags);
            d_CFRelease(flavor_copy);
            d_CFRelease(data_copy);
            return st;
        }

        id item_cls = (id)dx_objc_lookup_class("NSPasteboardItem");
        if (!item_cls) {
            d_CFRelease(flavor_copy);
            d_CFRelease(data_copy);
            return unimpErr;
        }
        id ns_item = SEND(id, id, dx_sel)(item_cls, dx_sel_register("new"));
        if (!ns_item) {
            d_CFRelease(flavor_copy);
            d_CFRelease(data_copy);
            return memFullErr;
        }
        SEND(signed char, id, dx_sel, id, id)(ns_item, dx_sel_register("setData:forType:"),
                                              (id)data_copy, (id)flavor_copy);

        struct pb_native_item *ni = realloc(board->native_items, (board->native_count + 1) * sizeof *ni);
        if (!ni) {
            d_CFRelease(ns_item);
            d_CFRelease(flavor_copy);
            d_CFRelease(data_copy);
            return memFullErr;
        }
        board->native_items = ni;
        entry = &ni[board->native_count];
        memset(entry, 0, sizeof *entry);
        entry->id = item_id;
        entry->ns_item = ns_item;
        board->native_count++;
        OSStatus st = record_native_flag(entry, flavor_copy, flags);

        const void *objs[1] = {ns_item};
        struct cf_array *arr = d_CFArrayCreate(NULL, objs, 1, &d_kCFTypeArrayCallBacks);
        if (arr) {
            SEND(signed char, id, dx_sel, id)(board->native, dx_sel_register("writeObjects:"), (id)arr);
            d_CFRelease(arr);
        }
        board->last_change = native_change_count(board);

        d_CFRelease(flavor_copy);
        d_CFRelease(data_copy);
        return st;
    }

    pthread_mutex_lock(&c_board_lock);
    if (board->c_board->change_count != board->last_change) {
        pthread_mutex_unlock(&c_board_lock);
        return badPasteboardSyncErr;
    }
    if (!board->owner) {
        pthread_mutex_unlock(&c_board_lock);
        return notPasteboardOwnerErr;
    }
    if (!data) {
        pthread_mutex_unlock(&c_board_lock);
        return noPasteboardPromiseKeeperErr;
    }
    struct cf_string *flavor_copy = d_CFStringCreateCopy(NULL, flavor_type);
    struct cf_data *data_copy = d_CFDataCreate(NULL, d_CFDataGetBytePtr(data), d_CFDataGetLength(data));
    if (!flavor_copy || !data_copy) {
        pthread_mutex_unlock(&c_board_lock);
        d_CFRelease(flavor_copy);
        d_CFRelease(data_copy);
        return memFullErr;
    }
    OSStatus st = c_item_put_flavor(&board->c_board->items, &board->c_board->item_count,
                                    item_id, flavor_copy, data_copy, flags);
    if (st == noErr) {
        board->last_change = ++board->c_board->change_count;
        snapshot_from_c_board_locked(board);
    }
    pthread_mutex_unlock(&c_board_lock);
    d_CFRelease(flavor_copy);
    d_CFRelease(data_copy);
    return st;
}
DX_FN(PasteboardPutItemFlavor);

typedef OSStatus (*promise_keeper)(struct pasteboard *, PasteboardItemID, const struct cf_string *, void *);
static OSStatus d_PasteboardSetPromiseKeeper(struct pasteboard *board, promise_keeper callback, void *context) {
    if (d_CFGetTypeID(board) != CF_PASTEBOARD) return paramErr;
    /* Deferred promise providers are not backed by NSPasteboard; report
     * unimplemented rather than silently dropping the callback. */
    (void)callback;
    (void)context;
    return unimpErr;
}
DX_FN(PasteboardSetPromiseKeeper);

static OSStatus d_PasteboardResolvePromises(struct pasteboard *board) {
    if (d_CFGetTypeID(board) != CF_PASTEBOARD) return paramErr;
    return noErr;
}
DX_FN(PasteboardResolvePromises);

/* Set by whoever pastes, read by whoever promised the file. */
static OSStatus d_PasteboardSetPasteLocation(struct pasteboard *board, const void *location) {
    if (!board || !location) return paramErr;
    const void *old = board->paste_location;
    board->paste_location = d_CFRetain(location);
    if (old) d_CFRelease(old);
    return noErr;
}
DX_FN(PasteboardSetPasteLocation);
static OSStatus d_PasteboardCopyPasteLocation(struct pasteboard *board, const void **out) {
    if (!board || !out) return paramErr;
    *out = board->paste_location ? d_CFRetain(board->paste_location) : NULL;
    return noErr;
}
DX_FN(PasteboardCopyPasteLocation);
