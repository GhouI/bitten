#import "FoundationInternal.h"

void BNRaise(const char *name, const char *format, ...) {
    char message[1024];
    va_list ap;
    va_start(ap, format);
    vsnprintf(message, sizeof message, format, ap);
    va_end(ap);
    NSString *reason = [NSString stringWithUTF8String:message];
    @throw [NSException exceptionWithName:[NSString stringWithUTF8String:name] reason:reason userInfo:nil];
}

NSString *BNDescribe(id object) {
    if (!object) return @"(null)";
    NSString *d = [object description];
    return d ? d : @"(null)";
}

static void unrecognized(id self, SEL selector) {
    BOOL isClass = object_isClass(self);
    [NSException raise:NSInvalidArgumentException format:@"%c[%s %s]: unrecognized selector sent to %s %p", isClass ? '+' : '-',
                       isClass ? class_getName((Class)self) : object_getClassName(self), sel_getName(selector),
                       isClass ? "class" : "instance", self];
}

/* NSObject and NSProxy live in the Objective-C runtime; Foundation adds
 * the description methods that need NSString, and the exception for a
 * message no one understands. */
@interface NSObject (FoundationAdditions)
@end
@implementation NSObject (FoundationAdditions)
- (void)doesNotRecognizeSelector:(SEL)selector { unrecognized(self, selector); }
+ (void)doesNotRecognizeSelector:(SEL)selector { unrecognized(self, selector); }
- (NSString *)description {
    return [NSString stringWithFormat:@"<%s: %p>", object_getClassName(self), self];
}
- (NSString *)debugDescription {
    return [self description];
}
+ (NSString *)description {
    return [NSString stringWithUTF8String:class_getName(self)];
}
+ (NSString *)debugDescription {
    return [self description];
}
@end

@interface NSProxy (FoundationAdditions)
@end
@implementation NSProxy (FoundationAdditions)
- (void)doesNotRecognizeSelector:(SEL)selector { unrecognized(self, selector); }
+ (void)doesNotRecognizeSelector:(SEL)selector { unrecognized(self, selector); }
- (NSString *)description {
    return [NSString stringWithFormat:@"<%s: %p>", object_getClassName(self), self];
}
- (NSString *)debugDescription {
    return [self description];
}
+ (NSString *)description {
    return [NSString stringWithUTF8String:class_getName(self)];
}
+ (NSString *)debugDescription {
    return [self description];
}
@end

extern void *malloc_default_zone(void);
void *NSDefaultMallocZone(void) { return malloc_default_zone(); }

NSString *NSStringFromClass(Class cls) { return cls ? [NSString stringWithUTF8String:class_getName(cls)] : nil; }
NSString *NSStringFromSelector(SEL sel) { return sel ? [NSString stringWithUTF8String:sel_getName(sel)] : nil; }
NSString *NSStringFromProtocol(Protocol *proto) {
    const char *name = proto ? protocol_getName(proto) : NULL;
    return name ? [NSString stringWithUTF8String:name] : nil;
}
Protocol *NSProtocolFromString(NSString *name) {
    if (!name.length) return nil;
    const char *u = name.UTF8String;
    return u ? objc_getProtocol(u) : nil;
}
Class NSClassFromString(NSString *name) { return name ? objc_getClass(name.UTF8String) : Nil; }
SEL NSSelectorFromString(NSString *name) { return name ? sel_registerName(name.UTF8String) : NULL; }

/* The bridged classes (NSNull, NSString, NSArray, ...) are created by
 * CoreFoundation so that CF objects can be instances of them; Foundation
 * supplies their methods as categories. */
@implementation NSNull (Foundation)
+ (NSNull *)null { return (__bridge NSNull *)kCFNull; }
/* There is one NSNull: NSNull() and [[NSNull alloc] init] give it too (code
 * compares against it by identity). */
+ (instancetype)allocWithZone:(NSZone *)zone { return (__bridge NSNull *)kCFNull; }
+ (instancetype)alloc { return (__bridge NSNull *)kCFNull; }
- (instancetype)init { return (__bridge NSNull *)kCFNull; }
+ (instancetype)new { return (__bridge NSNull *)kCFNull; }
- (id)copyWithZone:(NSZone *)zone { return self; }
- (NSString *)description { return @"<null>"; }
@end

@implementation NSAutoreleasePool {
    void *_token;
}
- (instancetype)init {
    if ((self = [super init])) _token = objc_autoreleasePoolPush();
    return self;
}
- (void)drain {
    if (_token) objc_autoreleasePoolPop(_token);
    _token = NULL;
}
- (void)dealloc { [self drain]; }
@end

/* NSComparisonMethods: comparisons by -isEqual: and -compare:. */
@implementation NSObject (NSComparisonMethods)
- (BOOL)isEqualTo:(id)object { return [self isEqual:object]; }
- (BOOL)isNotEqualTo:(id)object { return ![self isEqual:object]; }
- (NSComparisonResult)_bn_compare:(id)object {
    if (![self respondsToSelector:@selector(compare:)]) return NSOrderedSame;
    return ((NSComparisonResult(*)(id, SEL, id))objc_msgSend)(self, @selector(compare:), object);
}
- (BOOL)isLessThanOrEqualTo:(id)object { return [self _bn_compare:object] != NSOrderedDescending; }
- (BOOL)isLessThan:(id)object { return [self _bn_compare:object] == NSOrderedAscending; }
- (BOOL)isGreaterThanOrEqualTo:(id)object { return [self _bn_compare:object] != NSOrderedAscending; }
- (BOOL)isGreaterThan:(id)object { return [self _bn_compare:object] == NSOrderedDescending; }
- (BOOL)doesContain:(id)object {
    if ([self respondsToSelector:@selector(containsObject:)])
        return ((BOOL(*)(id, SEL, id))objc_msgSend)(self, @selector(containsObject:), object);
    return NO;
}
- (BOOL)isLike:(NSString *)object { return [self isEqual:object]; }
- (BOOL)isCaseInsensitiveLike:(NSString *)object {
    if (![self isKindOfClass:[NSString class]] || ![object isKindOfClass:[NSString class]]) return NO;
    return [(NSString *)self caseInsensitiveCompare:object] == NSOrderedSame;
}
@end
