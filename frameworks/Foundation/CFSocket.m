/* CFSocket: a socket's readiness as callbacks on the main run loop, over
 * dispatch sources on the main queue (which that run loop drains). A socket
 * is watched while its run loop source is scheduled and the callback is
 * enabled; a callback that is not re-enabled automatically (by default the
 * write one) is disabled before it is called. */
#import "FoundationInternal.h"
#include <errno.h>
#include <fcntl.h>
#include <sys/socket.h>
#include <unistd.h>

typedef void *CFSocketRef;
typedef void (*CFSocketCallBack)(CFSocketRef, CFOptionFlags type, CFDataRef address, const void *data, void *info);
typedef struct {
    CFIndex version;
    void *info;
    const void *(*retain)(const void *);
    void (*release)(const void *);
    CFStringRef (*copyDescription)(const void *);
} CFSocketContext;
enum { kRead = 1, kAccept = 2, kData = 3, kConnect = 4, kWrite = 8 };
enum { kReenableRead = 1, kReenableAccept = 2, kReenableData = 3, kReenableWrite = 8, kCloseOnInvalidate = 128 };
enum { kSuccess = 0, kError = -1, kTimeout = -2 };

enum { SOCKET_TYPE = 210 };
CFTypeID CFSocketGetTypeID(void) { return SOCKET_TYPE; }

@interface __NSCFSocket : NSObject {
  @public
    int _fd;
    BOOL _valid, _connecting;
    int _scheduled;
    CFOptionFlags _types, _enabled, _flags;
    CFSocketCallBack _callback;
    CFSocketContext _context;
    dispatch_source_t _reader, _writer;
    CFRunLoopSourceRef _source;
}
@end
@implementation __NSCFSocket
- (CFTypeID)_cfTypeID { return SOCKET_TYPE; }
static void drop(dispatch_source_t *source) {
    if (!*source) return;
    dispatch_source_cancel(*source);
    dispatch_release(*source);
    *source = NULL;
}
/* Makes the dispatch sources match what is scheduled and enabled. */
- (void)_bn_update {
    BOOL on = _valid && _scheduled > 0;
    BOOL read = on && (_enabled & _types & 3), write = on && ((_enabled & _types & kWrite) || _connecting);
    __weak __NSCFSocket *weak = self;
    if (!read) drop(&_reader);
    else if (!_reader) {
        _reader = dispatch_source_create(DISPATCH_SOURCE_TYPE_READ, (uintptr_t)_fd, 0, dispatch_get_main_queue());
        dispatch_source_set_event_handler(_reader, ^{ [weak _bn_readable]; });
        dispatch_resume(_reader);
    }
    if (!write) drop(&_writer);
    else if (!_writer) {
        _writer = dispatch_source_create(DISPATCH_SOURCE_TYPE_WRITE, (uintptr_t)_fd, 0, dispatch_get_main_queue());
        dispatch_source_set_event_handler(_writer, ^{ [weak _bn_writable]; });
        dispatch_resume(_writer);
    }
}
- (void)_bn_call:(CFOptionFlags)type address:(NSData *)address data:(const void *)data {
    if (_callback) _callback((__bridge void *)self, type, (__bridge CFDataRef)address, data, _context.info);
}
- (void)_bn_readable {
    CFOptionFlags kind = _types & 3;
    if (!_valid || !_scheduled || !(_enabled & kind)) return;
    if (!(_flags & 3)) {
        _enabled &= ~(CFOptionFlags)3;
        [self _bn_update];
    }
    if (kind == kRead) {
        [self _bn_call:kRead address:nil data:NULL];
        return;
    }
    struct sockaddr_storage from;
    socklen_t length = sizeof from;
    if (kind == kAccept) {
        int child = accept(_fd, (struct sockaddr *)&from, &length);
        if (child < 0) return;
        [self _bn_call:kAccept address:[NSData dataWithBytes:&from length:length] data:&child];
        return;
    }
    NSMutableData *buf = [NSMutableData dataWithLength:65536];
    ssize_t n = recvfrom(_fd, buf.mutableBytes, buf.length, 0, (struct sockaddr *)&from, &length);
    if (n < 0 && (errno == EAGAIN || errno == EINTR)) return;
    buf.length = n > 0 ? (NSUInteger)n : 0;
    if (n <= 0) { /* closed: said once, with empty data */
        _enabled &= ~(CFOptionFlags)3;
        [self _bn_update];
    }
    [self _bn_call:kData address:[NSData dataWithBytes:&from length:length] data:(__bridge const void *)buf];
}
- (void)_bn_writable {
    if (!_valid || !_scheduled) return;
    if (_connecting) {
        int error = 0;
        socklen_t n = sizeof error;
        getsockopt(_fd, SOL_SOCKET, SO_ERROR, &error, &n);
        _connecting = NO;
        [self _bn_update];
        if (_types & kConnect) [self _bn_call:kConnect address:nil data:error ? &error : NULL];
        return;
    }
    if (!(_enabled & kWrite)) return;
    if (!(_flags & kReenableWrite)) {
        _enabled &= ~(CFOptionFlags)kWrite;
        [self _bn_update];
    }
    [self _bn_call:kWrite address:nil data:NULL];
}
- (void)_bn_invalidate {
    if (!_valid) return;
    _valid = NO;
    [self _bn_update];
    if (_source) {
        CFRunLoopSourceRef source = _source;
        _source = NULL;
        CFRunLoopSourceInvalidate(source);
        CFRelease(source);
    }
    if (_flags & kCloseOnInvalidate) close(_fd);
    _fd = -1;
    if (_context.release && _context.info) _context.release(_context.info);
    _context.info = NULL;
}
- (void)dealloc { [self _bn_invalidate]; }
@end
#define S(ref) ((__bridge __NSCFSocket *)(ref))

CFSocketRef CFSocketCreateWithNative(CFAllocatorRef a, int fd, CFOptionFlags types, CFSocketCallBack callback,
                                     const CFSocketContext *context) {
    if (fcntl(fd, F_GETFD) < 0) return NULL;
    __NSCFSocket *s = [__NSCFSocket new];
    s->_fd = fd;
    s->_valid = YES;
    s->_types = s->_enabled = types;
    s->_flags = kReenableData | kCloseOnInvalidate;
    s->_callback = callback;
    if (context) {
        s->_context = *context;
        if (context->retain && context->info) s->_context.info = (void *)context->retain(context->info);
    }
    return (__bridge_retained void *)s;
}
CFSocketRef CFSocketCreate(CFAllocatorRef a, int32_t family, int32_t type, int32_t protocol, CFOptionFlags types,
                           CFSocketCallBack callback, const CFSocketContext *context) {
    int fd = socket(family > 0 ? family : PF_INET, type > 0 ? type : SOCK_STREAM, protocol > 0 ? protocol : 0);
    if (fd < 0) return NULL;
    CFSocketRef s = CFSocketCreateWithNative(a, fd, types, callback, context);
    if (!s) close(fd);
    return s;
}
int CFSocketGetNative(CFSocketRef s) { return s ? S(s)->_fd : -1; }
Boolean CFSocketIsValid(CFSocketRef s) { return s && S(s)->_valid; }
void CFSocketInvalidate(CFSocketRef s) { [S(s) _bn_invalidate]; }
void CFSocketGetContext(CFSocketRef s, CFSocketContext *context) { *context = S(s)->_context; }
CFOptionFlags CFSocketGetSocketFlags(CFSocketRef s) { return S(s)->_flags; }
void CFSocketSetSocketFlags(CFSocketRef s, CFOptionFlags flags) { S(s)->_flags = flags; }
void CFSocketEnableCallBacks(CFSocketRef s, CFOptionFlags types) {
    if (!CFSocketIsValid(s)) return;
    S(s)->_enabled |= types;
    [S(s) _bn_update];
}
void CFSocketDisableCallBacks(CFSocketRef s, CFOptionFlags types) {
    if (!CFSocketIsValid(s)) return;
    S(s)->_enabled &= ~types;
    [S(s) _bn_update];
}

static void scheduled(void *info, CFRunLoopRef rl, CFRunLoopMode mode) {
    S(info)->_scheduled++;
    [S(info) _bn_update];
}
static void cancelled(void *info, CFRunLoopRef rl, CFRunLoopMode mode) {
    S(info)->_scheduled--;
    [S(info) _bn_update];
}
static void nothing(void *info) {}
CFRunLoopSourceRef CFSocketCreateRunLoopSource(CFAllocatorRef a, CFSocketRef s, CFIndex order) {
    if (!CFSocketIsValid(s)) return NULL;
    if (!S(s)->_source) { /* the socket owns it: no reference back */
        CFRunLoopSourceContext context = {.info = s, .schedule = scheduled, .cancel = cancelled, .perform = nothing};
        S(s)->_source = CFRunLoopSourceCreate(a, order, &context);
    }
    CFRetain(S(s)->_source);
    return S(s)->_source;
}

/* ---- addresses and data ---- */

static CFDataRef copy_name(CFSocketRef s, int (*get)(int, struct sockaddr *, socklen_t *)) {
    struct sockaddr_storage at;
    socklen_t n = sizeof at;
    if (!CFSocketIsValid(s) || get(S(s)->_fd, (struct sockaddr *)&at, &n) < 0) return NULL;
    return CFDataCreate(NULL, (const uint8_t *)&at, n);
}
CFDataRef CFSocketCopyAddress(CFSocketRef s) { return copy_name(s, getsockname); }
CFDataRef CFSocketCopyPeerAddress(CFSocketRef s) { return copy_name(s, getpeername); }
CFIndex CFSocketSetAddress(CFSocketRef s, CFDataRef address) {
    if (!CFSocketIsValid(s) || !address) return kError;
    if (bind(S(s)->_fd, (const struct sockaddr *)CFDataGetBytePtr(address), (socklen_t)CFDataGetLength(address)) < 0) return kError;
    int type = 0;
    socklen_t n = sizeof type;
    getsockopt(S(s)->_fd, SOL_SOCKET, SO_TYPE, &type, &n);
    return type != SOCK_STREAM || listen(S(s)->_fd, 256) == 0 ? kSuccess : kError;
}
CFIndex CFSocketConnectToAddress(CFSocketRef s, CFDataRef address, CFTimeInterval timeout) {
    if (!CFSocketIsValid(s) || !address) return kError;
    int fd = S(s)->_fd, flags = fcntl(fd, F_GETFL);
    BOOL background = timeout < 0;
    if (background) fcntl(fd, F_SETFL, flags | O_NONBLOCK);
    int r = connect(fd, (const struct sockaddr *)CFDataGetBytePtr(address), (socklen_t)CFDataGetLength(address));
    int error = errno;
    if (background) fcntl(fd, F_SETFL, flags);
    if (r < 0 && !(background && error == EINPROGRESS)) return kError;
    if (background) {
        S(s)->_connecting = YES;
        [S(s) _bn_update];
    }
    return kSuccess;
}
CFIndex CFSocketSendData(CFSocketRef s, CFDataRef address, CFDataRef data, CFTimeInterval timeout) {
    if (!CFSocketIsValid(s) || !data) return kError;
    const uint8_t *p = CFDataGetBytePtr(data);
    size_t left = (size_t)CFDataGetLength(data);
    while (left) {
        ssize_t n = address ? sendto(S(s)->_fd, p, left, 0, (const struct sockaddr *)CFDataGetBytePtr(address),
                                     (socklen_t)CFDataGetLength(address))
                            : send(S(s)->_fd, p, left, 0);
        if (n < 0 && errno == EINTR) continue;
        if (n < 0) return errno == EAGAIN ? kTimeout : kError;
        p += n;
        left -= (size_t)n;
    }
    return kSuccess;
}
