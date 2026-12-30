/* Key-value coding (valueForKey: / setValue:forKey: through accessors) and
 * key-value observing: observers registered on an object are told about
 * changes announced with -willChangeValueForKey: / -didChangeValueForKey: and
 * their like for members of a collection, which the setters of an observed
 * object send by themselves. Key paths are observed as a whole, and a key that
 * depends on others changes with them. */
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
    NSMutableDictionary<NSString *, id> *dependencies; /* BNKVODependency, by the key that depends */
    NSString *quiet; /* a key whose setter is not to notify: its change is told of as one of members */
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
    if (!info || [info->quiet isEqualToString:key]) return @[];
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
static NSString *capital(NSString *key) {
    return key.length ? [[key substringToIndex:1].uppercaseString stringByAppendingString:[key substringFromIndex:1]] : key;
}
/* The method "before" + Key + "after", if the object has it. */
static SEL accessor(id object, NSString *before, NSString *key, NSString *after) {
    SEL s = NSSelectorFromString([NSString stringWithFormat:@"%@%@%@", before, before.length ? capital(key) : key, after]);
    return [object respondsToSelector:s] ? s : NULL;
}
#define SEND(ret, ...) ((ret(*)(id, SEL, ##__VA_ARGS__))objc_msgSend)

/* A list an object gives only member by member. */
@interface BNMemberList : NSArray {
  @public
    id _owner;
    SEL _count, _at, _several;
}
@end
@implementation BNMemberList
- (NSUInteger)count { return SEND(NSUInteger)(_owner, _count); }
- (id)objectAtIndex:(NSUInteger)index {
    if (index >= self.count) BNRaise("NSRangeException", "-[NSArray objectAtIndex:]: index %lu beyond bounds", index);
    return _at ? SEND(id, NSUInteger)(_owner, _at, index) : [SEND(id, id)(_owner, _several, [NSIndexSet indexSetWithIndex:index]) firstObject];
}
@end
static id listed_members(id object, NSString *key) {
    SEL count = accessor(object, @"countOf", key, @"");
    if (!count) return nil;
    SEL at = accessor(object, @"objectIn", key, @"AtIndex:"), several = accessor(object, @"", key, @"AtIndexes:");
    if (at || several) {
        BNMemberList *list = [BNMemberList alloc];
        list->_owner = object, list->_count = count, list->_at = at, list->_several = several;
        return list;
    }
    SEL each = accessor(object, @"enumeratorOf", key, @"");
    return each && accessor(object, @"memberOf", key, @":") ? [NSSet setWithArray:[SEND(id)(object, each) allObjects]] : nil;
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
    id members = listed_members(self, key);
    if (members) return members;
    if (g->ivar && [[self class] accessInstanceVariablesDirectly]) {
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
        if (!value && t != '@' && t != '#') {
            [self setNilValueForKey:key];
            return;
        }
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
            if (!value && t != '@' && t != '#') {
                [self setNilValueForKey:key];
                return;
            }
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
- (void)setNilValueForKey:(NSString *)key {
    BNRaise("NSInvalidArgumentException", "[<%s %p> setNilValueForKey]: could not set nil as the value for the key %s.",
            object_getClassName(self), (__bridge void *)self, key.UTF8String);
}
- (BOOL)validateValue:(id *)value forKey:(NSString *)key error:(NSError **)error {
    SEL own = accessor(self, @"validate", key, @":error:");
    return own ? SEND(BOOL, id *, NSError **)(self, own, value, error) : YES;
}
- (BOOL)validateValue:(id *)value forKeyPath:(NSString *)path error:(NSError **)error {
    NSRange dot = [path rangeOfString:@"."];
    if (!dot.length) return [self validateValue:value forKey:path error:error];
    return [[self valueForKey:[path substringToIndex:dot.location]] validateValue:value forKeyPath:[path substringFromIndex:NSMaxRange(dot)] error:error];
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
static const char kLinksKey, kTriggersKey;

/* Observes what a key depends on, and passes it on as a change of the key. */
@interface BNKVODependency : NSObject {
  @public
    __unsafe_unretained id object;
    NSString *key;
    NSSet<NSString *> *paths;
    NSUInteger uses;
}
@end
@implementation BNKVODependency
- (void)observeValueForKeyPath:(NSString *)path ofObject:(id)o change:(NSDictionary *)change context:(void *)context {
    if ([change[NSKeyValueChangeNotificationIsPriorKey] boolValue]) [object willChangeValueForKey:key];
    else [object didChangeValueForKey:key];
}
@end
static void depend(id object, NSString *key, NSInteger more) {
    BNObservationInfo *info = info_of(object, YES);
    BNKVODependency *d;
    BOOL begin = NO, end = NO;
    @synchronized(info) {
        d = info->dependencies[key];
        if (!d && more > 0) {
            NSMutableSet *paths = [[kvo_original(object_getClass(object)) keyPathsForValuesAffectingValueForKey:key] mutableCopy];
            [paths removeObject:key];
            if (!paths.count) return;
            d = [BNKVODependency new];
            d->object = object, d->key = [key copy], d->paths = paths;
            if (!info->dependencies) info->dependencies = [NSMutableDictionary dictionary];
            info->dependencies[key] = d;
            begin = YES;
        }
        if (!d) return;
        d->uses += (NSUInteger)more;
        if (!d->uses) {
            [info->dependencies removeObjectForKey:key];
            end = YES;
        }
    }
    if (begin)
        for (NSString *path in d->paths) [object addObserver:d forKeyPath:path options:NSKeyValueObservingOptionPrior context:(__bridge void *)d];
    if (end)
        for (NSString *path in d->paths) [object removeObserver:d forKeyPath:path context:(__bridge void *)d];
}

@implementation NSObject (BittenKeyValueObserving)
+ (NSSet<NSString *> *)keyPathsForValuesAffectingValueForKey:(NSString *)key {
    NSMutableSet *paths = [NSMutableSet set];
    SEL own = accessor(self, @"keyPathsForValuesAffecting", key, @"");
    if (own) [paths unionSet:SEND(NSSet *)(self, own)];
    for (Class c = self; c; c = class_getSuperclass(c)) {
        NSArray *more = ((NSDictionary *)objc_getAssociatedObject(c, &kTriggersKey))[key];
        if (more) [paths addObjectsFromArray:more];
    }
    return paths;
}
+ (void)setKeys:(NSArray<NSString *> *)keys triggerChangeNotificationsForDependentKey:(NSString *)key {
    NSMutableDictionary *all = [NSMutableDictionary dictionary];
    [all addEntriesFromDictionary:objc_getAssociatedObject(self, &kTriggersKey) ?: @{}];
    all[key] = [keys copy];
    objc_setAssociatedObject(self, &kTriggersKey, all, OBJC_ASSOCIATION_RETAIN);
}
- (void *)observationInfo { return (__bridge void *)info_of(self, NO); }
- (void)setObservationInfo:(void *)info { objc_setAssociatedObject(self, &kInfoKey, (__bridge id)info, OBJC_ASSOCIATION_RETAIN_NONATOMIC); }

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
    depend(self, keyPath, 1);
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
    NSInteger removed = 0;
    @synchronized(info) {
        for (NSInteger i = (NSInteger)info->entries.count - 1; i >= 0; i--) {
            BNObserverEntry *e = info->entries[i];
            if ((!e->observer || e->observer == observer) && [e->keyPath isEqualToString:keyPath] &&
                (!context || e->context == context)) {
                [info->entries removeObjectAtIndex:i];
                removed++;
                if (context) break;
            }
        }
    }
    if (removed) depend(self, keyPath, -removed);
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
+ (BOOL)automaticallyNotifiesObserversForKey:(NSString *)key {
    SEL own = accessor(self, @"automaticallyNotifiesObserversOf", key, @"");
    return own ? SEND(BOOL)(self, own) : YES;
}

/* A change of members: what goes is noted before, what came is read after. */
static void members_will_change(id self, NSString *key, NSKeyValueChange kind, NSIndexSet *indexes, id old) {
    NSArray *entries = entries_for(self, key);
    if (!entries.count) return;
    BNObservationInfo *info = info_of(self, YES);
    @synchronized(info) {
        NSString *slot = [key stringByAppendingString:@"\n"];
        if (!info->pendingOld[slot]) info->pendingOld[slot] = [NSMutableArray array];
        [info->pendingOld[slot] addObject:old ?: [NSNull null]];
    }
    for (BNObserverEntry *e in entries) {
        if (!(e->options & NSKeyValueObservingOptionPrior)) continue;
        NSMutableDictionary *change = [@{NSKeyValueChangeKindKey : @(kind), NSKeyValueChangeNotificationIsPriorKey : @YES} mutableCopy];
        if (indexes) change[NSKeyValueChangeIndexesKey] = indexes;
        if ((e->options & NSKeyValueObservingOptionOld) && old) change[NSKeyValueChangeOldKey] = old;
        notify(self, e, change);
    }
}
static void members_did_change(id self, NSString *key, NSKeyValueChange kind, NSIndexSet *indexes, id new) {
    NSArray *entries = entries_for(self, key);
    if (!entries.count) return;
    BNObservationInfo *info = info_of(self, YES);
    id old;
    @synchronized(info) {
        NSString *slot = [key stringByAppendingString:@"\n"];
        NSMutableArray *stack = info->pendingOld[slot];
        old = stack.lastObject;
        if (stack.count) [stack removeLastObject];
        if (!stack.count) [info->pendingOld removeObjectForKey:slot];
    }
    for (BNObserverEntry *e in entries) {
        NSMutableDictionary *change = [@{NSKeyValueChangeKindKey : @(kind)} mutableCopy];
        if (indexes) change[NSKeyValueChangeIndexesKey] = indexes;
        if ((e->options & NSKeyValueObservingOptionOld) && old && old != [NSNull null]) change[NSKeyValueChangeOldKey] = old;
        if ((e->options & NSKeyValueObservingOptionNew) && new) change[NSKeyValueChangeNewKey] = new;
        notify(self, e, change);
    }
}
- (void)willChange:(NSKeyValueChange)kind valuesAtIndexes:(NSIndexSet *)indexes forKey:(NSString *)key {
    if (!entries_for(self, key).count) return;
    members_will_change(self, key, kind, indexes, kind == NSKeyValueChangeInsertion ? nil : [[self valueForKey:key] objectsAtIndexes:indexes]);
}
- (void)didChange:(NSKeyValueChange)kind valuesAtIndexes:(NSIndexSet *)indexes forKey:(NSString *)key {
    if (!entries_for(self, key).count) return;
    members_did_change(self, key, kind, indexes, kind == NSKeyValueChangeRemoval ? nil : [[self valueForKey:key] objectsAtIndexes:indexes]);
}
/* What a change of a set takes out and puts in, and its kind as a change. */
static NSKeyValueChange set_change(id self, NSString *key, NSKeyValueSetMutationKind kind, NSSet *objects, NSSet **out, NSSet **in) {
    NSSet *now = [self valueForKey:key] ?: [NSSet set];
    NSMutableSet *gone = [NSMutableSet set], *come = [NSMutableSet set];
    if (kind == NSKeyValueUnionSetMutation || kind == NSKeyValueSetSetMutation)
        for (id o in objects) if (![now containsObject:o]) [come addObject:o];
    if (kind == NSKeyValueMinusSetMutation)
        for (id o in objects) if ([now containsObject:o]) [gone addObject:o];
    if (kind == NSKeyValueIntersectSetMutation || kind == NSKeyValueSetSetMutation)
        for (id o in now) if (![objects containsObject:o]) [gone addObject:o];
    *out = gone, *in = come;
    return kind == NSKeyValueUnionSetMutation ? NSKeyValueChangeInsertion : kind == NSKeyValueSetSetMutation ? NSKeyValueChangeReplacement : NSKeyValueChangeRemoval;
}
- (void)willChangeValueForKey:(NSString *)key withSetMutation:(NSKeyValueSetMutationKind)mutation usingObjects:(NSSet *)objects {
    if (!entries_for(self, key).count) return;
    NSSet *gone, *come;
    NSKeyValueChange kind = set_change(self, key, mutation, objects, &gone, &come);
    BNObservationInfo *info = info_of(self, YES);
    @synchronized(info) {
        NSString *slot = [key stringByAppendingString:@"\n\n"];
        if (!info->pendingOld[slot]) info->pendingOld[slot] = [NSMutableArray array];
        [info->pendingOld[slot] addObject:come];
    }
    members_will_change(self, key, kind, nil, kind == NSKeyValueChangeInsertion ? nil : gone);
}
- (void)didChangeValueForKey:(NSString *)key withSetMutation:(NSKeyValueSetMutationKind)mutation usingObjects:(NSSet *)objects {
    if (!entries_for(self, key).count) return;
    BNObservationInfo *info = info_of(self, YES);
    NSSet *come;
    @synchronized(info) {
        NSString *slot = [key stringByAppendingString:@"\n\n"];
        NSMutableArray *stack = info->pendingOld[slot];
        come = stack.lastObject;
        if (stack.count) [stack removeLastObject];
        if (!stack.count) [info->pendingOld removeObjectForKey:slot];
    }
    NSKeyValueChange kind = mutation == NSKeyValueUnionSetMutation ? NSKeyValueChangeInsertion
                          : mutation == NSKeyValueSetSetMutation ? NSKeyValueChangeReplacement : NSKeyValueChangeRemoval;
    members_did_change(self, key, kind, nil, kind == NSKeyValueChangeRemoval ? nil : come);
}
@end

/* ---- mutable collections of an object ----
 * What -mutableArrayValueForKey: and its like give: changes go to the object's
 * own methods for members if it has them, or else to its setter with a changed
 * copy, and its observers hear which members changed. */
static void set_quietly(id owner, NSString *key, id value) {
    BNObservationInfo *info = info_of(owner, YES);
    NSString *before = info->quiet;
    info->quiet = key;
    @try { [owner setValue:value forKey:key]; } @finally { info->quiet = before; }
}
static BOOL notifies(id owner, NSString *key) { return [kvo_original(object_getClass(owner)) automaticallyNotifiesObserversForKey:key]; }

@interface BNKeyArray : NSMutableArray {
  @public
    id _owner;
    NSString *_key;
}
@end
@implementation BNKeyArray
- (NSArray *)_bn_now { return [_owner valueForKey:_key]; }
- (NSUInteger)count { return self._bn_now.count; }
- (id)objectAtIndex:(NSUInteger)index {
    if (index >= self.count) BNRaise("NSRangeException", "-[NSMutableArray objectAtIndex:]: index %lu beyond bounds", index);
    return self._bn_now[index];
}
- (void)_bn_change:(NSKeyValueChange)kind at:(NSUInteger)index with:(id)object {
    NSUInteger limit = self.count + (kind == NSKeyValueChangeInsertion);
    if (index >= limit) BNRaise("NSRangeException", "-[NSMutableArray %s]: index %lu beyond bounds", kind == NSKeyValueChangeInsertion ? "insertObject:atIndex:" : "a change", index);
    if (!object && kind != NSKeyValueChangeRemoval) BNRaise("NSInvalidArgumentException", "-[NSMutableArray insertObject:atIndex:]: object cannot be nil");
    NSIndexSet *indexes = [NSIndexSet indexSetWithIndex:index];
    BOOL tell = notifies(_owner, _key);
    if (tell) [_owner willChange:kind valuesAtIndexes:indexes forKey:_key];
    SEL insert = accessor(_owner, @"insertObject:in", _key, @"AtIndex:"), remove = accessor(_owner, @"removeObjectFrom", _key, @"AtIndex:"),
        replace = accessor(_owner, @"replaceObjectIn", _key, @"AtIndex:withObject:"), insertAll = accessor(_owner, @"insert", _key, @":atIndexes:"),
        removeAll = accessor(_owner, @"remove", _key, @"AtIndexes:");
    if ((insert || insertAll) && (remove || removeAll)) {
        if (kind == NSKeyValueChangeReplacement && replace) {
            SEND(void, NSUInteger, id)(_owner, replace, index, object);
        } else {
            if (kind != NSKeyValueChangeInsertion) {
                if (remove) SEND(void, NSUInteger)(_owner, remove, index);
                else SEND(void, id)(_owner, removeAll, indexes);
            }
            if (kind != NSKeyValueChangeRemoval) {
                if (insert) SEND(void, id, NSUInteger)(_owner, insert, object, index);
                else SEND(void, id, id)(_owner, insertAll, @[ object ], indexes);
            }
        }
    } else {
        NSMutableArray *new = [NSMutableArray arrayWithArray:self._bn_now ?: @[]];
        if (kind == NSKeyValueChangeInsertion) [new insertObject:object atIndex:index];
        else if (kind == NSKeyValueChangeRemoval) [new removeObjectAtIndex:index];
        else [new replaceObjectAtIndex:index withObject:object];
        if (tell) set_quietly(_owner, _key, new);
        else [_owner setValue:new forKey:_key];
    }
    if (tell) [_owner didChange:kind valuesAtIndexes:indexes forKey:_key];
}
- (void)insertObject:(id)object atIndex:(NSUInteger)index { [self _bn_change:NSKeyValueChangeInsertion at:index with:object]; }
- (void)addObject:(id)object { [self insertObject:object atIndex:self.count]; }
- (void)removeObjectAtIndex:(NSUInteger)index { [self _bn_change:NSKeyValueChangeRemoval at:index with:nil]; }
- (void)removeLastObject { if (self.count) [self removeObjectAtIndex:self.count - 1]; }
- (void)removeAllObjects { while (self.count) [self removeLastObject]; }
- (void)replaceObjectAtIndex:(NSUInteger)index withObject:(id)object { [self _bn_change:NSKeyValueChangeReplacement at:index with:object]; }
- (void)exchangeObjectAtIndex:(NSUInteger)a withObjectAtIndex:(NSUInteger)b {
    id first = self[a], second = self[b];
    [self replaceObjectAtIndex:a withObject:second];
    [self replaceObjectAtIndex:b withObject:first];
}
- (NSUInteger)countByEnumeratingWithState:(NSFastEnumerationState *)state objects:(id __unsafe_unretained[])buffer count:(NSUInteger)limit {
    NSUInteger n = 0, all = self.count;
    for (; n < limit && state->state < all; state->state++) {
        id __autoreleasing object = self[state->state];
        buffer[n++] = object;
    }
    state->itemsPtr = buffer;
    state->mutationsPtr = &state->extra[0];
    return n;
}
- (id)copyWithZone:(NSZone *)zone { return [NSArray arrayWithArray:self._bn_now ?: @[]]; }
- (id)mutableCopyWithZone:(NSZone *)zone { return [NSMutableArray arrayWithArray:self._bn_now ?: @[]]; }
@end

@interface BNKeySet : NSMutableSet {
  @public
    id _owner;
    NSString *_key;
}
@end
@implementation BNKeySet
- (NSSet *)_bn_now { return [_owner valueForKey:_key] ?: [NSSet set]; }
- (NSUInteger)count { return self._bn_now.count; }
- (id)member:(id)object { return [self._bn_now member:object]; }
- (BOOL)containsObject:(id)object { return [self member:object] != nil; }
- (NSArray *)allObjects { return self._bn_now.allObjects; }
- (void)_bn_change:(NSKeyValueSetMutationKind)kind with:(NSSet *)objects {
    BOOL tell = notifies(_owner, _key), add = kind == NSKeyValueUnionSetMutation;
    objects = [objects copy];
    if (tell) [_owner willChangeValueForKey:_key withSetMutation:kind usingObjects:objects];
    SEL many = kind == NSKeyValueIntersectSetMutation ? accessor(_owner, @"intersect", _key, @":") : accessor(_owner, add ? @"add" : @"remove", _key, @":"),
        one = kind == NSKeyValueIntersectSetMutation ? NULL : accessor(_owner, add ? @"add" : @"remove", _key, @"Object:");
    if (kind != NSKeyValueSetSetMutation && many) {
        SEND(void, id)(_owner, many, objects);
    } else if (kind != NSKeyValueSetSetMutation && one) {
        for (id o in objects) SEND(void, id)(_owner, one, o);
    } else {
        NSMutableSet *new = [self._bn_now mutableCopy];
        if (add) [new unionSet:objects];
        else if (kind == NSKeyValueMinusSetMutation) [new minusSet:objects];
        else if (kind == NSKeyValueIntersectSetMutation) [new intersectSet:objects];
        else [new setSet:objects];
        if (tell) set_quietly(_owner, _key, new);
        else [_owner setValue:new forKey:_key];
    }
    if (tell) [_owner didChangeValueForKey:_key withSetMutation:kind usingObjects:objects];
}
- (void)addObject:(id)object {
    if (!object) BNRaise("NSInvalidArgumentException", "-[NSMutableSet addObject:]: object cannot be nil");
    [self _bn_change:NSKeyValueUnionSetMutation with:[NSSet setWithObject:object]];
}
- (void)removeObject:(id)object { if (object) [self _bn_change:NSKeyValueMinusSetMutation with:[NSSet setWithObject:object]]; }
- (void)removeAllObjects { [self _bn_change:NSKeyValueSetSetMutation with:[NSSet set]]; }
- (void)unionSet:(NSSet *)other { [self _bn_change:NSKeyValueUnionSetMutation with:other]; }
- (void)minusSet:(NSSet *)other { [self _bn_change:NSKeyValueMinusSetMutation with:other]; }
- (void)intersectSet:(NSSet *)other { [self _bn_change:NSKeyValueIntersectSetMutation with:other]; }
- (void)setSet:(NSSet *)other { [self _bn_change:NSKeyValueSetSetMutation with:other]; }
- (void)addObjectsFromArray:(NSArray *)array { [self unionSet:[NSSet setWithArray:array]]; }
- (id)copyWithZone:(NSZone *)zone { return [NSSet setWithSet:self._bn_now]; }
- (id)mutableCopyWithZone:(NSZone *)zone { return [NSMutableSet setWithSet:self._bn_now]; }
@end

/* An ordered set's: each message goes to a copy, which is set if it changed. */
@interface BNKeyOrderedSet : NSProxy {
  @public
    id _owner;
    NSString *_key;
}
@end
@implementation BNKeyOrderedSet
- (NSMethodSignature *)methodSignatureForSelector:(SEL)selector { return [NSMutableOrderedSet instanceMethodSignatureForSelector:selector]; }
- (BOOL)respondsToSelector:(SEL)selector { return [NSMutableOrderedSet instancesRespondToSelector:selector]; }
- (BOOL)isKindOfClass:(Class)class { return [NSMutableOrderedSet isSubclassOfClass:class]; }
- (void)forwardInvocation:(NSInvocation *)call {
    NSOrderedSet *now = [_owner valueForKey:_key] ?: [NSOrderedSet orderedSet];
    NSMutableOrderedSet *copy = [now mutableCopy];
    [call invokeWithTarget:copy];
    if (![copy isEqualToOrderedSet:now]) [_owner setValue:copy forKey:_key];
}
- (BOOL)isEqual:(id)other { return [([_owner valueForKey:_key] ?: [NSOrderedSet orderedSet]) isEqual:other]; }
- (NSUInteger)hash { return [[_owner valueForKey:_key] hash]; }
- (NSString *)description { return [[_owner valueForKey:_key] description]; }
@end

@implementation NSObject (BittenMutableMembers)
- (NSMutableArray *)mutableArrayValueForKey:(NSString *)key {
    BNKeyArray *a = [BNKeyArray alloc];
    a->_owner = self, a->_key = [key copy];
    return a;
}
- (NSMutableSet *)mutableSetValueForKey:(NSString *)key {
    BNKeySet *s = [BNKeySet alloc];
    s->_owner = self, s->_key = [key copy];
    return s;
}
- (NSMutableOrderedSet *)mutableOrderedSetValueForKey:(NSString *)key {
    BNKeyOrderedSet *s = [BNKeyOrderedSet alloc];
    s->_owner = self, s->_key = [key copy];
    return (id)s;
}
static id last_owner(id object, NSString **path) {
    NSRange dot = [*path rangeOfString:@"." options:NSBackwardsSearch];
    if (!dot.length) return object;
    id owner = [object valueForKeyPath:[*path substringToIndex:dot.location]];
    *path = [*path substringFromIndex:NSMaxRange(dot)];
    return owner;
}
- (NSMutableArray *)mutableArrayValueForKeyPath:(NSString *)path { return [last_owner(self, &path) mutableArrayValueForKey:path]; }
- (NSMutableSet *)mutableSetValueForKeyPath:(NSString *)path { return [last_owner(self, &path) mutableSetValueForKey:path]; }
- (NSMutableOrderedSet *)mutableOrderedSetValueForKeyPath:(NSString *)path { return [last_owner(self, &path) mutableOrderedSetValueForKey:path]; }
@end
