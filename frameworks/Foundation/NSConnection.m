/* Distributed objects: messages to objects of other processes.
 *
 * Two connected NSConnections share one Unix stream socket. One thread per
 * process (io_main) accepts and reads all of them, so a peer never blocks
 * for long on a process that is busy, and two processes sending each other
 * much at once cannot lock up. It only sorts what it reads: replies go to
 * whoever waits for them, requests queue on their connection until its run
 * loop runs in one of the connection's modes, or until the loop's thread
 * waits for a reply of its own (NSConnectionReplyMode), which is what lets
 * two processes call each other back.
 *
 * Frame: length (4 bytes), kind (1), then by kind
 *   HELLO    wanted port number, sender's port number and address
 *   REQUEST  sequence, op, one-way flag, authentication data, then by op
 *            MESSAGE    object, selector, type encoding, arguments
 *            ROOT       nothing: asks for the root object
 *            SIGNATURE  object, selector: asks for the type encoding
 *   REPLY    sequence, 0 and the results, or 1 and an exception
 *   RELEASE  object, count: the peer's proxy received count times is gone
 *   RETAIN   object: the peer got it from a third process
 * Objects go as described at NSPortCoder. Every exported object has a
 * number; a connection may only use the numbers it was given. */
#import "FoundationInternal.h"
#import "NSPortInternal.h"
#import <objc/message.h>
#include <fcntl.h>
#include <math.h>
#include <poll.h>
#include <pthread.h>
#include <signal.h>
#include <sys/socket.h>

NSString *const NSConnectionReplyMode = @"NSConnectionReplyMode";
NSNotificationName const NSConnectionDidDieNotification = @"NSConnectionDidDieNotification";
NSNotificationName const NSConnectionDidInitializeNotification = @"NSConnectionDidInitializeNotification";
NSExceptionName const NSFailedAuthenticationException = @"NSFailedAuthenticationException";

extern void *bn_retain(void *obj) __asm__("_objc_retain");
extern void *bn_autorelease(void *obj) __asm__("_objc_autorelease");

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
BOOL _bn_runloop_mode_is_common(NSRunLoop *loop, NSString *mode);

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
@implementation BNWeakProxy
@end

@interface BNExport : NSObject {
  @public
    id object;
    uint64_t number, holds;
}
@end
@implementation BNExport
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

    /* under state_lock */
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
- (void)_bn_proxyGone:(uint64_t)number received:(uint64_t)received;
@end

/* Guards the tables below and each connection's queues; state_cond tells
 * waiting threads that some queue or socket changed. */
static pthread_mutex_t state_lock; /* recursive: letting go of a proxy comes back here */
static pthread_cond_t state_cond = PTHREAD_COND_INITIALIZER;
static NSMutableArray<NSConnection *> *connections;
static NSMutableDictionary<NSNumber *, BNExport *> *exports;
static NSMapTable *export_numbers; /* object (by identity) -> BNExport */
static uint64_t next_export = 1, next_order = 1;
static int wake_pipe[2] = {-1, -1};
static __thread const void *conversation; /* the one being handled */

__attribute__((constructor)) static void make_state_lock(void) {
    pthread_mutexattr_t attr;
    pthread_mutexattr_init(&attr);
    pthread_mutexattr_settype(&attr, PTHREAD_MUTEX_RECURSIVE);
    pthread_mutex_init(&state_lock, &attr);
    pthread_mutexattr_destroy(&attr);
}
static void lock_state(void) { pthread_mutex_lock(&state_lock); }
static void unlock_state(void) { pthread_mutex_unlock(&state_lock); }

static struct timespec deadline_after(NSTimeInterval seconds) {
    double at = [NSDate date].timeIntervalSince1970 + (seconds < 0 ? 0 : seconds > FOREVER ? FOREVER : seconds);
    return (struct timespec){(time_t)at, (long)((at - floor(at)) * 1e9)};
}
static double seconds_until(struct timespec t) {
    return (double)t.tv_sec + (double)t.tv_nsec / 1e9 - [NSDate date].timeIntervalSince1970;
}

static void drop_front(NSMutableData *data, size_t n) {
    size_t left = data.length - n;
    memmove(data.mutableBytes, (const char *)data.bytes + n, left);
    data.length = left;
}

static void wake_io(void) {
    char c = 0;
    if (wake_pipe[1] >= 0) (void)!write(wake_pipe[1], &c, 1);
}

/* ---- frames ----------------------------------------------------------------------- */

static NSPortCoder *begin_frame(NSConnection *connection, uint8_t kind) {
    NSPortCoder *coder = [[NSPortCoder alloc] _bn_initWriting:connection];
    [coder _bn_putBytes:"\0\0\0\0" length:4];
    [coder _bn_putByte:kind];
    return coder;
}
static NSData *end_frame(NSPortCoder *coder) {
    NSMutableData *data = [coder _bn_data];
    if (data.length - 4 > MAX_FRAME)
        [NSException raise:NSPortSendException format:@"message of %lu bytes is too long", (unsigned long)data.length];
    uint32_t length = (uint32_t)(data.length - 4);
    memcpy(data.mutableBytes, &length, 4);
    return data;
}

/* ---- the reading thread ------------------------------------------------------------ */

/* Lets go of what the peer released. An object the peer just returned to us
 * may be released right behind the message that brings it, so this waits
 * until every message before it has been read. */
static void let_go(NSConnection *c) {
    NSMutableArray *objects = [NSMutableArray array];
    NSRunLoop *loop = nil;
    lock_state();
    if (!c->_unread) {
        for (NSArray<NSNumber *> *r in c->_released) {
            uint64_t held = c->_exported[r[0]].unsignedLongLongValue, count = r[1].unsignedLongLongValue;
            if (!held) continue;
            if (count < held) {
                c->_exported[r[0]] = @(held - count);
                continue;
            }
            [c->_exported removeObjectForKey:r[0]];
            BNExport *e = exports[r[0]];
            if (!e || --e->holds) continue;
            [objects addObject:e->object];
            [export_numbers removeObjectForKey:e->object];
            [exports removeObjectForKey:r[0]];
        }
        [c->_released removeAllObjects];
        loop = c->_loops.firstObject;
    }
    unlock_state();
    /* The program's objects die on the program's thread. */
    if (objects.count) [loop ?: [NSRunLoop mainRunLoop] performBlock:^{ [objects removeAllObjects]; }];
}

@implementation BNIncoming
- (void)done {
    NSConnection *c = unread;
    if (!c) return;
    unread = nil;
    lock_state();
    BOOL last = --c->_unread == 0 && c->_released.count;
    unlock_state();
    if (last) let_go(c);
}
- (void)dealloc { [self done]; }
@end

/* A frame with objects in it. state_lock is held. */
static BNIncoming *unread_frame(NSConnection *c, NSData *data) {
    BNIncoming *m = [BNIncoming new];
    m->data = data;
    m->unread = c;
    c->_unread++;
    return m;
}

/* Queues for the connection's run loops. state_lock is held. */
static void enqueue(NSConnection *c, NSData *data) {
    BNIncoming *m = data ? unread_frame(c, data) : [BNIncoming new];
    m->order = next_order++;
    [c->_incoming addObject:m];
    pthread_cond_broadcast(&state_cond);
}
static void wake_loops(NSConnection *c) {
    NSArray *loops;
    lock_state();
    loops = [c->_loops copy];
    unlock_state();
    for (NSRunLoop *loop in loops) [loop _bn_wake];
}

static void take_frame(NSConnection *c, const uint8_t *bytes, size_t length) {
    if (!length) return;
    NSData *data = [NSData dataWithBytes:bytes length:length];
    uint64_t a, b;
    switch (bytes[0]) {
    case FRAME_REQUEST:
        lock_state();
        c->_requestsReceived++;
        enqueue(c, data);
        unlock_state();
        wake_loops(c);
        break;
    case FRAME_REPLY:
        if (length < 9) return;
        memcpy(&a, bytes + 1, 8);
        lock_state();
        if ([c->_awaited containsObject:@(a)]) { /* else the caller gave up */
            c->_repliesReceived++;
            c->_replies[@(a)] = unread_frame(c, data);
            pthread_cond_broadcast(&state_cond);
        }
        unlock_state();
        break;
    case FRAME_RELEASE:
        if (length < 17) return;
        memcpy(&a, bytes + 1, 8);
        memcpy(&b, bytes + 9, 8);
        lock_state();
        [c->_released addObject:@[@(a), @(b)]];
        unlock_state();
        let_go(c);
        break;
    case FRAME_RETAIN:
        if (length < 9) return;
        memcpy(&a, bytes + 1, 8);
        lock_state();
        if (exports[@(a)]) {
            uint64_t held = c->_exported[@(a)].unsignedLongLongValue;
            if (!held) exports[@(a)]->holds++;
            c->_exported[@(a)] = @(held + 1);
        }
        unlock_state();
        break;
    }
}

static void socket_closed(NSConnection *c) {
    pthread_mutex_lock(&c->_outLock);
    if (c->_fd >= 0) close(c->_fd);
    c->_fd = -1;
    c->_backlog = nil;
    pthread_mutex_unlock(&c->_outLock);
    lock_state();
    BOOL news = !atomic_exchange(&c->_dead, YES) && c->_valid;
    if (news) enqueue(c, nil);
    if (!c->_valid) [connections removeObjectIdenticalTo:c];
    pthread_cond_broadcast(&state_cond);
    unlock_state();
    if (news) wake_loops(c);
}

/* Reads what the socket has and takes the whole frames. */
static void read_socket(NSConnection *c) {
    uint8_t buffer[65536];
    for (;;) {
        ssize_t n = recv(c->_fd, buffer, sizeof buffer, 0);
        if (n < 0 && errno == EINTR) continue;
        if (n < 0 && errno == EAGAIN) return;
        if (n <= 0) {
            socket_closed(c);
            return;
        }
        [c->_input appendBytes:buffer length:(size_t)n];
        const uint8_t *p = c->_input.bytes;
        size_t have = c->_input.length, at = 0;
        while (have - at >= 4) {
            uint32_t length;
            memcpy(&length, p + at, 4);
            if (length > MAX_FRAME) {
                socket_closed(c);
                return;
            }
            if (have - at - 4 < length) break;
            take_frame(c, p + at + 4, length);
            at += 4 + (size_t)length;
        }
        if (at) drop_front(c->_input, at);
        if ((size_t)n < sizeof buffer) return;
    }
}

static void flush_backlog(NSConnection *c) {
    pthread_mutex_lock(&c->_outLock);
    while (c->_fd >= 0 && c->_backlog.length) {
        ssize_t n = send(c->_fd, c->_backlog.bytes, c->_backlog.length, 0);
        if (n < 0 && errno == EINTR) continue;
        if (n <= 0) break; /* full, or gone: reading finds out */
        drop_front(c->_backlog, (size_t)n);
    }
    pthread_mutex_unlock(&c->_outLock);
    lock_state();
    pthread_cond_broadcast(&state_cond);
    unlock_state();
}

static void prepare_socket(int fd) {
    int one = 1;
    fcntl(fd, F_SETFD, FD_CLOEXEC);
    fcntl(fd, F_SETFL, O_NONBLOCK);
    setsockopt(fd, SOL_SOCKET, SO_NOSIGPIPE, &one, sizeof one);
}

/* A client's first frame names the port it wants. The connection made for
 * it starts out like the one serving that port. */
static NSConnection *accept_client(int fd, const uint8_t *bytes, size_t length) {
    if (length < 1 + 8 + 8 || bytes[0] != FRAME_HELLO) return nil;
    uint64_t wanted, number;
    memcpy(&wanted, bytes + 1, 8);
    memcpy(&number, bytes + 9, 8);
    NSString *address = [[NSString alloc] initWithBytes:bytes + 17 length:length - 17 encoding:NSUTF8StringEncoding];
    NSPort *peer = address.length ? [NSPort _bn_portWithNumber:number address:address] : nil;
    NSConnection *server = nil;
    lock_state();
    for (NSConnection *c in connections)
        if (c->_listening && c->_valid && [c->_receivePort _bn_number] == wanted) server = c;
    unlock_state();
    if (!server || !peer) return nil;
    NSConnection *c = [[NSConnection alloc] _bn_initReceive:server->_receivePort send:peer];
    lock_state();
    c->_ancestor = server;
    c->_fd = fd;
    c->_delegate = server->_delegate;
    c->_requestTimeout = server->_requestTimeout;
    c->_replyTimeout = server->_replyTimeout;
    c->_independent = server->_independent;
    c->_multipleThreads = server->_multipleThreads;
    c->_modes = [server->_modes mutableCopy];
    c->_loops = [server->_loops mutableCopy];
    [connections addObject:c];
    unlock_state();
    return c;
}

/* A client between connecting and its first frame. */
@interface BNNewcomer : NSObject {
  @public
    int fd;
    NSMutableData *input;
}
@end
@implementation BNNewcomer
@end

/* NO when the newcomer is done with, as a connection or not at all. */
static BOOL greet(BNNewcomer *who) {
    uint32_t length;
    for (;;) {
        size_t want = 4;
        if (who->input.length >= 4) {
            memcpy(&length, who->input.bytes, 4);
            if (length > 4096) break;
            want = 4 + length;
            if (who->input.length == want) {
                NSConnection *c = accept_client(who->fd, (const uint8_t *)who->input.bytes + 4, length);
                if (c) return NO;
                break;
            }
        }
        uint8_t buffer[4096];
        size_t missing = want - who->input.length;
        ssize_t n = recv(who->fd, buffer, missing < sizeof buffer ? missing : sizeof buffer, 0);
        if (n < 0 && errno == EINTR) continue;
        if (n < 0 && errno == EAGAIN) return YES;
        if (n <= 0) break;
        [who->input appendBytes:buffer length:(size_t)n];
    }
    close(who->fd);
    return NO;
}

static void *io_main(void *arg) {
    int listener = (int)(intptr_t)arg;
    NSMutableArray<BNNewcomer *> *newcomers = [NSMutableArray array];
    struct pollfd *fds = NULL;
    for (;;) {
        @autoreleasepool {
            NSMutableArray<NSConnection *> *polled = [NSMutableArray array];
            lock_state();
            for (NSConnection *c in connections)
                if (c->_fd >= 0) [polled addObject:c];
            unlock_state();
            NSArray<BNNewcomer *> *waiting = [newcomers copy];
            size_t n = 2 + waiting.count + polled.count, i = 2;
            fds = realloc(fds, n * sizeof *fds);
            fds[0] = (struct pollfd){.fd = wake_pipe[0], .events = POLLIN};
            fds[1] = (struct pollfd){.fd = listener, .events = POLLIN};
            for (BNNewcomer *who in waiting) fds[i++] = (struct pollfd){.fd = who->fd, .events = POLLIN};
            for (NSConnection *c in polled) {
                pthread_mutex_lock(&c->_outLock);
                fds[i++] = (struct pollfd){.fd = c->_fd, .events = POLLIN | (c->_backlog.length ? POLLOUT : 0)};
                pthread_mutex_unlock(&c->_outLock);
            }
            if (poll(fds, (nfds_t)n, -1) < 0) continue;
            if (fds[0].revents) {
                char drain[256];
                (void)!read(wake_pipe[0], drain, sizeof drain);
            }
            if (fds[1].revents) {
                int fd;
                while ((fd = accept(listener, NULL, NULL)) >= 0) {
                    prepare_socket(fd);
                    BNNewcomer *who = [BNNewcomer new];
                    who->fd = fd;
                    who->input = [NSMutableData data];
                    [newcomers addObject:who];
                }
            }
            i = 2;
            for (BNNewcomer *who in waiting)
                if (fds[i++].revents && !greet(who)) [newcomers removeObjectIdenticalTo:who];
            for (NSConnection *c in polled) {
                short got = fds[i++].revents;
                if (got & POLLOUT) flush_backlog(c);
                if (got & (POLLIN | POLLHUP | POLLERR)) read_socket(c);
            }
        }
    }
    return NULL;
}

/* Starts the reading thread. It takes no signals: handlers of the program
 * run on the program's threads. */
static BOOL start_io(void) {
    static dispatch_once_t once;
    static BOOL running;
    dispatch_once(&once, ^{
        int listener;
        if (!BNPortListen(&listener) || pipe(wake_pipe) != 0) return;
        for (int i = 0; i < 2; i++) {
            fcntl(wake_pipe[i], F_SETFD, FD_CLOEXEC);
            fcntl(wake_pipe[i], F_SETFL, O_NONBLOCK);
        }
        sigset_t all, saved;
        sigfillset(&all);
        pthread_t thread;
        pthread_sigmask(SIG_SETMASK, &all, &saved);
        running = pthread_create(&thread, NULL, io_main, (void *)(intptr_t)listener) == 0;
        pthread_sigmask(SIG_SETMASK, &saved, NULL);
        if (running) pthread_detach(thread);
    });
    return running;
}

/* ---- handling requests -------------------------------------------------------------- */

static NSData *exception_frame(NSConnection *c, uint64_t sequence, NSException *e) {
    NSPortCoder *coder = begin_frame(c, FRAME_REPLY);
    [coder _bn_putNumber:sequence];
    [coder _bn_putByte:1];
    [coder _bn_putObject:e.name bycopy:YES byref:NO];
    [coder _bn_putObject:e.reason bycopy:YES byref:NO];
    [coder _bn_putObject:e.userInfo bycopy:YES byref:NO];
    return end_frame(coder);
}

static const char *unqualified(const char *t) {
    while (*t && strchr("rnNoORVA", *t)) t++;
    return t;
}
static BOOL has_qualifier(const char *t, char q) {
    for (; *t && strchr("rnNoORVA", *t); t++)
        if (*t == q) return YES;
    return NO;
}
/* Which ways a pointer argument's value travels. Without a qualifier it
 * goes there and back, unless it points to const. */
static void directions(const char *t, BOOL *in, BOOL *out) {
    BOOL i = has_qualifier(t, 'n'), o = has_qualifier(t, 'o'), both = has_qualifier(t, 'N');
    if (!i && !o && !both) both = YES;
    if (has_qualifier(t, 'r') || has_qualifier(unqualified(t) + 1, 'r')) o = both = NO, i = YES;
    *in = i || both;
    *out = o || both;
}
/* The type a pointer argument points to, or NULL for any other argument.
 * A C string is a value of its own. */
static const char *pointee(const char *t) {
    t = unqualified(t);
    return *t == '^' ? t + 1 : NULL;
}

/* The caller's idea of the method must fit the method there is. */
static BOOL same_shape(NSMethodSignature *a, NSMethodSignature *b) {
    if (a.numberOfArguments != b.numberOfArguments || a.methodReturnLength != b.methodReturnLength) return NO;
    if (*unqualified(a.methodReturnType) != *unqualified(b.methodReturnType)) return NO;
    for (NSUInteger i = 0; i < a.numberOfArguments; i++) {
        const char *x = unqualified([a getArgumentTypeAtIndex:i]), *y = unqualified([b getArgumentTypeAtIndex:i]);
        NSUInteger sx, sy;
        NSGetSizeAndAlignment(x, &sx, NULL);
        NSGetSizeAndAlignment(y, &sy, NULL);
        if (*x != *y || sx != sy) return NO;
    }
    return YES;
}

static NSException *failure(NSExceptionName name, NSString *reason) {
    return [NSException exceptionWithName:name reason:reason userInfo:@{}];
}

@implementation NSDistantObjectRequest
- (NSInvocation *)invocation { return _invocation; }
- (NSConnection *)connection { return _connection; }
- (id)conversation { return _conversation; }
- (void)replyWithException:(NSException *)exception {
    if (_answered) return;
    _answered = YES;
    if (_oneway) return;
    NSData *frame;
    if (exception) {
        frame = exception_frame(_connection, _sequence, exception);
    } else {
        NSMethodSignature *sig = _invocation.methodSignature;
        NSPortCoder *coder = begin_frame(_connection, FRAME_REPLY);
        [coder _bn_putNumber:_sequence];
        [coder _bn_putByte:0];
        if (sig.methodReturnLength) {
            NSMutableData *value = [NSMutableData dataWithLength:sig.methodReturnLength];
            [_invocation getReturnValue:value.mutableBytes];
            [coder _bn_putValue:value.bytes type:sig.methodReturnType];
        }
        for (NSUInteger i = 2; i < sig.numberOfArguments; i++) {
            const char *type = [sig getArgumentTypeAtIndex:i], *to = pointee(type);
            BOOL in, out;
            if (!to) continue;
            directions(type, &in, &out);
            void *p = NULL;
            [_invocation getArgument:&p atIndex:(NSInteger)i];
            if (out && p) {
                BOOL copy = has_qualifier(type, 'O'), ref = has_qualifier(type, 'R');
                if (*unqualified(to) == '@') [coder _bn_putObject:*(__unsafe_unretained id *)p bycopy:copy byref:ref];
                else [coder _bn_putValue:p type:to];
            }
        }
        frame = end_frame(coder);
    }
    lock_state();
    _connection->_repliesSent++;
    unlock_state();
    [_connection _bn_send:frame];
}
@end

/* Carries out one MESSAGE; raises what goes wrong before the method runs. */
static void perform_message(NSConnection *c, NSPortCoder *in, BNIncoming *frame, uint64_t sequence, BOOL oneway) {
    uint64_t number = [in _bn_number];
    NSString *name = [in _bn_string], *types = [in _bn_string];
    SEL selector = NSSelectorFromString(name);
    id target = [c _bn_exportedObject:number];
    if (!target)
        @throw failure(NSObjectInaccessibleException,
                       [NSString stringWithFormat:@"no object %llu for -%@", (unsigned long long)number, name]);
    NSMethodSignature *sig = [NSMethodSignature signatureWithObjCTypes:types.UTF8String];
    NSMethodSignature *own = [target methodSignatureForSelector:selector];
    if (!own)
        @throw failure(NSInvalidArgumentException, [NSString stringWithFormat:@"-[%@ %@]: unrecognized selector sent to instance %p",
                                                                              object_getClass(target), name, target]);
    if (sig.numberOfArguments < 2 || !same_shape(sig, own))
        @throw failure(NSInvalidArgumentException, [NSString stringWithFormat:@"-%@: the caller declares it as %@, here it is %s",
                                                                              name, types, [own _bn_types]]);
    NSInvocation *inv = [NSInvocation invocationWithMethodSignature:sig];
    inv.selector = selector;
    NSMutableArray *kept = [NSMutableArray array]; /* what pointers point to */
    for (NSUInteger i = 2; i < sig.numberOfArguments; i++) {
        const char *type = [sig getArgumentTypeAtIndex:i], *to = pointee(type);
        if (!to) {
            NSUInteger size;
            NSGetSizeAndAlignment(type, &size, NULL);
            NSMutableData *value = [NSMutableData dataWithLength:size];
            [in _bn_getValue:value.mutableBytes type:type];
            [inv setArgument:value.mutableBytes atIndex:(NSInteger)i];
            continue;
        }
        BOOL goes, comes;
        directions(type, &goes, &comes);
        void *p = NULL;
        if ([in _bn_byte]) {
            NSUInteger size;
            NSGetSizeAndAlignment(to, &size, NULL);
            NSMutableData *value = [NSMutableData dataWithLength:size ? size : 1];
            [kept addObject:value];
            p = value.mutableBytes;
            if (goes) [in _bn_getValue:p type:to];
        }
        [inv setArgument:&p atIndex:(NSInteger)i];
    }
    [inv setTarget:target];
    [frame done];

    NSDistantObjectRequest *request = [NSDistantObjectRequest new];
    request->_invocation = inv;
    request->_connection = c;
    request->_sequence = sequence;
    request->_oneway = oneway;
    request->_outs = kept;
    id<NSConnectionDelegate> delegate = c->_delegate;
    request->_conversation = [delegate respondsToSelector:@selector(createConversationForConnection:)]
                                 ? [delegate createConversationForConnection:c] : [NSObject new];
    const void *outer = conversation;
    conversation = (__bridge const void *)request->_conversation;
    NSException *raised = nil;
    @try {
        if (![delegate respondsToSelector:@selector(connection:handleRequest:)] ||
            ![delegate connection:c handleRequest:request]) {
            [inv invoke];
            [request replyWithException:nil];
        }
    } @catch (NSException *e) {
        raised = e;
    }
    conversation = outer;
    if (raised) {
        if (oneway) NSLog(@"-%@ sent one way raised %@: %@", name, raised.name, raised.reason);
        [request replyWithException:raised];
    }
}

static void handle_request(NSConnection *c, BNIncoming *frame) {
    NSPortCoder *in = [[NSPortCoder alloc] _bn_initReading:frame->data at:1 connection:c];
    uint64_t sequence = 0;
    BOOL oneway = NO;
    @try {
        sequence = [in _bn_number];
        uint8_t op = [in _bn_byte];
        oneway = [in _bn_byte] != 0;
        id authentication = [in _bn_object];
        id<NSConnectionDelegate> delegate = c->_delegate;
        if ([delegate respondsToSelector:@selector(authenticateComponents:withData:)] &&
            ![delegate authenticateComponents:@[[in _bn_rest]] withData:authentication ?: [NSData data]])
            @throw failure(NSFailedAuthenticationException, @"the request's authentication data was refused");
        if (op == OP_MESSAGE) {
            perform_message(c, in, frame, sequence, oneway);
            return;
        }
        NSPortCoder *out = begin_frame(c, FRAME_REPLY);
        [out _bn_putNumber:sequence];
        [out _bn_putByte:0];
        if (op == OP_ROOT) {
            [out _bn_putObject:c.rootObject bycopy:NO byref:YES];
        } else if (op == OP_SIGNATURE) {
            uint64_t number = [in _bn_number];
            SEL selector = NSSelectorFromString([in _bn_string]);
            NSMethodSignature *sig = [[c _bn_exportedObject:number] methodSignatureForSelector:selector];
            [out _bn_putString:sig ? [sig _bn_types] : ""];
        }
        lock_state();
        c->_repliesSent++;
        unlock_state();
        [c _bn_send:end_frame(out)];
    } @catch (NSException *e) {
        if (oneway) {
            NSLog(@"dropping one-way message: %@: %@", e.name, e.reason);
            return;
        }
        @try {
            [c _bn_send:exception_frame(c, sequence, e)];
        } @catch (NSException *gone) { /* no one left to tell */
        }
    }
}

/* The first message of a client is when its connection is shown to the
 * server's delegate, on the server's thread. */
static BOOL announce(NSConnection *c) {
    if (c->_announced) return YES;
    c->_announced = YES;
    NSConnection *server = c->_ancestor;
    id<NSConnectionDelegate> delegate = c->_delegate;
    BOOL welcome = YES;
    if (server && [delegate respondsToSelector:@selector(connection:shouldMakeNewConnection:)])
        welcome = [delegate connection:server shouldMakeNewConnection:c];
    else if (server && [delegate respondsToSelector:@selector(makeNewConnection:sender:)])
        welcome = [delegate makeNewConnection:c sender:server];
    if (!welcome) {
        [c _bn_invalidateQuietly:YES];
        return NO;
    }
    [[NSNotificationCenter defaultCenter] postNotificationName:NSConnectionDidInitializeNotification object:c];
    return YES;
}

/* The oldest thing the loop may handle in the mode (nil: while waiting for
 * a reply). state_lock is held. */
static NSConnection *next_for_loop(NSRunLoop *loop, NSString *mode) {
    NSConnection *best = nil;
    for (NSConnection *c in connections) {
        BNIncoming *m = c->_incoming.firstObject;
        if (!m || (best && best->_incoming.firstObject->order < m->order)) continue;
        if ([c->_loops indexOfObjectIdenticalTo:loop] == NSNotFound) continue;
        if (!mode) {
            if (c->_independent) continue;
        } else if (![c->_modes containsObject:mode] &&
                   !([c->_modes containsObject:NSRunLoopCommonModes] && _bn_runloop_mode_is_common(loop, mode))) {
            continue;
        }
        best = c;
    }
    return best;
}
static BNIncoming *take_next(NSRunLoop *loop, NSString *mode, NSConnection **from) {
    NSConnection *c = *from = next_for_loop(loop, mode);
    if (!c) return nil;
    BNIncoming *m = c->_incoming.firstObject;
    [c->_incoming removeObjectAtIndex:0];
    return m;
}
static void handle(NSConnection *c, BNIncoming *m) {
    @autoreleasepool {
        if (!m->data) {
            if (c->_announced) [c invalidate];
            else [c _bn_invalidateQuietly:YES];
        } else if (c->_valid && announce(c)) {
            handle_request(c, m);
        }
    }
}

/* Called by a run loop's turn: handles one thing, if any may be. */
BOOL _bn_connections_handle(NSRunLoop *loop, NSString *mode) {
    if (!connections) return NO;
    NSConnection *c = nil;
    lock_state();
    BNIncoming *m = take_next(loop, [mode isEqualToString:NSConnectionReplyMode] ? nil : mode, &c);
    unlock_state();
    if (!m) return NO;
    handle(c, m);
    return YES;
}
/* Waits, until a time at most, for something to handle in reply mode. */
void _bn_connections_wait(NSRunLoop *loop, NSDate *limit) {
    struct timespec until = deadline_after(limit.timeIntervalSinceNow);
    lock_state();
    while (!next_for_loop(loop, nil) && pthread_cond_timedwait(&state_cond, &state_lock, &until) == 0) {}
    unlock_state();
}

/* ---- NSConnection ------------------------------------------------------------------- */

@implementation NSConnection
- (instancetype)_bn_initReceive:(NSPort *)receive send:(NSPort *)send {
    if ((self = [super init])) {
        _receivePort = receive;
        _sendPort = send;
        _fd = -1;
        _valid = YES;
        _requestTimeout = _replyTimeout = FOREVER;
        _modes = [NSMutableArray arrayWithObject:NSDefaultRunLoopMode];
        _loops = [NSMutableArray array];
        _names = [NSMutableArray array];
        _incoming = [NSMutableArray array];
        _replies = [NSMutableDictionary dictionary];
        _awaited = [NSMutableSet set];
        _exported = [NSMutableDictionary dictionary];
        _proxies = [NSMutableDictionary dictionary];
        _released = [NSMutableArray array];
        _backlog = [NSMutableData data];
        _input = [NSMutableData data];
        pthread_mutex_init(&_outLock, NULL);
        lock_state();
        if (!connections) {
            connections = [NSMutableArray array];
            exports = [NSMutableDictionary dictionary];
            export_numbers = [[NSMapTable alloc]
                initWithKeyOptions:NSPointerFunctionsOpaqueMemory | NSPointerFunctionsObjectPointerPersonality
                      valueOptions:NSPointerFunctionsStrongMemory capacity:0];
        }
        unlock_state();
    }
    return self;
}
- (instancetype)init { return [self initWithReceivePort:[NSPort port] sendPort:nil]; }
- (instancetype)initWithReceivePort:(NSPort *)receive sendPort:(NSPort *)send {
    if (!receive && !send) return nil;
    if (!receive) receive = [NSPort port];
    if (!send) send = receive;
    if (![receive isValid] || ![send isValid] || ![receive _bn_isLocal] || !start_io()) return nil;
    if ((self = [self _bn_initReceive:receive send:send])) {
        _listening = send == receive;
        _announced = YES;
        lock_state();
        NSConnection *same = nil;
        for (NSConnection *c in connections)
            if (c->_receivePort == receive && c->_sendPort == send && c->_valid && !c->_dead) same = c;
        unlock_state();
        if (same) return same;
        if (!_listening) {
            /* To a port of this process as well: both ends are ours then. */
            int fd = BNPortConnect([send _bn_address]);
            if (fd < 0) return nil;
            prepare_socket(fd);
            _fd = fd;
            NSPortCoder *hello = begin_frame(nil, FRAME_HELLO);
            [hello _bn_putNumber:[send _bn_number]];
            [hello _bn_putNumber:[receive _bn_number]];
            NSString *address = [receive _bn_address];
            [[hello _bn_data] appendBytes:address.UTF8String length:strlen(address.UTF8String)];
            [self _bn_send:end_frame(hello)];
        }
        [_loops addObject:[NSRunLoop currentRunLoop]];
        lock_state();
        [connections addObject:self];
        unlock_state();
        wake_io();
        [[NSNotificationCenter defaultCenter] postNotificationName:NSConnectionDidInitializeNotification object:self];
    }
    return self;
}
- (void)dealloc { pthread_mutex_destroy(&_outLock); }
+ (instancetype)connectionWithReceivePort:(NSPort *)receive sendPort:(NSPort *)send {
    return [[self alloc] initWithReceivePort:receive sendPort:send];
}
+ (NSArray<NSConnection *> *)allConnections {
    lock_state();
    NSArray *all = [connections copy] ?: @[];
    unlock_state();
    return all;
}
/* One for each thread, as documented. */
+ (NSConnection *)defaultConnection {
    NSMutableDictionary *mine = [NSThread currentThread].threadDictionary;
    NSConnection *c = mine[@"NSConnectionDefault"];
    if (!c || !c->_valid) {
        c = [[NSConnection alloc] initWithReceivePort:[NSPort port] sendPort:nil];
        if (c) mine[@"NSConnectionDefault"] = c;
    }
    return c;
}
+ (instancetype)connectionWithRegisteredName:(NSString *)name host:(NSString *)host {
    return [self connectionWithRegisteredName:name host:host usingNameServer:[NSPortNameServer systemDefaultPortNameServer]];
}
+ (instancetype)connectionWithRegisteredName:(NSString *)name host:(NSString *)host usingNameServer:(NSPortNameServer *)server {
    NSPort *port = [server portForName:name host:host];
    return port ? [[self alloc] initWithReceivePort:[self defaultConnection].receivePort sendPort:port] : nil;
}
+ (NSDistantObject *)rootProxyForConnectionWithRegisteredName:(NSString *)name host:(NSString *)host {
    return [self connectionWithRegisteredName:name host:host].rootProxy;
}
+ (NSDistantObject *)rootProxyForConnectionWithRegisteredName:(NSString *)name host:(NSString *)host
                                              usingNameServer:(NSPortNameServer *)server {
    return [self connectionWithRegisteredName:name host:host usingNameServer:server].rootProxy;
}
+ (instancetype)serviceConnectionWithName:(NSString *)name rootObject:(id)root {
    return [self serviceConnectionWithName:name rootObject:root usingNameServer:[NSPortNameServer systemDefaultPortNameServer]];
}
+ (instancetype)serviceConnectionWithName:(NSString *)name rootObject:(id)root usingNameServer:(NSPortNameServer *)server {
    NSConnection *c = [[self alloc] initWithReceivePort:[NSPort port] sendPort:nil];
    c.rootObject = root;
    if ([c registerName:name withNameServer:server]) return c;
    [c invalidate];
    return nil;
}
+ (id)currentConversation { return (__bridge id)conversation; }

- (NSPort *)receivePort { return _receivePort; }
- (NSPort *)sendPort { return _sendPort; }
- (BOOL)isValid { return _valid && !_dead; }
- (NSTimeInterval)requestTimeout { return _requestTimeout; }
- (void)setRequestTimeout:(NSTimeInterval)t { _requestTimeout = t; }
- (NSTimeInterval)replyTimeout { return _replyTimeout; }
- (void)setReplyTimeout:(NSTimeInterval)t { _replyTimeout = t; }
- (id<NSConnectionDelegate>)delegate { return _delegate; }
- (void)setDelegate:(id<NSConnectionDelegate>)d { _delegate = d; }
- (BOOL)independentConversationQueueing { return _independent; }
- (void)setIndependentConversationQueueing:(BOOL)yes { _independent = yes; }
- (void)enableMultipleThreads { _multipleThreads = YES; }
- (BOOL)multipleThreadsEnabled { return _multipleThreads; }
/* The root object belongs to the receive port: a client's connection
 * answers with that of the connection serving the port. */
- (id)rootObject {
    NSConnection *server = _ancestor;
    return _rootObject ?: server ? server->_rootObject : nil;
}
- (void)setRootObject:(id)root { _rootObject = root; }

- (void)addRequestMode:(NSString *)mode {
    if (!mode) return;
    lock_state();
    if (![_modes containsObject:mode]) [_modes addObject:mode];
    unlock_state();
    wake_loops(self);
}
- (void)removeRequestMode:(NSString *)mode {
    lock_state();
    [_modes removeObject:mode];
    unlock_state();
}
- (NSArray<NSString *> *)requestModes {
    lock_state();
    NSArray *modes = [_modes copy];
    unlock_state();
    return modes;
}
- (void)addRunLoop:(NSRunLoop *)loop {
    if (!loop) return;
    lock_state();
    if ([_loops indexOfObjectIdenticalTo:loop] == NSNotFound) [_loops addObject:loop];
    unlock_state();
    [loop _bn_wake];
}
- (void)removeRunLoop:(NSRunLoop *)loop {
    lock_state();
    [_loops removeObjectIdenticalTo:loop];
    unlock_state();
}
- (void)runInNewThread {
    [self enableMultipleThreads];
    [self removeRunLoop:[NSRunLoop currentRunLoop]];
    [NSThread detachNewThreadWithBlock:^{
        NSRunLoop *loop = [NSRunLoop currentRunLoop];
        [self addRunLoop:loop];
        while (self->_valid)
            @autoreleasepool { [loop runMode:NSDefaultRunLoopMode beforeDate:[NSDate distantFuture]]; }
    }];
}
- (BOOL)registerName:(NSString *)name {
    return [self registerName:name withNameServer:[NSPortNameServer systemDefaultPortNameServer]];
}
- (BOOL)registerName:(NSString *)name withNameServer:(NSPortNameServer *)server {
    if (!name) { /* gives up the names it has */
        for (NSString *n in _names) [server removePortForName:n];
        [_names removeAllObjects];
        return YES;
    }
    if ([_names containsObject:name]) return YES;
    if (!_valid || ![server registerPort:_receivePort name:name]) return NO;
    [_names addObject:name];
    return YES;
}
- (NSDictionary<NSString *, NSNumber *> *)statistics {
    lock_state();
    NSDictionary *d = @{@"NSRepliesReceived" : @(_repliesReceived), @"NSRepliesSent" : @(_repliesSent),
                        @"NSRequestsReceived" : @(_requestsReceived), @"NSRequestsSent" : @(_requestsSent)};
    unlock_state();
    return d;
}
- (NSArray *)remoteObjects {
    NSMutableArray *all = [NSMutableArray array];
    lock_state();
    for (BNWeakProxy *w in _proxies.allValues) {
        id proxy = w->proxy;
        if (proxy) [all addObject:proxy];
    }
    unlock_state();
    return all;
}
- (NSArray *)localObjects {
    NSMutableArray *all = [NSMutableArray array];
    lock_state();
    for (NSNumber *n in _exported)
        if (exports[n]) [all addObject:exports[n]->object];
    unlock_state();
    return all;
}

- (void)_bn_invalidateQuietly:(BOOL)quiet {
    if (!atomic_exchange(&_valid, NO)) return;
    [self registerName:nil];
    NSMutableArray *released = [NSMutableArray array], *clients = [NSMutableArray array];
    pthread_mutex_lock(&_outLock);
    if (_fd >= 0) shutdown(_fd, SHUT_RDWR); /* the reading thread closes it */
    pthread_mutex_unlock(&_outLock);
    lock_state();
    for (NSNumber *n in _exported) {
        BNExport *e = exports[n];
        if (!e || --e->holds) continue;
        [released addObject:e->object];
        [export_numbers removeObjectForKey:e->object];
        [exports removeObjectForKey:n];
    }
    [_exported removeAllObjects];
    [_incoming removeAllObjects];
    if (_listening)
        for (NSConnection *c in connections)
            if (c != self && c->_receivePort == _receivePort) [clients addObject:c];
    pthread_cond_broadcast(&state_cond);
    unlock_state();
    /* Without a socket nothing else keeps the reading thread from it. */
    for (NSConnection *c in clients) [c invalidate];
    NSConnection *me = self;
    lock_state();
    if (_fd < 0) [connections removeObjectIdenticalTo:me];
    unlock_state();
    if (!quiet) [[NSNotificationCenter defaultCenter] postNotificationName:NSConnectionDidDieNotification object:me];
    [released removeAllObjects];
}
- (void)invalidate { [self _bn_invalidateQuietly:NO]; }

/* ---- objects over the connection ---- */

/* The number for an object the peer is being sent. */
- (uint64_t)_bn_export:(id)object {
    lock_state();
    BNExport *e = [export_numbers objectForKey:object];
    if (!e) {
        e = [BNExport new];
        e->object = object;
        e->number = next_export++;
        [export_numbers setObject:e forKey:object];
        exports[@(e->number)] = e;
    }
    uint64_t sent = _exported[@(e->number)].unsignedLongLongValue;
    if (!sent) e->holds++;
    _exported[@(e->number)] = @(sent + 1);
    unlock_state();
    return e->number;
}
- (id)_bn_exportedObject:(uint64_t)number {
    lock_state();
    id object = _exported[@(number)] ? exports[@(number)]->object : nil;
    unlock_state();
    return object;
}
+ (id)_bn_localObject:(uint64_t)number {
    lock_state();
    BNExport *e = exports[@(number)];
    id object = e ? e->object : nil;
    unlock_state();
    return object;
}
/* Tells the peer that this process now has its object as well. */
- (void)_bn_adopt:(uint64_t)number {
    NSPortCoder *coder = begin_frame(self, FRAME_RETAIN);
    [coder _bn_putNumber:number];
    [self _bn_send:end_frame(coder)];
}
/* The one proxy for an object of the peer, which has just been received. */
- (NSDistantObject *)_bn_proxyFor:(uint64_t)number {
    lock_state();
    NSDistantObject *proxy = nil;
    BNWeakProxy *w = _proxies[@(number)];
    if (w) proxy = w->proxy;
    if (!proxy) {
        proxy = [NSDistantObject alloc];
        proxy->_connection = self;
        proxy->_number = number;
        w = [BNWeakProxy new];
        w->proxy = proxy;
        _proxies[@(number)] = w;
    }
    proxy->_received++;
    unlock_state();
    return proxy;
}
- (void)_bn_proxyGone:(uint64_t)number received:(uint64_t)received {
    lock_state();
    BNWeakProxy *w = _proxies[@(number)];
    if (w && !w->proxy) [_proxies removeObjectForKey:@(number)]; /* else a new one took its place */
    unlock_state();
    if (!_valid || _dead) return;
    NSPortCoder *coder = begin_frame(self, FRAME_RELEASE);
    [coder _bn_putNumber:number];
    [coder _bn_putNumber:received];
    @try {
        [self _bn_send:end_frame(coder)];
    } @catch (NSException *e) { /* then the peer has let go already */
    }
}

/* ---- sending ---- */

/* Writes a frame whole. When the socket has no room for requestTimeout the
 * frame is not sent at all; one that got in partly is finished by the
 * reading thread. */
- (void)_bn_send:(NSData *)frame {
    struct timespec until = deadline_after(_requestTimeout);
    pthread_mutex_lock(&_outLock);
    while (_fd >= 0 && _backlog.length) {
        pthread_mutex_unlock(&_outLock);
        lock_state();
        struct timespec look = deadline_after(MIN(0.05, seconds_until(until)));
        pthread_cond_timedwait(&state_cond, &state_lock, &look);
        unlock_state();
        BOOL late = seconds_until(until) <= 0;
        pthread_mutex_lock(&_outLock);
        if (late && _fd >= 0 && _backlog.length) {
            pthread_mutex_unlock(&_outLock);
            [NSException raise:NSPortTimeoutException format:@"[NSPortCoder sendBeforeDate:sendReplyPort:] timed out"];
        }
    }
    const uint8_t *p = frame.bytes;
    size_t left = frame.length;
    BOOL gone = _fd < 0, late = NO;
    while (left && !gone && !late) {
        ssize_t n = send(_fd, p, left, 0);
        if (n > 0) {
            p += n;
            left -= (size_t)n;
        } else if (n < 0 && errno == EAGAIN) {
            double wait = seconds_until(until);
            struct pollfd room = {.fd = _fd, .events = POLLOUT};
            late = wait <= 0 || poll(&room, 1, wait > 3600 ? 3600000 : (int)ceil(wait * 1000)) == 0;
        } else if (n == 0 || errno != EINTR) {
            gone = YES;
        }
    }
    BOOL unsent = late && left == frame.length;
    if (late && !unsent) [_backlog appendBytes:p length:left];
    pthread_mutex_unlock(&_outLock);
    if (gone) [NSException raise:NSInvalidSendPortException format:@"[NSPort sendBeforeDate:] destination port invalid"];
    if (unsent) [NSException raise:NSPortTimeoutException format:@"[NSPortCoder sendBeforeDate:sendReplyPort:] timed out"];
    if (late) wake_io();
}

- (NSPortCoder *)_bn_request:(uint8_t)op oneway:(BOOL)oneway sequence:(uint64_t *)sequence body:(void (^)(NSPortCoder *))body {
    if (!_valid || _dead) [NSException raise:NSInvalidSendPortException format:@"connection is invalid"];
    lock_state();
    *sequence = ++_sequence;
    _requestsSent++;
    if (!oneway) [_awaited addObject:@(*sequence)];
    unlock_state();
    @try {
        NSPortCoder *content = [[NSPortCoder alloc] _bn_initWriting:self];
        if (body) body(content);
        NSPortCoder *coder = begin_frame(self, FRAME_REQUEST);
        [coder _bn_putNumber:*sequence];
        [coder _bn_putByte:op];
        [coder _bn_putByte:oneway];
        id<NSConnectionDelegate> delegate = _delegate;
        NSData *authentication = [delegate respondsToSelector:@selector(authenticationDataForComponents:)]
                                     ? [delegate authenticationDataForComponents:@[[content _bn_data]]] : nil;
        [coder _bn_putObject:authentication bycopy:YES byref:NO];
        [[coder _bn_data] appendData:[content _bn_data]];
        [self _bn_send:end_frame(coder)];
    } @catch (NSException *e) {
        lock_state();
        [_awaited removeObject:@(*sequence)];
        unlock_state();
        @throw;
    }
    if (oneway) return nil;

    /* Wait, serving the requests this thread is there for. */
    NSRunLoop *loop = [NSRunLoop currentRunLoop];
    struct timespec until = deadline_after(_replyTimeout);
    BNIncoming *reply = nil;
    lock_state();
    while (!(reply = _replies[@(*sequence)])) {
        if (_dead || !_valid || seconds_until(until) <= 0) break;
        NSConnection *from = nil;
        BNIncoming *m = take_next(loop, nil, &from);
        if (!m) {
            pthread_cond_timedwait(&state_cond, &state_lock, &until);
            continue;
        }
        unlock_state();
        NSString *mode = loop.currentMode;
        [loop _bn_setCurrentMode:NSConnectionReplyMode];
        handle(from, m);
        [loop _bn_setCurrentMode:mode];
        lock_state();
    }
    [_replies removeObjectForKey:@(*sequence)];
    [_awaited removeObject:@(*sequence)];
    unlock_state();
    if (!reply) {
        if (_dead || !_valid)
            [NSException raise:NSInvalidReceivePortException format:@"connection went invalid while waiting for a reply"];
        [NSException raise:NSPortTimeoutException format:@"[NSPortCoder receiveBeforeDate:] timed out waiting for a reply"];
    }
    NSPortCoder *in = [[NSPortCoder alloc] _bn_initReading:reply->data at:9 connection:self];
    [in _bn_keep:reply]; /* read by whoever gets the coder */
    if ([in _bn_byte]) {
        NSString *name = [in _bn_object], *reason = [in _bn_object];
        NSDictionary *info = [in _bn_object];
        [[NSException exceptionWithName:name ?: NSGenericException reason:reason userInfo:info] raise];
    }
    return in;
}
- (NSDistantObject *)rootProxy {
    uint64_t sequence;
    return [[self _bn_request:OP_ROOT oneway:NO sequence:&sequence body:nil] _bn_object];
}
@end

/* ---- NSDistantObject ------------------------------------------------------------------ */

@implementation NSDistantObject
+ (id)proxyWithTarget:(id)target connection:(NSConnection *)connection { return target; }
+ (id)proxyWithLocal:(id)target connection:(NSConnection *)connection {
    NSDistantObject *proxy = [NSDistantObject alloc];
    proxy->_connection = connection;
    proxy->_local = target;
    return proxy;
}
- (void)dealloc {
    if (!_local && _received) [_connection _bn_proxyGone:_number received:_received];
}
- (void)setProtocolForProxy:(Protocol *)protocol { _protocol = protocol; }
- (NSConnection *)connectionForProxy { return _connection; }
- (id)_bn_local { return _local; }
- (uint64_t)_bn_number { return _number; }

- (id)forwardingTargetForSelector:(SEL)selector { return _local; }

/* The protocol's word saves asking the other side. */
- (NSMethodSignature *)methodSignatureForSelector:(SEL)selector {
    if (_local) return [_local methodSignatureForSelector:selector];
    NSString *name = NSStringFromSelector(selector);
    @synchronized(self) {
        NSMethodSignature *known = _signatures[name];
        if (known) return known;
    }
    const char *types = NULL;
    for (int required = 1; required >= 0 && !types && _protocol; required--)
        types = protocol_getMethodDescription(_protocol, selector, required, YES).types;
    if (!types) types = protocol_getMethodDescription(@protocol(NSObject), selector, YES, YES).types;
    NSString *remote = nil;
    if (!types) {
        uint64_t sequence, number = _number;
        remote = [[_connection _bn_request:OP_SIGNATURE oneway:NO sequence:&sequence body:^(NSPortCoder *coder) {
            [coder _bn_putNumber:number];
            [coder _bn_putString:name.UTF8String];
        }] _bn_string];
        types = remote.UTF8String;
    }
    NSMethodSignature *sig = types && *types ? [NSMethodSignature signatureWithObjCTypes:types] : nil;
    @synchronized(self) {
        if (!_signatures) _signatures = [NSMutableDictionary dictionary];
        if (sig) _signatures[name] = sig;
    }
    return sig;
}

- (void)forwardInvocation:(NSInvocation *)inv {
    NSMethodSignature *sig = inv.methodSignature;
    NSUInteger count = sig.numberOfArguments;
    BOOL oneway = sig.isOneway;
    uint64_t sequence, number = _number;
    NSPortCoder *reply = [_connection _bn_request:OP_MESSAGE oneway:oneway sequence:&sequence body:^(NSPortCoder *coder) {
        [coder _bn_putNumber:number];
        [coder _bn_putString:sel_getName(inv.selector)];
        [coder _bn_putString:[sig _bn_types]];
        for (NSUInteger i = 2; i < count; i++) {
            const char *type = [sig getArgumentTypeAtIndex:i], *to = pointee(type);
            NSUInteger size;
            NSGetSizeAndAlignment(type, &size, NULL);
            NSMutableData *value = [NSMutableData dataWithLength:size];
            [inv getArgument:value.mutableBytes atIndex:(NSInteger)i];
            if (!to) {
                [coder _bn_putValue:value.bytes type:type];
                continue;
            }
            BOOL in, out;
            directions(type, &in, &out);
            const void *p = *(const void *const *)value.bytes;
            [coder _bn_putByte:p != NULL];
            if (!p || !in) continue;
            if (*unqualified(to) == '@')
                [coder _bn_putObject:*(const __unsafe_unretained id *)p bycopy:has_qualifier(type, 'O')
                               byref:has_qualifier(type, 'R')];
            else [coder _bn_putValue:p type:to];
        }
    }];
    if (oneway) return;
    if (sig.methodReturnLength) {
        NSMutableData *value = [NSMutableData dataWithLength:sig.methodReturnLength];
        [reply _bn_getValue:value.mutableBytes type:sig.methodReturnType];
        [inv setReturnValue:value.mutableBytes];
    }
    for (NSUInteger i = 2; i < count; i++) {
        const char *type = [sig getArgumentTypeAtIndex:i], *to = pointee(type);
        BOOL in, out;
        if (!to) continue;
        directions(type, &in, &out);
        void *p = NULL;
        [inv getArgument:&p atIndex:(NSInteger)i];
        if (out && p) [reply _bn_getValue:p type:to];
    }
}

/* What NSProxy would answer for itself is asked of the object. */
- (BOOL)_bn_ask:(SEL)selector with:(const void *)argument {
    NSMethodSignature *sig = [self methodSignatureForSelector:selector];
    NSInvocation *inv = [NSInvocation invocationWithMethodSignature:sig];
    inv.selector = selector;
    [inv setArgument:(void *)argument atIndex:2];
    if (_local) [inv invokeWithTarget:_local];
    else [self forwardInvocation:inv];
    BOOL answer = NO;
    [inv getReturnValue:&answer];
    return answer;
}
- (BOOL)respondsToSelector:(SEL)selector {
    if (class_getInstanceMethod([NSDistantObject class], selector)) return YES;
    return [self _bn_ask:@selector(respondsToSelector:) with:&selector];
}
- (BOOL)conformsToProtocol:(Protocol *)protocol {
    if (_protocol && protocol_conformsToProtocol(_protocol, protocol)) return YES;
    if (_local) return [_local conformsToProtocol:protocol];
    return NO;
}
- (BOOL)isKindOfClass:(Class)cls { return cls == [NSDistantObject class] || cls == [NSProxy class] || [self _bn_ask:_cmd with:&cls]; }
- (NSString *)description {
    if (_local) return [_local description];
    if (!_connection.valid) return [NSString stringWithFormat:@"<NSDistantObject: %p; connection is invalid>", self];
    NSInvocation *inv = [NSInvocation invocationWithMethodSignature:[self methodSignatureForSelector:_cmd]];
    inv.selector = _cmd;
    [self forwardInvocation:inv];
    __unsafe_unretained NSString *answer = nil;
    [inv getReturnValue:&answer];
    return answer;
}
@end

/* ---- NSProtocolChecker ------------------------------------------------------------------ */

/* Lets through what its protocol declares. */
@implementation NSProtocolChecker {
    NSObject *_target;
    Protocol *_protocol;
}
+ (instancetype)protocolCheckerWithTarget:(NSObject *)target protocol:(Protocol *)protocol {
    return [[self alloc] initWithTarget:target protocol:protocol];
}
- (instancetype)initWithTarget:(NSObject *)target protocol:(Protocol *)protocol {
    _target = target;
    _protocol = protocol;
    return self;
}
- (Protocol *)protocol { return _protocol; }
- (NSObject *)target { return _target; }
- (const char *)_bn_typesFor:(SEL)selector {
    const char *types = protocol_getMethodDescription(_protocol, selector, YES, YES).types;
    return types ?: protocol_getMethodDescription(_protocol, selector, NO, YES).types;
}
- (NSMethodSignature *)methodSignatureForSelector:(SEL)selector {
    const char *types = [self _bn_typesFor:selector];
    return types ? [NSMethodSignature signatureWithObjCTypes:types] : nil;
}
- (BOOL)respondsToSelector:(SEL)selector {
    if (class_getInstanceMethod([NSProtocolChecker class], selector)) return YES;
    return [self _bn_typesFor:selector] && [_target respondsToSelector:selector];
}
- (BOOL)conformsToProtocol:(Protocol *)protocol { return protocol_conformsToProtocol(_protocol, protocol); }
/* A method that returns its target returns the checker, or the target would
 * be out in the open. */
- (void)forwardInvocation:(NSInvocation *)inv {
    if (![self _bn_typesFor:inv.selector])
        [NSException raise:NSInvalidArgumentException format:@"*** -[NSProtocolChecker %@]: not in the protocol %s",
                                                             NSStringFromSelector(inv.selector), protocol_getName(_protocol)];
    [inv invokeWithTarget:_target];
    if (*unqualified(inv.methodSignature.methodReturnType) != '@') return;
    __unsafe_unretained id result = nil;
    [inv getReturnValue:&result];
    if (result != _target) return;
    result = self;
    [inv setReturnValue:&result];
}
@end
