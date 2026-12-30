/* What BITTEN_ALLOC_STATS, BITTEN_SELECTOR_DUMP and BITTEN_METHODS print. */
#define _GNU_SOURCE
#include <dlfcn.h>
#include <stdlib.h>
#include <malloc.h>
#include <signal.h>

#include "runtime_internal.h"

/* ---- BITTEN_ALLOC_STATS=N ----
 * Live instances per class (Objective-C objects and Swift class instances):
 * every N seconds, the classes with the most live instances are printed,
 * with how many were made since the last report (leak hunting). SIGUSR1
 * prints a report at once. */
struct alloc_count { const void *cls; long live, made; };
static struct alloc_count *alloc_table;
static size_t alloc_cap, alloc_used;
static pthread_mutex_t alloc_lock = PTHREAD_MUTEX_INITIALIZER;
static pthread_once_t alloc_once = PTHREAD_ONCE_INIT;
static int alloc_period;
static int by_live(const void *a, const void *b) {
    long x = ((const struct alloc_count *)a)->live, y = ((const struct alloc_count *)b)->live;
    return x < y ? 1 : x > y ? -1 : 0;
}

void dx_objc_selector_dump(void) {
    const char *path = getenv("BITTEN_SELECTOR_DUMP");
    if (!path || !*path) return;
    FILE *f = fopen(path, "w");
    if (!f) return;
    unsigned nc = 0;
    Class *classes = d_objc_copyClassList(&nc);
    for (unsigned i = 0; classes && i < nc; i++) {
        for (int meta = 0; meta < 2; meta++) {
            Class c = meta ? d_object_getClass((id)classes[i]) : classes[i];
            if (!c) continue;
            if (!class_realized(c)) {
                /* Not realized (never used): its own methods from its
                 * read-only data. Realizing it here would set up classes
                 * the program never touched, in the middle of its run. */
                pthread_mutex_lock(&dx_objc_lock);
                const struct class_ro *ro = (const struct class_ro *)(c->bits & CLASS_DATA_MASK);
                struct mlist *l = ro ? dx_objc_convert_methods(ro->base_methods) : NULL;
                for (int k = 0; l && k < l->count; k++) fprintf(f, "%c%s\n", meta ? '+' : '-', d_sel_getName(l->m[k].name));
                free(l);
                /* and its categories, still waiting to be attached */
                for (struct pending_category *pc = dx_objc_pending_categories; pc; pc = pc->next) {
                    if (pc->cat->cls != classes[i]) continue;
                    struct mlist *cl = dx_objc_convert_methods(meta ? pc->cat->class_methods : pc->cat->instance_methods);
                    for (int k = 0; cl && k < cl->count; k++) fprintf(f, "%c%s\n", meta ? '+' : '-', d_sel_getName(cl->m[k].name));
                    free(cl);
                }
                pthread_mutex_unlock(&dx_objc_lock);
                continue;
            }
            unsigned nm = 0;
            Method *ms = d_class_copyMethodList(c, &nm);
            for (unsigned k = 0; ms && k < nm; k++) fprintf(f, "%c%s\n", meta ? '+' : '-', d_sel_getName(ms[k]->name));
            dx_free(ms);
        }
    }
    dx_free(classes);
    fclose(f);
    fprintf(stderr, "bitten: selector dump: %u classes written to %s\n", nc, path);
}
static volatile sig_atomic_t alloc_asked;
static void alloc_on_signal(int sig) { (void)sig; alloc_asked = 1; }
static void *alloc_reporter(void *arg) {
    (void)arg;
    for (;;) {
        for (int waited = 0; waited < alloc_period * 5 && !alloc_asked; waited++) usleep(200000);
        alloc_asked = 0;
        pthread_mutex_lock(&alloc_lock);
        size_t n = 0;
        struct alloc_count *copy = malloc((alloc_used ? alloc_used : 1) * sizeof *copy);
        for (size_t i = 0; copy && i < alloc_cap; i++)
            if (alloc_table[i].cls) {
                copy[n++] = alloc_table[i];
                alloc_table[i].made = 0;
            }
        pthread_mutex_unlock(&alloc_lock);
        if (!copy) continue;
        qsort(copy, n, sizeof *copy, by_live);
        long total = 0;
        for (size_t i = 0; i < n; i++) total += copy[i].live;
        /* Observation's registrations, when the program uses it */
        {
            void (*obs)(void) = (void (*)(void))dx_global_lookup("_bitten_obs_stats");
            if (obs) obs();
        }
        struct mallinfo2 mi = mallinfo2();
        fprintf(stderr, "bitten: alloc stats: %ld live objects in %zu classes; malloc %zu KB in use, %zu KB held, %zu KB mmapped\n",
                total, n, mi.uordblks / 1024, (mi.arena + mi.hblkhd) / 1024, mi.hblkhd / 1024);
        static long top = -1;
        if (top < 0) {
            const char *t = getenv("BITTEN_ALLOC_TOP");   /* how many classes (30) */
            top = t && atol(t) > 0 ? atol(t) : 30;
        }
        for (size_t i = 0; i < n && i < (size_t)top; i++)
            fprintf(stderr, "bitten:   %8ld live  %+7ld made  %s\n", copy[i].live, copy[i].made,
                    class_name((Class)copy[i].cls));
        /* under tools/redzone.so: malloc blocks by allocation site too */
        void (*summary)(int) = (void (*)(int))dlsym(RTLD_DEFAULT, "redzone_summary");
        if (summary) summary((int)top);
        free(copy);
        dx_objc_selector_dump();
    }
    return NULL;
}
/* BITTEN_METHODS=Name also covers classes that aren't views: the first
 * time an instance of a class whose name contains it is made, its own
 * methods are printed with their implementations. */
const char *dx_objc_methods_of;

static void alloc_init(void) {
    dx_objc_methods_of = getenv("BITTEN_METHODS");
    const char *e = getenv("BITTEN_ALLOC_STATS");
    alloc_period = e ? atoi(e) : 0;
    if (alloc_period <= 0) return;
    signal(SIGUSR1, alloc_on_signal);
    pthread_t t;
    pthread_create(&t, NULL, alloc_reporter, NULL);
    pthread_detach(t);
}
void dx_alloc_note(const void *cls, int delta) {
    /* Off (the usual case): one load, after the first call. */
    static _Atomic int state;   /* 0 unknown, 1 off, 2 on */
    int st = state;
    if (st == 1) return;
    if (st == 0) {
        pthread_once(&alloc_once, alloc_init);
        state = (alloc_period > 0 || dx_objc_methods_of) ? 2 : 1;
        if (state == 1) return;
    }
    if (dx_objc_methods_of && delta > 0 && cls) dx_objc_methods_note(cls);
    if (alloc_period <= 0 || !cls) return;
    pthread_mutex_lock(&alloc_lock);
    if (alloc_used * 2 >= alloc_cap) {
        size_t cap = alloc_cap ? alloc_cap * 2 : 4096;
        struct alloc_count *t = calloc(cap, sizeof *t);
        for (size_t i = 0; t && i < alloc_cap; i++)
            if (alloc_table[i].cls) {
                size_t j = ((uintptr_t)alloc_table[i].cls >> 4) & (cap - 1);
                while (t[j].cls) j = (j + 1) & (cap - 1);
                t[j] = alloc_table[i];
            }
        if (t) {
            free(alloc_table);
            alloc_table = t;
            alloc_cap = cap;
        }
    }
    size_t j = ((uintptr_t)cls >> 4) & (alloc_cap - 1);
    while (alloc_table[j].cls && alloc_table[j].cls != cls) j = (j + 1) & (alloc_cap - 1);
    if (!alloc_table[j].cls) {
        alloc_table[j].cls = cls;
        alloc_used++;
    }
    alloc_table[j].live += delta;
    if (delta > 0) alloc_table[j].made++;
    pthread_mutex_unlock(&alloc_lock);
}
