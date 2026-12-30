/* NSMachPort, NSPortMessage and NSMachBootstrapServer, over libSystem's Mach
 * ports. A port has its Mach right only once somebody needs it: most ports
 * programs make just keep a run loop alive.
 *
 * A message carries each piece of data out of line and each port as a
 * descriptor, in the order of the components. */
#import "FoundationInternal.h"
#import "NSPortInternal.h"
#include <math.h>

/* ---- the Mach calls used (libsystem/mach_*.c) ---- */
typedef uint32_t mach_name;
extern mach_name mach_task_self_;
int mach_port_allocate(mach_name task, uint32_t right, mach_name *name);
int mach_port_insert_right(mach_name task, mach_name name, mach_name right, uint32_t disposition);
int mach_port_type(mach_name task, mach_name name, uint32_t *type);
int mach_port_deallocate(mach_name task, mach_name name);
int mach_port_mod_refs(mach_name task, mach_name name, uint32_t right, int delta);
int mach_msg(void *msg, int option, uint32_t send_size, uint32_t rcv_size, mach_name rcv_name, uint32_t timeout, mach_name notify);
void mach_msg_destroy(void *msg);
int bootstrap_look_up(mach_name bp, const char *service, mach_name *name);
int bootstrap_check_in(mach_name bp, const char *service, mach_name *name);
int bootstrap_register(mach_name bp, const char *service, mach_name name);
extern mach_name bootstrap_port;
extern const struct dispatch_source_type_s _dispatch_source_type_mach_recv, _dispatch_source_type_mach_send;
#define DISPATCH_SOURCE_TYPE_MACH_RECV (&_dispatch_source_type_mach_recv)
#define DISPATCH_SOURCE_TYPE_MACH_SEND (&_dispatch_source_type_mach_send)
enum { DISPATCH_MACH_SEND_DEAD = 1 };
int vm_deallocate(mach_name task, uintptr_t address, uintptr_t size);

enum { RIGHT_SEND = 0, RIGHT_RECEIVE = 1, TYPE_SEND = 1 << 16, TYPE_RECEIVE = 1 << 17, TYPE_SEND_ONCE = 1 << 18, TYPE_DEAD = 1 << 20 };
enum { MOVE_SEND = 17, MOVE_SEND_ONCE = 18, COPY_SEND = 19, MAKE_SEND = 20 };
enum { SEND = 1, RECEIVE = 2, RECEIVE_LARGE = 4, SEND_TIMEOUT = 0x10, RECEIVE_TIMEOUT = 0x100 };
enum { SEND_INVALID_DEST = 0x10000003, SEND_TIMED_OUT = 0x10000004, RECEIVE_TOO_LARGE = 0x10004004, TRAILER = 68 };
struct header { uint32_t bits, size, remote, local, voucher; int32_t id; };
struct port_part { uint32_t name, pad1; uint16_t pad2; uint8_t disposition, type; };
struct data_part { uint64_t address; uint8_t deallocate, copy, disposition, type; uint32_t size; } __attribute__((packed, aligned(4)));
enum { PART_PORT = 0, PART_DATA = 1 };
#define COMPLEX 0x80000000u

static uint32_t rights_of(mach_name name) {
    uint32_t type = 0;
    return name && mach_port_type(mach_task_self_, name, &type) == 0 ? type : 0;
}
/* How the kernel is told to give a receiver a send right to a port. */
static uint32_t giving(mach_name name) {
    uint32_t type = rights_of(name);
    return type & TYPE_SEND ? COPY_SEND : type & TYPE_RECEIVE ? MAKE_SEND : type & TYPE_SEND_ONCE ? MOVE_SEND_ONCE : 0;
}

@implementation NSPort (NSPortMessages)
- (BOOL)sendBeforeDate:(NSDate *)limit components:(NSMutableArray *)components from:(NSPort *)receivePort reserved:(NSUInteger)reserved {
    return [self sendBeforeDate:limit msgid:0 components:components from:receivePort reserved:reserved];
}
- (BOOL)sendBeforeDate:(NSDate *)limit msgid:(NSUInteger)msgid components:(NSMutableArray *)components from:(NSPort *)receivePort
              reserved:(NSUInteger)reserved {
    [NSException raise:NSInvalidSendPortException format:@"-[%@ %@]: this port takes no messages", [self class], NSStringFromSelector(_cmd)];
    return NO;
}
@end

/* ---- NSMachPort -------------------------------------------------------------------- */

static NSMapTable<NSNumber *, NSMachPort *> *known; /* by Mach name; guarded by itself */

@implementation NSMachPort {
    mach_name _name;
    NSMachPortOptions _options;
    NSMutableArray<NSRunLoop *> *_loops;
    dispatch_source_t _watch; /* messages coming, or the receiver going */
}
+ (void)initialize {
    if (self == [NSMachPort class]) known = [NSMapTable strongToWeakObjectsMapTable];
}
+ (NSPort *)port { return [[self alloc] init]; }
+ (NSPort *)portWithMachPort:(uint32_t)name { return [[self alloc] initWithMachPort:name]; }
+ (NSPort *)portWithMachPort:(uint32_t)name options:(NSMachPortOptions)options { return [[self alloc] initWithMachPort:name options:options]; }
- (instancetype)init {
    if ((self = [super init])) {
        _options = NSMachPortDeallocateSendRight | NSMachPortDeallocateReceiveRight;
        _loops = [NSMutableArray array];
    }
    return self;
}
- (instancetype)initWithMachPort:(uint32_t)name { return [self initWithMachPort:name options:NSMachPortDeallocateNone]; }
- (instancetype)initWithMachPort:(uint32_t)name options:(NSMachPortOptions)options {
    if (!name || name == UINT32_MAX) return nil;
    @synchronized(known) {
        NSMachPort *there = [known objectForKey:@(name)];
        if (there.isValid) {
            there->_options |= options;
            return there;
        }
        if ((self = [super init])) {
            _name = name;
            _options = options;
            _loops = [NSMutableArray array];
            [known setObject:self forKey:@(name)];
        }
    }
    uint32_t rights = rights_of(name);
    if (self && rights & TYPE_SEND && !(rights & TYPE_RECEIVE)) [self _bn_watch:DISPATCH_SOURCE_TYPE_MACH_SEND for:DISPATCH_MACH_SEND_DEAD];
    return self;
}
- (void)dealloc {
    if (_watch) dispatch_source_cancel(_watch);
    [self _bn_give_up];
}
- (void)_bn_give_up {
    mach_name name;
    @synchronized(known) {
        name = _name;
        _name = 0;
        if (name && [known objectForKey:@(name)] == self) [known removeObjectForKey:@(name)];
    }
    uint32_t rights = rights_of(name);
    if (_options & NSMachPortDeallocateSendRight && rights & (TYPE_SEND | TYPE_SEND_ONCE | TYPE_DEAD)) mach_port_deallocate(mach_task_self_, name);
    if (_options & NSMachPortDeallocateReceiveRight && rights & TYPE_RECEIVE) mach_port_mod_refs(mach_task_self_, name, RIGHT_RECEIVE, -1);
}
- (uint32_t)machPort {
    @synchronized(known) {
        if (!_name && self.isValid && mach_port_allocate(mach_task_self_, RIGHT_RECEIVE, &_name) == 0) {
            mach_port_insert_right(mach_task_self_, _name, _name, MAKE_SEND);
            [known setObject:self forKey:@(_name)];
        }
        return _name;
    }
}
- (void)invalidate {
    if (!self.isValid) return;
    dispatch_source_t watch;
    @synchronized(self) {
        watch = _watch;
        _watch = nil;
        [_loops removeAllObjects];
    }
    if (watch) dispatch_source_cancel(watch);
    [super invalidate];
    [self _bn_give_up];
}
- (void)setDelegate:(id<NSMachPortDelegate>)delegate { [super setDelegate:delegate]; }
- (id<NSMachPortDelegate>)delegate { return (id<NSMachPortDelegate>)[super delegate]; }

/* ---- coming in ---- */

- (void)_bn_watch:(dispatch_source_type_t)type for:(uintptr_t)mask {
    @synchronized(self) {
        if (_watch) return;
        dispatch_source_t watch = dispatch_source_create(type, self.machPort, mask, dispatch_get_global_queue(0, 0));
        if (!watch) return;
        __weak NSMachPort *port = self;
        dispatch_source_set_event_handler(watch, ^{
            if (mask) [port invalidate];
            else [port _bn_ready];
        });
        _watch = watch;
        dispatch_resume(watch);
    }
}
- (void)_bn_watchIn:(NSRunLoop *)loop {
    if (!self.isValid) return;
    /* Nobody but a receiver without a delegate asks for messages. */
    @synchronized(self) {
        if ([_loops indexOfObjectIdenticalTo:loop] == NSNotFound) [_loops addObject:loop];
    }
    if (!self.delegate && !_name) return; /* it only keeps the loop alive */
    if (rights_of(self.machPort) & TYPE_RECEIVE) [self _bn_watch:DISPATCH_SOURCE_TYPE_MACH_RECV for:0];
}
- (void)_bn_leave:(NSRunLoop *)loop {
    dispatch_source_t watch = nil;
    @synchronized(self) {
        [_loops removeObjectIdenticalTo:loop];
        if (!_loops.count && rights_of(_name) & TYPE_RECEIVE) {
            watch = _watch;
            _watch = nil;
        }
    }
    if (watch) dispatch_source_cancel(watch);
}
/* Messages are taken on the run loop's thread. The source is quiet until
 * then: it would tell of the same ones again. */
- (void)_bn_ready {
    NSRunLoop *loop;
    dispatch_source_t watch;
    @synchronized(self) {
        loop = _loops.firstObject;
        watch = _watch;
    }
    if (!loop || !watch) return;
    dispatch_suspend(watch);
    [loop performInModes:@[ NSRunLoopCommonModes ] block:^{
        while (self.isValid && [self _bn_receive]) {}
        dispatch_resume(watch);
    }];
}
- (BOOL)_bn_receive {
    uint32_t room = 4096, result;
    struct header *h = NULL;
    do {
        h = reallocf(h, room);
        if (!h) return NO;
        memset(h, 0, sizeof *h);
        result = (uint32_t)mach_msg(h, RECEIVE | RECEIVE_TIMEOUT | RECEIVE_LARGE, 0, room, _name, 0, 0);
        if (result == RECEIVE_TOO_LARGE) room = h->size + TRAILER;
    } while (result == RECEIVE_TOO_LARGE && h->size < 1u << 30);
    if (!result) [self _bn_deliver:h];
    free(h);
    return !result;
}
- (void)_bn_deliver:(struct header *)h {
    id<NSMachPortDelegate> delegate = self.delegate;
    if ([delegate respondsToSelector:@selector(handleMachMessage:)]) {
        [delegate handleMachMessage:h];
        return;
    }
    if (![delegate respondsToSelector:@selector(handlePortMessage:)]) {
        mach_msg_destroy(h);
        return;
    }
    NSMutableArray *components = [NSMutableArray array];
    const uint8_t *at = (const uint8_t *)(h + 1);
    uint32_t count = h->bits & COMPLEX ? *(const uint32_t *)at : 0;
    if (h->bits & COMPLEX) at += 4;
    for (uint32_t i = 0; i < count; i++) {
        const struct port_part *p = (const void *)at;
        if (p->type == PART_PORT) {
            NSPort *port = [NSMachPort portWithMachPort:p->name options:NSMachPortDeallocateSendRight];
            if (port) [components addObject:port];
            at += sizeof *p;
        } else {
            const struct data_part *d = (const void *)at;
            [components addObject:[NSData dataWithBytes:(const void *)(uintptr_t)d->address length:d->size]];
            if (d->size) vm_deallocate(mach_task_self_, (uintptr_t)d->address, d->size);
            at += sizeof *d;
        }
    }
    /* What another program put in the message itself. */
    const uint8_t *end = (const uint8_t *)h + h->size;
    if (at < end) [components addObject:[NSData dataWithBytes:at length:(NSUInteger)(end - at)]];
    NSPort *reply = h->remote ? [NSMachPort portWithMachPort:h->remote options:NSMachPortDeallocateSendRight] : nil;
    NSPortMessage *message = [[NSPortMessage alloc] initWithSendPort:reply receivePort:self components:components];
    message.msgid = (uint32_t)h->id;
    [delegate handlePortMessage:message];
}

/* ---- going out ---- */

- (NSUInteger)reservedSpaceLength { return sizeof(struct header); }
- (BOOL)sendBeforeDate:(NSDate *)limit msgid:(NSUInteger)msgid components:(NSMutableArray *)components from:(NSPort *)from
              reserved:(NSUInteger)reserved {
    mach_name name = self.isValid ? self.machPort : 0;
    uint32_t to = giving(name);
    if (!to) [NSException raise:NSInvalidSendPortException format:@"%@: nobody can receive from this port", self];
    if (from && ![from isKindOfClass:[NSMachPort class]])
        [NSException raise:NSInvalidReceivePortException format:@"%@: replies to a Mach message come to a Mach port", from];
    NSMutableData *message = [NSMutableData dataWithLength:sizeof(struct header) + 4];
    for (id part in components) {
        if ([part isKindOfClass:[NSMachPort class]]) {
            mach_name given = [(NSMachPort *)part machPort];
            struct port_part p = {.name = given, .disposition = (uint8_t)giving(given), .type = PART_PORT};
            [message appendBytes:&p length:sizeof p];
        } else if ([part isKindOfClass:[NSData class]]) {
            struct data_part d = {.address = (uintptr_t)[part bytes], .copy = 1, .type = PART_DATA, .size = (uint32_t)[part length]};
            [message appendBytes:&d length:sizeof d];
        } else {
            [NSException raise:NSInvalidArgumentException format:@"a port message is made of NSData and NSMachPort objects, not %@", [part class]];
        }
    }
    struct header *h = message.mutableBytes;
    mach_name reply = [(NSMachPort *)from machPort];
    *(uint32_t *)(h + 1) = (uint32_t)components.count;
    *h = (struct header){.bits = COMPLEX | to | giving(reply) << 8, .size = (uint32_t)message.length, .remote = name, .local = reply, .id = (int32_t)msgid};
    double left = limit ? limit.timeIntervalSinceNow * 1000 : INFINITY;
    int option = left < 1e9 ? SEND | SEND_TIMEOUT : SEND;
    uint32_t result = (uint32_t)mach_msg(h, option, h->size, 0, 0, left <= 0 || left >= 1e9 ? 0 : (uint32_t)ceil(left), 0);
    if (!result) return YES;
    if (result == SEND_TIMED_OUT) return NO;
    if (result == SEND_INVALID_DEST) [self invalidate];
    [NSException raise:result == SEND_INVALID_DEST ? NSInvalidSendPortException : NSPortSendException
                format:@"%@: the message could not be sent (%#x)", self, result];
    return NO;
}
- (NSString *)description { return [NSString stringWithFormat:@"<%@: %p; Mach port %#x>", [self class], (void *)self, _name]; }
@end

/* ---- NSPortMessage ----------------------------------------------------------------- */

@implementation NSPortMessage {
    NSPort *_sendPort, *_receivePort;
    NSArray *_components;
    uint32_t _msgid;
}
- (instancetype)initWithSendPort:(NSPort *)sendPort receivePort:(NSPort *)receivePort components:(NSArray *)components {
    if ((self = [super init])) {
        _sendPort = sendPort;
        _receivePort = receivePort;
        _components = [components copy];
    }
    return self;
}
- (NSPort *)sendPort { return _sendPort; }
- (NSPort *)receivePort { return _receivePort; }
- (NSArray *)components { return _components; }
- (uint32_t)msgid { return _msgid; }
- (void)setMsgid:(uint32_t)msgid { _msgid = msgid; }
- (BOOL)sendBeforeDate:(NSDate *)date {
    if (!_sendPort) [NSException raise:NSInvalidSendPortException format:@"%@: no port to send to", self];
    return [_sendPort sendBeforeDate:date msgid:_msgid components:[_components mutableCopy] from:_receivePort reserved:0];
}
@end

/* ---- names ------------------------------------------------------------------------- */

@implementation NSMachBootstrapServer
+ (id)sharedInstance {
    static NSMachBootstrapServer *server;
    static dispatch_once_t once;
    dispatch_once(&once, ^{ server = [NSMachBootstrapServer new]; });
    return server;
}
- (NSPort *)portForName:(NSString *)name { return [self portForName:name host:nil]; }
- (NSPort *)portForName:(NSString *)name host:(NSString *)host {
    if (host.length && ![host isEqualToString:@"localhost"] && ![host isEqualToString:[NSProcessInfo processInfo].hostName]) return nil;
    mach_name found = 0;
    if (!name.length || bootstrap_look_up(bootstrap_port, name.UTF8String, &found) != 0) return nil;
    return [NSMachPort portWithMachPort:found options:NSMachPortDeallocateSendRight];
}
- (BOOL)registerPort:(NSPort *)port name:(NSString *)name {
    if (!name.length || ![port isKindOfClass:[NSMachPort class]]) return NO;
    return bootstrap_register(bootstrap_port, name.UTF8String, [(NSMachPort *)port machPort]) == 0;
}
- (NSPort *)servicePortWithName:(NSString *)name {
    mach_name made = 0;
    if (!name.length || bootstrap_check_in(bootstrap_port, name.UTF8String, &made) != 0) return nil;
    return [NSMachPort portWithMachPort:made options:NSMachPortDeallocateReceiveRight];
}
- (BOOL)removePortForName:(NSString *)name { return NO; } /* a name goes with its port */
@end
