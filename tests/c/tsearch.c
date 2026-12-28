/* POSIX ordered search trees (tsearch, tfind, tdelete, twalk). */
#include "darwin.h"

typedef enum { preorder, postorder, endorder, leaf } VISIT;
typedef int (*compare_fn)(const void *, const void *);

void *tsearch(const void *, void **, compare_fn);
void *tfind(const void *, void *const *, compare_fn);
void *tdelete(const void *, void **, compare_fn);
void twalk(const void *, void (*)(const void *, VISIT, int));

static int cmp(const void *a, const void *b) {
    int x = *(const int *)a, y = *(const int *)b;
    return (x > y) - (x < y);
}

static int walked[4], visits, seen_pre, seen_end, max_depth;

static void visit(const void *node, VISIT order, int depth) {
    if (depth > max_depth) max_depth = depth;
    if (order == preorder) seen_pre++;
    if (order == endorder) seen_end++;
    if (order == leaf || order == postorder) {
        if (visits < 4) walked[visits] = **(const int *const *)node;
        visits++;
    }
}

int main(void) {
    const int vals[] = {2, 1, 4, 3};
    const int missing = 99, duplicate = 2;
    void *root = 0;

    CHECK(tfind(&vals[0], &root, cmp) == 0);
    CHECK(tdelete(&vals[0], &root, cmp) == 0);
    twalk(root, visit);
    CHECK(visits == 0);

    for (int i = 0; i < 4; i++) {
        const int *const *n = tsearch(&vals[i], &root, cmp);
        CHECK(n && *n == &vals[i]);
    }
    const int *const *dup = tsearch(&duplicate, &root, cmp);
    CHECK(dup && *dup == &vals[0] && tfind(&vals[0], &root, cmp) == dup);
    CHECK(tfind(&missing, &root, cmp) == 0);

    twalk(root, visit);
    CHECK(visits == 4);
    CHECK(walked[0] == 1 && walked[1] == 2 && walked[2] == 3 && walked[3] == 4);
    CHECK(seen_pre > 0 && seen_pre == seen_end && max_depth >= 1);

    CHECK(tdelete(&missing, &root, cmp) == 0);
    CHECK(tdelete(&vals[0], &root, cmp) != 0);
    CHECK(tfind(&vals[0], &root, cmp) == 0);
    CHECK(tfind(&vals[1], &root, cmp) != 0 && tfind(&vals[2], &root, cmp) != 0 &&
          tfind(&vals[3], &root, cmp) != 0);

    CHECK(tdelete(&vals[1], &root, cmp) != 0);
    CHECK(tdelete(&vals[2], &root, cmp) != 0);
    CHECK(tdelete(&vals[3], &root, cmp) != 0);
    CHECK(root == 0);

    puts("tsearch ok");
    return 0;
}
