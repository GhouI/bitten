#import "FoundationInternal.h"
#include <ctype.h>

static inline CFArrayRef CFA(NSArray *a) { return (__bridge CFArrayRef)a; }
static inline CFMutableArrayRef CFMA(NSArray *a) { return (__bridge CFMutableArrayRef)a; }
static BOOL wants_mutable(id self) { return [self isKindOfClass:[NSMutableArray class]]; }

static void check_objects(const id __unsafe_unretained objects[], NSUInteger count, const char *where) {
    for (NSUInteger i = 0; i < count; i++)
        if (!objects[i]) BNRaise("NSInvalidArgumentException", "%s: attempt to insert nil object from objects[%lu]", where, i);
}

static id make_array(id self, const id __unsafe_unretained objects[], NSUInteger count) {
    check_objects(objects, count, "-[NSArray initWithObjects:count:]");
    if (wants_mutable(self)) {
        CFMutableArrayRef m = CFArrayCreateMutable(NULL, 0, &kCFTypeArrayCallBacks);
        for (NSUInteger i = 0; i < count; i++) CFArrayAppendValue(m, (__bridge const void *)objects[i]);
        return (__bridge_transfer id)m;
    }
    return (__bridge_transfer id)CFArrayCreate(NULL, (const void **)(void *)objects, (CFIndex)count, &kCFTypeArrayCallBacks);
}

static void bounds(NSArray *a, NSUInteger index, const char *what) {
    NSUInteger n = a.count;
    if (index >= n) {
        if (n) BNRaise("NSRangeException", "-[NSArray %s]: index %lu beyond bounds [0 .. %lu]", what, index, n - 1);
        BNRaise("NSRangeException", "-[NSArray %s]: index %lu beyond bounds for empty array", what, index);
    }
}

static void check_range(NSArray *a, NSRange range, const char *what) {
    NSUInteger n = a.count;
    if (range.location > n || range.length > n - range.location)
        BNRaise("NSRangeException", "-[NSArray %s]: range {%lu, %lu} extends beyond bounds [0 .. %lu]",
                what, (unsigned long)range.location, (unsigned long)range.length, (unsigned long)n);
}

struct sort_ctx {
    __unsafe_unretained NSComparator comparator;
    SEL selector;
};
/* Items carry their original position, so equal items keep their order
 * (sorting is stable, as Foundation's is). */
struct sort_item { void *object; size_t index; };
static int sort_compare(void *ctx, const void *a, const void *b) {
    struct sort_ctx *c = ctx;
    const struct sort_item *p = a, *q = b;
    id x = (__bridge id)p->object, y = (__bridge id)q->object;
    NSComparisonResult r = c->comparator ? c->comparator(x, y)
                                         : ((NSComparisonResult (*)(id, SEL, id))objc_msgSend)(x, c->selector, y);
    if (r != NSOrderedSame) return (int)r;
    return p->index < q->index ? -1 : p->index > q->index;
}
static NSArray *sorted(NSArray *self, NSComparator comparator, SEL selector, BOOL mutable) {
    NSUInteger n = self.count;
    void **objects = malloc((n ? n : 1) * sizeof(void *));
    struct sort_item *items = malloc((n ? n : 1) * sizeof *items);
    CFArrayGetValues(CFA(self), CFRangeMake(0, (CFIndex)n), (const void **)objects);
    for (NSUInteger i = 0; i < n; i++) items[i] = (struct sort_item){objects[i], i};
    struct sort_ctx ctx = {comparator, selector};
    qsort_r(items, n, sizeof *items, &ctx, sort_compare);
    for (NSUInteger i = 0; i < n; i++) objects[i] = items[i].object;
    free(items);
    id result;
    if (mutable) {
        CFMutableArrayRef m = CFArrayCreateMutable(NULL, 0, &kCFTypeArrayCallBacks);
        for (NSUInteger i = 0; i < n; i++) CFArrayAppendValue(m, objects[i]);
        result = (__bridge_transfer id)m;
    } else {
        result = (__bridge_transfer id)CFArrayCreate(NULL, (const void **)objects, (CFIndex)n, &kCFTypeArrayCallBacks);
    }
    free(objects);
    return result;
}

void BNDescribeItem(NSMutableString *out, id item, id locale, NSUInteger level) {
    if ([item respondsToSelector:@selector(descriptionWithLocale:indent:)]) {
        [out appendString:[item descriptionWithLocale:locale indent:level]];
        return;
    }
    NSString *text = locale && [item respondsToSelector:@selector(descriptionWithLocale:)] ? [item descriptionWithLocale:locale] : BNDescribe(item);
    NSUInteger n = text.length, plain = 0;
    unichar *c = malloc((n + 1) * sizeof *c);
    [text getCharacters:c range:NSMakeRange(0, n)];
    while (plain < n && c[plain] < 128 && isalnum(c[plain])) plain++;
    if (n && plain == n) {
        [out appendString:text];
    } else {
        [out appendString:@"\""];
        for (NSUInteger i = 0; i < n; i++) {
            if (c[i] == '"' || c[i] == '\\') [out appendFormat:@"\\%c", c[i]];
            else if (c[i] == '\n') [out appendString:@"\\n"];
            else if (c[i] >= ' ' && c[i] < 127) [out appendFormat:@"%c", c[i]];
            else if (c[i] < 128) [out appendFormat:@"\\%03o", c[i]];
            else [out appendFormat:@"\\U%04x", c[i]];
        }
        [out appendString:@"\""];
    }
    free(c);
}
void BNDescribeList(NSMutableString *out, NSArray *items, id locale, NSUInteger level) {
    NSString *pad = [@"" stringByPaddingToLength:4 * level withString:@" " startingAtIndex:0];
    [out appendFormat:@"%@(", pad];
    NSUInteger left = items.count;
    for (id item in items) {
        [out appendFormat:@"\n%@    ", pad];
        BNDescribeItem(out, item, locale, level + 1);
        if (--left) [out appendString:@","];
    }
    [out appendFormat:@"\n%@)", pad];
}

@implementation NSArray (Foundation)
/* As a set answers it. Not in Apple's documentation, but Electron's save dialog
 * (shell/browser/ui/file_dialog_mac.mm) sends it to an array and works on a Mac. */
- (NSArray *)allObjects { return [self copy]; }
+ (instancetype)array { return [[self alloc] init]; }
+ (instancetype)arrayWithObject:(id)object { return [[self alloc] initWithObjects:&object count:1]; }
+ (instancetype)arrayWithObjects:(const id[])objects count:(NSUInteger)count {
    return [[self alloc] initWithObjects:objects count:count];
}
+ (instancetype)arrayWithObjects:(id)first, ... {
    NSMutableArray *m = [NSMutableArray array];
    va_list ap;
    va_start(ap, first);
    for (id o = first; o; o = va_arg(ap, id)) [m addObject:o];
    va_end(ap);
    NSUInteger n = m.count;
    if (!n) return [[self alloc] initWithObjects:NULL count:0];
    id __unsafe_unretained stack[16];
    id __unsafe_unretained *buf = n <= 16 ? stack : (id __unsafe_unretained *)malloc(n * sizeof(id));
    if (!buf) BNRaise("NSMallocException", "+[NSArray arrayWithObjects:]: out of memory");
    CFArrayGetValues(CFA(m), CFRangeMake(0, (CFIndex)n), (const void **)(void *)buf);
    id result = [[self alloc] initWithObjects:buf count:n];
    if (buf != stack) free(buf);
    return result;
}
+ (instancetype)arrayWithArray:(NSArray *)array { return [[self alloc] initWithArray:array]; }
- (instancetype)init { return make_array(self, NULL, 0); }
- (instancetype)initWithObjects:(const id[])objects count:(NSUInteger)count { return make_array(self, objects, count); }
- (instancetype)initWithObjects:(id)first, ... {
    NSMutableArray *objects = [NSMutableArray array];
    va_list ap;
    va_start(ap, first);
    for (id value = first; value; value = va_arg(ap, id)) [objects addObject:value];
    va_end(ap);
    NSUInteger n = objects.count;
    if (!n) return [self initWithObjects:NULL count:0];
    id __unsafe_unretained stack[16];
    id __unsafe_unretained *buf = n <= 16 ? stack : (id __unsafe_unretained *)malloc(n * sizeof(id));
    if (!buf) BNRaise("NSMallocException", "-[NSArray initWithObjects:]: out of memory");
    CFArrayGetValues(CFA(objects), CFRangeMake(0, (CFIndex)n), (const void **)(void *)buf);
    self = [self initWithObjects:buf count:n];
    if (buf != stack) free(buf);
    return self;
}
- (instancetype)initWithArray:(NSArray *)array {
    if (wants_mutable(self)) return (__bridge_transfer id)CFArrayCreateMutableCopy(NULL, 0, CFA(array ?: @[]));
    return (__bridge_transfer id)CFArrayCreateCopy(NULL, CFA(array ?: @[]));
}
- (instancetype)initWithArray:(NSArray *)array copyItems:(BOOL)flag {
    if (!flag) return [self initWithArray:array];
    NSUInteger n = array.count;
    if (!n) return [self initWithObjects:NULL count:0];
    NSMutableArray *copies = [NSMutableArray arrayWithCapacity:n];
    for (id object in array) {
        id copied = [object copyWithZone:NULL];
        if (!copied) BNRaise("NSInvalidArgumentException", "-[NSArray initWithArray:copyItems:]: copyWithZone: returned nil");
        [copies addObject:copied];
    }
    id __unsafe_unretained stack[16];
    id __unsafe_unretained *buf = n <= 16 ? stack : (id __unsafe_unretained *)malloc(n * sizeof(id));
    if (!buf) BNRaise("NSMallocException", "-[NSArray initWithArray:copyItems:]: out of memory");
    CFArrayGetValues(CFA(copies), CFRangeMake(0, (CFIndex)n), (const void **)(void *)buf);
    self = [self initWithObjects:buf count:n];
    if (buf != stack) free(buf);
    return self;
}
+ (instancetype)arrayWithContentsOfFile:(NSString *)path { return [[self alloc] initWithContentsOfFile:path]; }
+ (instancetype)arrayWithContentsOfURL:(NSURL *)url { return [[self alloc] initWithContentsOfURL:url]; }
+ (instancetype)arrayWithContentsOfURL:(NSURL *)url error:(NSError **)error {
    return [[self alloc] initWithContentsOfURL:url error:error];
}
- (instancetype)initWithContentsOfFile:(NSString *)path {
    if (!path) return nil;
    NSData *data = [NSData dataWithContentsOfFile:path];
    if (!data) return nil;
    id plist = [NSPropertyListSerialization propertyListWithData:data options:0 format:NULL error:NULL];
    if (![plist isKindOfClass:[NSArray class]]) return nil;
    return [self initWithArray:(NSArray *)plist];
}
- (instancetype)initWithContentsOfURL:(NSURL *)url {
    return [self initWithContentsOfURL:url error:NULL];
}
- (instancetype)initWithContentsOfURL:(NSURL *)url error:(NSError **)error {
    if (!url) return nil;
    NSData *data = [NSData dataWithContentsOfURL:url options:0 error:error];
    if (!data) return nil;
    id plist = [NSPropertyListSerialization propertyListWithData:data options:0 format:NULL error:error];
    if (![plist isKindOfClass:[NSArray class]]) return nil;
    return [self initWithArray:(NSArray *)plist];
}
- (BOOL)writeToFile:(NSString *)path atomically:(BOOL)useAuxiliaryFile {
    NSData *data = [NSPropertyListSerialization dataWithPropertyList:self format:NSPropertyListXMLFormat_v1_0 options:0 error:NULL];
    return data ? [data writeToFile:path atomically:useAuxiliaryFile] : NO;
}
- (BOOL)writeToURL:(NSURL *)url atomically:(BOOL)atomically {
    return url.isFileURL ? [self writeToFile:url.path atomically:atomically] : NO;
}
- (BOOL)writeToURL:(NSURL *)url error:(NSError **)error {
    NSData *data = [NSPropertyListSerialization dataWithPropertyList:self format:NSPropertyListXMLFormat_v1_0 options:0 error:error];
    return data && url.isFileURL ? [data writeToURL:url options:NSDataWritingAtomic error:error] : NO;
}

- (NSUInteger)count { return (NSUInteger)CFArrayGetCount(CFA(self)); }
- (id)objectAtIndex:(NSUInteger)index {
    bounds(self, index, "objectAtIndex:");
    return (__bridge id)CFArrayGetValueAtIndex(CFA(self), (CFIndex)index);
}
- (id)objectAtIndexedSubscript:(NSUInteger)index {
    bounds(self, index, "objectAtIndexedSubscript:");
    return (__bridge id)CFArrayGetValueAtIndex(CFA(self), (CFIndex)index);
}
- (id)firstObject { return self.count ? [self objectAtIndex:0] : nil; }
- (id)lastObject { NSUInteger n = self.count; return n ? [self objectAtIndex:n - 1] : nil; }
- (NSUInteger)indexOfObject:(id)object {
    NSUInteger n = self.count;
    for (NSUInteger i = 0; i < n; i++) {
        id o = [self objectAtIndex:i];
        if (o == object || [o isEqual:object]) return i;
    }
    return NSNotFound;
}
- (BOOL)containsObject:(id)object { return [self indexOfObject:object] != NSNotFound; }
- (NSUInteger)indexOfObjectIdenticalTo:(id)object {
    NSUInteger n = self.count;
    for (NSUInteger i = 0; i < n; i++)
        if ([self objectAtIndex:i] == object) return i;
    return NSNotFound;
}
- (NSArray *)arrayByAddingObject:(id)object {
    NSMutableArray *m = [self mutableCopy];
    [m addObject:object];
    return [m copy];
}
- (NSArray *)arrayByAddingObjectsFromArray:(NSArray *)other {
    NSMutableArray *m = [self mutableCopy];
    if (other) [m addObjectsFromArray:other];
    return [m copy];
}
- (NSArray *)subarrayWithRange:(NSRange)range {
    check_range(self, range, "subarrayWithRange:");
    void **items = malloc((range.length ? range.length : 1) * sizeof(void *));
    CFArrayGetValues(CFA(self), CFRangeMake((CFIndex)range.location, (CFIndex)range.length), (const void **)items);
    NSArray *r = (__bridge_transfer NSArray *)CFArrayCreate(NULL, (const void **)items, (CFIndex)range.length, &kCFTypeArrayCallBacks);
    free(items);
    return r;
}
- (NSString *)componentsJoinedByString:(NSString *)separator {
    NSMutableString *s = [NSMutableString string];
    NSUInteger n = self.count;
    for (NSUInteger i = 0; i < n; i++) {
        if (i && separator) [s appendString:separator];
        [s appendString:BNDescribe([self objectAtIndex:i])];
    }
    return [s copy];
}
- (BOOL)isEqualToArray:(NSArray *)other {
    if (!other || other.count != self.count) return NO;
    NSUInteger n = self.count;
    for (NSUInteger i = 0; i < n; i++)
        if (![[self objectAtIndex:i] isEqual:[other objectAtIndex:i]]) return NO;
    return YES;
}
- (BOOL)isEqual:(id)other {
    return other == self || ([other isKindOfClass:[NSArray class]] && [self isEqualToArray:other]);
}
- (NSUInteger)hash { return self.count; }
- (void)makeObjectsPerformSelector:(SEL)selector {
    if (!selector) BNRaise("NSInvalidArgumentException", "-[NSArray makeObjectsPerformSelector:]: NULL selector");
    for (id object in [self copy])
        ((void (*)(id, SEL))objc_msgSend)(object, selector);
}
- (void)makeObjectsPerformSelector:(SEL)selector withObject:(id)argument {
    if (!selector) BNRaise("NSInvalidArgumentException", "-[NSArray makeObjectsPerformSelector:withObject:]: NULL selector");
    id arg = argument;
    for (id object in [self copy])
        ((void (*)(id, SEL, id))objc_msgSend)(object, selector, arg);
}
- (void)enumerateObjectsUsingBlock:(void (^)(id, NSUInteger, BOOL *))block {
    BOOL stop = NO;
    NSUInteger n = self.count;
    for (NSUInteger i = 0; i < n && !stop; i++) block([self objectAtIndex:i], i, &stop);
}
- (NSArray *)sortedArrayUsingComparator:(NSComparator)comparator { return sorted(self, comparator, NULL, NO); }
- (NSArray *)sortedArrayUsingFunction:(NSInteger (*)(id, id, void *))compare context:(void *)context {
    return [self sortedArrayUsingComparator:^NSComparisonResult(id a, id b) { return (NSComparisonResult)compare(a, b, context); }];
}
- (NSArray *)sortedArrayUsingSelector:(SEL)selector { return sorted(self, nil, selector, NO); }
- (NSArray *)sortedArrayWithOptions:(NSSortOptions)opts usingComparator:(NSComparator)comparator {
    return sorted(self, comparator, NULL, NO);
}
- (NSArray *)sortedArrayUsingDescriptors:(NSArray *)sortDescriptors {
    if (!sortDescriptors.count) return [self copy];
    return [self sortedArrayUsingComparator:^NSComparisonResult(id a, id b) {
        for (id sd in sortDescriptors) {
            NSComparisonResult r = ((NSComparisonResult (*)(id, SEL, id, id))objc_msgSend)(
                sd, @selector(compareObject:toObject:), a, b);
            if (r != NSOrderedSame) return r;
        }
        return NSOrderedSame;
    }];
}
- (NSUInteger)countByEnumeratingWithState:(NSFastEnumerationState *)state
                                  objects:(id __unsafe_unretained[])buffer
                                    count:(NSUInteger)len {
    NSUInteger n = self.count, start = state->state;
    if (start >= n) return 0;
    NSUInteger take = n - start < len ? n - start : len;
    CFArrayGetValues(CFA(self), CFRangeMake((CFIndex)start, (CFIndex)take), (const void **)(void *)buffer);
    state->state = start + take;
    state->itemsPtr = buffer;
    state->mutationsPtr = &state->extra[0];
    return take;
}
- (id)copyWithZone:(NSZone *)zone { return (__bridge_transfer id)CFArrayCreateCopy(NULL, CFA(self)); }
- (id)mutableCopyWithZone:(NSZone *)zone { return (__bridge_transfer id)CFArrayCreateMutableCopy(NULL, 0, CFA(self)); }
- (NSString *)description { return [self descriptionWithLocale:nil indent:0]; }
- (NSString *)descriptionWithLocale:(id)locale { return [self descriptionWithLocale:locale indent:0]; }
- (NSString *)descriptionWithLocale:(id)locale indent:(NSUInteger)level {
    NSMutableString *s = [NSMutableString string];
    BNDescribeList(s, self, locale, level);
    return s;
}
- (void)getObjects:(id __unsafe_unretained[])objects range:(NSRange)range {
    check_range(self, range, "getObjects:range:");
    for (NSUInteger i = 0; i < range.length; i++) objects[i] = [self objectAtIndex:range.location + i];
}
- (void)getObjects:(id __unsafe_unretained[])objects { [self getObjects:objects range:NSMakeRange(0, self.count)]; }
- (id)firstObjectCommonWithArray:(NSArray *)other {
    for (id o in self)
        if ([other containsObject:o]) return o;
    return nil;
}
- (NSUInteger)indexOfObjectIdenticalTo:(id)object inRange:(NSRange)range {
    check_range(self, range, "indexOfObjectIdenticalTo:inRange:");
    for (NSUInteger i = range.location; i < NSMaxRange(range); i++)
        if ([self objectAtIndex:i] == object) return i;
    return NSNotFound;
}
- (NSArray<NSString *> *)pathsMatchingExtensions:(NSArray<NSString *> *)extensions {
    NSMutableArray *found = [NSMutableArray array];
    for (NSString *path in self)
        if ([extensions containsObject:path.pathExtension]) [found addObject:path];
    return found;
}
/* A hint can only save time; sorting takes none here. */
- (NSData *)sortedArrayHint { return [NSData data]; }
- (NSArray *)sortedArrayUsingFunction:(NSInteger (*)(id, id, void *))compare context:(void *)context hint:(NSData *)hint {
    return [self sortedArrayUsingFunction:compare context:context];
}
- (void)addObserver:(NSObject *)observer toObjectsAtIndexes:(NSIndexSet *)indexes forKeyPath:(NSString *)path
            options:(NSKeyValueObservingOptions)options context:(void *)context {
    for (id o in [self objectsAtIndexes:indexes]) [o addObserver:observer forKeyPath:path options:options context:context];
}
- (void)removeObserver:(NSObject *)observer fromObjectsAtIndexes:(NSIndexSet *)indexes forKeyPath:(NSString *)path {
    for (id o in [self objectsAtIndexes:indexes]) [o removeObserver:observer forKeyPath:path];
}
- (void)removeObserver:(NSObject *)observer fromObjectsAtIndexes:(NSIndexSet *)indexes forKeyPath:(NSString *)path context:(void *)context {
    for (id o in [self objectsAtIndexes:indexes]) [o removeObserver:observer forKeyPath:path context:context];
}
- (NSUInteger)indexOfObject:(id)object inRange:(NSRange)range {
    if (NSMaxRange(range) > self.count) [NSException raise:NSRangeException format:@"-[NSArray indexOfObject:inRange:]: range beyond bounds"];
    for (NSUInteger i = range.location; i < NSMaxRange(range); i++)
        if ([self[i] isEqual:object]) return i;
    return NSNotFound;
}
- (void)enumerateObjectsAtIndexes:(NSIndexSet *)indexes options:(NSUInteger)options
                       usingBlock:(void (^)(id object, NSUInteger index, BOOL *stop))block {
    [indexes enumerateIndexesWithOptions:options usingBlock:^(NSUInteger i, BOOL *stop) { block(self[i], i, stop); }];
}
- (NSUInteger)indexOfObjectAtIndexes:(NSIndexSet *)indexes options:(NSUInteger)options
                         passingTest:(BOOL (^)(id object, NSUInteger index, BOOL *stop))test {
    __block NSUInteger found = NSNotFound;
    [indexes enumerateIndexesWithOptions:options usingBlock:^(NSUInteger i, BOOL *stop) {
        if (!test(self[i], i, stop)) return;
        found = i;
        *stop = YES;
    }];
    return found;
}
/* options: 0x100 finds the first equal object, 0x200 the last, and 0x400
 * where the object would go. */
- (NSUInteger)indexOfObject:(id)object inSortedRange:(NSRange)range options:(NSUInteger)options
            usingComparator:(NSComparisonResult (^)(id a, id b))compare {
    if (NSMaxRange(range) > self.count)
        [NSException raise:NSRangeException format:@"-[NSArray indexOfObject:inSortedRange:options:usingComparator:]: range beyond bounds"];
    BOOL last = (options & 0x200) != 0, insert = (options & 0x400) != 0;
    NSUInteger lo = range.location, hi = NSMaxRange(range);
    while (lo < hi) {
        NSUInteger mid = lo + (hi - lo) / 2;
        NSComparisonResult r = compare(self[mid], object);
        if (r == NSOrderedAscending || (last && r == NSOrderedSame)) lo = mid + 1;
        else hi = mid;
    }
    if (insert) return lo;
    if (last) return lo > range.location && compare(self[lo - 1], object) == NSOrderedSame ? lo - 1 : NSNotFound;
    return lo < NSMaxRange(range) && compare(self[lo], object) == NSOrderedSame ? lo : NSNotFound;
}
@end

@implementation NSMutableArray (Foundation)
- (void)exchangeObjectAtIndex:(NSUInteger)a withObjectAtIndex:(NSUInteger)b {
    id first = [self objectAtIndex:a], second = [self objectAtIndex:b];
    [self replaceObjectAtIndex:a withObject:second];
    [self replaceObjectAtIndex:b withObject:first];
}
- (void)sortUsingFunction:(NSInteger (*)(id, id, void *))compare context:(void *)context {
    [self sortUsingComparator:^NSComparisonResult(id a, id b) { return (NSComparisonResult)compare(a, b, context); }];
}
+ (instancetype)arrayWithCapacity:(NSUInteger)capacity { return [[self alloc] init]; }
- (instancetype)initWithCapacity:(NSUInteger)capacity {
    return (__bridge_transfer id)CFArrayCreateMutable(NULL, 0, &kCFTypeArrayCallBacks);
}
- (void)addObject:(id)object {
    if (!object) BNRaise("NSInvalidArgumentException", "-[NSMutableArray addObject:]: object cannot be nil");
    CFArrayAppendValue(CFMA(self), (__bridge const void *)object);
}
- (void)addObjectsFromArray:(NSArray *)array {
    NSUInteger n = array.count;
    for (NSUInteger i = 0; i < n; i++) [self addObject:[array objectAtIndex:i]];
}
- (void)insertObject:(id)object atIndex:(NSUInteger)index {
    if (!object) BNRaise("NSInvalidArgumentException", "-[NSMutableArray insertObject:atIndex:]: object cannot be nil");
    if (index > self.count) BNRaise("NSRangeException", "-[NSMutableArray insertObject:atIndex:]: index %lu beyond bounds", index);
    CFArrayInsertValueAtIndex(CFMA(self), (CFIndex)index, (__bridge const void *)object);
}
- (void)insertObjects:(NSArray *)objects atIndexes:(NSIndexSet *)indexes {
    if (!objects) BNRaise("NSInvalidArgumentException", "-[NSMutableArray insertObjects:atIndexes:]: objects cannot be nil");
    if (!indexes) BNRaise("NSInvalidArgumentException", "-[NSMutableArray insertObjects:atIndexes:]: indexes cannot be nil");
    NSArray *values = [objects copy];
    NSUInteger n = indexes.count;
    if (n != values.count)
        BNRaise("NSInvalidArgumentException", "-[NSMutableArray insertObjects:atIndexes:]: count of objects (%lu) differs from count of indexes (%lu)",
                (unsigned long)values.count, (unsigned long)n);
    if (!n) return;
    NSUInteger stack[64];
    NSUInteger *positions = n <= 64 ? stack : malloc(n * sizeof(NSUInteger));
    if (!positions) BNRaise("NSMallocException", "-[NSMutableArray insertObjects:atIndexes:]: out of memory");
    NSUInteger count = self.count;
    __block NSUInteger k = 0;
    __block BOOL invalid = NO;
    __block NSUInteger badIndex = 0;
    [indexes enumerateIndexesUsingBlock:^(NSUInteger index, BOOL *stop) {
        if ((index > count && index - count > k) || k >= n) {
            invalid = YES;
            badIndex = index;
            *stop = YES;
            return;
        }
        positions[k++] = index;
    }];
    if (invalid) {
        if (positions != stack) free(positions);
        BNRaise("NSRangeException", "-[NSMutableArray insertObjects:atIndexes:]: index %lu beyond insertion bounds",
                (unsigned long)badIndex);
    }
    for (NSUInteger i = 0; i < k; i++)
        [self insertObject:values[i] atIndex:positions[i]];
    if (positions != stack) free(positions);
}
- (void)removeObjectAtIndex:(NSUInteger)index {
    bounds(self, index, "removeObjectAtIndex:");
    CFArrayRemoveValueAtIndex(CFMA(self), (CFIndex)index);
}
- (void)removeObjectsAtIndexes:(NSIndexSet *)indexes {
    if (!indexes) BNRaise("NSInvalidArgumentException", "-[NSMutableArray removeObjectsAtIndexes:]: indexes cannot be nil");
    NSUInteger n = indexes.count;
    if (!n) return;
    NSUInteger stack[64];
    NSUInteger *positions = n <= 64 ? stack : malloc(n * sizeof(NSUInteger));
    if (!positions) BNRaise("NSMallocException", "-[NSMutableArray removeObjectsAtIndexes:]: out of memory");
    NSUInteger count = self.count;
    __block NSUInteger k = 0;
    __block BOOL invalid = NO;
    __block NSUInteger badIndex = 0;
    [indexes enumerateIndexesUsingBlock:^(NSUInteger index, BOOL *stop) {
        if (index >= count || k >= n) {
            invalid = YES;
            badIndex = index;
            *stop = YES;
            return;
        }
        positions[k++] = index;
    }];
    if (invalid) {
        if (positions != stack) free(positions);
        BNRaise("NSRangeException", "-[NSMutableArray removeObjectsAtIndexes:]: index %lu beyond bounds [0 .. %lu]",
                (unsigned long)badIndex, (unsigned long)(count ? count - 1 : 0));
    }
    for (NSUInteger i = k; i-- > 0;)
        [self removeObjectAtIndex:positions[i]];
    if (positions != stack) free(positions);
}
- (void)removeLastObject {
    NSUInteger n = self.count;
    if (n) CFArrayRemoveValueAtIndex(CFMA(self), (CFIndex)n - 1);
}
- (void)removeObject:(id)object {
    [self removeObject:object inRange:NSMakeRange(0, self.count)];
}
- (void)removeObject:(id)object inRange:(NSRange)range {
    check_range(self, range, "removeObject:inRange:");
    if (!object || !range.length) return;
    id target = object;
    for (NSUInteger i = range.location + range.length; i-- > range.location;) {
        id o = [self objectAtIndex:i];
        if (o == target || [o isEqual:target]) CFArrayRemoveValueAtIndex(CFMA(self), (CFIndex)i);
    }
}
- (void)removeObjectIdenticalTo:(id)object {
    [self removeObjectIdenticalTo:object inRange:NSMakeRange(0, self.count)];
}
- (void)removeObjectIdenticalTo:(id)object inRange:(NSRange)range {
    check_range(self, range, "removeObjectIdenticalTo:inRange:");
    if (!object || !range.length) return;
    id target = object;
    for (NSUInteger i = range.location + range.length; i-- > range.location;)
        if ([self objectAtIndex:i] == target) CFArrayRemoveValueAtIndex(CFMA(self), (CFIndex)i);
}
- (void)removeObjectsInArray:(NSArray *)array {
    if (!array.count || !self.count) return;
    if (array == self) {
        [self removeAllObjects];
        return;
    }
    if (array.count > 16) {
        NSSet *drop = [NSSet setWithArray:array];
        for (NSUInteger i = self.count; i-- > 0;)
            if ([drop containsObject:[self objectAtIndex:i]]) CFArrayRemoveValueAtIndex(CFMA(self), (CFIndex)i);
    } else {
        NSArray *drop = [array copy];
        for (NSUInteger i = self.count; i-- > 0;)
            if ([drop containsObject:[self objectAtIndex:i]]) CFArrayRemoveValueAtIndex(CFMA(self), (CFIndex)i);
    }
}
- (void)removeAllObjects { CFArrayRemoveAllValues(CFMA(self)); }
- (void)replaceObjectAtIndex:(NSUInteger)index withObject:(id)object {
    if (!object) BNRaise("NSInvalidArgumentException", "-[NSMutableArray replaceObjectAtIndex:withObject:]: object cannot be nil");
    bounds(self, index, "replaceObjectAtIndex:withObject:");
    CFArraySetValueAtIndex(CFMA(self), (CFIndex)index, (__bridge const void *)object);
}
- (void)replaceObjectsInRange:(NSRange)range withObjectsFromArray:(NSArray *)other {
    check_range(self, range, "replaceObjectsInRange:withObjectsFromArray:");
    NSArray *new = [other copy];
    [self removeObjectsInRange:range];
    NSUInteger at = range.location;
    for (id o in new) [self insertObject:o atIndex:at++];
}
- (void)replaceObjectsInRange:(NSRange)range withObjectsFromArray:(NSArray *)other range:(NSRange)otherRange {
    [self replaceObjectsInRange:range withObjectsFromArray:[other subarrayWithRange:otherRange]];
}
- (void)replaceObjectsAtIndexes:(NSIndexSet *)indexes withObjects:(NSArray *)objects {
    if (!indexes) BNRaise("NSInvalidArgumentException", "-[NSMutableArray replaceObjectsAtIndexes:withObjects:]: indexes cannot be nil");
    if (!objects) BNRaise("NSInvalidArgumentException", "-[NSMutableArray replaceObjectsAtIndexes:withObjects:]: objects cannot be nil");
    NSArray *values = [objects copy];
    NSUInteger n = indexes.count;
    if (n != values.count)
        BNRaise("NSInvalidArgumentException", "-[NSMutableArray replaceObjectsAtIndexes:withObjects:]: count of objects (%lu) differs from count of indexes (%lu)",
                (unsigned long)values.count, (unsigned long)n);
    if (!n) return;
    NSUInteger stack[64];
    NSUInteger *positions = n <= 64 ? stack : malloc(n * sizeof(NSUInteger));
    if (!positions) BNRaise("NSMallocException", "-[NSMutableArray replaceObjectsAtIndexes:withObjects:]: out of memory");
    NSUInteger count = self.count;
    __block NSUInteger k = 0;
    __block BOOL invalid = NO;
    __block NSUInteger badIndex = 0;
    [indexes enumerateIndexesUsingBlock:^(NSUInteger index, BOOL *stop) {
        if (index >= count || k >= n) {
            invalid = YES;
            badIndex = index;
            *stop = YES;
            return;
        }
        positions[k++] = index;
    }];
    if (invalid) {
        if (positions != stack) free(positions);
        BNRaise("NSRangeException", "-[NSMutableArray replaceObjectsAtIndexes:withObjects:]: index %lu beyond bounds [0 .. %lu]",
                (unsigned long)badIndex, (unsigned long)(count ? count - 1 : 0));
    }
    for (NSUInteger i = 0; i < k; i++)
        [self replaceObjectAtIndex:positions[i] withObject:values[i]];
    if (positions != stack) free(positions);
}
- (void)setObject:(id)object atIndexedSubscript:(NSUInteger)index {
    if (index == self.count) [self addObject:object];
    else [self replaceObjectAtIndex:index withObject:object];
}
- (void)setArray:(NSArray *)array {
    array = [array copy]; /* it may be this one */
    [self removeAllObjects];
    [self addObjectsFromArray:array];
}
- (void)sortUsingComparator:(NSComparator)comparator {
    NSArray *s = sorted(self, comparator, NULL, NO);
    [self removeAllObjects];
    [self addObjectsFromArray:s];
}
- (void)sortWithOptions:(NSSortOptions)opts usingComparator:(NSComparator)comparator {
    [self sortUsingComparator:comparator];
}
- (void)sortUsingDescriptors:(NSArray *)sortDescriptors {
    if (!sortDescriptors.count) return;
    NSArray *s = [self sortedArrayUsingDescriptors:sortDescriptors];
    [self removeAllObjects];
    [self addObjectsFromArray:s];
}
- (id)copyWithZone:(NSZone *)zone { return (__bridge_transfer id)CFArrayCreateCopy(NULL, CFA(self)); }
- (void)sortUsingSelector:(SEL)comparator {
    [self sortUsingComparator:^NSComparisonResult(id a, id b) {
        return ((NSComparisonResult (*)(id, SEL, id))objc_msgSend)(a, comparator, b);
    }];
}
- (void)removeObjectsInRange:(NSRange)range {
    if (NSMaxRange(range) > self.count)
        [NSException raise:NSRangeException format:@"-[NSMutableArray removeObjectsInRange:]: range %@ extends beyond bounds [0 .. %ld]",
                                                   NSStringFromRange(range), (long)self.count - 1];
    for (NSUInteger i = range.length; i--;) [self removeObjectAtIndex:range.location + i];
}
@end
