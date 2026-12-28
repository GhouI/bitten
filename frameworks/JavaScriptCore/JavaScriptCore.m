/* JavaScriptCore without an engine; see JavaScriptCore.h. Programs that
 * script themselves (IINA's plugins) start, and hear from their exception
 * handler that a script cannot run. */
#import <JavaScriptCore/JavaScriptCore.h>
#include <math.h>

@implementation JSVirtualMachine
- (void)addManagedReference:(id)object withOwner:(id)owner {}
- (void)removeManagedReference:(id)object withOwner:(id)owner {}
@end

@implementation JSManagedValue
+ (JSManagedValue *)managedValueWithValue:(JSValue *)value { return [[self alloc] initWithValue:value]; }
+ (JSManagedValue *)managedValueWithValue:(JSValue *)value andOwner:(id)owner { return [[self alloc] initWithValue:value]; }
- (instancetype)initWithValue:(JSValue *)value {
    if ((self = [super init])) _value = value;
    return self;
}
@end

@interface JSContext ()
- (JSValue *)_bn_refuse;
@end

@implementation JSValue {
    id _object; /* nil is undefined, NSNull null; objects made here are mutable dictionaries and arrays */
}
+ (JSValue *)_bn_value:(id)object in:(JSContext *)context {
    JSValue *v = [self new];
    v->_object = object;
    v->_context = context;
    return v;
}
+ (JSValue *)valueWithObject:(id)object inContext:(JSContext *)context {
    if ([object isKindOfClass:[JSValue class]]) return object;
    if ([object isKindOfClass:[JSManagedValue class]]) return [object value];
    return [self _bn_value:object in:context];
}
+ (JSValue *)valueWithBool:(BOOL)value inContext:(JSContext *)context { return [self _bn_value:@(value) in:context]; }
+ (JSValue *)valueWithDouble:(double)value inContext:(JSContext *)context { return [self _bn_value:@(value) in:context]; }
+ (JSValue *)valueWithInt32:(int32_t)value inContext:(JSContext *)context { return [self _bn_value:@(value) in:context]; }
+ (JSValue *)valueWithUInt32:(uint32_t)value inContext:(JSContext *)context { return [self _bn_value:@(value) in:context]; }
+ (JSValue *)valueWithNewObjectInContext:(JSContext *)context { return [self _bn_value:[NSMutableDictionary dictionary] in:context]; }
+ (JSValue *)valueWithNewArrayInContext:(JSContext *)context { return [self _bn_value:[NSMutableArray array] in:context]; }
+ (JSValue *)valueWithNewErrorFromMessage:(NSString *)message inContext:(JSContext *)context {
    return [self _bn_value:[@{@"name" : @"Error", @"message" : message ?: @""} mutableCopy] in:context];
}
+ (JSValue *)valueWithNullInContext:(JSContext *)context { return [self _bn_value:NSNull.null in:context]; }
+ (JSValue *)valueWithUndefinedInContext:(JSContext *)context { return [self _bn_value:nil in:context]; }
+ (JSValue *)valueWithJSValueRef:(JSValueRef)value inContext:(JSContext *)context {
    return value ? (__bridge JSValue *)(const void *)value : nil;
}
- (JSValueRef)JSValueRef { return (__bridge const void *)self; }

- (BOOL)_bn_is:(Class)cls { return [_object isKindOfClass:cls]; }
- (BOOL)isUndefined { return !_object; }
- (BOOL)isNull { return _object == NSNull.null; }
- (BOOL)isBoolean { return [self _bn_is:[NSNumber class]] && CFGetTypeID((__bridge CFTypeRef)_object) == CFBooleanGetTypeID(); }
- (BOOL)isNumber { return [self _bn_is:[NSNumber class]] && !self.isBoolean; }
- (BOOL)isString { return [self _bn_is:[NSString class]]; }
- (BOOL)isArray { return [self _bn_is:[NSArray class]]; }
- (BOOL)isDate { return [self _bn_is:[NSDate class]]; }
- (BOOL)isSymbol { return NO; }
- (BOOL)isObject { return _object && !self.isNull && ![self _bn_is:[NSNumber class]] && !self.isString; }

- (id)toObject {
    if ([self _bn_is:[NSDictionary class]]) return self.toDictionary;
    return self.isArray ? self.toArray : _object;
}
- (id)toObjectOfClass:(Class)expected {
    id o = self.toObject;
    return [o isKindOfClass:expected] ? o : nil;
}
- (BOOL)toBool {
    if ([self _bn_is:[NSNumber class]]) return [_object doubleValue] != 0 && !isnan([_object doubleValue]);
    return self.isString ? [_object length] > 0 : self.isObject;
}
- (double)toDouble {
    if ([self _bn_is:[NSNumber class]]) return [_object doubleValue];
    if (self.isNull) return 0;
    if (self.isDate) return [_object timeIntervalSince1970] * 1000;
    if (!self.isString) return NAN;
    NSString *text = [_object stringByTrimmingCharactersInSet:NSCharacterSet.whitespaceAndNewlineCharacterSet];
    if (!text.length) return 0;
    double number;
    NSScanner *scanner = [NSScanner scannerWithString:text];
    return [scanner scanDouble:&number] && scanner.isAtEnd ? number : NAN;
}
- (uint32_t)toUInt32 {
    double d = trunc(self.toDouble);
    if (!isfinite(d)) return 0;
    d = fmod(d, 4294967296.0);
    return (uint32_t)(int64_t)d;
}
- (int32_t)toInt32 { return (int32_t)self.toUInt32; }
- (NSNumber *)toNumber { return [self _bn_is:[NSNumber class]] ? _object : @(self.toDouble); }
- (NSString *)toString {
    if (!_object) return @"undefined";
    if (self.isNull) return @"null";
    if (self.isString) return _object;
    if (self.isBoolean) return [_object boolValue] ? @"true" : @"false";
    if (self.isNumber) {
        double d = [_object doubleValue];
        if (isnan(d)) return @"NaN";
        return isinf(d) ? (d < 0 ? @"-Infinity" : @"Infinity") : [_object stringValue];
    }
    if (self.isArray) {
        NSMutableArray *parts = [NSMutableArray array];
        for (id one in _object) {
            JSValue *v = [JSValue valueWithObject:one inContext:_context];
            [parts addObject:v.isNull || v.isUndefined ? @"" : v.toString];
        }
        return [parts componentsJoinedByString:@","];
    }
    if ([self _bn_is:[NSDictionary class]]) {
        id message = _object[@"message"], name = _object[@"name"];
        return message && name ? [NSString stringWithFormat:@"%@: %@", name, message] : @"[object Object]";
    }
    return [_object description];
}
- (NSString *)description { return self.toString; }
- (NSDate *)toDate { return self.isDate ? _object : [NSDate dateWithTimeIntervalSince1970:self.toDouble / 1000]; }
static id plain(id value) { return [value isKindOfClass:[JSValue class]] ? [value toObject] ?: NSNull.null : value; }
- (NSArray *)toArray {
    if (!self.isArray) return nil;
    NSMutableArray *out = [NSMutableArray array];
    for (id one in _object) [out addObject:plain(one)];
    return out;
}
- (NSDictionary *)toDictionary {
    if (![self _bn_is:[NSDictionary class]]) return nil;
    NSMutableDictionary *out = [NSMutableDictionary dictionary];
    for (id key in _object) out[key] = plain(_object[key]);
    return out;
}
- (BOOL)isEqualToObject:(id)value {
    id other = [JSValue valueWithObject:value inContext:_context].toObject, mine = self.toObject;
    return mine == other || [mine isEqual:other];
}
- (BOOL)isEqualWithTypeCoercionToObject:(id)value {
    JSValue *other = [JSValue valueWithObject:value inContext:_context];
    if ([self isEqualToObject:other]) return YES;
    BOOL none = self.isNull || self.isUndefined, otherNone = other.isNull || other.isUndefined;
    return none || otherNone ? none && otherNone : !self.isObject && !other.isObject && self.toDouble == other.toDouble;
}

- (JSValue *)callWithArguments:(NSArray *)arguments { return [_context _bn_refuse]; }
- (JSValue *)constructWithArguments:(NSArray *)arguments { return [_context _bn_refuse]; }
- (JSValue *)invokeMethod:(NSString *)method withArguments:(NSArray *)arguments { return [_context _bn_refuse]; }

- (JSValue *)valueForProperty:(id)property {
    if ([property isKindOfClass:[JSValue class]]) property = [property toString];
    id found = nil;
    if ([self _bn_is:[NSDictionary class]]) found = _object[property];
    else if ([property isEqual:@"length"] && (self.isArray || self.isString)) found = @(self.isArray ? [_object count] : [_object length]);
    return [JSValue valueWithObject:found inContext:_context];
}
- (void)setValue:(id)value forProperty:(id)property {
    if ([property isKindOfClass:[JSValue class]]) property = [property toString];
    if ([self _bn_is:[NSMutableDictionary class]] && property) _object[property] = value ?: [JSValue valueWithUndefinedInContext:_context];
}
- (BOOL)hasProperty:(id)property { return [self _bn_is:[NSDictionary class]] && _object[property] != nil; }
- (BOOL)deleteProperty:(id)property {
    if ([self _bn_is:[NSMutableDictionary class]]) [_object removeObjectForKey:property];
    return YES;
}
- (JSValue *)valueAtIndex:(NSUInteger)index {
    if (!self.isArray) return [self valueForProperty:@(index).stringValue];
    return [JSValue valueWithObject:index < [_object count] ? _object[index] : nil inContext:_context];
}
- (void)setValue:(id)value atIndex:(NSUInteger)index {
    if (![self _bn_is:[NSMutableArray class]]) {
        [self setValue:value forProperty:@(index).stringValue];
        return;
    }
    while ([_object count] <= index) [_object addObject:[JSValue valueWithUndefinedInContext:_context]];
    _object[index] = value ?: [JSValue valueWithUndefinedInContext:_context];
}
- (JSValue *)objectForKeyedSubscript:(id)key { return [self valueForProperty:key]; }
- (JSValue *)objectAtIndexedSubscript:(NSUInteger)index { return [self valueAtIndex:index]; }
- (void)setObject:(id)object forKeyedSubscript:(id)key { [self setValue:object forProperty:key]; }
- (void)setObject:(id)object atIndexedSubscript:(NSUInteger)index { [self setValue:object atIndex:index]; }
@end

@implementation JSContext {
    NSMutableDictionary *_globals;
}
- (instancetype)init { return [self initWithVirtualMachine:[JSVirtualMachine new]]; }
- (instancetype)initWithVirtualMachine:(JSVirtualMachine *)machine {
    if ((self = [super init])) {
        _virtualMachine = machine;
        _globals = [NSMutableDictionary dictionary];
    }
    return self;
}
+ (JSContext *)currentContext { return nil; } /* no script ever calls back */
+ (JSValue *)currentCallee { return nil; }
+ (JSValue *)currentThis { return nil; }
+ (NSArray *)currentArguments { return nil; }
- (JSValue *)globalObject { return [JSValue valueWithObject:_globals inContext:self]; }
- (JSGlobalContextRef)JSGlobalContextRef { return (__bridge void *)self; }
- (JSValue *)_bn_refuse {
    JSValue *why = [JSValue valueWithNewErrorFromMessage:@"bitten has no JavaScript engine, so this script does not run" inContext:self];
    if (_exceptionHandler) _exceptionHandler(self, why);
    else self.exception = why;
    return [JSValue valueWithUndefinedInContext:self];
}
- (JSValue *)evaluateScript:(NSString *)script { return [self evaluateScript:script withSourceURL:nil]; }
- (JSValue *)evaluateScript:(NSString *)script withSourceURL:(NSURL *)url { return [self _bn_refuse]; }
- (JSValue *)objectForKeyedSubscript:(id)key { return [self.globalObject valueForProperty:key]; }
- (void)setObject:(id)object forKeyedSubscript:(id<NSCopying>)key { [self.globalObject setValue:object forProperty:key]; }
@end

JSObjectRef JSObjectMakeTypedArrayWithBytesNoCopy(JSContextRef context, JSTypedArrayType type, void *bytes, size_t length,
                                                  JSTypedArrayBytesDeallocator release, void *info, JSValueRef *exception) {
    if (release) release(bytes, info);
    return NULL;
}
