/* Shared by the parts of distributed objects: NSConnection.m, NSConnectionIO.m
 * (sockets and frames), NSConnectionRequests.m (carrying out what comes in)
 * and NSDistantObject.m. */
#import "FoundationInternal.h"
#import "NSPortInternal.h"
#import <objc/message.h>

enum { FRAME_HELLO = 1, FRAME_REQUEST, FRAME_REPLY, FRAME_RELEASE, FRAME_RETAIN };
enum { OP_MESSAGE = 1, OP_ROOT, OP_SIGNATURE };
#define MAX_FRAME (1u << 30)
#define FOREVER 1.0e8 /* the default time-outs, some years */

@interface NSMethodSignature (BittenTypes)
- (const char *)_bn_types;
@end
@interface NSRunLoop (BittenConnections)
- (void)_bn_setCurrentMode:(NSString *)mode;
@end
BOOL _bn_runloop_is_common(NSRunLoop *loop, NSString *mode);

/* What waits on a connection's queue: a frame, or (nil data) the news that
 * the peer is gone, behind everything the peer still sent. */
@interface BNIncoming : NSObject {
  @public
    NSData *data;
    uint64_t order;
    NSConnection *unread; /* counts in its _unread until the objects in here are looked up */
}
- (void)done;
@end

@interface BNWeakProxy : NSObject {
  @public
    __weak NSDistantObject *proxy;
}
@end

@interface BNExport : NSObject {
  @public
    id object;
    uint64_t number, holds;
}
@end

@interface NSPortCoder ()
- (NSMutableData *)_bn_data;
- (void)_bn_putByte:(uint8_t)b;
- (void)_bn_putNumber:(uint64_t)n;
- (void)_bn_putBytes:(const void *)bytes length:(size_t)length;
- (void)_bn_putString:(const char *)s;
- (uint8_t)_bn_byte;
- (uint64_t)_bn_number;
- (NSData *)_bn_bytes;
- (NSString *)_bn_string;
- (void)_bn_putObject:(id)object bycopy:(BOOL)bycopy byref:(BOOL)byref;
- (id)_bn_object;
- (void)_bn_putValue:(const void *)value type:(const char *)type;
- (void)_bn_getValue:(void *)value type:(const char *)type;
- (NSData *)_bn_rest;
- (void)_bn_keep:(id)object;
@end

@interface NSDistantObject () {
  @public
    NSConnection *_connection;
    uint64_t _number;        /* the object's number in its process */
    uint64_t _received;      /* times it came over the connection */
    id _local;               /* set: this stands for an object of our own */
    Protocol *_protocol;
    NSMutableDictionary<NSString *, NSMethodSignature *> *_signatures;
}
@end

@interface NSDistantObjectRequest () {
  @public
    NSInvocation *_invocation;
    NSConnection *_connection;
    id _conversation;
    uint64_t _sequence;
    BOOL _oneway, _answered;
    NSArray *_outs;
}
@end

@interface NSConnection () {
  @public
    NSPort *_receivePort, *_sendPort;
    BOOL _listening;                    /* serves its receive port */
    __unsafe_unretained id<NSConnectionDelegate> _delegate;
    id _rootObject;
    NSTimeInterval _requestTimeout, _replyTimeout;
    NSMutableArray<NSString *> *_modes;
    NSMutableArray<NSRunLoop *> *_loops;
    NSMutableArray<NSString *> *_names;
    BOOL _independent, _multipleThreads, _announced;
    _Atomic(BOOL) _valid, _dead;        /* invalidated; the peer is gone */
    __weak NSConnection *_ancestor;     /* of one made for a client */

    /* under BNConnectionsLock */
    NSMutableArray<BNIncoming *> *_incoming;
    NSMutableDictionary<NSNumber *, BNIncoming *> *_replies;
    NSMutableSet<NSNumber *> *_awaited;
    NSMutableDictionary<NSNumber *, NSNumber *> *_exported; /* number -> times sent */
    NSMutableDictionary<NSNumber *, BNWeakProxy *> *_proxies;
    uint64_t _unread;                   /* frames whose objects are not looked up yet */
    NSMutableArray<NSArray<NSNumber *> *> *_released; /* what the peer let go of since */
    uint64_t _sequence, _requestsSent, _requestsReceived, _repliesSent, _repliesReceived;

    /* the socket; writers hold _outLock, only the reading thread closes it */
    pthread_mutex_t _outLock;
    int _fd;
    NSMutableData *_backlog;            /* the rest of a frame the socket had no room for */
    NSMutableData *_input;
}
- (instancetype)_bn_initReceive:(NSPort *)receive send:(NSPort *)send __attribute__((objc_method_family(init)));
- (void)_bn_invalidateQuietly:(BOOL)quiet;
- (NSDistantObject *)_bn_proxyFor:(uint64_t)number;
- (uint64_t)_bn_export:(id)object;
- (id)_bn_exportedObject:(uint64_t)number;
- (void)_bn_send:(NSData *)frame;
/* Sends a request; returns its reply, or nil for a one-way one. */
- (NSPortCoder *)_bn_request:(uint8_t)op oneway:(BOOL)oneway sequence:(uint64_t *)sequence body:(void (^)(NSPortCoder *))body;
- (void)_bn_proxyGone:(uint64_t)number received:(uint64_t)received;
@end

/* NSConnection.m */
extern pthread_mutex_t BNConnectionsLock;
extern pthread_cond_t BNConnectionsChanged;
extern NSMutableArray<NSConnection *> *BNConnections;
extern NSMutableDictionary<NSNumber *, BNExport *> *BNExports;
extern NSMapTable *BNExportNumbers;
extern __thread const void *BNCurrentConversation;
void BNLockConnections(void);
void BNUnlockConnections(void);
struct timespec BNDeadlineAfter(NSTimeInterval seconds);

/* NSConnectionIO.m */
NSPortCoder *BNBeginFrame(NSConnection *connection, uint8_t kind);
NSData *BNEndFrame(NSPortCoder *coder);
void BNWakeConnectionIO(void);
void BNWakeConnectionLoops(NSConnection *c);
BOOL BNStartConnectionIO(void);
void BNPrepareSocket(int fd);

/* NSConnectionRequests.m */
BNIncoming *BNNextIncoming(NSRunLoop *loop, NSString *mode, NSConnection **from);
void BNHandleIncoming(NSConnection *c, BNIncoming *m);

/* ---- the qualifiers in a method's types ---- */

static inline const char *unqualified(const char *t) {
    while (*t && strchr("rnNoORVA", *t)) t++;
    return t;
}
static inline BOOL has_qualifier(const char *t, char q) {
    for (; *t && strchr("rnNoORVA", *t); t++)
        if (*t == q) return YES;
    return NO;
}
/* Which ways a pointer argument's value travels. Without a qualifier it
 * goes there and back, unless it points to const. */
static inline void directions(const char *t, BOOL *in, BOOL *out) {
    BOOL i = has_qualifier(t, 'n'), o = has_qualifier(t, 'o'), both = has_qualifier(t, 'N');
    if (!i && !o && !both) both = YES;
    if (has_qualifier(t, 'r') || has_qualifier(unqualified(t) + 1, 'r')) o = both = NO, i = YES;
    *in = i || both;
    *out = o || both;
}
/* The type a pointer argument points to, or NULL for any other argument.
 * A C string is a value of its own. */
static inline const char *pointee(const char *t) {
    t = unqualified(t);
    return *t == '^' ? t + 1 : NULL;
}
