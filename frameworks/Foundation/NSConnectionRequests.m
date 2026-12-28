/* Carrying out what the other side of an NSConnection asks for. */
#import "NSConnectionInternal.h"
#include <pthread.h>

static NSData *exception_frame(NSConnection *c, uint64_t sequence, NSException *e) {
    NSPortCoder *coder = BNBeginFrame(c, FRAME_REPLY);
    [coder _bn_putNumber:sequence];
    [coder _bn_putByte:1];
    [coder _bn_putObject:e.name bycopy:YES byref:NO];
    [coder _bn_putObject:e.reason bycopy:YES byref:NO];
    [coder _bn_putObject:e.userInfo bycopy:YES byref:NO];
    return BNEndFrame(coder);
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
        NSPortCoder *coder = BNBeginFrame(_connection, FRAME_REPLY);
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
        frame = BNEndFrame(coder);
    }
    BNLockConnections();
    _connection->_repliesSent++;
    BNUnlockConnections();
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
    const void *outer = BNCurrentConversation;
    BNCurrentConversation = (__bridge const void *)request->_conversation;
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
    BNCurrentConversation = outer;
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
        NSPortCoder *out = BNBeginFrame(c, FRAME_REPLY);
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
        BNLockConnections();
        c->_repliesSent++;
        BNUnlockConnections();
        [c _bn_send:BNEndFrame(out)];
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
 * a reply). The connections are locked. */
static NSConnection *next_for_loop(NSRunLoop *loop, NSString *mode) {
    NSConnection *best = nil;
    for (NSConnection *c in BNConnections) {
        BNIncoming *m = c->_incoming.firstObject;
        if (!m || (best && best->_incoming.firstObject->order < m->order)) continue;
        if ([c->_loops indexOfObjectIdenticalTo:loop] == NSNotFound) continue;
        if (!mode) {
            if (c->_independent) continue;
        } else if (![c->_modes containsObject:mode] &&
                   !([c->_modes containsObject:NSRunLoopCommonModes] && _bn_runloop_is_common(loop, mode))) {
            continue;
        }
        best = c;
    }
    return best;
}
BNIncoming *BNNextIncoming(NSRunLoop *loop, NSString *mode, NSConnection **from) {
    NSConnection *c = *from = next_for_loop(loop, mode);
    if (!c) return nil;
    BNIncoming *m = c->_incoming.firstObject;
    [c->_incoming removeObjectAtIndex:0];
    return m;
}
void BNHandleIncoming(NSConnection *c, BNIncoming *m) {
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
    if (!BNConnections) return NO;
    NSConnection *c = nil;
    BNLockConnections();
    BNIncoming *m = BNNextIncoming(loop, [mode isEqualToString:NSConnectionReplyMode] ? nil : mode, &c);
    BNUnlockConnections();
    if (!m) return NO;
    BNHandleIncoming(c, m);
    return YES;
}
/* Waits, until a time at most, for something to handle in reply mode. */
void _bn_connections_wait(NSRunLoop *loop, NSDate *limit) {
    struct timespec until = BNDeadlineAfter(limit.timeIntervalSinceNow);
    BNLockConnections();
    while (!next_for_loop(loop, nil) && pthread_cond_timedwait(&BNConnectionsChanged, &BNConnectionsLock, &until) == 0) {}
    BNUnlockConnections();
}
