/* Key-value coding (valueForKey: / setValue:forKey: through accessors) and
 * key-value observing: observers registered on an object are told about
 * changes announced with -willChangeValueForKey: / -didChangeValueForKey:.
 * Classes are not rewritten to announce changes from their setters
 * automatically; Foundation classes whose values observers care about
 * (NSUserDefaults) announce their own. Key paths are observed as a whole. */
#include <pthread.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#import "FoundationInternal.h"

NSKeyValueChangeKey const NSKeyValueChangeKindKey = @"kind";
NSKeyValueChangeKey const NSKeyValueChangeNewKey = @"new";
NSKeyValueChangeKey const NSKeyValueChangeOldKey = @"old";
NSKeyValueChangeKey const NSKeyValueChangeIndexesKey = @"indexes";
NSKeyValueChangeKey const NSKeyValueChangeNotificationIsPriorKey = @"notificationIsPrior";

@interface BNObserverEntry : NSObject {
  @public
    __weak id observer;
    NSString *keyPath;
    NSKeyValueObservingOptions options;
    void *context;
}
@end
@implementation BNObserverEntry
@end

/* Per observed object: its observers and the old values of changes in progress. */
@interface BNObservationInfo : NSObject {
  @public
    NSMutableArray<BNObserverEntry *> *entries;
    NSMutableDictionary<NSString *, id> *pendingOld;
}
@end
@implementation BNObservationInfo
@end

static const char kInfoKey;
static pthread_mutex_t kvo_lock = PTHREAD_MUTEX_INITIALIZER;
static BOOL kvo_setter_notifies(id self, SEL sel);

static BNObservationInfo *info_of(id object, BOOL create) {
    pthread_mutex_lock(&kvo_lock);
    BNObservationInfo *info = objc_getAssociatedObject(object, &kInfoKey);
    if (!info && create) {
        info = [BNObservationInfo new];
        info->entries = [NSMutableArray array];
        info->pendingOld = [NSMutableDictionary dictionary];
        objc_setAssociatedObject(object, &kInfoKey, info, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    }
    pthread_mutex_unlock(&kvo_lock);
    return info;
}

static NSArray<BNObserverEntry *> *entries_for(id object, NSString *key) {
    BNObservationInfo *info = info_of(object, NO);
    if (!info) return @[];
    NSMutableArray *out = [NSMutableArray array];
    @synchronized(info) {
        for (BNObserverEntry *e in info->entries)
            if (e->observer && [e->keyPath isEqualToString:key]) [out addObject:e];
    }
    return out;
}

static void notify(id object, BNObserverEntry *e, NSDictionary *change) {
    id observer = e->observer;
    if (!observer) return;
    [observer observeValueForKeyPath:e->keyPath ofObject:object change:change context:e->context];
}

/* Structs and other values without a case of their own (CGRect, NSRange,
 * short integers) go through an invocation, boxed in an NSValue. */
static id kvc_get_boxed(id self, SEL sel) {
    NSMethodSignature *sig = [self methodSignatureForSelector:sel];
    if (!sig) return nil;
    NSInvocation *inv = [NSInvocation invocationWithMethodSignature:sig];
    inv.selector = sel;
    NSUInteger size = sig.methodReturnLength;
    void *buf = calloc(1, size ? size : 1);
    [inv invokeWithTarget:self];
    [inv getReturnValue:buf];
    const char *t = sig.methodReturnType;
    id v;
    switch (*t) {
    case 's': v = @(*(short *)buf); break;
    case 'S': v = @(*(unsigned short *)buf); break;
    case 'C': v = @(*(unsigned char *)buf); break;
    default: v = [NSValue valueWithBytes:buf objCType:t]; break;
    }
    free(buf);
    return v;
}
static void kvc_set_boxed(id self, SEL sel, id value) {
    NSMethodSignature *sig = [self methodSignatureForSelector:sel];
    if (!sig || sig.numberOfArguments < 3) return;
    const char *t = [sig getArgumentTypeAtIndex:2];
    NSUInteger size = 0;
    NSGetSizeAndAlignment(t, &size, NULL);
    void *buf = calloc(1, size ? size : 1);
    switch (*t) {
    case 's': *(short *)buf = [value shortValue]; break;
    case 'S': *(unsigned short *)buf = [value unsignedShortValue]; break;
    case 'C': *(unsigned char *)buf = (unsigned char)[value unsignedIntValue]; break;
    default:
        /* nil for a struct sets it to zero, as setNilValueForKey: would */
        if ([value isKindOfClass:[NSValue class]]) [(NSValue *)value getValue:buf size:size];
        break;
    }
    NSInvocation *inv = [NSInvocation invocationWithMethodSignature:sig];
    inv.selector = sel;
    [inv setArgument:buf atIndex:2];
    [inv invokeWithTarget:self];
    free(buf);
}


/* How a class reads a key, found once per class and key: the getter (key,
 * isKey, getKey) and its return type, or else an object ivar (_key, key).
 * valueForKey: is called while drawing; deriving selector names and
 * searching for them on every call made strings each time. */
@interface BNKVCGetter : NSObject {
  @public
    SEL sel;      /* NULL: no getter */
    char ret;
    Ivar ivar;    /* when there is no getter */
}
@end
@implementation BNKVCGetter
@end
static BNKVCGetter *kvc_getter(Class cls, NSString *key) {
    static CFMutableDictionaryRef byClass;   /* Class -> {key -> getter} */
    static pthread_mutex_t lock = PTHREAD_MUTEX_INITIALIZER;
    pthread_mutex_lock(&lock);
    if (!byClass) byClass = CFDictionaryCreateMutable(NULL, 0, NULL, &kCFTypeDictionaryValueCallBacks);
    NSMutableDictionary *keys = (__bridge NSMutableDictionary *)CFDictionaryGetValue(byClass, (__bridge void *)cls);
    BNKVCGetter *g = keys[key];
    pthread_mutex_unlock(&lock);
    if (g) return g;
    g = [BNKVCGetter new];
    NSString *cap = key.length ? [[[key substringToIndex:1] uppercaseString] stringByAppendingString:[key substringFromIndex:1]] : key;
    for (NSString *name in @[ [@"get" stringByAppendingString:cap], key, [@"is" stringByAppendingString:cap],
                              [@"_get" stringByAppendingString:cap], [@"_" stringByAppendingString:key] ]) {
        SEL sel = NSSelectorFromString(name);
        if (!class_respondsToSelector(cls, sel)) continue;
        const char *types = method_getTypeEncoding(class_getInstanceMethod(cls, sel));
        g->sel = sel;
        g->ret = types ? types[0] : '@';
        break;
    }
    if (!g->sel) {
        for (NSString *name in @[ [@"_" stringByAppendingString:key],
                                  [@"_is" stringByAppendingString:cap],
                                  key,
                                  [@"is" stringByAppendingString:cap] ]) {
            Ivar iv = class_getInstanceVariable(cls, name.UTF8String);
            const char *t = iv ? ivar_getTypeEncoding(iv) : NULL;
            if (t && (t[0] == '@' || t[0] == '#' || t[0] == 'c' || t[0] == 'B' ||
                      t[0] == 's' || t[0] == 'S' || t[0] == 'i' || t[0] == 'I' ||
                      t[0] == 'q' || t[0] == 'Q' || t[0] == 'l' || t[0] == 'L' ||
                      t[0] == 'f' || t[0] == 'd')) {
                g->ivar = iv;
                g->ret = t[0];
                break;
            }
        }
    }
    pthread_mutex_lock(&lock);
    keys = (__bridge NSMutableDictionary *)CFDictionaryGetValue(byClass, (__bridge void *)cls);
    if (!keys) {
        keys = [NSMutableDictionary dictionary];
        CFDictionarySetValue(byClass, (__bridge void *)cls, (__bridge void *)keys);
    }
    keys[[key copy]] = g;
    pthread_mutex_unlock(&lock);
    return g;
}
@implementation NSObject (BittenKeyValueCoding)
- (id)valueForKey:(NSString *)key {
    if (!key) return nil;
    BNKVCGetter *g = kvc_getter(object_getClass(self), key);
    if (g->sel) {
        SEL sel = g->sel;
        switch (g->ret) {
        case '@': case '#': return ((id(*)(id, SEL))objc_msgSend)(self, sel);
        case 'c': case 'B': return @(((BOOL(*)(id, SEL))objc_msgSend)(self, sel));
        case 'i': return @(((int(*)(id, SEL))objc_msgSend)(self, sel));
        case 'I': return @(((unsigned(*)(id, SEL))objc_msgSend)(self, sel));
        case 'q': case 'l': return @(((long long(*)(id, SEL))objc_msgSend)(self, sel));
        case 'Q': case 'L': return @(((unsigned long long(*)(id, SEL))objc_msgSend)(self, sel));
        case 'd': return @(((double(*)(id, SEL))objc_msgSend)(self, sel));
        case 'f': return @(((float(*)(id, SEL))objc_msgSend)(self, sel));
        case 'v': return nil;
        default: return kvc_get_boxed(self, sel);
        }
    }
    if (g->ivar) {
        if (g->ret == '@' || g->ret == '#') return object_getIvar(self, g->ivar);
        char *p = (char *)(__bridge void *)self + ivar_getOffset(g->ivar);
        switch (g->ret) {
        case 'c': case 'B': return @(*(BOOL *)p);
        case 's': return @(*(short *)p);
        case 'S': return @(*(unsigned short *)p);
        case 'i': return @(*(int *)p);
        case 'I': return @(*(unsigned int *)p);
        case 'q': case 'l': return @(*(long long *)p);
        case 'Q': case 'L': return @(*(unsigned long long *)p);
        case 'f': return @(*(float *)p);
        case 'd': return @(*(double *)p);
        default: return nil;
        }
    }
    return [self valueForUndefinedKey:key];
}
- (id)valueForUndefinedKey:(NSString *)key {
    BNRaise("NSUnknownKeyException", "[%s valueForUndefinedKey:]: this class is not key value coding-compliant for the key %s.",
            object_getClassName(self), key.UTF8String);
}
- (id)valueForKeyPath:(NSString *)keyPath {
    /* What the first key gives has the rest: a collection takes an operator with its path. */
    NSRange dot = [keyPath rangeOfString:@"."];
    if (!dot.length) return [self valueForKey:keyPath];
    return [[self valueForKey:[keyPath substringToIndex:dot.location]] valueForKeyPath:[keyPath substringFromIndex:NSMaxRange(dot)]];
}
+ (BOOL)accessInstanceVariablesDirectly { return YES; }
- (void)setValue:(id)value forKey:(NSString *)key {
    NSString *cap = key.length ? [[[key substringToIndex:1] uppercaseString] stringByAppendingString:[key substringFromIndex:1]] : key;
    SEL sel = NULL;
    for (NSString *cand in @[ [NSString stringWithFormat:@"set%@:", cap],
                              [NSString stringWithFormat:@"_set%@:", cap],
                              [NSString stringWithFormat:@"setIs%@:", cap] ]) {
        SEL s = NSSelectorFromString(cand);
        if ([self respondsToSelector:s]) { sel = s; break; }
    }
    if (sel) {
        const char *types = method_getTypeEncoding(class_getInstanceMethod(object_getClass(self), sel));
        /* types: v24@0:8X16 — find the argument's type after the second ':' */
        const char *arg = types ? strchr(types, ':') : NULL;
        while (arg && *arg && (*arg == ':' || (*arg >= '0' && *arg <= '9'))) arg++;
        char t = arg && *arg ? *arg : '@';
        /* (a notifying setter of ours tells observers itself) */
        BOOL notify = !kvo_setter_notifies(self, sel);
        if (notify) [self willChangeValueForKey:key];
        switch (t) {
        case 'c': case 'B': ((void (*)(id, SEL, BOOL))objc_msgSend)(self, sel, [value boolValue]); break;
        case 'i': ((void (*)(id, SEL, int))objc_msgSend)(self, sel, [value intValue]); break;
        case 'q': case 'l': ((void (*)(id, SEL, long long))objc_msgSend)(self, sel, [value longLongValue]); break;
        case 'Q': case 'L': ((void (*)(id, SEL, unsigned long long))objc_msgSend)(self, sel, [value unsignedLongLongValue]); break;
        case 'd': ((void (*)(id, SEL, double))objc_msgSend)(self, sel, [value doubleValue]); break;
        case 'f': ((void (*)(id, SEL, float))objc_msgSend)(self, sel, [value floatValue]); break;
        case '@': case '#': ((void (*)(id, SEL, id))objc_msgSend)(self, sel, value); break;
        default: kvc_set_boxed(self, sel, value); break;
        }
        if (notify) [self didChangeValueForKey:key];
        return;
    }
    if ([[self class] accessInstanceVariablesDirectly]) {
        Class cls = object_getClass(self);
        for (NSString *name in @[ [@"_" stringByAppendingString:key],
                                  [@"_is" stringByAppendingString:cap],
                                  key,
                                  [@"is" stringByAppendingString:cap] ]) {
            Ivar iv = class_getInstanceVariable(cls, name.UTF8String);
            if (!iv) continue;
            const char *enc = ivar_getTypeEncoding(iv);
            char t = enc ? enc[0] : '@';
            [self willChangeValueForKey:key];
            if (t == '@' || t == '#') {
                object_setIvar(self, iv, value);
            } else {
                char *p = (char *)(__bridge void *)self + ivar_getOffset(iv);
                switch (t) {
                case 'c': case 'B': *(BOOL *)p = [value boolValue]; break;
                case 's': *(short *)p = [value shortValue]; break;
                case 'S': *(unsigned short *)p = [value unsignedShortValue]; break;
                case 'i': *(int *)p = [value intValue]; break;
                case 'I': *(unsigned int *)p = [value unsignedIntValue]; break;
                case 'q': case 'l': *(long long *)p = [value longLongValue]; break;
                case 'Q': case 'L': *(unsigned long long *)p = [value unsignedLongLongValue]; break;
                case 'f': *(float *)p = [value floatValue]; break;
                case 'd': *(double *)p = [value doubleValue]; break;
                default: break;
                }
            }
            [self didChangeValueForKey:key];
            return;
        }
    }
    [self setValue:value forUndefinedKey:key];
}
- (void)setValue:(id)value forUndefinedKey:(NSString *)key {
    BNRaise("NSUnknownKeyException", "[%s setValue:forUndefinedKey:]: this class is not key value coding-compliant for the key %s.",
            object_getClassName(self), key.UTF8String);
}
- (void)setValue:(id)value forKeyPath:(NSString *)keyPath {
    NSArray *parts = [keyPath componentsSeparatedByString:@"."];
    id target = self;
    for (NSUInteger i = 0; i + 1 < parts.count; i++) target = [target valueForKey:parts[i]];
    [target setValue:value forKey:parts.lastObject];
}
- (NSDictionary<NSString *, id> *)dictionaryWithValuesForKeys:(NSArray<NSString *> *)keys {
    NSMutableDictionary *values = [NSMutableDictionary dictionary];
    for (NSString *key in keys) values[key] = [self valueForKey:key] ?: [NSNull null];
    return values;
}
- (void)setValuesForKeysWithDictionary:(NSDictionary<NSString *, id> *)values {
    for (NSString *key in values) [self setValue:values[key] == [NSNull null] ? nil : values[key] forKey:key];
}
@end


/* ---- automatic notification ----
 * As in Foundation, the first observer of a key with a setter turns the
 * object into an instance of a subclass made for its class
 * (NSKVONotifying_<Class>) whose setter for that key sends
 * willChangeValueForKey: and didChangeValueForKey: around the original
 * one; -class still answers the original class. Swift @objc dynamic
 * properties have Objective-C setters, so they notify the same way. */
static CFMutableDictionaryRef kvo_subclass_of;   /* original class -> notifying subclass */
static CFMutableDictionaryRef kvo_original_of;   /* notifying subclass -> original class */
static CFMutableDictionaryRef kvo_key_of;        /* setter selector -> key (retained) */

static Class kvo_original(Class c) {
    pthread_mutex_lock(&kvo_lock);
    Class o = kvo_original_of ? (__bridge Class)CFDictionaryGetValue(kvo_original_of, (__bridge void *)c) : Nil;
    pthread_mutex_unlock(&kvo_lock);
    return o ?: c;
}
static NSString *kvo_key(SEL sel) {
    pthread_mutex_lock(&kvo_lock);
    NSString *k = (__bridge NSString *)CFDictionaryGetValue(kvo_key_of, sel);
    pthread_mutex_unlock(&kvo_lock);
    return k;
}
static IMP kvo_original_setter(id self, SEL sel) {
    return method_getImplementation(class_getInstanceMethod(kvo_original(object_getClass(self)), sel));
}
#define KVO_SETTER(name, T)                                                    \
    static void name(id self, SEL _cmd, T v) {                                 \
        NSString *key = kvo_key(_cmd);                                         \
        [self willChangeValueForKey:key];                                      \
        ((void (*)(id, SEL, T))kvo_original_setter(self, _cmd))(self, _cmd, v); \
        [self didChangeValueForKey:key];                                       \
    }
typedef struct { double a, b; } KVOPair;          /* CGPoint, CGSize, NSRange as doubles */
typedef struct { double a, b, c, d; } KVOQuad;    /* CGRect */
KVO_SETTER(kvo_set_word, uintptr_t)
KVO_SETTER(kvo_set_float, float)
KVO_SETTER(kvo_set_double, double)
KVO_SETTER(kvo_set_pair, KVOPair)
KVO_SETTER(kvo_set_quad, KVOQuad)
static Class kvo_class_method(id self, SEL _cmd) { return kvo_original(object_getClass(self)); }

static IMP kvo_setter_for_type(const char *t) {
    if (!t) return NULL;
    while (*t == 'r' || *t == 'n' || *t == 'N' || *t == 'o' || *t == 'O' || *t == 'R' || *t == 'V') t++;   /* qualifiers */
    switch (*t) {
    case 'c': case 'C': case 's': case 'S': case 'i': case 'I': case 'l': case 'L': case 'q': case 'Q': case 'B':
    case '@': case '#': case ':': case '*': case '^':
        return (IMP)kvo_set_word;
    case 'f': return (IMP)kvo_set_float;
    case 'd': return (IMP)kvo_set_double;
    case '{':
        if (!strncmp(t, "{CGPoint=dd}", 12) || !strncmp(t, "{CGSize=dd}", 11)) return (IMP)kvo_set_pair;
        if (!strncmp(t, "{CGRect={CGPoint=dd}{CGSize=dd}}", 32)) return (IMP)kvo_set_quad;
        return NULL;
    default: return NULL;
    }
}
static SEL setter_for_key(NSString *key) {
    if (!key.length) return NULL;
    NSString *cap = [[[key substringToIndex:1] uppercaseString] stringByAppendingString:[key substringFromIndex:1]];
    return NSSelectorFromString([NSString stringWithFormat:@"set%@:", cap]);
}
/* Whether `self`'s setter `sel` already notifies (it is one of ours). */
static BOOL kvo_setter_notifies(id self, SEL sel) {
    Class c = object_getClass(self);
    if (kvo_original(c) == c) return NO;
    IMP imp = method_getImplementation(class_getInstanceMethod(c, sel));
    return imp == (IMP)kvo_set_word || imp == (IMP)kvo_set_float || imp == (IMP)kvo_set_double ||
           imp == (IMP)kvo_set_pair || imp == (IMP)kvo_set_quad;
}
static void kvo_install(id object, NSString *key) {
    Class current = object_getClass(object), original = kvo_original(current);
    if (![original automaticallyNotifiesObserversForKey:key]) return;
    SEL sel = setter_for_key(key);
    Method m = sel ? class_getInstanceMethod(current, sel) : NULL;
    if (!m) return;
    char *arg = method_copyArgumentType(m, 2);
    IMP setter = kvo_setter_for_type(arg);
    free(arg);
    if (!setter) return;
    pthread_mutex_lock(&kvo_lock);
    if (!kvo_subclass_of) {
        kvo_subclass_of = CFDictionaryCreateMutable(NULL, 0, NULL, NULL);
        kvo_original_of = CFDictionaryCreateMutable(NULL, 0, NULL, NULL);
        kvo_key_of = CFDictionaryCreateMutable(NULL, 0, NULL, &kCFTypeDictionaryValueCallBacks);
    }
    Class sub = (__bridge Class)CFDictionaryGetValue(kvo_subclass_of, (__bridge void *)original);
    if (!sub) {
        char name[512];
        snprintf(name, sizeof name, "NSKVONotifying_%s", class_getName(original));
        sub = objc_allocateClassPair(original, name, 0);
        if (sub) {
            class_addMethod(sub, @selector(class), (IMP)kvo_class_method, "#16@0:8");
            objc_registerClassPair(sub);
            CFDictionarySetValue(kvo_subclass_of, (__bridge void *)original, (__bridge void *)sub);
            CFDictionarySetValue(kvo_original_of, (__bridge void *)sub, (__bridge void *)original);
        }
    }
    if (sub) {
        Method own = class_getInstanceMethod(sub, sel);
        if (!own || method_getImplementation(own) != setter) class_addMethod(sub, sel, setter, method_getTypeEncoding(m));
        if (!CFDictionaryContainsKey(kvo_key_of, sel)) CFDictionarySetValue(kvo_key_of, sel, (__bridge void *)[key copy]);
        if (object_getClass(object) == original) object_setClass(object, sub);
    }
    pthread_mutex_unlock(&kvo_lock);
}

/* ---- key paths ----
 * An observer of "a.b.c" hears of changes to a, and through whatever a is
 * now, of b.c: a link observes "a" on the object and "b.c" on its value,
 * moving to the new value when a changes, and tells the observer of each
 * change as one of the whole path. */
@interface BNKVOPathLink : NSObject {
  @public
    __unsafe_unretained id object;    /* the observed object (it removes the link before it goes) */
    __weak id observer;
    NSString *path, *first, *rest;
    NSKeyValueObservingOptions options;
    void *context;
    __weak id child;                   /* what `first` is now, observed for `rest` */
    id pendingOld;
}
@end
@implementation BNKVOPathLink
- (void)attach {
    id c = [object valueForKey:first];
    child = c;
    if (c) [c addObserver:self forKeyPath:rest options:options & ~NSKeyValueObservingOptionInitial context:NULL];
}
- (void)detach {
    id c = child;
    child = nil;
    if (c) [c removeObserver:self forKeyPath:rest context:NULL];
}
- (void)dealloc {
    [self detach];
}
- (void)observeValueForKeyPath:(NSString *)keyPath ofObject:(id)o change:(NSDictionary *)change context:(void *)ctx {
    id target = observer;
    if (!target) return;
    if (o == child) {   /* a change further down the path */
        [target observeValueForKeyPath:path ofObject:object change:change context:context];
        return;
    }
    /* `first` itself changed: before, note the old value; after, move to the new one */
    BOOL prior = [change[NSKeyValueChangeNotificationIsPriorKey] boolValue];
    NSMutableDictionary *out = [NSMutableDictionary dictionaryWithObject:@(NSKeyValueChangeSetting) forKey:NSKeyValueChangeKindKey];
    if (prior) {
        pendingOld = [object valueForKeyPath:path] ?: [NSNull null];
        if (options & NSKeyValueObservingOptionPrior) {
            out[NSKeyValueChangeNotificationIsPriorKey] = @YES;
            if (options & NSKeyValueObservingOptionOld) out[NSKeyValueChangeOldKey] = pendingOld;
            [target observeValueForKeyPath:path ofObject:object change:out context:context];
        }
        return;
    }
    [self detach];
    [self attach];
    if (options & NSKeyValueObservingOptionOld) out[NSKeyValueChangeOldKey] = pendingOld ?: [NSNull null];
    if (options & NSKeyValueObservingOptionNew) out[NSKeyValueChangeNewKey] = [object valueForKeyPath:path] ?: [NSNull null];
    pendingOld = nil;
    [target observeValueForKeyPath:path ofObject:object change:out context:context];
}
@end
static const char kLinksKey;

@implementation NSObject (BittenKeyValueObserving)

- (void)addObserver:(NSObject *)observer forKeyPath:(NSString *)keyPath options:(NSKeyValueObservingOptions)options
            context:(void *)context {
    static int debug = -1;
    if (debug < 0) debug = getenv("BITTEN_KVO_DEBUG") != NULL;
    if (debug) fprintf(stderr, "bitten: kvo %s observes %s.%s (options %lu)\n", object_getClassName(observer),
                       object_getClassName(self), keyPath.UTF8String, (unsigned long)options);
    NSRange dot = [keyPath rangeOfString:@"."];
    if (dot.location != NSNotFound) {
        BNKVOPathLink *l = [BNKVOPathLink new];
        l->object = self;
        l->observer = observer;
        l->path = [keyPath copy];
        l->first = [keyPath substringToIndex:dot.location];
        l->rest = [keyPath substringFromIndex:dot.location + 1];
        l->options = options;
        l->context = context;
        pthread_mutex_lock(&kvo_lock);
        NSMutableArray *links = objc_getAssociatedObject(self, &kLinksKey);
        if (!links) {
            links = [NSMutableArray array];
            objc_setAssociatedObject(self, &kLinksKey, links, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
        }
        pthread_mutex_unlock(&kvo_lock);
        @synchronized(links) { [links addObject:l]; }
        [self addObserver:l forKeyPath:l->first options:NSKeyValueObservingOptionPrior context:NULL];
        [l attach];
        if (options & NSKeyValueObservingOptionInitial) {
            NSMutableDictionary *change = [NSMutableDictionary dictionaryWithObject:@(NSKeyValueChangeSetting) forKey:NSKeyValueChangeKindKey];
            if (options & NSKeyValueObservingOptionNew) change[NSKeyValueChangeNewKey] = [self valueForKeyPath:keyPath] ?: [NSNull null];
            [observer observeValueForKeyPath:keyPath ofObject:self change:change context:context];
        }
        return;
    }
    kvo_install(self, keyPath);
    BNObserverEntry *e = [BNObserverEntry new];
    e->observer = observer;
    e->keyPath = [keyPath copy];
    e->options = options;
    e->context = context;
    BNObservationInfo *info = info_of(self, YES);
    @synchronized(info) { [info->entries addObject:e]; }
    if (options & NSKeyValueObservingOptionInitial) {
        NSMutableDictionary *change = [NSMutableDictionary dictionaryWithObject:@(NSKeyValueChangeSetting) forKey:NSKeyValueChangeKindKey];
        if (options & NSKeyValueObservingOptionNew) change[NSKeyValueChangeNewKey] = [self valueForKeyPath:keyPath] ?: [NSNull null];
        notify(self, e, change);
    }
}
- (void)removeObserver:(NSObject *)observer forKeyPath:(NSString *)keyPath context:(void *)context {
    if ([keyPath rangeOfString:@"."].location != NSNotFound) {
        pthread_mutex_lock(&kvo_lock);
        NSMutableArray *links = objc_getAssociatedObject(self, &kLinksKey);
        pthread_mutex_unlock(&kvo_lock);
        BNKVOPathLink *found = nil;
        @synchronized(links) {
            for (BNKVOPathLink *l in links)
                if ((!l->observer || l->observer == observer) && [l->path isEqualToString:keyPath] && (!context || l->context == context)) {
                    found = l;
                    break;
                }
            if (found) [links removeObjectIdenticalTo:found];
        }
        if (found) {
            [found detach];
            [self removeObserver:found forKeyPath:found->first context:NULL];
        }
        return;
    }
    BNObservationInfo *info = info_of(self, NO);
    if (!info) return;
    @synchronized(info) {
        for (NSInteger i = (NSInteger)info->entries.count - 1; i >= 0; i--) {
            BNObserverEntry *e = info->entries[i];
            if ((!e->observer || e->observer == observer) && [e->keyPath isEqualToString:keyPath] &&
                (!context || e->context == context)) {
                [info->entries removeObjectAtIndex:i];
                if (context) break;
            }
        }
    }
}
- (void)removeObserver:(NSObject *)observer forKeyPath:(NSString *)keyPath {
    [self removeObserver:observer forKeyPath:keyPath context:NULL];
}
- (void)observeValueForKeyPath:(NSString *)keyPath ofObject:(id)object change:(NSDictionary *)change context:(void *)context {
}

- (void)willChangeValueForKey:(NSString *)key {
    NSArray *entries = entries_for(self, key);
    if (!entries.count) return;
    BOOL wantsOld = NO;
    for (BNObserverEntry *e in entries) wantsOld |= (e->options & NSKeyValueObservingOptionOld) != 0;
    id old = wantsOld ? ([self valueForKeyPath:key] ?: [NSNull null]) : nil;
    BNObservationInfo *info = info_of(self, YES);
    @synchronized(info) {
        if (old) {
            NSMutableArray *stack = info->pendingOld[key];
            if (!stack) info->pendingOld[key] = stack = [NSMutableArray array];
            [stack addObject:old];
        }
    }
    for (BNObserverEntry *e in entries) {
        if (!(e->options & NSKeyValueObservingOptionPrior)) continue;
        NSMutableDictionary *change = [NSMutableDictionary dictionaryWithObject:@(NSKeyValueChangeSetting) forKey:NSKeyValueChangeKindKey];
        change[NSKeyValueChangeNotificationIsPriorKey] = @YES;
        if ((e->options & NSKeyValueObservingOptionOld) && old) change[NSKeyValueChangeOldKey] = old;
        notify(self, e, change);
    }
}
- (void)didChangeValueForKey:(NSString *)key {
    NSArray *entries = entries_for(self, key);
    if (!entries.count) return;
    BNObservationInfo *info = info_of(self, YES);
    id old = nil;
    @synchronized(info) {
        NSMutableArray *stack = info->pendingOld[key];
        if (stack.count) {
            old = stack.lastObject;
            [stack removeLastObject];
            if (!stack.count) [info->pendingOld removeObjectForKey:key];
        }
    }
    BOOL wantsNew = NO;
    for (BNObserverEntry *e in entries) wantsNew |= (e->options & NSKeyValueObservingOptionNew) != 0;
    id new = wantsNew ? ([self valueForKeyPath:key] ?: [NSNull null]) : nil;
    for (BNObserverEntry *e in entries) {
        NSMutableDictionary *change = [NSMutableDictionary dictionaryWithObject:@(NSKeyValueChangeSetting) forKey:NSKeyValueChangeKindKey];
        if ((e->options & NSKeyValueObservingOptionNew) && new) change[NSKeyValueChangeNewKey] = new;
        if ((e->options & NSKeyValueObservingOptionOld) && old) change[NSKeyValueChangeOldKey] = old;
        notify(self, e, change);
    }
}
+ (BOOL)automaticallyNotifiesObserversForKey:(NSString *)key { return YES; }
@end
