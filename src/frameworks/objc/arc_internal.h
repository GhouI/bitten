/* Shared by the files that were cut from arc.c. */
#ifndef BITTEN_ARC_INTERNAL_H
#define BITTEN_ARC_INTERNAL_H
#include "objc_internal.h"

#define PROP_LOCKS 64

/* arc.c */
id d_objc_retain(id obj);
void d_objc_release(id obj);
extern pthread_key_t dx_objc_pool_key;
void dx_objc_pool_thread_exit(void *arg);
id d_objc_autorelease(id obj);

/* properties.c */
extern pthread_mutex_t dx_objc_prop_locks[PROP_LOCKS];

/* nsobject.c */
id dx_objc_ns_retain(id self, SEL _cmd);
void dx_objc_ns_release(id self, SEL _cmd);
id dx_objc_ns_autorelease(id self, SEL _cmd);

#endif
