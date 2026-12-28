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
#import "NSConnectionInternal.h"
#include <math.h>
#include <string.h>
#include <time.h>
#include <pthread.h>
#include <errno.h>
#include <sys/socket.h>
#include <poll.h>

NSString *const NSConnectionReplyMode = @"NSConnectionReplyMode";
NSNotificationName const NSConnectionDidDieNotification = @"NSConnectionDidDieNotification";
NSNotificationName const NSConnectionDidInitializeNotification = @"NSConnectionDidInitializeNotification";
NSExceptionName const NSFailedAuthenticationException = @"NSFailedAuthenticationException";

@implementation BNWeakProxy
@end

@implementation BNExport
@end

/* Guards the tables below and each connection's queues;
 * BNConnectionsChanged tells waiting threads that some queue or socket
 * changed. */
pthread_mutex_t BNConnectionsLock; /* recursive: letting go of a proxy comes back here */
pthread_cond_t BNConnectionsChanged = PTHREAD_COND_INITIALIZER;
NSMutableArray<NSConnection *> *BNConnections;
NSMutableDictionary<NSNumber *, BNExport *> *BNExports;
NSMapTable *BNExportNumbers; /* object (by identity) -> BNExport */
static uint64_t next_export = 1;
__thread const void *BNCurrentConversation; /* the one being handled */

__attribute__((constructor)) static void make_state_lock(void) {
    pthread_mutexattr_t attr;
    pthread_mutexattr_init(&attr);
    pthread_mutexattr_settype(&attr, PTHREAD_MUTEX_RECURSIVE);
    pthread_mutex_init(&BNConnectionsLock, &attr);
    pthread_mutexattr_destroy(&attr);
}
void BNLockConnections(void) { pthread_mutex_lock(&BNConnectionsLock); }
void BNUnlockConnections(void) { pthread_mutex_unlock(&BNConnectionsLock); }

struct timespec BNDeadlineAfter(NSTimeInterval seconds) {
    double at = [NSDate date].timeIntervalSince1970 + (seconds < 0 ? 0 : seconds > FOREVER ? FOREVER : seconds);
    return (struct timespec){(time_t)at, (long)((at - floor(at)) * 1e9)};
}
static double seconds_until(struct timespec t) {
    return (double)t.tv_sec + (double)t.tv_nsec / 1e9 - [NSDate date].timeIntervalSince1970;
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
        BNLockConnections();
        if (!BNConnections) {
            BNConnections = [NSMutableArray array];
            BNExports = [NSMutableDictionary dictionary];
            BNExportNumbers = [[NSMapTable alloc]
                initWithKeyOptions:NSPointerFunctionsOpaqueMemory | NSPointerFunctionsObjectPointerPersonality
                      valueOptions:NSPointerFunctionsStrongMemory capacity:0];
        }
        BNUnlockConnections();
    }
    return self;
}
- (instancetype)init { return [self initWithReceivePort:[NSPort port] sendPort:nil]; }
- (instancetype)initWithReceivePort:(NSPort *)receive sendPort:(NSPort *)send {
    if (!receive && !send) return nil;
    if (!receive) receive = [NSPort port];
    if (!send) send = receive;
    if (![receive isValid] || ![send isValid] || ![receive _bn_isLocal] || !BNStartConnectionIO()) return nil;
    if ((self = [self _bn_initReceive:receive send:send])) {
        _listening = send == receive;
        _announced = YES;
        BNLockConnections();
        NSConnection *same = nil;
        for (NSConnection *c in BNConnections)
            if (c->_receivePort == receive && c->_sendPort == send && c->_valid && !c->_dead) same = c;
        BNUnlockConnections();
        if (same) return same;
        if (!_listening) {
            /* To a port of this process as well: both ends are ours then. */
            int fd = BNPortConnect([send _bn_address]);
            if (fd < 0) return nil;
            BNPrepareSocket(fd);
            _fd = fd;
            NSPortCoder *hello = BNBeginFrame(nil, FRAME_HELLO);
            [hello _bn_putNumber:[send _bn_number]];
            [hello _bn_putNumber:[receive _bn_number]];
            NSString *address = [receive _bn_address];
            [[hello _bn_data] appendBytes:address.UTF8String length:strlen(address.UTF8String)];
            [self _bn_send:BNEndFrame(hello)];
        }
        [_loops addObject:[NSRunLoop currentRunLoop]];
        BNLockConnections();
        [BNConnections addObject:self];
        BNUnlockConnections();
        BNWakeConnectionIO();
        [[NSNotificationCenter defaultCenter] postNotificationName:NSConnectionDidInitializeNotification object:self];
    }
    return self;
}
- (void)dealloc { pthread_mutex_destroy(&_outLock); }
+ (instancetype)connectionWithReceivePort:(NSPort *)receive sendPort:(NSPort *)send {
    return [[self alloc] initWithReceivePort:receive sendPort:send];
}
+ (NSArray<NSConnection *> *)allConnections {
    BNLockConnections();
    NSArray *all = [BNConnections copy] ?: @[];
    BNUnlockConnections();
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
+ (id)currentConversation { return (__bridge id)BNCurrentConversation; }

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
    BNLockConnections();
    if (![_modes containsObject:mode]) [_modes addObject:mode];
    BNUnlockConnections();
    BNWakeConnectionLoops(self);
}
- (void)removeRequestMode:(NSString *)mode {
    BNLockConnections();
    [_modes removeObject:mode];
    BNUnlockConnections();
}
- (NSArray<NSString *> *)requestModes {
    BNLockConnections();
    NSArray *modes = [_modes copy];
    BNUnlockConnections();
    return modes;
}
- (void)addRunLoop:(NSRunLoop *)loop {
    if (!loop) return;
    BNLockConnections();
    if ([_loops indexOfObjectIdenticalTo:loop] == NSNotFound) [_loops addObject:loop];
    BNUnlockConnections();
    [loop _bn_wake];
}
- (void)removeRunLoop:(NSRunLoop *)loop {
    BNLockConnections();
    [_loops removeObjectIdenticalTo:loop];
    BNUnlockConnections();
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
    BNLockConnections();
    NSDictionary *d = @{@"NSRepliesReceived" : @(_repliesReceived), @"NSRepliesSent" : @(_repliesSent),
                        @"NSRequestsReceived" : @(_requestsReceived), @"NSRequestsSent" : @(_requestsSent)};
    BNUnlockConnections();
    return d;
}
- (NSArray *)remoteObjects {
    NSMutableArray *all = [NSMutableArray array];
    BNLockConnections();
    for (BNWeakProxy *w in _proxies.allValues) {
        id proxy = w->proxy;
        if (proxy) [all addObject:proxy];
    }
    BNUnlockConnections();
    return all;
}
- (NSArray *)localObjects {
    NSMutableArray *all = [NSMutableArray array];
    BNLockConnections();
    for (NSNumber *n in _exported)
        if (BNExports[n]) [all addObject:BNExports[n]->object];
    BNUnlockConnections();
    return all;
}

- (void)_bn_invalidateQuietly:(BOOL)quiet {
    if (!atomic_exchange(&_valid, NO)) return;
    [self registerName:nil];
    NSMutableArray *released = [NSMutableArray array], *clients = [NSMutableArray array];
    pthread_mutex_lock(&_outLock);
    if (_fd >= 0) shutdown(_fd, SHUT_RDWR); /* the reading thread closes it */
    pthread_mutex_unlock(&_outLock);
    BNLockConnections();
    for (NSNumber *n in _exported) {
        BNExport *e = BNExports[n];
        if (!e || --e->holds) continue;
        [released addObject:e->object];
        [BNExportNumbers removeObjectForKey:e->object];
        [BNExports removeObjectForKey:n];
    }
    [_exported removeAllObjects];
    [_incoming removeAllObjects];
    if (_listening)
        for (NSConnection *c in BNConnections)
            if (c != self && c->_receivePort == _receivePort) [clients addObject:c];
    pthread_cond_broadcast(&BNConnectionsChanged);
    BNUnlockConnections();
    /* Without a socket nothing else keeps the reading thread from it. */
    for (NSConnection *c in clients) [c invalidate];
    NSConnection *me = self;
    BNLockConnections();
    if (_fd < 0) [BNConnections removeObjectIdenticalTo:me];
    BNUnlockConnections();
    if (!quiet) [[NSNotificationCenter defaultCenter] postNotificationName:NSConnectionDidDieNotification object:me];
    [released removeAllObjects];
}
- (void)invalidate { [self _bn_invalidateQuietly:NO]; }

/* ---- objects over the connection ---- */

/* The number for an object the peer is being sent. */
- (uint64_t)_bn_export:(id)object {
    BNLockConnections();
    BNExport *e = [BNExportNumbers objectForKey:object];
    if (!e) {
        e = [BNExport new];
        e->object = object;
        e->number = next_export++;
        [BNExportNumbers setObject:e forKey:object];
        BNExports[@(e->number)] = e;
    }
    uint64_t sent = _exported[@(e->number)].unsignedLongLongValue;
    if (!sent) e->holds++;
    _exported[@(e->number)] = @(sent + 1);
    BNUnlockConnections();
    return e->number;
}
- (id)_bn_exportedObject:(uint64_t)number {
    BNLockConnections();
    id object = _exported[@(number)] ? BNExports[@(number)]->object : nil;
    BNUnlockConnections();
    return object;
}
+ (id)_bn_localObject:(uint64_t)number {
    BNLockConnections();
    BNExport *e = BNExports[@(number)];
    id object = e ? e->object : nil;
    BNUnlockConnections();
    return object;
}
/* Tells the peer that this process now has its object as well. */
- (void)_bn_adopt:(uint64_t)number {
    NSPortCoder *coder = BNBeginFrame(self, FRAME_RETAIN);
    [coder _bn_putNumber:number];
    [self _bn_send:BNEndFrame(coder)];
}
/* The one proxy for an object of the peer, which has just been received. */
- (NSDistantObject *)_bn_proxyFor:(uint64_t)number {
    BNLockConnections();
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
    BNUnlockConnections();
    return proxy;
}
- (void)_bn_proxyGone:(uint64_t)number received:(uint64_t)received {
    BNLockConnections();
    BNWeakProxy *w = _proxies[@(number)];
    if (w && !w->proxy) [_proxies removeObjectForKey:@(number)]; /* else a new one took its place */
    BNUnlockConnections();
    if (!_valid || _dead) return;
    NSPortCoder *coder = BNBeginFrame(self, FRAME_RELEASE);
    [coder _bn_putNumber:number];
    [coder _bn_putNumber:received];
    @try {
        [self _bn_send:BNEndFrame(coder)];
    } @catch (NSException *e) { /* then the peer has let go already */
    }
}

/* ---- sending ---- */

/* Writes a frame whole. When the socket has no room for requestTimeout the
 * frame is not sent at all; one that got in partly is finished by the
 * reading thread. */
- (void)_bn_send:(NSData *)frame {
    struct timespec until = BNDeadlineAfter(_requestTimeout);
    pthread_mutex_lock(&_outLock);
    while (_fd >= 0 && _backlog.length) {
        pthread_mutex_unlock(&_outLock);
        BNLockConnections();
        struct timespec look = BNDeadlineAfter(MIN(0.05, seconds_until(until)));
        pthread_cond_timedwait(&BNConnectionsChanged, &BNConnectionsLock, &look);
        BNUnlockConnections();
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
    if (late) BNWakeConnectionIO();
}

- (NSPortCoder *)_bn_request:(uint8_t)op oneway:(BOOL)oneway sequence:(uint64_t *)sequence body:(void (^)(NSPortCoder *))body {
    if (!_valid || _dead) [NSException raise:NSInvalidSendPortException format:@"connection is invalid"];
    BNLockConnections();
    *sequence = ++_sequence;
    _requestsSent++;
    if (!oneway) [_awaited addObject:@(*sequence)];
    BNUnlockConnections();
    @try {
        NSPortCoder *content = [[NSPortCoder alloc] _bn_initWriting:self];
        if (body) body(content);
        NSPortCoder *coder = BNBeginFrame(self, FRAME_REQUEST);
        [coder _bn_putNumber:*sequence];
        [coder _bn_putByte:op];
        [coder _bn_putByte:oneway];
        id<NSConnectionDelegate> delegate = _delegate;
        NSData *authentication = [delegate respondsToSelector:@selector(authenticationDataForComponents:)]
                                     ? [delegate authenticationDataForComponents:@[[content _bn_data]]] : nil;
        [coder _bn_putObject:authentication bycopy:YES byref:NO];
        [[coder _bn_data] appendData:[content _bn_data]];
        [self _bn_send:BNEndFrame(coder)];
    } @catch (NSException *e) {
        BNLockConnections();
        [_awaited removeObject:@(*sequence)];
        BNUnlockConnections();
        @throw;
    }
    if (oneway) return nil;

    /* Wait, serving the requests this thread is there for. */
    NSRunLoop *loop = [NSRunLoop currentRunLoop];
    struct timespec until = BNDeadlineAfter(_replyTimeout);
    BNIncoming *reply = nil;
    BNLockConnections();
    while (!(reply = _replies[@(*sequence)])) {
        if (_dead || !_valid || seconds_until(until) <= 0) break;
        NSConnection *from = nil;
        BNIncoming *m = BNNextIncoming(loop, nil, &from);
        if (!m) {
            pthread_cond_timedwait(&BNConnectionsChanged, &BNConnectionsLock, &until);
            continue;
        }
        BNUnlockConnections();
        NSString *mode = loop.currentMode;
        [loop _bn_setCurrentMode:NSConnectionReplyMode];
        BNHandleIncoming(from, m);
        [loop _bn_setCurrentMode:mode];
        BNLockConnections();
    }
    [_replies removeObjectForKey:@(*sequence)];
    [_awaited removeObject:@(*sequence)];
    BNUnlockConnections();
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
