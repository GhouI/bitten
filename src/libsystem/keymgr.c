/* keymgr, where the unwinder keeps process-wide values. */
#define _GNU_SOURCE
#include <errno.h>
#include <pthread.h>

#include "dx.h"

/* Darwin's FP_ classes: NAN 1, INFINITE 2, ZERO 3, NORMAL 4, SUBNORMAL 5. */
/* keymgr: process-wide values under a number, each with a lock. GCC's
 * runtime keeps its registered unwind tables there. */
#define KEYMGR_KEYS 32
static struct { unsigned key; int used; void *value; pthread_mutex_t lock; } keymgr[KEYMGR_KEYS];
static pthread_mutex_t keymgr_lock = PTHREAD_MUTEX_INITIALIZER;
static int keymgr_slot(unsigned key) {
    int found = -1;
    pthread_mutex_lock(&keymgr_lock);
    for (int i = 0; i < KEYMGR_KEYS && found < 0; i++) {
        if (keymgr[i].used && keymgr[i].key != key) continue;
        if (!keymgr[i].used) {
            keymgr[i].used = 1;
            keymgr[i].key = key;
            keymgr[i].lock = (pthread_mutex_t)PTHREAD_RECURSIVE_MUTEX_INITIALIZER_NP;
        }
        found = i;
    }
    pthread_mutex_unlock(&keymgr_lock);
    return found;
}
static int d__keymgr_get_and_lock_processwide_ptr_2(unsigned key, void **value) {
    int i = keymgr_slot(key);
    if (i < 0) return ENOMEM;
    pthread_mutex_lock(&keymgr[i].lock);
    *value = keymgr[i].value;
    return 0;
}
static void *d__keymgr_get_and_lock_processwide_ptr(unsigned key) {
    void *value = NULL;
    d__keymgr_get_and_lock_processwide_ptr_2(key, &value);
    return value;
}
static int d__keymgr_unlock_processwide_ptr(unsigned key) {
    int i = keymgr_slot(key);
    if (i >= 0) pthread_mutex_unlock(&keymgr[i].lock);
    return i < 0 ? ENOMEM : 0;
}
static int d__keymgr_set_and_unlock_processwide_ptr(unsigned key, void *value) {
    int i = keymgr_slot(key);
    if (i < 0) return ENOMEM;
    keymgr[i].value = value;
    pthread_mutex_unlock(&keymgr[i].lock);
    return 0;
}
static int d__keymgr_set_lockmode_processwide_ptr(unsigned key, unsigned mode) {
    (void)mode;                           /* the locks are always recursive */
    return keymgr_slot(key) < 0 ? ENOMEM : 0;
}
DX_FN(_keymgr_get_and_lock_processwide_ptr);
DX_FN(_keymgr_get_and_lock_processwide_ptr_2);
DX_FN(_keymgr_unlock_processwide_ptr);
DX_FN(_keymgr_set_and_unlock_processwide_ptr);
DX_FN(_keymgr_set_lockmode_processwide_ptr);
