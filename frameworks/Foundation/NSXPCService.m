/* XPC services: the helper programs an app keeps in Contents/XPCServices and
 * talks to with NSXPCConnection.
 *
 * macOS has launchd start a service at the first message sent to it, one
 * process per service and app. Here the app starts it, leaving it one end
 * of a control socket as descriptor 3 (named in BITTEN_XPC_SERVICE). Every
 * connection is a socket pair of its own, whose far end goes over the
 * control socket; the service leaves when the control socket closes, which
 * the app's exit does.
 *
 * A message is a header and a keyed archive: for a call its selector, its
 * arguments and the signature of its reply block, for a reply the block's
 * arguments. A reply block travels as a number; the other side gets a block
 * that sends its arguments back when called, or word that it never will be
 * when it is released uncalled. */
#import "NSXPCInternal.h"
#include <stdio.h>
#include <errno.h>
#include <fcntl.h>
#include <objc/runtime.h>
#include <pthread.h>
#include <signal.h>
#include <spawn.h>
#include <stdlib.h>
#include <string.h>
#include <sys/socket.h>
#include <sys/wait.h>
#include <unistd.h>

#define CONTROL_FD 3
#define CONTROL_ENV "BITTEN_XPC_SERVICE"

/* GOODBYE is the last message of a side that closes on purpose; without it
 * the process has died. */
enum { CALL, REPLY, REPLY_DROPPED, GOODBYE };
static void forget_service(pid_t pid);
struct header {
    uint32_t length, kind;
    uint64_t reply;  /* the reply block's number, 0 for none */
};

@interface NSInvocation (BittenService)
+ (NSInvocation *)_bn_captureSignature:(NSMethodSignature *)sig registers:(const uint64_t *)gp
                               vectors:(const uint64_t *)fp stack:(const uint64_t *)stack structReturn:(int)stret;
- (void)_bn_invokeOnTarget:(id)target function:(IMP)function;
@end

struct block {
    void *isa;
    int flags, reserved;
    void (*invoke)(void);
    void *descriptor;
    void *captured;
};
extern const char *_Block_signature(void *block);

/* ---- values ---- */

static const char *unqualified(const char *t) {
    while (*t && strchr("rnNoORV", *t)) t++;
    return t;
}

/* An invocation's arguments from `first` on, as objects an archive takes: an
 * object in an array (empty for nil), a name, or the bytes of a value. */
static NSArray *pack(NSInvocation *inv, NSUInteger first, NSUInteger skip) {
    NSMethodSignature *sig = inv.methodSignature;
    NSMutableArray *out = [NSMutableArray array];
    for (NSUInteger i = first; i < sig.numberOfArguments; i++) {
        const char *t = unqualified([sig getArgumentTypeAtIndex:i]);
        NSUInteger size = 0;
        NSGetSizeAndAlignment(t, &size, NULL);
        NSMutableData *value = [NSMutableData dataWithLength:size];
        [inv getArgument:value.mutableBytes atIndex:(NSInteger)i];
        void *p = size == sizeof(p) ? *(void **)value.mutableBytes : NULL;
        if (i == skip) [out addObject:@[]];
        else if (t[0] == '@') [out addObject:p ? @[ (__bridge id)p ] : @[]];
        else if (t[0] == '#') [out addObject:p ? @[ NSStringFromClass((__bridge Class)p) ] : @[]];
        else if (t[0] == ':') [out addObject:p ? @[ NSStringFromSelector((SEL)p) ] : @[]];
        else if (t[0] == '*') [out addObject:p ? @[ @((const char *)p) ] : @[]];
        else [out addObject:value];
    }
    return out;
}

static BOOL unpack(NSInvocation *inv, NSArray *values, NSUInteger first) {
    NSMethodSignature *sig = inv.methodSignature;
    if (![values isKindOfClass:[NSArray class]] || values.count != sig.numberOfArguments - first) return NO;
    for (NSUInteger i = first; i < sig.numberOfArguments; i++) {
        const char *t = unqualified([sig getArgumentTypeAtIndex:i]);
        id value = values[i - first];
        if (strchr("@#:*", t[0])) {
            if (![value isKindOfClass:[NSArray class]]) return NO;
            id object = [value firstObject];
            if (t[0] != '@' && object && ![object isKindOfClass:[NSString class]]) return NO;
            const void *p = !object ? NULL
                          : t[0] == '@' ? (__bridge const void *)object
                          : t[0] == '#' ? (__bridge const void *)NSClassFromString(object)
                          : t[0] == ':' ? (const void *)NSSelectorFromString(object)
                                        : (const void *)[object UTF8String];
            [inv setArgument:&p atIndex:(NSInteger)i];
        } else {
            NSUInteger size = 0;
            NSGetSizeAndAlignment(t, &size, NULL);
            if (![value isKindOfClass:[NSData class]] || [value length] != size) return NO;
            [inv setArgument:(void *)[value bytes] atIndex:(NSInteger)i];
        }
    }
    return YES;
}

static NSData *archive(id root) {
    NSKeyedArchiver *a = [[NSKeyedArchiver alloc] initRequiringSecureCoding:NO];
    a.outputFormat = NSPropertyListBinaryFormat_v1_0;
    [a encodeObject:root forKey:NSKeyedArchiveRootObjectKey];
    return a.encodedData;
}

static id unarchive(NSData *data) {
    @try {
        return [NSKeyedUnarchiver unarchiveObjectWithData:data];
    } @catch (NSException *e) {
        NSLog(@"NSXPCConnection: a message could not be read: %@", e.reason);
        return nil;
    }
}

/* ---- channels ---- */

/* A reply block the other side is to call. */
@interface BNXPCPending : NSObject {
@public
    id _block;
    void (^_handler)(NSError *);
    dispatch_semaphore_t _done;  /* a caller waiting for it */
    NSData *_values;
    NSInteger _error;
}
- (void)finish;
@end

@implementation BNXPCPending
- (void)finish {
    NSInteger error = _error;
    NSInvocation *inv = nil;
    if (!error) {
        const char *types = _Block_signature((__bridge void *)_block);
        inv = types ? [NSInvocation invocationWithMethodSignature:[NSMethodSignature signatureWithObjCTypes:types]] : nil;
        [inv retainArguments];
        if (!inv || !unpack(inv, unarchive(_values), 1)) error = NSXPCConnectionReplyInvalid;
    }
    if (error) {
        if (_handler) _handler(_bn_xpc_error(error));
        return;
    }
    [inv _bn_invokeOnTarget:_block function:(IMP)((__bridge struct block *)_block)->invoke];
}
@end

@interface BNXPCChannel ()
- (instancetype)initWithSocket:(int)fd pid:(pid_t)pid;
- (BOOL)write:(uint32_t)kind reply:(uint64_t)reply data:(NSData *)data;
@end

/* What the block standing in for the other side's reply block captures. */
@interface BNXPCReply : NSObject {
@public
    BNXPCChannel *_channel;
    NSMethodSignature *_signature;
    uint64_t _number;
    BOOL _sent;
}
- (void)drop;
@end
@implementation BNXPCReply
/* Whether this is the first answer; there is only ever one. */
- (BOOL)claim {
    @synchronized(self) {
        BOOL first = !_sent;
        _sent = YES;
        return first;
    }
}
- (void)drop {
    if ([self claim]) [_channel write:REPLY_DROPPED reply:_number data:nil];
}
- (void)dealloc { [self drop]; }
@end

__attribute__((used, visibility("hidden")))
void _bn_xpc_reply_called(const uint64_t *gp, const uint64_t *fp, const uint64_t *stack) {
    BNXPCReply *reply = (__bridge BNXPCReply *)((struct block *)(uintptr_t)gp[0])->captured;
    if (![reply claim]) return;
    NSData *data = nil;
    @try {
        NSInvocation *inv = [NSInvocation _bn_captureSignature:reply->_signature registers:gp vectors:fp stack:stack structReturn:0];
        if (inv) data = archive(pack(inv, 1, NSNotFound));
    } @finally {
        [reply->_channel write:data ? REPLY : REPLY_DROPPED reply:reply->_number data:data];
    }
}

/* Hands a block call's argument registers and stack to the function above. */
__attribute__((naked)) static void reply_entry(void) {
    __asm__(".cfi_startproc\n"
            "pushq %rbp\n"
            ".cfi_def_cfa_offset 16\n"
            ".cfi_offset %rbp, -16\n"
            "movq %rsp, %rbp\n"
            ".cfi_def_cfa_register %rbp\n"
            "subq $112, %rsp\n"
            "movq %rdi, 0(%rsp)\n"
            "movq %rsi, 8(%rsp)\n"
            "movq %rdx, 16(%rsp)\n"
            "movq %rcx, 24(%rsp)\n"
            "movq %r8, 32(%rsp)\n"
            "movq %r9, 40(%rsp)\n"
            "movsd %xmm0, 48(%rsp)\n"
            "movsd %xmm1, 56(%rsp)\n"
            "movsd %xmm2, 64(%rsp)\n"
            "movsd %xmm3, 72(%rsp)\n"
            "movsd %xmm4, 80(%rsp)\n"
            "movsd %xmm5, 88(%rsp)\n"
            "movsd %xmm6, 96(%rsp)\n"
            "movsd %xmm7, 104(%rsp)\n"
            "movq %rsp, %rdi\n"
            "leaq 48(%rsp), %rsi\n"
            "leaq 16(%rbp), %rdx\n"
            "callq __bn_xpc_reply_called\n"
            "leave\n"
            ".cfi_def_cfa %rsp, 8\n"
            "retq\n"
            ".cfi_endproc\n");
}

static id reply_block(BNXPCReply *reply) {
    id block = [^{ (void)[reply self]; } copy];
    ((__bridge struct block *)block)->invoke = reply_entry;
    return block;
}

@implementation BNXPCChannel {
    int _fd;
    NSLock *_writing;
    NSMutableDictionary<NSNumber *, BNXPCPending *> *_pending;
    uint64_t _last;
    BOOL _started, _closed, _closing;
}
- (instancetype)initWithSocket:(int)fd pid:(pid_t)pid {
    if ((self = [super init])) {
        _fd = fd;
        _pid = pid;
        _writing = [NSLock new];
        _pending = [NSMutableDictionary dictionary];
        _queue = dispatch_queue_create("com.apple.NSXPCConnection.user", DISPATCH_QUEUE_SERIAL);
    }
    return self;
}
- (void)dealloc {
    [self close];
    close(_fd);
}

- (BOOL)write:(uint32_t)kind reply:(uint64_t)reply data:(NSData *)data {
    if (data.length > UINT32_MAX) return NO;
    struct header h = {(uint32_t)data.length, kind, reply};
    NSMutableData *all = [NSMutableData dataWithBytes:&h length:sizeof h];
    if (data) [all appendData:data];
    const char *p = all.bytes;
    size_t left = all.length;
    [_writing lock];
    while (left) {
        ssize_t n = write(_fd, p, left);
        if (n < 0 && errno == EINTR) continue;
        if (n <= 0) break;
        p += n;
        left -= (size_t)n;
    }
    if (left) shutdown(_fd, SHUT_RDWR);
    [_writing unlock];
    return !left;
}

- (void)send:(NSInvocation *)inv handler:(void (^)(NSError *))handler synchronous:(BOOL)sync {
    NSMethodSignature *sig = inv.methodSignature;
    NSUInteger slot = NSNotFound;
    for (NSUInteger i = 2; i < sig.numberOfArguments; i++)
        if (!strncmp(unqualified([sig getArgumentTypeAtIndex:i]), "@?", 2)) slot = i;
    __unsafe_unretained id block = nil;
    if (slot != NSNotFound) [inv getArgument:&block atIndex:(NSInteger)slot];

    NSMutableDictionary *call = [NSMutableDictionary dictionary];
    call[@"selector"] = NSStringFromSelector(inv.selector);
    call[@"arguments"] = pack(inv, 2, slot);
    const char *types = block ? _Block_signature((__bridge void *)block) : NULL;
    if (types) call[@"reply"] = @(types);
    NSData *data = archive(call);

    BNXPCPending *pending = nil;
    uint64_t number = 0;
    if (types) {
        pending = [BNXPCPending new];
        pending->_block = [block copy];
        pending->_handler = handler;
        if (sync) pending->_done = dispatch_semaphore_create(0);
        BOOL closed;
        @synchronized(_pending) {
            closed = _closed;
            if (!closed) _pending[@(number = ++_last)] = pending;
        }
        if (closed) {
            pending->_error = NSXPCConnectionInterrupted;
            [pending finish];
            return;
        }
    }
    if (![self write:CALL reply:number data:data] && !pending && handler) handler(_bn_xpc_error(NSXPCConnectionInterrupted));
    if (pending && sync) {
        dispatch_semaphore_wait(pending->_done, DISPATCH_TIME_FOREVER);
        [pending finish];
    }
}

- (void)complete:(uint64_t)number values:(NSData *)values error:(NSInteger)error {
    BNXPCPending *pending;
    @synchronized(_pending) {
        pending = _pending[@(number)];
        [_pending removeObjectForKey:@(number)];
    }
    if (!pending) return;
    pending->_values = values;
    pending->_error = error;
    if (pending->_done) dispatch_semaphore_signal(pending->_done);
    else dispatch_async(_queue, ^{ [pending finish]; });
}

- (void)perform:(NSDictionary *)call reply:(uint64_t)number on:(NSXPCConnection *)connection {
    /* Made first, so that a call that cannot be delivered is answered. */
    BNXPCReply *reply = nil;
    if (number) {
        reply = [BNXPCReply new];
        reply->_channel = self;
        reply->_number = number;
    }
    @try {
        [self perform:call answer:reply on:connection];
    } @catch (NSException *e) {
        [reply drop];
        @throw;
    }
}
- (void)perform:(NSDictionary *)call answer:(BNXPCReply *)reply on:(NSXPCConnection *)connection {
    if (![call isKindOfClass:[NSDictionary class]] || ![call[@"selector"] isKindOfClass:[NSString class]]) return;
    id block = nil;
    if (reply && [call[@"reply"] isKindOfClass:[NSString class]]) {
        reply->_signature = [NSMethodSignature signatureWithObjCTypes:[call[@"reply"] UTF8String]];
        block = reply_block(reply);
    }

    SEL sel = NSSelectorFromString(call[@"selector"]);
    id target = connection.exportedObject;
    Protocol *protocol = connection.exportedInterface.protocol;
    struct objc_method_description d = protocol ? protocol_getMethodDescription(protocol, sel, YES, YES) : (struct objc_method_description){0};
    if (protocol && !d.name) d = protocol_getMethodDescription(protocol, sel, NO, YES);
    if (!d.name || ![target respondsToSelector:sel]) {
        NSLog(@"%@: there is no exported method %@", connection, call[@"selector"]);
        return;
    }
    NSMethodSignature *sig = [NSMethodSignature signatureWithObjCTypes:d.types];
    NSInvocation *inv = [NSInvocation invocationWithMethodSignature:sig];
    [inv retainArguments];
    if (!unpack(inv, call[@"arguments"], 2)) {
        NSLog(@"%@: the arguments of %@ do not match it", connection, call[@"selector"]);
        return;
    }
    for (NSUInteger i = 2; block && i < sig.numberOfArguments; i++)
        if (!strncmp(unqualified([sig getArgumentTypeAtIndex:i]), "@?", 2)) [inv setArgument:&block atIndex:(NSInteger)i];
    inv.selector = sel;
    [inv invokeWithTarget:target];
}

static BOOL read_all(int fd, void *into, size_t left) {
    char *p = into;
    while (left) {
        ssize_t n = read(fd, p, left);
        if (n < 0 && errno == EINTR) continue;
        if (n <= 0) return NO;
        p += n;
        left -= (size_t)n;
    }
    return YES;
}

- (void)readFor:(NSXPCConnection *)connection {
    struct header h;
    BOOL goodbye = NO;
    while (!goodbye && read_all(_fd, &h, sizeof h)) {
        @autoreleasepool {
            if ((goodbye = h.kind == GOODBYE)) break;
            NSMutableData *data = [NSMutableData dataWithLength:h.length];
            if (!read_all(_fd, data.mutableBytes, h.length)) break;
            if (h.kind != CALL) {
                [self complete:h.reply values:data error:h.kind == REPLY ? 0 : NSXPCConnectionInterrupted];
                continue;
            }
            uint64_t number = h.reply;
            dispatch_async(_queue, ^{
                [connection _bn_perform:^{ [self perform:unarchive(data) reply:number on:connection]; }];
            });
        }
    }
    shutdown(_fd, SHUT_RDWR);
    NSArray<NSNumber *> *left;
    @synchronized(_pending) {
        if (!goodbye && !_closing) forget_service(_pid);
        _closed = YES;
        left = [_pending.allKeys sortedArrayUsingSelector:@selector(compare:)];
    }
    for (NSNumber *n in left) [self complete:n.unsignedLongLongValue values:nil error:NSXPCConnectionInterrupted];
    dispatch_async(_queue, ^{ [connection _bn_channelClosed:self]; });
}

static void *run_block(void *arg) {
    @autoreleasepool {
        void (^work)(void) = (__bridge_transfer id)arg;
        work();
    }
    return NULL;
}
static void start_thread(void (^work)(void)) {
    pthread_attr_t attr;
    pthread_attr_init(&attr);
    pthread_attr_setdetachstate(&attr, PTHREAD_CREATE_DETACHED);
    pthread_t thread;
    void *arg = (__bridge_retained void *)[work copy];
    if (pthread_create(&thread, &attr, run_block, arg)) ((void)(__bridge_transfer id)arg);
    pthread_attr_destroy(&attr);
}

/* The thread keeps the connection until the channel closes, as a resumed
 * connection keeps itself until it is invalidated. */
- (void)startFor:(NSXPCConnection *)connection {
    @synchronized(self) {
        if (_started) return;
        _started = YES;
    }
    start_thread(^{ [self readFor:connection]; });
}
- (void)close {
    BOOL first;
    @synchronized(_pending) {
        first = !_closing;
        _closing = YES;
    }
    if (first && [_writing tryLock]) {
        struct header h = {0, GOODBYE, 0};
        send(_fd, &h, sizeof h, MSG_DONTWAIT);
        [_writing unlock];
    }
    shutdown(_fd, SHUT_RDWR);
}
@end

/* ---- the app's side ---- */

NSBundle *_bn_xpc_service_bundle(NSString *name) {
    if (!name.length) return nil;
    NSFileManager *fm = [NSFileManager defaultManager];
    NSMutableArray<NSString *> *places = [NSMutableArray array];
    [places addObject:[[NSBundle mainBundle].bundlePath stringByAppendingPathComponent:@"Contents/XPCServices"]];
    for (NSBundle *framework in [NSBundle allFrameworks])
        [places addObject:[framework.bundlePath stringByAppendingPathComponent:@"XPCServices"]];
    for (NSString *place in places) {
        for (NSString *entry in [fm contentsOfDirectoryAtPath:place error:NULL]) {
            if (![entry.pathExtension isEqualToString:@"xpc"]) continue;
            NSBundle *b = [NSBundle bundleWithPath:[place stringByAppendingPathComponent:entry]];
            if ([b.bundleIdentifier isEqualToString:name]) return b;
        }
    }
    return nil;
}

/* A running service: the app's end of its control socket. */
@interface BNXPCProcess : NSObject {
@public
    int _control;
    pid_t _pid;
}
@end
@implementation BNXPCProcess
- (void)dealloc { close(_control); }
@end

static BOOL socket_pair(int fds[2]) {
    int raw[2];
    if (socketpair(AF_UNIX, SOCK_STREAM, 0, raw)) return NO;
    for (int i = 0; i < 2; i++) {
        /* Above the standard streams and CONTROL_FD. */
        fds[i] = fcntl(raw[i], F_DUPFD_CLOEXEC, 10);
        close(raw[i]);
    }
    if (fds[0] >= 0 && fds[1] >= 0) {
        int on = 1;
        for (int i = 0; i < 2; i++) setsockopt(fds[i], SOL_SOCKET, SO_NOSIGPIPE, &on, sizeof on);
        return YES;
    }
    for (int i = 0; i < 2; i++) if (fds[i] >= 0) close(fds[i]);
    return NO;
}

extern char **environ;

static BNXPCProcess *start_service(NSBundle *service) {
    int fds[2];
    if (!service.executablePath || !socket_pair(fds)) return nil;
    NSMutableDictionary<NSString *, NSString *> *env = [[NSProcessInfo processInfo].environment mutableCopy];
    env[@CONTROL_ENV] = @"1";
    env[@"XPC_SERVICE_NAME"] = service.bundleIdentifier;
    char **envp = calloc(env.count + 1, sizeof(char *));
    size_t n = 0;
    for (NSString *k in env) envp[n++] = strdup([NSString stringWithFormat:@"%@=%@", k, env[k]].UTF8String);
    char *argv[] = {strdup(service.executablePath.fileSystemRepresentation), NULL};

    posix_spawn_file_actions_t actions;
    posix_spawn_file_actions_init(&actions);
    posix_spawn_file_actions_addopen(&actions, 0, "/dev/null", O_RDONLY, 0);
    posix_spawn_file_actions_adddup2(&actions, fds[1], CONTROL_FD);
    posix_spawnattr_t attr;
    posix_spawnattr_init(&attr);
    sigset_t none, all;
    sigemptyset(&none);
    sigfillset(&all);
    posix_spawnattr_setsigmask(&attr, &none);
    posix_spawnattr_setsigdefault(&attr, &all);
    posix_spawnattr_setflags(&attr, POSIX_SPAWN_SETSIGMASK | POSIX_SPAWN_SETSIGDEF);
    pid_t pid = 0;
    int rc = posix_spawn(&pid, argv[0], &actions, &attr, argv, envp);
    posix_spawn_file_actions_destroy(&actions);
    posix_spawnattr_destroy(&attr);
    for (size_t i = 0; i < n; i++) free(envp[i]);
    free(envp);
    free(argv[0]);
    close(fds[1]);
    if (rc) {
        NSLog(@"XPC service %@ did not start: %s", service.bundleIdentifier, strerror(rc));
        close(fds[0]);
        return nil;
    }
    BNXPCProcess *p = [BNXPCProcess new];
    p->_control = fds[0];
    p->_pid = pid;
    start_thread(^{ while (waitpid(pid, NULL, 0) < 0 && errno == EINTR) {} });
    return p;
}

/* Pass a descriptor to the process at the other end of a control socket. */
static BOOL send_descriptor(int control, int fd) {
    char byte = 0;
    struct iovec iov = {&byte, 1};
    union { struct cmsghdr align; char bytes[CMSG_SPACE(sizeof(int))]; } u;
    memset(&u, 0, sizeof u);
    struct msghdr m = {.msg_iov = &iov, .msg_iovlen = 1, .msg_control = u.bytes, .msg_controllen = CMSG_LEN(sizeof(int))};
    struct cmsghdr *c = CMSG_FIRSTHDR(&m);
    c->cmsg_len = CMSG_LEN(sizeof(int));
    c->cmsg_level = SOL_SOCKET;
    c->cmsg_type = SCM_RIGHTS;
    memcpy(CMSG_DATA(c), &fd, sizeof fd);
    ssize_t n;
    while ((n = sendmsg(control, &m, 0)) < 0 && errno == EINTR) {}
    return n == 1;
}

/* The next descriptor sent, or -1 when the other end has closed. */
static int receive_descriptor(int control) {
    for (;;) {
        char byte;
        struct iovec iov = {&byte, 1};
        union { struct cmsghdr align; char bytes[CMSG_SPACE(sizeof(int))]; } u;
        struct msghdr m = {.msg_iov = &iov, .msg_iovlen = 1, .msg_control = u.bytes, .msg_controllen = sizeof u.bytes};
        ssize_t n = recvmsg(control, &m, 0);
        if (n < 0 && errno == EINTR) continue;
        if (n <= 0) return -1;
        struct cmsghdr *c = CMSG_FIRSTHDR(&m);
        if (!c || c->cmsg_level != SOL_SOCKET || c->cmsg_type != SCM_RIGHTS) continue;
        int fd;
        memcpy(&fd, CMSG_DATA(c), sizeof fd);
        return fd;
    }
}

static NSMutableDictionary<NSString *, BNXPCProcess *> *running_services(void) {
    static NSMutableDictionary<NSString *, BNXPCProcess *> *running;
    static dispatch_once_t once;
    dispatch_once(&once, ^{ running = [NSMutableDictionary dictionary]; });
    return running;
}
/* A process on its way out still takes descriptors for a moment, so the next
 * connection must not go to it. */
static void forget_service(pid_t pid) {
    NSMutableDictionary<NSString *, BNXPCProcess *> *running = running_services();
    @synchronized(running) {
        for (NSString *path in running.allKeys) if (running[path]->_pid == pid) [running removeObjectForKey:path];
    }
}

BNXPCChannel *_bn_xpc_connect(NSBundle *service) {
    NSMutableDictionary<NSString *, BNXPCProcess *> *running = running_services();
    @synchronized(running) {
        for (int attempt = 0; attempt < 2; attempt++) {
            BNXPCProcess *p = running[service.bundlePath];
            if (!p && !(p = start_service(service))) return nil;
            running[service.bundlePath] = p;
            int fds[2];
            if (!socket_pair(fds)) return nil;
            BOOL sent = send_descriptor(p->_control, fds[1]);
            close(fds[1]);
            if (sent) return [[BNXPCChannel alloc] initWithSocket:fds[0] pid:p->_pid];
            close(fds[0]);
            [running removeObjectForKey:service.bundlePath];  /* it has exited since */
        }
    }
    return nil;
}

/* ---- the service's side ---- */

void _bn_xpc_serve(void (^accept)(BNXPCChannel *)) {
    if (!getenv(CONTROL_ENV)) return;  /* run by hand */
    unsetenv(CONTROL_ENV);
    fcntl(CONTROL_FD, F_SETFD, FD_CLOEXEC);
    start_thread(^{
        dispatch_queue_t queue = dispatch_queue_create("com.apple.NSXPCListener.service", DISPATCH_QUEUE_SERIAL);
        int fd;
        while ((fd = receive_descriptor(CONTROL_FD)) >= 0) {
            int on = 1;
            fcntl(fd, F_SETFD, FD_CLOEXEC);
            setsockopt(fd, SOL_SOCKET, SO_NOSIGPIPE, &on, sizeof on);
            BNXPCChannel *channel = [[BNXPCChannel alloc] initWithSocket:fd pid:getppid()];
            dispatch_async(queue, ^{ accept(channel); });
        }
        _exit(0);
    });
}

/* The main function of an app extension. macOS starts one for the program
 * that hosts it and hands it a connection; nothing here does, and by hand an
 * extension does not run on macOS either. */
int NSExtensionMain(int argc, char *argv[]) {
    fprintf(stderr, "%s: an extension cannot be run directly\n", argc > 0 ? argv[0] : "NSExtensionMain");
    return 1;
}
