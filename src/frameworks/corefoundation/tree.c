/* CFTree. A tree holds its children; its parent it only knows. */
#define _GNU_SOURCE
#include <string.h>

#include "cf.h"

struct tree_context {
    CFIndex version;
    void *info;
    const void *(*retain)(const void *info);
    void (*release)(const void *info);
    struct cf_string *(*describe)(const void *info);
};
struct cf_tree {
    struct cf_object base;
    struct tree_context context;
    struct cf_tree *parent, *next, *first, *last;
};

static void d_CFTreeRemoveAllChildren(struct cf_tree *t) {
    struct cf_tree *child = t->first;
    t->first = t->last = NULL;
    while (child) {
        struct cf_tree *next = child->next;
        child->parent = child->next = NULL;
        d_CFRelease(child);
        child = next;
    }
}
DX_FN(CFTreeRemoveAllChildren);
static void drop_info(struct cf_tree *t) { if (t->context.release && t->context.info) t->context.release(t->context.info); }
static void tree_destroy(void *object) {
    d_CFTreeRemoveAllChildren(object);
    drop_info(object);
}
static const struct cf_ops tree_ops = {.destroy = tree_destroy};
CF_TYPE_ID(CFTree, CF_TREE);

static void d_CFTreeSetContext(struct cf_tree *t, const struct tree_context *context) {
    struct tree_context new = *context;
    if (new.retain && new.info) new.info = (void *)new.retain(new.info);
    drop_info(t);
    t->context = new;
}
DX_FN(CFTreeSetContext);
static void d_CFTreeGetContext(const struct cf_tree *t, struct tree_context *context) { *context = t->context; }
DX_FN(CFTreeGetContext);
static struct cf_tree *d_CFTreeCreate(const void *allocator, const struct tree_context *context) {
    struct cf_tree *t = context ? cf_alloc(allocator, sizeof *t, CF_TREE, &tree_ops) : NULL;
    if (t) d_CFTreeSetContext(t, context);
    return t;
}
DX_FN(CFTreeCreate);

static struct cf_tree *d_CFTreeGetParent(const struct cf_tree *t) { return t->parent; }
DX_FN(CFTreeGetParent);
static struct cf_tree *d_CFTreeGetNextSibling(const struct cf_tree *t) { return t->next; }
DX_FN(CFTreeGetNextSibling);
static struct cf_tree *d_CFTreeGetFirstChild(const struct cf_tree *t) { return t->first; }
DX_FN(CFTreeGetFirstChild);
static struct cf_tree *d_CFTreeFindRoot(const struct cf_tree *t) {
    while (t->parent) t = t->parent;
    return (struct cf_tree *)t;
}
DX_FN(CFTreeFindRoot);
static CFIndex d_CFTreeGetChildCount(const struct cf_tree *t) {
    CFIndex n = 0;
    for (const struct cf_tree *c = t->first; c; c = c->next) n++;
    return n;
}
DX_FN(CFTreeGetChildCount);
static struct cf_tree *d_CFTreeGetChildAtIndex(const struct cf_tree *t, CFIndex i) {
    struct cf_tree *c = i < 0 ? NULL : t->first;
    while (c && i--) c = c->next;
    return c;
}
DX_FN(CFTreeGetChildAtIndex);
static void d_CFTreeGetChildren(const struct cf_tree *t, struct cf_tree **children) {
    for (struct cf_tree *c = t->first; c; c = c->next) *children++ = c;
}
DX_FN(CFTreeGetChildren);
static void d_CFTreeApplyFunctionToChildren(const struct cf_tree *t, void (*apply)(const void *, void *), void *context) {
    for (struct cf_tree *c = t->first, *next; c; c = next) {
        next = c->next;
        apply(c, context);
    }
}
DX_FN(CFTreeApplyFunctionToChildren);

/* Puts a tree without a parent after `before`, or first. */
static void insert(struct cf_tree *t, struct cf_tree *before, struct cf_tree *child) {
    if (!child || child->parent || child == t) return;
    d_CFRetain(child);
    child->parent = t;
    child->next = before ? before->next : t->first;
    if (before) before->next = child;
    else t->first = child;
    if (!child->next) t->last = child;
}
static void d_CFTreePrependChild(struct cf_tree *t, struct cf_tree *child) { insert(t, NULL, child); }
DX_FN(CFTreePrependChild);
static void d_CFTreeAppendChild(struct cf_tree *t, struct cf_tree *child) { insert(t, t->last, child); }
DX_FN(CFTreeAppendChild);
static void d_CFTreeInsertSibling(struct cf_tree *t, struct cf_tree *sibling) { if (t->parent) insert(t->parent, t, sibling); }
DX_FN(CFTreeInsertSibling);
static void d_CFTreeRemove(struct cf_tree *t) {
    struct cf_tree *parent = t->parent, *before = NULL;
    if (!parent) return;
    for (struct cf_tree *c = parent->first; c != t; c = c->next) before = c;
    if (before) before->next = t->next;
    else parent->first = t->next;
    if (parent->last == t) parent->last = before;
    t->parent = t->next = NULL;
    d_CFRelease(t);
}
DX_FN(CFTreeRemove);

struct sorting { CFIndex (*compare)(const void *, const void *, void *); void *context; };
static int sort_children(const void *left, const void *right, void *context) {
    const struct sorting *by = context;
    CFIndex order = by->compare(*(const void *const *)left, *(const void *const *)right, by->context);
    return (order > 0) - (order < 0);
}
static void d_CFTreeSortChildren(struct cf_tree *t, CFIndex (*compare)(const void *, const void *, void *), void *context) {
    CFIndex n = d_CFTreeGetChildCount(t);
    struct cf_tree **children = n > 1 && compare ? malloc((size_t)n * sizeof *children) : NULL;
    if (!children) return;
    d_CFTreeGetChildren(t, children);
    struct sorting by = {compare, context};
    qsort_r(children, (size_t)n, sizeof *children, sort_children, &by);
    for (CFIndex i = 0; i < n; i++) children[i]->next = i + 1 < n ? children[i + 1] : NULL;
    t->first = children[0];
    t->last = children[n - 1];
    free(children);
}
DX_FN(CFTreeSortChildren);
