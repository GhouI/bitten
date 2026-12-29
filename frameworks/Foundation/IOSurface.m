/* IOSurface: pixel memory with a size, a format and properties, as the C
 * functions and the IOSurface class (one object, both ways). The memory is a
 * Mach memory entry, whose first page describes the surface, so a send right
 * to the entry is all another process needs to have it too. An id finds a
 * surface in the processes that have it. Locking keeps the seed and nothing
 * else, since no GPU writes them. */
#import <Foundation/Foundation.h>
#include <stdatomic.h>
#include <stdlib.h>
#include <string.h>

extern uint32_t mach_task_self_;
extern int mach_make_memory_entry_64(uint32_t, uint64_t *, uint64_t, int, uint32_t *, uint32_t);
extern int mach_vm_map(uint32_t, uint64_t *, uint64_t, uint64_t, int, uint32_t, uint64_t, int, int, int, int);
extern int mach_vm_deallocate(uint32_t, uint64_t, uint64_t);
extern int mach_port_mod_refs(uint32_t, uint32_t, uint32_t, int);

@interface IOSurface : NSObject
@end
typedef void *IOSurfaceRef;
#define SURFACE(ref) ((__bridge IOSurface *)(ref))

#define KEY(name) const CFStringRef kIOSurface##name = (__bridge CFStringRef)@"IOSurface" #name;
KEY(Width) KEY(Height) KEY(BytesPerRow) KEY(BytesPerElement) KEY(ElementWidth) KEY(ElementHeight) KEY(Offset)
KEY(AllocSize) KEY(PixelFormat) KEY(CacheMode) KEY(IsGlobal) KEY(Name) KEY(ColorSpace) KEY(PixelSizeCastingAllowed)
KEY(PlaneInfo) KEY(PlaneWidth) KEY(PlaneHeight) KEY(PlaneBytesPerRow) KEY(PlaneOffset) KEY(PlaneSize)
KEY(PlaneBase) KEY(PlaneBytesPerElement) KEY(PlaneElementWidth) KEY(PlaneElementHeight) KEY(ICCProfile)
#define PROPERTY(name, key) NSString *const IOSurfaceProperty##name = @"IOSurface" #key;
PROPERTY(KeyWidth, Width) PROPERTY(KeyHeight, Height) PROPERTY(KeyBytesPerRow, BytesPerRow)
PROPERTY(KeyBytesPerElement, BytesPerElement) PROPERTY(KeyElementWidth, ElementWidth)
PROPERTY(KeyElementHeight, ElementHeight) PROPERTY(KeyOffset, Offset) PROPERTY(KeyAllocSize, AllocSize)
PROPERTY(KeyPixelFormat, PixelFormat) PROPERTY(KeyCacheMode, CacheMode) PROPERTY(AllocSizeKey, AllocSize)
PROPERTY(KeyPlaneInfo, PlaneInfo) PROPERTY(KeyPlaneWidth, PlaneWidth) PROPERTY(KeyPlaneHeight, PlaneHeight)
PROPERTY(KeyPlaneBytesPerRow, PlaneBytesPerRow) PROPERTY(KeyPlaneOffset, PlaneOffset)
PROPERTY(KeyPlaneSize, PlaneSize) PROPERTY(KeyPlaneBase, PlaneBase) PROPERTY(KeyPlaneBytesPerElement, PlaneBytesPerElement)
PROPERTY(KeyPixelSizeCastingAllowed, PixelSizeCastingAllowed) PROPERTY(KeyName, Name)

enum { ROW_ALIGN = 64, kIOReturnBadArgument = (int)0xe00002c2, kIOSurfaceLockReadOnly = 1 };
struct plane { size_t width, height, bytesPerRow, bytesPerElement, offset; };
#define MAGIC 0x494f5375726661ull
enum { HEADER = 4096, MAX_PLANES = 4 };
struct shared { /* the first page */
    uint64_t magic, size;
    struct plane whole, planes[MAX_PLANES];
    uint32_t planeCount, format, ident;
    _Atomic uint32_t seed;
    _Atomic int32_t useCount;
};

@implementation IOSurface {
  @public
    uint8_t *_base;
    size_t _size;
    struct plane _whole, _planes[MAX_PLANES];
    unsigned _planeCount;
    uint32_t _format, _ident, _port;
    struct shared *_shared;
    _Atomic int _localUseCount;
    NSMutableDictionary *_values;
}
/* A surface without planes answers for plane 0 as a whole. */
static struct plane *plane_at(IOSurface *s, NSUInteger i) {
    if (!s->_planeCount && !i) return &s->_whole;
    return i < s->_planeCount ? &s->_planes[i] : NULL;
}
static NSMapTable *surfaces; /* id -> surface, weak */
static size_t align_up(size_t n, size_t to) { return (n + to - 1) / to * to; }
/* Fills in the row size when it was left out and gives where the plane ends;
 * NO when that does not fit in memory. */
static BOOL measure(struct plane *p, size_t *end) {
    size_t row, bytes;
    if (__builtin_mul_overflow(p->width, p->bytesPerElement, &row) || row > SIZE_MAX / 2) return NO;
    if (!p->bytesPerRow) p->bytesPerRow = align_up(row, ROW_ALIGN);
    return !__builtin_mul_overflow(p->bytesPerRow, p->height, &bytes) &&
           !__builtin_add_overflow(p->offset, bytes, end) && *end <= SIZE_MAX / 2;
}

- (instancetype)initWithProperties:(NSDictionary *)p {
    if (!(self = [super init])) return nil;
    _whole.width = [p[@"IOSurfaceWidth"] unsignedLongValue];
    _whole.height = [p[@"IOSurfaceHeight"] unsignedLongValue];
    _whole.bytesPerElement = [p[@"IOSurfaceBytesPerElement"] unsignedLongValue];
    _whole.bytesPerRow = [p[@"IOSurfaceBytesPerRow"] unsignedLongValue];
    _format = [p[@"IOSurfacePixelFormat"] unsignedIntValue];
    size_t need;
    if (!measure(&_whole, &need)) return nil;
    for (NSDictionary *info in p[@"IOSurfacePlaneInfo"]) {
        if (_planeCount == MAX_PLANES) break;
        struct plane *pl = &_planes[_planeCount++];
        pl->width = [info[@"IOSurfacePlaneWidth"] unsignedLongValue];
        pl->height = [info[@"IOSurfacePlaneHeight"] unsignedLongValue];
        pl->bytesPerElement = [info[@"IOSurfacePlaneBytesPerElement"] unsignedLongValue] ?: 1;
        pl->bytesPerRow = [info[@"IOSurfacePlaneBytesPerRow"] unsignedLongValue];
        pl->offset = info[@"IOSurfacePlaneOffset"] ? [info[@"IOSurfacePlaneOffset"] unsignedLongValue] : need;
        size_t end;
        if (!measure(pl, &end)) return nil;
        if (end > need) need = end;
    }
    size_t asked = [p[@"IOSurfaceAllocSize"] unsignedLongValue];
    if (asked > SIZE_MAX / 2) return nil;
    _size = align_up(asked > need ? asked : need, 4096);
    if (!_size) return nil;
    uint64_t total = HEADER + _size;
    if (mach_make_memory_entry_64(mach_task_self_, &total, 0, 0x20000 | 3, &_port, 0)) return nil;
    if (![self _map]) return nil;
    while (!_ident) _ident = arc4random();
    *_shared = (struct shared){.magic = MAGIC, .size = _size, .whole = _whole, .planeCount = _planeCount,
                               .format = _format, .ident = _ident, .seed = 1};
    memcpy(_shared->planes, _planes, sizeof _planes);
    if (p[@"IOSurfaceName"]) _values[@"IOSurfaceName"] = p[@"IOSurfaceName"];
    [self _register];
    return self;
}
- (BOOL)_map {
    uint64_t at = 0;
    if (mach_vm_map(mach_task_self_, &at, HEADER + _size, 0, 1, _port, 0, 0, 3, 3, 1)) return NO;
    _shared = (struct shared *)at;
    _base = (uint8_t *)at + HEADER;
    _values = [NSMutableDictionary dictionary];
    return YES;
}
- (void)_register {
    @synchronized([IOSurface class]) {
        if (!surfaces) surfaces = [NSMapTable strongToWeakObjectsMapTable];
        [surfaces setObject:self forKey:@(_ident)];
    }
}
/* The surface behind a right to its memory: the object this process already
 * has for it, or a new one on the same pages. */
+ (IOSurface *)_surfaceForPort:(uint32_t)port {
    uint64_t at = 0;
    if (mach_vm_map(mach_task_self_, &at, HEADER, 0, 1, port, 0, 0, 1, 1, 1)) return nil;
    struct shared d = *(struct shared *)at;
    mach_vm_deallocate(mach_task_self_, at, HEADER);
    if (d.magic != MAGIC || d.planeCount > MAX_PLANES || !d.size || d.size > SIZE_MAX / 2) return nil;
    @synchronized(self) {
        IOSurface *known = [surfaces objectForKey:@(d.ident)];
        if (known) return known;
        IOSurface *s = [[self alloc] _init];
        if (mach_port_mod_refs(mach_task_self_, port, 0, 1)) return nil;
        s->_port = port;
        s->_size = d.size;
        s->_whole = d.whole;
        s->_planeCount = d.planeCount;
        memcpy(s->_planes, d.planes, sizeof d.planes);
        s->_format = d.format;
        s->_ident = d.ident;
        if (![s _map]) return nil;
        [s _register];
        return s;
    }
}
- (instancetype)_init { return [super init]; }
- (void)dealloc {
    while (_localUseCount > 0) [self decrementUseCount];
    if (_shared) mach_vm_deallocate(mach_task_self_, (uint64_t)_shared, HEADER + _size);
    if (_port) mach_port_mod_refs(mach_task_self_, _port, 0, -1);
}
- (void *)baseAddress { return _base; }
- (NSInteger)allocationSize { return (NSInteger)_size; }
- (NSInteger)width { return (NSInteger)_whole.width; }
- (NSInteger)height { return (NSInteger)_whole.height; }
- (NSInteger)bytesPerRow { return (NSInteger)_whole.bytesPerRow; }
- (NSInteger)bytesPerElement { return (NSInteger)_whole.bytesPerElement; }
- (NSInteger)elementWidth { return 1; }
- (NSInteger)elementHeight { return 1; }
- (uint32_t)pixelFormat { return _format; }
- (uint32_t)seed { return _shared->seed; }
- (NSUInteger)planeCount { return _planeCount; }
- (NSInteger)widthOfPlaneAtIndex:(NSUInteger)i { struct plane *p = plane_at(self, i); return p ? (NSInteger)p->width : 0; }
- (NSInteger)heightOfPlaneAtIndex:(NSUInteger)i { struct plane *p = plane_at(self, i); return p ? (NSInteger)p->height : 0; }
- (NSInteger)bytesPerRowOfPlaneAtIndex:(NSUInteger)i { struct plane *p = plane_at(self, i); return p ? (NSInteger)p->bytesPerRow : 0; }
- (NSInteger)bytesPerElementOfPlaneAtIndex:(NSUInteger)i { struct plane *p = plane_at(self, i); return p ? (NSInteger)p->bytesPerElement : 0; }
- (void *)baseAddressOfPlaneAtIndex:(NSUInteger)i { struct plane *p = plane_at(self, i); return p ? _base + p->offset : NULL; }
- (int)lockWithOptions:(uint32_t)options seed:(uint32_t *)seed {
    if (seed) *seed = _shared->seed;
    return 0;
}
- (int)unlockWithOptions:(uint32_t)options seed:(uint32_t *)seed {
    if (!(options & kIOSurfaceLockReadOnly)) _shared->seed++;
    if (seed) *seed = _shared->seed;
    return 0;
}
- (void)incrementUseCount { _localUseCount++; _shared->useCount++; }
- (void)decrementUseCount { _localUseCount--; _shared->useCount--; }
- (int32_t)localUseCount { return _localUseCount; }
- (BOOL)isInUse { return _shared->useCount > 0; } /* in any process */
- (BOOL)allowsPixelSizeCasting { return NO; }
- (int)setPurgeable:(uint32_t)state oldState:(uint32_t *)old {
    if (old) *old = 0;
    return 0;
}
- (void)setAttachment:(id)value forKey:(NSString *)key {
    @synchronized(self) { _values[key] = value; }
}
- (id)attachmentForKey:(NSString *)key {
    @synchronized(self) { return _values[key]; }
}
- (void)removeAttachmentForKey:(NSString *)key {
    @synchronized(self) { [_values removeObjectForKey:key]; }
}
- (void)setAllAttachments:(NSDictionary *)all {
    @synchronized(self) { [_values addEntriesFromDictionary:all]; }
}
- (NSDictionary *)allAttachments {
    @synchronized(self) { return [_values copy]; }
}
- (void)removeAllAttachments {
    @synchronized(self) { [_values removeAllObjects]; }
}
@end

IOSurfaceRef IOSurfaceCreate(CFDictionaryRef properties) {
    return (__bridge_retained void *)[[IOSurface alloc] initWithProperties:(__bridge NSDictionary *)properties];
}
IOSurfaceRef IOSurfaceLookup(uint32_t ident) {
    @synchronized([IOSurface class]) { return (__bridge_retained void *)[surfaces objectForKey:@(ident)]; }
}
/* The caller gets a send right of its own. */
uint32_t IOSurfaceCreateMachPort(IOSurfaceRef s) {
    if (!s || mach_port_mod_refs(mach_task_self_, SURFACE(s)->_port, 0, 1)) return 0;
    return SURFACE(s)->_port;
}
IOSurfaceRef IOSurfaceLookupFromMachPort(uint32_t port) {
    return port ? (__bridge_retained void *)[IOSurface _surfaceForPort:port] : NULL;
}
CFTypeID IOSurfaceGetTypeID(void) {
    static IOSurface *any;
    static dispatch_once_t once;
    dispatch_once(&once, ^{ any = [[IOSurface alloc] initWithProperties:@{@"IOSurfaceAllocSize" : @1}]; });
    return CFGetTypeID((__bridge CFTypeRef)any);
}
uint32_t IOSurfaceGetID(IOSurfaceRef s) { return s ? SURFACE(s)->_ident : 0; }
int IOSurfaceLock(IOSurfaceRef s, uint32_t options, uint32_t *seed) {
    return s ? [SURFACE(s) lockWithOptions:options seed:seed] : kIOReturnBadArgument;
}
int IOSurfaceUnlock(IOSurfaceRef s, uint32_t options, uint32_t *seed) {
    return s ? [SURFACE(s) unlockWithOptions:options seed:seed] : kIOReturnBadArgument;
}
size_t IOSurfaceGetAllocSize(IOSurfaceRef s) { return s ? SURFACE(s)->_size : 0; }
size_t IOSurfaceGetWidth(IOSurfaceRef s) { return s ? SURFACE(s)->_whole.width : 0; }
size_t IOSurfaceGetHeight(IOSurfaceRef s) { return s ? SURFACE(s)->_whole.height : 0; }
size_t IOSurfaceGetBytesPerRow(IOSurfaceRef s) { return s ? SURFACE(s)->_whole.bytesPerRow : 0; }
size_t IOSurfaceGetBytesPerElement(IOSurfaceRef s) { return s ? SURFACE(s)->_whole.bytesPerElement : 0; }
size_t IOSurfaceGetElementWidth(IOSurfaceRef s) { return s ? 1 : 0; }
size_t IOSurfaceGetElementHeight(IOSurfaceRef s) { return s ? 1 : 0; }
uint32_t IOSurfaceGetPixelFormat(IOSurfaceRef s) { return s ? SURFACE(s)->_format : 0; }
uint32_t IOSurfaceGetSeed(IOSurfaceRef s) { return s ? SURFACE(s)->_shared->seed : 0; }
void *IOSurfaceGetBaseAddress(IOSurfaceRef s) { return s ? SURFACE(s)->_base : NULL; }
size_t IOSurfaceGetPlaneCount(IOSurfaceRef s) { return s ? SURFACE(s)->_planeCount : 0; }
#define OF_PLANE(name, field) \
    size_t IOSurfaceGet##name##OfPlane(IOSurfaceRef s, size_t i) { struct plane *p = s ? plane_at(SURFACE(s), i) : NULL; return p ? p->field : 0; }
OF_PLANE(Width, width)
OF_PLANE(Height, height)
OF_PLANE(BytesPerRow, bytesPerRow)
OF_PLANE(BytesPerElement, bytesPerElement)
void *IOSurfaceGetBaseAddressOfPlane(IOSurfaceRef s, size_t i) { return s ? [SURFACE(s) baseAddressOfPlaneAtIndex:i] : NULL; }
void IOSurfaceIncrementUseCount(IOSurfaceRef s) { [SURFACE(s) incrementUseCount]; }
void IOSurfaceDecrementUseCount(IOSurfaceRef s) { [SURFACE(s) decrementUseCount]; }
int32_t IOSurfaceGetUseCount(IOSurfaceRef s) { return s ? SURFACE(s)->_localUseCount : 0; }
Boolean IOSurfaceIsInUse(IOSurfaceRef s) { return s && SURFACE(s)->_shared->useCount > 0; }
Boolean IOSurfaceAllowsPixelSizeCasting(IOSurfaceRef s) { return false; }
int IOSurfaceSetPurgeable(IOSurfaceRef s, uint32_t state, uint32_t *old) {
    return s ? [SURFACE(s) setPurgeable:state oldState:old] : kIOReturnBadArgument;
}
void IOSurfaceSetValue(IOSurfaceRef s, CFStringRef key, CFTypeRef value) {
    if (key && value) [SURFACE(s) setAttachment:(__bridge id)value forKey:(__bridge NSString *)key];
}
CFTypeRef IOSurfaceCopyValue(IOSurfaceRef s, CFStringRef key) {
    return key ? (__bridge_retained CFTypeRef)[SURFACE(s) attachmentForKey:(__bridge NSString *)key] : NULL;
}
void IOSurfaceRemoveValue(IOSurfaceRef s, CFStringRef key) {
    if (key) [SURFACE(s) removeAttachmentForKey:(__bridge NSString *)key];
}
void IOSurfaceSetValues(IOSurfaceRef s, CFDictionaryRef values) { [SURFACE(s) setAllAttachments:(__bridge NSDictionary *)values]; }
CFDictionaryRef IOSurfaceCopyAllValues(IOSurfaceRef s) { return (__bridge_retained CFDictionaryRef)[SURFACE(s) allAttachments]; }
void IOSurfaceRemoveAllValues(IOSurfaceRef s) { [SURFACE(s) removeAllAttachments]; }
size_t IOSurfaceGetPropertyAlignment(CFStringRef property) {
    return [(__bridge NSString *)property hasSuffix:@"BytesPerRow"] ? ROW_ALIGN : 1;
}
size_t IOSurfaceAlignProperty(CFStringRef property, size_t value) {
    return align_up(value, IOSurfaceGetPropertyAlignment(property));
}
size_t IOSurfaceGetPropertyMaximum(CFStringRef property) {
    NSString *p = (__bridge NSString *)property;
    return [p hasSuffix:@"Width"] || [p hasSuffix:@"Height"] ? 16384 : 0;
}
