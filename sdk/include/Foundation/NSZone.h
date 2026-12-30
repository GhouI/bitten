/* Memory zones, and objects made and unmade by hand. */
#ifndef BITTEN_NSZONE_H
#define BITTEN_NSZONE_H
#import <Foundation/Foundation.h>

#pragma clang assume_nonnull begin

NSZone *NSCreateZone(NSUInteger startSize, NSUInteger granularity, BOOL canFree);
void NSRecycleZone(NSZone *zone);
void NSSetZoneName(NSZone *_Nullable zone, NSString *name);
NSString *NSZoneName(NSZone *_Nullable zone);
NSZone *_Nullable NSZoneFromPointer(void *_Nullable pointer);
void *NSZoneMalloc(NSZone *_Nullable zone, NSUInteger size);
void *NSZoneCalloc(NSZone *_Nullable zone, NSUInteger count, NSUInteger size);
void *NSZoneRealloc(NSZone *_Nullable zone, void *_Nullable pointer, NSUInteger size);
void NSZoneFree(NSZone *_Nullable zone, void *pointer);

#if !__has_feature(objc_arc)
id NSAllocateObject(Class aClass, NSUInteger extraBytes, NSZone *_Nullable zone);
void NSDeallocateObject(id object);
id NSCopyObject(id object, NSUInteger extraBytes, NSZone *_Nullable zone);
BOOL NSShouldRetainWithZone(id object, NSZone *_Nullable zone);
void NSIncrementExtraRefCount(id object);
BOOL NSDecrementExtraRefCountWasZero(id object);
NSUInteger NSExtraRefCount(id object);
#endif

/* The version of Foundation, which grows with each macOS. */
extern double NSFoundationVersionNumber;

#pragma clang assume_nonnull end
#endif
