/* Memory zones are malloc's, where all blocks are of one heap: a pointer's zone
 * is the default one. Objects made by hand are the runtime's. */
#import "FoundationInternal.h"
#include <malloc/malloc.h>

const char *malloc_get_zone_name(malloc_zone_t *zone);
extern const double kCFCoreFoundationVersionNumber;

static malloc_zone_t *in(NSZone *zone) { return zone ? (malloc_zone_t *)zone : malloc_default_zone(); }
NSZone *NSCreateZone(NSUInteger size, NSUInteger granularity, BOOL canFree) { return (NSZone *)malloc_create_zone(size, 0); }
/* What is still in the zone stays usable, in the default one. */
void NSRecycleZone(NSZone *zone) { malloc_set_zone_name(in(zone), NULL); }
void NSSetZoneName(NSZone *zone, NSString *name) { malloc_set_zone_name(in(zone), name.UTF8String); }
NSString *NSZoneName(NSZone *zone) {
    const char *name = malloc_get_zone_name(in(zone));
    return name ? @(name) : @"";
}
NSZone *NSZoneFromPointer(void *pointer) { return (NSZone *)malloc_zone_from_ptr(pointer); }
static void *got(void *p, NSUInteger size) {
    if (!p && size) BNRaise("NSMallocException", "NSZone: %lu bytes cannot be had", size);
    return p;
}
void *NSZoneMalloc(NSZone *zone, NSUInteger size) { return got(malloc_zone_malloc(in(zone), size), size); }
void *NSZoneCalloc(NSZone *zone, NSUInteger count, NSUInteger size) { return got(malloc_zone_calloc(in(zone), count, size), count * size); }
void *NSZoneRealloc(NSZone *zone, void *pointer, NSUInteger size) { return got(malloc_zone_realloc(in(zone), pointer, size), size); }
void NSZoneFree(NSZone *zone, void *pointer) { malloc_zone_free(in(zone), pointer); }

/* Objects as plain pointers: their counts are the caller's to keep here. */
void *class_createInstance_ptr(Class class, size_t extra) __asm("_class_createInstance");
void *object_dispose_ptr(void *object) __asm("_object_dispose");
void *object_copy_ptr(void *object, size_t size) __asm("_object_copy");
void *objc_retain_ptr(void *object) __asm("_objc_retain");
void objc_release_ptr(void *object) __asm("_objc_release");
void *NSAllocateObject_ptr(Class class, NSUInteger extra, NSZone *zone) __asm("_NSAllocateObject");
void NSDeallocateObject_ptr(void *object) __asm("_NSDeallocateObject");
void *NSCopyObject_ptr(void *object, NSUInteger extra, NSZone *zone) __asm("_NSCopyObject");
BOOL NSShouldRetainWithZone_ptr(void *object, NSZone *zone) __asm("_NSShouldRetainWithZone");
void NSIncrementExtraRefCount_ptr(void *object) __asm("_NSIncrementExtraRefCount");
BOOL NSDecrementExtraRefCountWasZero_ptr(void *object) __asm("_NSDecrementExtraRefCountWasZero");
NSUInteger NSExtraRefCount_ptr(void *object) __asm("_NSExtraRefCount");

void *NSAllocateObject_ptr(Class class, NSUInteger extra, NSZone *zone) { return class_createInstance_ptr(class, extra); }
void NSDeallocateObject_ptr(void *object) { object_dispose_ptr(object); }
void *NSCopyObject_ptr(void *object, NSUInteger extra, NSZone *zone) {
    return object ? object_copy_ptr(object, class_getInstanceSize(object_getClass((__bridge id)object)) + extra) : NULL;
}
BOOL NSShouldRetainWithZone_ptr(void *object, NSZone *zone) { return YES; }
void NSIncrementExtraRefCount_ptr(void *object) { objc_retain_ptr(object); }
NSUInteger NSExtraRefCount_ptr(void *object) { return (NSUInteger)CFGetRetainCount(object) - 1; }
BOOL NSDecrementExtraRefCountWasZero_ptr(void *object) {
    if (!NSExtraRefCount_ptr(object)) return YES;
    objc_release_ptr(object);
    return NO;
}

double NSFoundationVersionNumber;
__attribute__((constructor)) static void version(void) { NSFoundationVersionNumber = kCFCoreFoundationVersionNumber; }
