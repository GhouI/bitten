/* NSDistantObject, which stands for an object of another process, and
 * NSProtocolChecker. */
#import "NSConnectionInternal.h"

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
