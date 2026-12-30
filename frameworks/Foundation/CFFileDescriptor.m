/* CFFileDescriptor: a descriptor's readiness as a callback on a run loop,
 * over a dispatch source on that run loop's queue. A callback that was called
 * stays off until it is enabled again. */
#import "FoundationInternal.h"

typedef void *CFFileDescriptorRef;
typedef void (*CFFileDescriptorCallBack)(CFFileDescriptorRef, CFOptionFlags types, void *info);
typedef struct {
    CFIndex version;
    void *info;
    void *(*retain)(void *);
    void (*release)(void *);
    CFStringRef (*copyDescription)(void *);
} CFFileDescriptorContext;
enum { READ = 1, WRITE = 2 };

enum { FILE_DESCRIPTOR_TYPE = 209 };

@interface __NSCFFileDescriptor : NSObject {
  @public
    int _fd;
    BOOL _valid, _closes;
    CFOptionFlags _enabled;
    CFFileDescriptorCallBack _callback;
    CFFileDescriptorContext _context;
    NSMutableArray<NSRunLoop *> *_loops; /* one for each time it was scheduled */
    dispatch_source_t _reader, _writer;
    CFRunLoopSourceRef _source;
}
@end
@implementation __NSCFFileDescriptor
static void drop(dispatch_source_t *source) {
    if (!*source) return;
    dispatch_source_cancel(*source);
    dispatch_release(*source);
    *source = NULL;
}
/* Makes the dispatch sources match what is scheduled and enabled. */
- (void)_bn_watch:(dispatch_source_t *)source type:(dispatch_source_type_t)type for:(CFOptionFlags)bit {
    NSRunLoop *loop = _valid && (_enabled & bit) ? _loops.firstObject : nil;
    if (!loop) {
        drop(source);
    } else if (!*source) {
        __weak __NSCFFileDescriptor *weak = self;
        *source = dispatch_source_create(type, (uintptr_t)_fd, 0, loop._bn_queue);
        dispatch_source_set_event_handler(*source, ^{ [weak _bn_ready:bit]; });
        dispatch_resume(*source);
    }
}
- (void)_bn_update {
    [self _bn_watch:&_reader type:DISPATCH_SOURCE_TYPE_READ for:READ];
    [self _bn_watch:&_writer type:DISPATCH_SOURCE_TYPE_WRITE for:WRITE];
}
- (void)_bn_ready:(CFOptionFlags)bit {
    @synchronized(self) {
        if (!_valid || !(_enabled & bit)) return;
        _enabled &= ~bit;
        [self _bn_update];
    }
    if (_callback) _callback((__bridge void *)self, bit, _context.info);
}
- (void)_bn_invalidate {
    CFRunLoopSourceRef source;
    @synchronized(self) {
        if (!_valid) return;
        _valid = NO;
        [self _bn_update];
        source = _source;
        _source = NULL;
        if (_closes) close(_fd);
        _fd = -1;
    }
    if (source) {
        CFRunLoopSourceInvalidate(source);
        CFRelease(source);
    }
    if (_context.release && _context.info) _context.release(_context.info);
    _context.info = NULL;
}
- (void)dealloc { [self _bn_invalidate]; }
- (CFTypeID)_cfTypeID { return FILE_DESCRIPTOR_TYPE; }
@end
CFTypeID CFFileDescriptorGetTypeID(void) { return FILE_DESCRIPTOR_TYPE; }
#define F(ref) ((__bridge __NSCFFileDescriptor *)(ref))

CFFileDescriptorRef CFFileDescriptorCreate(CFAllocatorRef allocator, int fd, Boolean closeOnInvalidate,
                                           CFFileDescriptorCallBack callback, const CFFileDescriptorContext *context) {
    if (fd < 0) return NULL;
    __NSCFFileDescriptor *f = [__NSCFFileDescriptor new];
    f->_fd = fd;
    f->_valid = YES;
    f->_closes = closeOnInvalidate;
    f->_callback = callback;
    f->_loops = [NSMutableArray array];
    if (context) {
        f->_context = *context;
        if (context->retain && context->info) f->_context.info = context->retain(context->info);
    }
    return (__bridge_retained void *)f;
}
int CFFileDescriptorGetNativeDescriptor(CFFileDescriptorRef f) { return F(f)->_fd; }
void CFFileDescriptorGetContext(CFFileDescriptorRef f, CFFileDescriptorContext *context) { *context = F(f)->_context; }
Boolean CFFileDescriptorIsValid(CFFileDescriptorRef f) { return f && F(f)->_valid; }
void CFFileDescriptorInvalidate(CFFileDescriptorRef f) { [F(f) _bn_invalidate]; }
void CFFileDescriptorEnableCallBacks(CFFileDescriptorRef f, CFOptionFlags types) {
    @synchronized(F(f)) {
        F(f)->_enabled |= types & (READ | WRITE);
        [F(f) _bn_update];
    }
}
void CFFileDescriptorDisableCallBacks(CFFileDescriptorRef f, CFOptionFlags types) {
    @synchronized(F(f)) {
        F(f)->_enabled &= ~types;
        [F(f) _bn_update];
    }
}

static void scheduled(void *info, CFRunLoopRef loop, CFRunLoopMode mode) {
    @synchronized(F(info)) {
        [F(info)->_loops addObject:(__bridge NSRunLoop *)loop];
        [F(info) _bn_update];
    }
}
static void cancelled(void *info, CFRunLoopRef loop, CFRunLoopMode mode) {
    @synchronized(F(info)) {
        NSUInteger at = [F(info)->_loops indexOfObjectIdenticalTo:(__bridge NSRunLoop *)loop];
        if (at == NSNotFound) return;
        [F(info)->_loops removeObjectAtIndex:at];
        if (at == 0) { /* the one whose queue the sources are on */
            drop(&F(info)->_reader);
            drop(&F(info)->_writer);
        }
        [F(info) _bn_update];
    }
}
static void nothing(void *info) {}
CFRunLoopSourceRef CFFileDescriptorCreateRunLoopSource(CFAllocatorRef allocator, CFFileDescriptorRef f, CFIndex order) {
    if (!CFFileDescriptorIsValid(f)) return NULL;
    @synchronized(F(f)) {
        if (!F(f)->_source) { /* the descriptor owns it: no reference back */
            CFRunLoopSourceContext context = {.info = f, .schedule = scheduled, .cancel = cancelled, .perform = nothing};
            F(f)->_source = CFRunLoopSourceCreate(allocator, order, &context);
        }
        return (CFRunLoopSourceRef)CFRetain(F(f)->_source);
    }
}
