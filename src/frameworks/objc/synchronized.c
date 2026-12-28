/* @synchronized. */
#define _GNU_SOURCE
#include <malloc.h>

#include "arc_internal.h"

struct sync_node {
    struct sync_node *next;
    id obj;
    pthread_mutex_t lock;
    int users;
};
static struct sync_node *sync_nodes;
static pthread_mutex_t sync_table_lock = PTHREAD_MUTEX_INITIALIZER;

static int d_objc_sync_enter(id obj) {
    if (!obj) return 0;
    pthread_mutex_lock(&sync_table_lock);
    struct sync_node *n = sync_nodes, *spare = NULL;
    for (; n; n = n->next) {
        if (n->obj == obj) break;
        if (!n->users && !spare) spare = n;
    }
    if (!n) {
        n = spare;
        if (!n) {
            n = calloc(1, sizeof *n);
            pthread_mutexattr_t a;
            pthread_mutexattr_init(&a);
            pthread_mutexattr_settype(&a, PTHREAD_MUTEX_RECURSIVE);
            pthread_mutex_init(&n->lock, &a);
            n->next = sync_nodes;
            sync_nodes = n;
        }
        n->obj = obj;
    }
    n->users++;
    pthread_mutex_unlock(&sync_table_lock);
    pthread_mutex_lock(&n->lock);
    return 0;
}
DX_FN(objc_sync_enter);
static int d_objc_sync_exit(id obj) {
    if (!obj) return 0;
    pthread_mutex_lock(&sync_table_lock);
    struct sync_node *n = sync_nodes;
    while (n && n->obj != obj) n = n->next;
    if (n) {
        pthread_mutex_unlock(&n->lock);
        if (!--n->users) n->obj = NULL;
    }
    pthread_mutex_unlock(&sync_table_lock);
    return n ? 0 : -1;
}
DX_FN(objc_sync_exit);
