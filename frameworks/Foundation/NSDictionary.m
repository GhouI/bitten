#import "FoundationInternal.h"

static inline CFDictionaryRef CFD(NSDictionary *d) { return (__bridge CFDictionaryRef)d; }
static inline CFMutableDictionaryRef CFMD(NSDictionary *d) { return (__bridge CFMutableDictionaryRef)d; }
static BOOL wants_mutable(id self) { return [self isKindOfClass:[NSMutableDictionary class]]; }

static CFMutableDictionaryRef new_table(void) {
    return CFDictionaryCreateMutable(NULL, 0, &kCFTypeDictionaryKeyCallBacks, &kCFTypeDictionaryValueCallBacks);
}
/* Keys are copied, as NSDictionary documents. */
static void put(CFMutableDictionaryRef table, id key, id value, const char *where) {
    if (!key) BNRaise("NSInvalidArgumentException", "%s: key cannot be nil", where);
    if (!value) BNRaise("NSInvalidArgumentException", "%s: object cannot be nil (key: %s)", where, BNDescribe(key).UTF8String);
    id copied = [key copy];
    CFDictionarySetValue(table, (__bridge const void *)copied, (__bridge const void *)value);
}
static id freeze(id self, CFMutableDictionaryRef table) {
    if (wants_mutable(self)) return (__bridge_transfer id)table;
    CFDictionaryRef frozen = CFDictionaryCreateCopy(NULL, table);
    CFRelease(table);
    return (__bridge_transfer id)frozen;
}

/* What +sharedKeySetForKeys: gives. */
@interface BNSharedKeys : NSObject {
  @public
    NSSet *_keys;
}
@end
@implementation BNSharedKeys
- (id)copyWithZone:(NSZone *)zone { return self; }
@end

@implementation NSDictionary (Foundation)
+ (instancetype)dictionary { return [[self alloc] init]; }
+ (instancetype)dictionaryWithObject:(id)object forKey:(id)key {
    return [[self alloc] initWithObjects:&object forKeys:&key count:1];
}
+ (instancetype)dictionaryWithObjects:(const id[])objects forKeys:(const id[])keys count:(NSUInteger)count {
    return [[self alloc] initWithObjects:objects forKeys:keys count:count];
}
+ (instancetype)dictionaryWithObjectsAndKeys:(id)firstObject, ... {
    NSMutableArray *objs = [NSMutableArray array], *keys = [NSMutableArray array];
    va_list ap;
    va_start(ap, firstObject);
    for (id obj = firstObject; obj; obj = va_arg(ap, id)) {
        id key = va_arg(ap, id);
        if (!key) break;
        [objs addObject:obj];
        [keys addObject:key];
    }
    va_end(ap);
    return [[self alloc] initWithObjects:objs forKeys:keys];
}
- (instancetype)initWithObjectsAndKeys:(id)firstObject, ... {
    NSMutableArray *objs = [NSMutableArray array], *keys = [NSMutableArray array];
    va_list ap;
    va_start(ap, firstObject);
    for (id obj = firstObject; obj; obj = va_arg(ap, id)) {
        id key = va_arg(ap, id);
        if (!key) break;
        [objs addObject:obj];
        [keys addObject:key];
    }
    va_end(ap);
    return [self initWithObjects:objs forKeys:keys];
}
+ (instancetype)dictionaryWithDictionary:(NSDictionary *)other { return [[self alloc] initWithDictionary:other]; }
- (instancetype)init { return freeze(self, new_table()); }
- (instancetype)initWithObjects:(const id[])objects forKeys:(const id[])keys count:(NSUInteger)count {
    CFMutableDictionaryRef t = new_table();
    for (NSUInteger i = 0; i < count; i++) put(t, keys[i], objects[i], "-[NSDictionary initWithObjects:forKeys:count:]");
    return freeze(self, t);
}
+ (instancetype)dictionaryWithObjects:(NSArray *)objects forKeys:(NSArray *)keys {
    return [[self alloc] initWithObjects:objects forKeys:keys];
}
- (instancetype)initWithObjects:(NSArray *)objects forKeys:(NSArray *)keys {
    if (objects.count != keys.count)
        BNRaise("NSInvalidArgumentException", "-[NSDictionary initWithObjects:forKeys:]: count of objects (%lu) differs from count of keys (%lu)",
                (unsigned long)objects.count, (unsigned long)keys.count);
    CFMutableDictionaryRef t = new_table();
    for (NSUInteger i = 0; i < objects.count; i++) put(t, keys[i], objects[i], "-[NSDictionary initWithObjects:forKeys:]");
    return freeze(self, t);
}
- (instancetype)initWithDictionary:(NSDictionary *)other {
    if (!other) return [self init];
    if (wants_mutable(self)) return (__bridge_transfer id)CFDictionaryCreateMutableCopy(NULL, 0, CFD(other));
    return (__bridge_transfer id)CFDictionaryCreateCopy(NULL, CFD(other));
}
+ (instancetype)dictionaryWithContentsOfFile:(NSString *)path { return [[self alloc] initWithContentsOfFile:path]; }
+ (instancetype)dictionaryWithContentsOfURL:(NSURL *)url { return [[self alloc] initWithContentsOfURL:url]; }
+ (instancetype)dictionaryWithContentsOfURL:(NSURL *)url error:(NSError **)error {
    return [[self alloc] initWithContentsOfURL:url error:error];
}
- (instancetype)initWithContentsOfFile:(NSString *)path {
    if (!path) return nil;
    NSData *data = [NSData dataWithContentsOfFile:path];
    if (!data) return nil;
    id plist = [NSPropertyListSerialization propertyListWithData:data options:0 format:NULL error:NULL];
    if (![plist isKindOfClass:[NSDictionary class]]) return nil;
    return [self initWithDictionary:(NSDictionary *)plist];
}
- (instancetype)initWithContentsOfURL:(NSURL *)url {
    return [self initWithContentsOfURL:url error:NULL];
}
- (instancetype)initWithContentsOfURL:(NSURL *)url error:(NSError **)error {
    if (!url) return nil;
    NSData *data = [NSData dataWithContentsOfURL:url options:0 error:error];
    if (!data) return nil;
    id plist = [NSPropertyListSerialization propertyListWithData:data options:0 format:NULL error:error];
    if (![plist isKindOfClass:[NSDictionary class]]) return nil;
    return [self initWithDictionary:(NSDictionary *)plist];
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

- (NSUInteger)count { return (NSUInteger)CFDictionaryGetCount(CFD(self)); }
- (id)objectForKey:(id)key { return key ? (__bridge id)CFDictionaryGetValue(CFD(self), (__bridge const void *)key) : nil; }
- (id)objectForKeyedSubscript:(id)key { return [self objectForKey:key]; }
- (id)__swift_objectForKeyedSubscript:(id)key { return [self objectForKey:key]; }
/* The keys in the order of their values, as the values compare. */
- (NSArray *)keysSortedByValueUsingComparator:(NS_NOESCAPE NSComparator)cmp {
    return [self.allKeys sortedArrayUsingComparator:^NSComparisonResult(id a, id b) {
        return cmp([self objectForKey:a], [self objectForKey:b]);
    }];
}
- (NSArray *)keysSortedByValueWithOptions:(NSSortOptions)opts usingComparator:(NS_NOESCAPE NSComparator)cmp {
    return [self.allKeys sortedArrayWithOptions:opts usingComparator:^NSComparisonResult(id a, id b) {
        return cmp([self objectForKey:a], [self objectForKey:b]);
    }];
}
- (NSArray *)keysSortedByValueUsingSelector:(SEL)comparator {
    return [self keysSortedByValueUsingComparator:^NSComparisonResult(id a, id b) {
        return ((NSComparisonResult(*)(id, SEL, id))objc_msgSend)(a, comparator, b);
    }];
}
- (NSArray *)allKeys {
    NSUInteger n = self.count;
    void **keys = malloc((n ? n : 1) * sizeof(void *));
    CFDictionaryGetKeysAndValues(CFD(self), (const void **)keys, NULL);
    NSArray *a = (__bridge_transfer NSArray *)CFArrayCreate(NULL, (const void **)keys, (CFIndex)n, &kCFTypeArrayCallBacks);
    free(keys);
    return a;
}
- (NSArray *)allValues {
    NSUInteger n = self.count;
    void **values = malloc((n ? n : 1) * sizeof(void *));
    CFDictionaryGetKeysAndValues(CFD(self), NULL, (const void **)values);
    NSArray *a = (__bridge_transfer NSArray *)CFArrayCreate(NULL, (const void **)values, (CFIndex)n, &kCFTypeArrayCallBacks);
    free(values);
    return a;
}
- (BOOL)isEqualToDictionary:(NSDictionary *)other {
    if (!other || other.count != self.count) return NO;
    for (id key in self) {
        id mine = [self objectForKey:key], theirs = [other objectForKey:key];
        if (!theirs || ![mine isEqual:theirs]) return NO;
    }
    return YES;
}
- (BOOL)isEqual:(id)other {
    return other == self || ([other isKindOfClass:[NSDictionary class]] && [self isEqualToDictionary:other]);
}
- (NSUInteger)hash { return self.count; }
- (void)enumerateKeysAndObjectsUsingBlock:(void (^)(id, id, BOOL *))block {
    BOOL stop = NO;
    for (id key in self.allKeys) {
        block(key, [self objectForKey:key], &stop);
        if (stop) break;
    }
}
- (NSUInteger)countByEnumeratingWithState:(NSFastEnumerationState *)state
                                  objects:(id __unsafe_unretained[])buffer
                                    count:(NSUInteger)len {
    /* Enumerate a snapshot of the keys. Assigning to an __autoreleasing
     * variable keeps it alive until the enclosing pool drains. */
    if (state->state == 0) {
        id __autoreleasing snapshot = self.allKeys;
        state->extra[1] = (unsigned long)(__bridge void *)snapshot;
    }
    NSArray *keys = (__bridge NSArray *)(void *)state->extra[1];
    NSUInteger n = keys.count, start = state->state;
    if (start >= n) return 0;
    NSUInteger take = n - start < len ? n - start : len;
    CFArrayGetValues((__bridge CFArrayRef)keys, CFRangeMake((CFIndex)start, (CFIndex)take), (const void **)(void *)buffer);
    state->state = start + take;
    state->itemsPtr = buffer;
    state->mutationsPtr = &state->extra[0];
    return take;
}
- (id)valueForKey:(NSString *)key {
    if (!key) return nil;
    if ([key hasPrefix:@"@"]) {
        NSString *rest = [key substringFromIndex:1];
        if ([rest isEqualToString:@"count"]) return @(self.count);
        if ([rest isEqualToString:@"allKeys"]) return self.allKeys;
        if ([rest isEqualToString:@"allValues"]) return self.allValues;
        return [super valueForKey:rest];
    }
    return [self objectForKey:key];
}
- (id)copyWithZone:(NSZone *)zone { return (__bridge_transfer id)CFDictionaryCreateCopy(NULL, CFD(self)); }
- (id)mutableCopyWithZone:(NSZone *)zone { return (__bridge_transfer id)CFDictionaryCreateMutableCopy(NULL, 0, CFD(self)); }
- (NSString *)description { return [self descriptionWithLocale:nil indent:0]; }
- (NSString *)descriptionWithLocale:(id)locale { return [self descriptionWithLocale:locale indent:0]; }
/* The keys in order when they are all of a kind that has one. */
static NSArray *in_order(NSArray *keys) {
    static Class kinds[2];
    kinds[0] = [NSString class], kinds[1] = [NSNumber class];
    for (int i = 0; i < 2; i++) {
        BOOL all = YES;
        for (id key in keys)
            if (![key isKindOfClass:kinds[i]]) { all = NO; break; }
        if (all) return [keys sortedArrayUsingSelector:@selector(compare:)];
    }
    return keys;
}
- (NSString *)descriptionWithLocale:(id)locale indent:(NSUInteger)level {
    NSString *pad = [@"" stringByPaddingToLength:4 * level withString:@" " startingAtIndex:0];
    NSMutableString *s = [NSMutableString stringWithFormat:@"%@{", pad];
    for (id key in in_order(self.allKeys)) {
        [s appendFormat:@"\n%@    ", pad];
        BNDescribeItem(s, key, locale, level + 1);
        [s appendString:@" = "];
        BNDescribeItem(s, [self objectForKey:key], locale, level + 1);
        [s appendString:@";"];
    }
    [s appendFormat:@"\n%@}", pad];
    return s;
}
- (NSString *)descriptionInStringsFileFormat {
    NSMutableString *s = [NSMutableString string];
    for (id key in in_order(self.allKeys)) {
        id pair[] = {key, [self objectForKey:key]};
        for (int i = 0; i < 2; i++) {
            NSMutableString *text = [BNDescribe(pair[i]) mutableCopy];
            for (NSArray *swap in @[ @[ @"\\", @"\\\\" ], @[ @"\"", @"\\\"" ], @[ @"\n", @"\\n" ], @[ @"\t", @"\\t" ] ])
                [text replaceOccurrencesOfString:swap[0] withString:swap[1] options:0 range:NSMakeRange(0, text.length)];
            [s appendFormat:@"\"%@\"%@", text, i ? @";\n" : @" = "];
        }
    }
    return s;
}
- (instancetype)initWithDictionary:(NSDictionary *)other copyItems:(BOOL)copy {
    if (!copy) return [self initWithDictionary:other];
    CFMutableDictionaryRef t = new_table();
    for (id key in other) put(t, key, [[other objectForKey:key] copy], "-[NSDictionary initWithDictionary:copyItems:]");
    return freeze(self, t);
}
- (void)getObjects:(id __unsafe_unretained[])objects andKeys:(id __unsafe_unretained[])keys count:(NSUInteger)count {
    NSUInteger i = 0;
    for (id key in self.allKeys) {
        if (i == count) break;
        if (objects) objects[i] = [self objectForKey:key];
        if (keys) keys[i] = key;
        i++;
    }
}
- (void)getObjects:(id __unsafe_unretained[])objects andKeys:(id __unsafe_unretained[])keys { [self getObjects:objects andKeys:keys count:self.count]; }
- (NSArray *)objectsForKeys:(NSArray *)keys notFoundMarker:(id)marker {
    NSMutableArray *found = [NSMutableArray array];
    for (id key in keys) [found addObject:[self objectForKey:key] ?: marker];
    return found;
}
/* Nothing here is worth the threads, so options that ask for them change nothing. */
- (void)enumerateKeysAndObjectsWithOptions:(NSEnumerationOptions)options usingBlock:(void (^)(id, id, BOOL *))block {
    [self enumerateKeysAndObjectsUsingBlock:block];
}
- (NSSet *)keysOfEntriesPassingTest:(BOOL (^)(id, id, BOOL *))test {
    NSMutableSet *found = [NSMutableSet set];
    [self enumerateKeysAndObjectsUsingBlock:^(id key, id object, BOOL *stop) {
        if (test(key, object, stop)) [found addObject:key];
    }];
    return found;
}
- (NSSet *)keysOfEntriesWithOptions:(NSEnumerationOptions)options passingTest:(BOOL (^)(id, id, BOOL *))test { return [self keysOfEntriesPassingTest:test]; }
/* A set of shared keys only saves memory: the dictionary may have others too. */
+ (id)sharedKeySetForKeys:(NSArray *)keys {
    BNSharedKeys *shared = [BNSharedKeys new];
    shared->_keys = [NSSet setWithArray:keys];
    return shared;
}
/* What attributesOfItemAtPath:error: gives, by name; 0, NO or nil for what
 * is not there. */
- (unsigned long long)fileSize { return [self[NSFileSize] unsignedLongLongValue]; }
- (NSString *)fileType { return self[NSFileType]; }
- (NSDate *)fileModificationDate { return self[NSFileModificationDate]; }
- (NSDate *)fileCreationDate { return self[NSFileCreationDate]; }
- (NSUInteger)filePosixPermissions { return [self[NSFilePosixPermissions] unsignedIntegerValue]; }
- (NSNumber *)fileOwnerAccountID { return self[NSFileOwnerAccountID]; }
- (NSNumber *)fileGroupOwnerAccountID { return self[NSFileGroupOwnerAccountID]; }
- (NSString *)fileOwnerAccountName { return self[NSFileOwnerAccountName]; }
- (NSString *)fileGroupOwnerAccountName { return self[NSFileGroupOwnerAccountName]; }
- (NSInteger)fileSystemNumber { return [self[NSFileSystemNumber] integerValue]; }
- (NSUInteger)fileSystemFileNumber { return [self[NSFileSystemFileNumber] unsignedIntegerValue]; }
- (BOOL)fileExtensionHidden { return [self[@"NSFileExtensionHidden"] boolValue]; }
- (BOOL)fileIsImmutable { return [self[NSFileImmutable] boolValue]; }
- (BOOL)fileIsAppendOnly { return [self[NSFileAppendOnly] boolValue]; }
- (unsigned)fileHFSCreatorCode { return [self[@"NSFileHFSCreatorCode"] unsignedIntValue]; }
- (unsigned)fileHFSTypeCode { return [self[@"NSFileHFSTypeCode"] unsignedIntValue]; }
@end

@implementation NSMutableDictionary (Foundation)
+ (instancetype)dictionaryWithCapacity:(NSUInteger)capacity { return [[self alloc] init]; }
+ (NSMutableDictionary *)dictionaryWithSharedKeySet:(id)keys {
    if (![keys isKindOfClass:[BNSharedKeys class]])
        BNRaise("NSInvalidArgumentException", "+[NSMutableDictionary dictionaryWithSharedKeySet:]: not a set of shared keys");
    return [NSMutableDictionary dictionary];
}
- (void)setDictionary:(NSDictionary *)other {
    NSDictionary *new = [other copy];
    [self removeAllObjects];
    [self addEntriesFromDictionary:new];
}
- (instancetype)initWithCapacity:(NSUInteger)capacity { return (__bridge_transfer id)new_table(); }
- (void)setObject:(id)object forKey:(id)key { put(CFMD(self), key, object, "-[NSMutableDictionary setObject:forKey:]"); }
- (void)setObject:(id)object forKeyedSubscript:(id)key {
    if (object) [self setObject:object forKey:key];
    else [self removeObjectForKey:key];
}
- (void)__swift_setObject:(id)object forKeyedSubscript:(id)key { [self setObject:object forKeyedSubscript:key]; }
- (void)removeObjectForKey:(id)key {
    if (key) CFDictionaryRemoveValue(CFMD(self), (__bridge const void *)key);
}
- (void)removeObjectsForKeys:(NSArray *)keys {
    for (id key in keys) [self removeObjectForKey:key];
}
- (void)removeAllObjects { CFDictionaryRemoveAllValues(CFMD(self)); }
- (void)setValue:(id)value forKey:(NSString *)key {
    if (!key) return;
    if (value) [self setObject:value forKey:key];
    else [self removeObjectForKey:key];
}
- (void)addEntriesFromDictionary:(NSDictionary *)other {
    for (id key in other) [self setObject:[other objectForKey:key] forKey:key];
}
- (id)copyWithZone:(NSZone *)zone { return (__bridge_transfer id)CFDictionaryCreateCopy(NULL, CFD(self)); }
@end
