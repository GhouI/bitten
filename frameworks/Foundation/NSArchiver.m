/* NSArchiver and NSUnarchiver: the "typedstream" format.
 *
 * After a header the stream is groups, each the type string of its values and
 * then the values. Small integers take a byte; the bytes from -128 to -111
 * are tags. Type strings and class names are written once, and objects,
 * classes and C strings once in a second table; when they come again their
 * number in the table stands for them. An object is its class with all
 * superclasses, the groups its -encodeWithCoder: wrote, and an end mark. */
#import "FoundationInternal.h"
#import <Foundation/NSArchiver.h>
#include <stdarg.h>

enum { TAG_INT2 = -127, TAG_INT4 = -126, TAG_FLOAT = -125, TAG_NEW = -124, TAG_NIL = -123, TAG_END = -122, TAG_INT8 = -121 };
enum { LAST_TAG = -111, FIRST_NUMBER = -110, STREAM_VERSION = 4, SYSTEM_VERSION = 1000 };

extern void *bn_retain(void *obj) __asm__("_objc_retain");

NSExceptionName const NSInconsistentArchiveException = @"NSInconsistentArchiveException";
#define INCONSISTENT(...) [NSException raise:NSInconsistentArchiveException format:__VA_ARGS__]

static const char *unqualified(const char *t) {
    while (*t && strchr("rnNoORVA", *t)) t++;
    return t;
}
/* The rest of a type string after its first type, and that type's size. */
static const char *type_after(const char *t, NSUInteger *size, NSUInteger *align) {
    t = unqualified(t);
    if (*t == '+' || *t == '%') {
        *size = *align = sizeof(char *);
        return t + 1;
    }
    return NSGetSizeAndAlignment(t, size, align);
}
/* The first field of "{name=...}", or NULL when it does not say. */
static const char *fields_of(const char *t) {
    for (t++; *t && *t != '}'; t++)
        if (*t == '=') return t + 1;
    return NULL;
}
static BOOL is_public(Class c, Class plain, Class mutable) { return c == plain || (mutable && c == mutable); }

@implementation NSObject (NSArchiverCallback)
+ (NSInteger)version { return class_getVersion(self); }
+ (void)setVersion:(NSInteger)version { class_setVersion(self, (int)version); }
- (Class)classForArchiver { return self.classForCoder; }
- (id)replacementObjectForArchiver:(NSArchiver *)archiver { return self; }
@end

@implementation NSCoder (NSExtendedCoder)
- (unsigned int)systemVersion { return SYSTEM_VERSION; }
- (void)encodeValueOfObjCType:(const char *)type at:(const void *)address {
    [NSException raise:NSInvalidArgumentException format:@"%@ does not write values without keys", [self class]];
}
- (void)decodeValueOfObjCType:(const char *)type at:(void *)data {
    [NSException raise:NSInvalidArgumentException format:@"%@ does not read values without keys", [self class]];
}
- (void)decodeValueOfObjCType:(const char *)type at:(void *)data size:(NSUInteger)size {
    NSUInteger needed, align;
    type_after(type, &needed, &align);
    if (needed > size) [NSException raise:NSInvalidArgumentException format:@"%lu bytes are too few for type %s", (unsigned long)size, type];
    [self decodeValueOfObjCType:type at:data];
}
- (void)_bn_eachOf:(const char *)types in:(va_list)args encode:(BOOL)encode {
    while (*types) {
        NSUInteger size, align;
        const char *next = type_after(types, &size, &align);
        NSString *one = [[NSString alloc] initWithBytes:types length:(NSUInteger)(next - types) encoding:NSUTF8StringEncoding];
        void *address = va_arg(args, void *);
        if (encode) [self encodeValueOfObjCType:one.UTF8String at:address];
        else [self decodeValueOfObjCType:one.UTF8String at:address];
        types = next;
    }
}
- (void)encodeValuesOfObjCTypes:(const char *)types, ... {
    va_list args;
    va_start(args, types);
    [self _bn_eachOf:types in:args encode:YES];
    va_end(args);
}
- (void)decodeValuesOfObjCTypes:(const char *)types, ... {
    va_list args;
    va_start(args, types);
    [self _bn_eachOf:types in:args encode:NO];
    va_end(args);
}
- (void)encodeArrayOfObjCType:(const char *)type count:(NSUInteger)count at:(const void *)array {
    NSString *all = [NSString stringWithFormat:@"[%lu%s]", (unsigned long)count, type];
    [self encodeValueOfObjCType:all.UTF8String at:array];
}
- (void)decodeArrayOfObjCType:(const char *)type count:(NSUInteger)count at:(void *)array {
    NSString *all = [NSString stringWithFormat:@"[%lu%s]", (unsigned long)count, type];
    [self decodeValueOfObjCType:all.UTF8String at:array];
}
- (void)encodeRootObject:(id)object { [self encodeObject:object]; }
- (void)encodeConditionalObject:(id)object { [self encodeObject:object]; }
- (void)encodeBycopyObject:(id)object { [self encodeObject:object]; }
- (void)encodeByrefObject:(id)object { [self encodeObject:object]; }
- (void)encodeDataObject:(NSData *)data {
    int length = (int)data.length;
    [self encodeValueOfObjCType:"i" at:&length];
    [self encodeArrayOfObjCType:"c" count:data.length at:data.bytes];
}
- (NSData *)decodeDataObject {
    int length = 0;
    [self decodeValueOfObjCType:"i" at:&length];
    if (length < 0) INCONSISTENT(@"data of %d bytes", length);
    NSMutableData *data = [NSMutableData dataWithLength:(NSUInteger)length];
    [self decodeArrayOfObjCType:"c" count:(NSUInteger)length at:data.mutableBytes];
    return data;
}
- (void)encodeBytes:(const void *)bytes length:(NSUInteger)length {
    [self encodeDataObject:[NSData dataWithBytes:bytes length:length]];
}
- (void *)decodeBytesWithReturnedLength:(NSUInteger *)length {
    __autoreleasing NSData *data = [self decodeDataObject];
    *length = data.length;
    return (void *)data.bytes;
}
- (void)encodePoint:(NSPoint)p {
    float v[2] = {(float)p.x, (float)p.y};
    [self encodeValueOfObjCType:"{_NSPoint=ff}" at:v];
}
- (NSPoint)decodePoint {
    float v[2] = {0};
    [self decodeValueOfObjCType:"{_NSPoint=ff}" at:v];
    return NSMakePoint(v[0], v[1]);
}
- (void)encodeSize:(NSSize)s {
    float v[2] = {(float)s.width, (float)s.height};
    [self encodeValueOfObjCType:"{_NSSize=ff}" at:v];
}
- (NSSize)decodeSize {
    float v[2] = {0};
    [self decodeValueOfObjCType:"{_NSSize=ff}" at:v];
    return NSMakeSize(v[0], v[1]);
}
- (void)encodeRect:(NSRect)r {
    float v[4] = {(float)r.origin.x, (float)r.origin.y, (float)r.size.width, (float)r.size.height};
    [self encodeValueOfObjCType:"{_NSRect={_NSPoint=ff}{_NSSize=ff}}" at:v];
}
- (NSRect)decodeRect {
    float v[4] = {0};
    [self decodeValueOfObjCType:"{_NSRect={_NSPoint=ff}{_NSSize=ff}}" at:v];
    return NSMakeRect(v[0], v[1], v[2], v[3]);
}
/* With a key, as the text NSStringFromPoint and the others make. */
- (void)encodePoint:(NSPoint)p forKey:(NSString *)key { [self encodeObject:NSStringFromPoint(p) forKey:key]; }
- (void)encodeSize:(NSSize)s forKey:(NSString *)key { [self encodeObject:NSStringFromSize(s) forKey:key]; }
- (void)encodeRect:(NSRect)r forKey:(NSString *)key { [self encodeObject:NSStringFromRect(r) forKey:key]; }
- (NSPoint)decodePointForKey:(NSString *)key { return NSPointFromString([self decodeObjectOfClass:[NSString class] forKey:key]); }
- (NSSize)decodeSizeForKey:(NSString *)key { return NSSizeFromString([self decodeObjectOfClass:[NSString class] forKey:key]); }
- (NSRect)decodeRectForKey:(NSString *)key { return NSRectFromString([self decodeObjectOfClass:[NSString class] forKey:key]); }
- (NSInteger)versionForClassName:(NSString *)name { return NSNotFound; }
@end

static NSMapTable *identity_table(void) {
    return [[NSMapTable alloc] initWithKeyOptions:NSPointerFunctionsStrongMemory | NSPointerFunctionsObjectPointerPersonality
                                     valueOptions:NSPointerFunctionsStrongMemory capacity:0];
}

/* ---- writing ---- */
/* The class whose name goes into the archive: the public one of a cluster.
 * The class of an object does not say whether it can change; one that cannot
 * is its own copy. */
static Class public_class(id o) {
#define PUBLIC(plain, mutable) \
    if ([o isKindOfClass:[plain class]]) return [o copy] == o ? [plain class] : [mutable class]
    PUBLIC(NSString, NSMutableString);
    PUBLIC(NSArray, NSMutableArray);
    PUBLIC(NSDictionary, NSMutableDictionary);
    PUBLIC(NSSet, NSMutableSet);
    PUBLIC(NSData, NSMutableData);
    PUBLIC(NSAttributedString, NSMutableAttributedString);
    PUBLIC(NSDate, NSDate);
    PUBLIC(NSURL, NSURL);
    PUBLIC(NSNull, NSNull);
    if ([o isKindOfClass:[NSNumber class]]) return [o isKindOfClass:[NSDecimalNumber class]] ? Nil : [NSNumber class];
    PUBLIC(NSValue, NSValue);
    return Nil;
}
static NSInteger version_of(Class c) {
    return is_public(c, [NSString class], [NSMutableString class]) ? 1 : class_getVersion(c);
}

@implementation NSArchiver {
    NSMutableData *_out;
    NSMutableDictionary<NSData *, NSNumber *> *_strings;
    NSMapTable *_objects;      /* object or class -> its number */
    NSUInteger _count;
    NSMutableDictionary<NSString *, NSString *> *_names;
    NSMapTable *_replaced;
    NSMapTable *_reached;      /* what the root object holds other than conditionally */
    BOOL _started, _scouting;
}
+ (NSData *)archivedDataWithRootObject:(id)object {
    NSMutableData *data = [NSMutableData data];
    [[[self alloc] initForWritingWithMutableData:data] encodeRootObject:object];
    return data;
}
+ (BOOL)archiveRootObject:(id)object toFile:(NSString *)path {
    return [[self archivedDataWithRootObject:object] writeToFile:path atomically:YES];
}
- (instancetype)init { return [self initForWritingWithMutableData:[NSMutableData data]]; }
- (instancetype)initForWritingWithMutableData:(NSMutableData *)data {
    if ((self = [super init])) {
        _out = data;
        _strings = [NSMutableDictionary dictionary];
        _objects = identity_table();
        _names = [NSMutableDictionary dictionary];
        _replaced = identity_table();
    }
    return self;
}
- (NSMutableData *)archiverData { return _out; }
- (void)encodeClassName:(NSString *)name intoClassName:(NSString *)archived { _names[name] = archived; }
- (NSString *)classNameEncodedForTrueClassName:(NSString *)name { return _names[name] ?: name; }
- (void)replaceObject:(id)object withObject:(id)other { [_replaced setObject:other forKey:object]; }

- (void)_bn_byte:(int)b {
    int8_t byte = (int8_t)b;
    [_out appendBytes:&byte length:1];
}
- (void)_bn_tag:(int)tag bytes:(const void *)bytes length:(NSUInteger)length {
    [self _bn_byte:tag];
    [_out appendBytes:bytes length:length];
}
- (void)_bn_integer:(int64_t)v {
    if (v > LAST_TAG && v <= INT8_MAX) [self _bn_byte:(int)v];
    else if (v == (int16_t)v) [self _bn_tag:TAG_INT2 bytes:&v length:2];
    else if (v == (int32_t)v) [self _bn_tag:TAG_INT4 bytes:&v length:4];
    else [self _bn_tag:TAG_INT8 bytes:&v length:8];
}
- (void)_bn_unsigned:(uint64_t)v {
    if (v <= INT8_MAX) [self _bn_byte:(int)v];
    else if (v <= UINT16_MAX) [self _bn_tag:TAG_INT2 bytes:&v length:2];
    else if (v <= UINT32_MAX) [self _bn_tag:TAG_INT4 bytes:&v length:4];
    else [self _bn_tag:TAG_INT8 bytes:&v length:8];
}
- (void)_bn_text:(const void *)bytes length:(NSUInteger)length {
    [self _bn_unsigned:length];
    [_out appendBytes:bytes length:length];
}
- (void)_bn_shared:(const char *)s {
    if (!s) {
        [self _bn_byte:TAG_NIL];
        return;
    }
    NSData *key = [NSData dataWithBytes:s length:strlen(s)];
    NSNumber *number = _strings[key];
    if (number) {
        [self _bn_integer:number.integerValue + FIRST_NUMBER];
        return;
    }
    _strings[key] = @(_strings.count);
    [self _bn_byte:TAG_NEW];
    [self _bn_text:s length:strlen(s)];
}
- (void)_bn_start {
    if (_started) return;
    _started = YES;
    [self _bn_byte:STREAM_VERSION];
    [self _bn_text:"streamtyped" length:11];
    [self _bn_integer:SYSTEM_VERSION];
}
- (void)_bn_class:(Class)c {
    for (; c; c = class_getSuperclass(c)) {
        NSNumber *number = [_objects objectForKey:(id)c];
        if (number) {
            [self _bn_integer:number.integerValue + FIRST_NUMBER];
            return;
        }
        [_objects setObject:@(_count++) forKey:(id)c];
        [self _bn_byte:TAG_NEW];
        [self _bn_shared:[self classNameEncodedForTrueClassName:NSStringFromClass(c)].UTF8String];
        [self _bn_integer:version_of(c)];
    }
    [self _bn_byte:TAG_NIL];
}
- (void)_bn_object:(id)object {
    id other = object ? [_replaced objectForKey:object] : nil;
    if (other) object = other;
    if (!object) {
        [self _bn_byte:TAG_NIL];
        return;
    }
    NSNumber *number = [_objects objectForKey:object];
    if (number) {
        [self _bn_integer:number.integerValue + FIRST_NUMBER];
        return;
    }
    Class c = public_class(object);
    if (!c) {
        other = [object replacementObjectForArchiver:self];
        if (other != object) {
            if (other) [_replaced setObject:other forKey:object];
            [self _bn_object:other];
            return;
        }
        c = [object classForArchiver];
        if (!c || ![object respondsToSelector:@selector(encodeWithCoder:)])
            [NSException raise:NSInvalidArgumentException format:@"*** -[NSArchiver encodeObject:]: %@ cannot be archived", [object class]];
    }
    [_objects setObject:@(_count++) forKey:object];
    [self _bn_byte:TAG_NEW];
    [self _bn_class:c];
    if (public_class(object)) [self _bn_contents:object];
    else [object encodeWithCoder:self];
    [self _bn_byte:TAG_END];
}
- (void)_bn_contents:(id)object {
    if ([object isKindOfClass:[NSString class]]) {
        NSData *utf8 = [object dataUsingEncoding:NSUTF8StringEncoding allowLossyConversion:YES];
        [self _bn_shared:"+"];
        [self _bn_text:utf8.bytes length:utf8.length];
    } else if ([object isKindOfClass:[NSArray class]] || [object isKindOfClass:[NSSet class]]) {
        int count = (int)[object count];
        [self encodeValueOfObjCType:[object isKindOfClass:[NSSet class]] ? "I" : "i" at:&count];
        for (id o in object) [self encodeObject:o];
    } else if ([object isKindOfClass:[NSDictionary class]]) {
        int count = (int)[object count];
        [self encodeValueOfObjCType:"i" at:&count];
        for (id key in object) {
            [self encodeObject:key];
            [self encodeObject:[object objectForKey:key]];
        }
    } else if ([object isKindOfClass:[NSData class]]) {
        [self encodeDataObject:object];
    } else if ([object isKindOfClass:[NSDate class]]) {
        double t = [object timeIntervalSinceReferenceDate];
        [self encodeValueOfObjCType:"d" at:&t];
    } else if ([object isKindOfClass:[NSURL class]]) {
        char relative = 0;
        [self encodeValueOfObjCType:"c" at:&relative];
        [self encodeObject:[object absoluteString]];
    } else if ([object isKindOfClass:[NSValue class]]) {
        const char *type = [object objCType];
        NSUInteger size, align;
        type_after(type, &size, &align);
        NSMutableData *bytes = [NSMutableData dataWithLength:size];
        [object getValue:bytes.mutableBytes];
        [self encodeValueOfObjCType:"*" at:&type];
        [self encodeValueOfObjCType:type at:bytes.bytes];
    } else if ([object isKindOfClass:[NSAttributedString class]]) {
        /* runs, each the number of its attributes; new attributes follow */
        NSString *text = [object string];
        NSMutableArray<NSDictionary *> *known = [NSMutableArray array];
        [self encodeObject:text];
        for (NSUInteger at = 0; at < text.length;) {
            NSRange run;
            NSDictionary *attributes = [object attributesAtIndex:at longestEffectiveRange:&run inRange:NSMakeRange(at, text.length - at)] ?: @{};
            NSUInteger i = [known indexOfObject:attributes];
            BOOL new = i == NSNotFound;
            if (new) {
                i = known.count;
                [known addObject:attributes];
            }
            int number = (int)i + 1;
            unsigned int length = (unsigned int)(NSMaxRange(run) - at);
            [self encodeValuesOfObjCTypes:"iI", &number, &length];
            if (new) [self encodeObject:attributes];
            at = NSMaxRange(run);
        }
    }
}
/* Writes the first value of `type`; returns the rest of the types. */
- (const char *)_bn_value:(const void *)p type:(const char *)type {
    NSUInteger size, align;
    const char *rest = type_after(type, &size, &align);
    type = unqualified(type);
    switch (*type) {
    case '@':
        if (type[1] == '?') [NSException raise:NSInvalidArgumentException format:@"a block cannot be archived"];
        [self _bn_object:*(const __unsafe_unretained id *)p];
        break;
    case '#': [self _bn_class:*(const __unsafe_unretained Class *)p]; break;
    case ':': [self _bn_shared:*(const SEL *)p ? sel_getName(*(const SEL *)p) : NULL]; break;
    case '%': [self _bn_shared:*(const char *const *)p]; break;
    case '*':
        if (*(const char *const *)p) {
            _count++;
            [self _bn_byte:TAG_NEW];
        }
        [self _bn_shared:*(const char *const *)p];
        break;
    case 'c': case 'C': case 'B': [_out appendBytes:p length:1]; break;
    case 's': [self _bn_integer:*(const short *)p]; break;
    case 'S': [self _bn_unsigned:*(const unsigned short *)p]; break;
    case 'i': [self _bn_integer:*(const int *)p]; break;
    case 'I': [self _bn_unsigned:*(const unsigned int *)p]; break;
    case 'l': case 'q': [self _bn_integer:*(const int64_t *)p]; break;
    case 'L': case 'Q': [self _bn_unsigned:*(const uint64_t *)p]; break;
    case 'f': {
        float f = *(const float *)p;
        if (f > -1e6f && f < 1e6f && f == (float)(int)f && !(f == 0 && __builtin_signbit(f))) [self _bn_integer:(int)f];
        else [self _bn_tag:TAG_FLOAT bytes:&f length:4];
        break;
    }
    case 'd': {
        double d = *(const double *)p;
        if (d > -1e9 && d < 1e9 && d == (double)(int)d && !(d == 0 && __builtin_signbit(d))) [self _bn_integer:(int)d];
        else [self _bn_tag:TAG_FLOAT bytes:&d length:8];
        break;
    }
    case '[': {
        char *element;
        unsigned long n = strtoul(type + 1, &element, 10);
        if (*element == 'c' || *element == 'C') {
            [_out appendBytes:p length:n];
            break;
        }
        for (unsigned long i = 0; i < n; i++) [self _bn_value:(const char *)p + i * (size / n) type:element];
        break;
    }
    case '{': {
        const char *field = fields_of(type);
        if (!field) [NSException raise:NSInvalidArgumentException format:@"type %s does not say what it holds", type];
        for (NSUInteger at = 0; *field && *field != '}';) {
            type_after(field, &size, &align);
            at = (at + align - 1) / align * align;
            field = [self _bn_value:(const char *)p + at type:field];
            at += size;
        }
        break;
    }
    default: [NSException raise:NSInvalidArgumentException format:@"type %s cannot be archived", type];
    }
    return rest;
}
- (void)encodeValueOfObjCType:(const char *)type at:(const void *)address {
    [self _bn_start];
    [self _bn_shared:type];
    [self _bn_value:address type:type];
}
- (void)encodeValuesOfObjCTypes:(const char *)types, ... {
    [self _bn_start];
    [self _bn_shared:types];
    va_list args;
    va_start(args, types);
    while (*types) types = [self _bn_value:va_arg(args, const void *) type:types];
    va_end(args);
}
- (void)encodeObject:(id)object { [self encodeValueOfObjCType:"@" at:&object]; }
- (void)encodeBytes:(const void *)bytes length:(NSUInteger)length {
    [self _bn_start];
    [self _bn_shared:"+"];
    [self _bn_text:bytes length:length];
}
/* Conditional objects go in when something else needs them. What that is
 * shows once everything has been written, so it is written twice. */
- (void)encodeRootObject:(id)object {
    NSArchiver *scout = [[NSArchiver alloc] initForWritingWithMutableData:[NSMutableData data]];
    scout->_scouting = YES;
    for (id key in _replaced) [scout->_replaced setObject:[_replaced objectForKey:key] forKey:key];
    [scout encodeObject:object];
    _reached = scout->_objects;
    [self encodeObject:object];
    _reached = nil;
}
- (void)encodeConditionalObject:(id)object {
    if (_scouting) return;
    if (!_reached) [NSException raise:NSInvalidArgumentException format:@"*** -[NSArchiver encodeConditionalObject:]: call encodeRootObject: first"];
    id other = object ? [_replaced objectForKey:object] ?: object : nil;
    [self encodeObject:other && [_reached objectForKey:other] ? object : nil];
}
- (void)encodeObject:(id)object forKey:(NSString *)key {
    [NSException raise:NSInvalidArgumentException format:@"*** -encodeObject:forKey: (%@): NSArchiver writes no keys", key];
}
@end

/* ---- reading ---- */
@interface BNArchivedClass : NSObject {
  @public
    NSString *name;
    NSInteger version;
    BNArchivedClass *above;
}
@end
@implementation BNArchivedClass
@end

static NSMutableDictionary<NSString *, NSString *> *known_names(void) {
    static NSMutableDictionary *names;
    static dispatch_once_t once;
    dispatch_once(&once, ^{ names = [NSMutableDictionary dictionary]; });
    return names;
}

@implementation NSUnarchiver {
    NSData *_in;
    NSUInteger _at;
    BOOL _swapped;
    unsigned int _system;
    NSMutableArray<NSData *> *_strings;   /* each with a final zero */
    NSMutableArray *_objects;             /* objects, BNArchivedClass and C strings */
    NSMutableDictionary<NSString *, NSString *> *_names;
    NSMutableDictionary<NSString *, NSNumber *> *_versions;
    NSMapTable *_replaced;
}
+ (id)unarchiveObjectWithData:(NSData *)data { return [[[self alloc] initForReadingWithData:data] decodeObject]; }
+ (id)unarchiveObjectWithFile:(NSString *)path {
    NSData *data = [NSData dataWithContentsOfFile:path];
    return data ? [self unarchiveObjectWithData:data] : nil;
}
- (instancetype)initForReadingWithData:(NSData *)data {
    if (!(self = [super init])) return nil;
    if (!data) [NSException raise:NSInvalidArgumentException format:@"*** -[NSUnarchiver initForReadingWithData:]: data is nil"];
    _in = [data copy];
    _strings = [NSMutableArray array];
    _objects = [NSMutableArray array];
    _names = [NSMutableDictionary dictionary];
    _versions = [NSMutableDictionary dictionary];
    _replaced = identity_table();
    const char *bytes = _in.bytes;
    BOOL little = _in.length > 13 && !memcmp(bytes + 1, "\x0bstreamtyped", 12), big = _in.length > 13 && !memcmp(bytes + 1, "\x0btypedstream", 12);
    if (!little && !big) INCONSISTENT(@"*** -[NSUnarchiver initForReadingWithData:]: incomprehensible archive");
    _swapped = big;
    _at = 13;
    _system = (unsigned int)[self _bn_unsigned:[self _bn_byte]];
    return self;
}
- (unsigned int)systemVersion { return _system; }
- (BOOL)isAtEnd { return _at >= _in.length; }
+ (void)decodeClassName:(NSString *)archived asClassName:(NSString *)name {
    @synchronized(known_names()) { known_names()[archived] = name; }
}
+ (NSString *)classNameDecodedForArchiveClassName:(NSString *)archived {
    @synchronized(known_names()) { return known_names()[archived] ?: archived; }
}
- (void)decodeClassName:(NSString *)archived asClassName:(NSString *)name { _names[archived] = name; }
- (NSString *)classNameDecodedForArchiveClassName:(NSString *)archived {
    return _names[archived] ?: [NSUnarchiver classNameDecodedForArchiveClassName:archived];
}
- (void)replaceObject:(id)object withObject:(id)other { [_replaced setObject:other forKey:object]; }
- (NSInteger)versionForClassName:(NSString *)name {
    NSNumber *version = _versions[name];
    return version ? version.integerValue : NSNotFound;
}

- (const void *)_bn_take:(NSUInteger)length {
    if (length > _in.length - _at) INCONSISTENT(@"*** NSUnarchiver: the archive ends in the middle of a value");
    const void *p = (const char *)_in.bytes + _at;
    _at += length;
    return p;
}
- (int)_bn_byte { return *(const int8_t *)[self _bn_take:1]; }
- (uint64_t)_bn_bits:(NSUInteger)size {
    const uint8_t *p = [self _bn_take:size];
    uint64_t v = 0;
    for (NSUInteger i = 0; i < size; i++) v |= (uint64_t)p[_swapped ? size - 1 - i : i] << (8 * i);
    return v;
}
- (int64_t)_bn_integer:(int)head {
    if (head > LAST_TAG) return head;
    if (head == TAG_INT2) return (int16_t)[self _bn_bits:2];
    if (head == TAG_INT4) return (int32_t)[self _bn_bits:4];
    if (head == TAG_INT8) return (int64_t)[self _bn_bits:8];
    INCONSISTENT(@"*** NSUnarchiver: a number was expected, not the tag %d", head);
    return 0;
}
- (uint64_t)_bn_unsigned:(int)head {
    if (head > LAST_TAG) return (uint8_t)head;
    if (head == TAG_INT2) return [self _bn_bits:2];
    if (head == TAG_INT4) return [self _bn_bits:4];
    return (uint64_t)[self _bn_integer:head];
}
- (NSUInteger)_bn_place:(int)head in:(NSArray *)table {
    int64_t n = [self _bn_integer:head] - FIRST_NUMBER;
    if (n < 0 || n >= (int64_t)table.count) INCONSISTENT(@"*** NSUnarchiver: reference to something not in the archive");
    return (NSUInteger)n;
}
- (NSData *)_bn_text:(int)head {
    if (head == TAG_NIL) return nil;
    uint64_t length = [self _bn_unsigned:head];
    return [NSData dataWithBytes:[self _bn_take:length] length:length];
}
- (NSData *)_bn_shared:(int)head {
    if (head == TAG_NIL) return nil;
    if (head != TAG_NEW) return _strings[[self _bn_place:head in:_strings]];
    NSMutableData *s = [[self _bn_text:[self _bn_byte]] mutableCopy];
    if (!s) INCONSISTENT(@"*** NSUnarchiver: a string is missing");
    [s appendBytes:"" length:1];
    [_strings addObject:s];
    return s;
}
- (id)_bn_again:(int)head of:(Class)kind {
    id o = _objects[[self _bn_place:head in:_objects]];
    BOOL fits = kind ? [o isKindOfClass:kind] : ![o isKindOfClass:[BNArchivedClass class]];
    if (!fits) INCONSISTENT(@"*** NSUnarchiver: reference to something of another kind");
    return o == [NSNull null] ? nil : o;
}
- (BNArchivedClass *)_bn_class:(int)head {
    if (head == TAG_NIL) return nil;
    if (head != TAG_NEW) return [self _bn_again:head of:[BNArchivedClass class]];
    BNArchivedClass *c = [BNArchivedClass new];
    [_objects addObject:c];
    NSData *name = [self _bn_shared:[self _bn_byte]];
    if (!name) INCONSISTENT(@"*** NSUnarchiver: a class has no name");
    c->name = [self classNameDecodedForArchiveClassName:[NSString stringWithUTF8String:name.bytes] ?: @""];
    c->version = [self _bn_integer:[self _bn_byte]];
    _versions[c->name] = @(c->version);
    c->above = [self _bn_class:[self _bn_byte]];
    return c;
}
- (id)_bn_object:(int)head {
    if (head == TAG_NIL) return nil;
    if (head != TAG_NEW) {
        id o = [self _bn_again:head of:Nil];
        return o ? [_replaced objectForKey:o] ?: o : nil;
    }
    NSUInteger place = _objects.count;
    [_objects addObject:[NSNull null]];
    BNArchivedClass *archived = [self _bn_class:[self _bn_byte]];
    Class c = archived ? NSClassFromString(archived->name) : Nil;
    if (!c) INCONSISTENT(@"*** class error for '%@': class not loaded", archived ? archived->name : @"nil");
    BOOL public = NO;
    id object = [self _bn_contentsOf:c place:place public:&public];
    if (!public) {
        if (![c instancesRespondToSelector:@selector(initWithCoder:)])
            INCONSISTENT(@"*** -[NSUnarchiver decodeObject]: %@ cannot be unarchived", archived->name);
        object = [c alloc];
        _objects[place] = object ?: [NSNull null];
        object = [object initWithCoder:self];
        object = [object awakeAfterUsingCoder:self];
    }
    _objects[place] = object ?: [NSNull null];
    /* what this version of the class did not ask for */
    int next;
    while ((next = [self _bn_byte]) != TAG_END) {
        const char *types = [self _bn_shared:next].bytes;
        if (!types) INCONSISTENT(@"*** NSUnarchiver: values without a type");
        while (*types) types = [self _bn_value:NULL type:types];
    }
    return object ? [_replaced objectForKey:object] ?: object : nil;
}
- (id)_bn_contentsOf:(Class)c place:(NSUInteger)place public:(BOOL *)public {
    *public = YES;
    if (is_public(c, [NSString class], [NSMutableString class])) {
        [self _bn_types:"+"];
        NSData *text = [self _bn_text:[self _bn_byte]];
        return text ? [[c alloc] initWithData:text encoding:NSUTF8StringEncoding] : nil;
    }
    if (is_public(c, [NSArray class], [NSMutableArray class]) || is_public(c, [NSSet class], [NSMutableSet class])) {
        BOOL set = is_public(c, [NSSet class], [NSMutableSet class]);
        int count = 0;
        [self decodeValueOfObjCType:set ? "I" : "i" at:&count];
        id all = set ? [NSMutableSet set] : [NSMutableArray array];
        _objects[place] = all;
        while (count-- > 0) {
            id o = [self decodeObject];
            if (o) [all addObject:o];
        }
        return c == [NSArray class] || c == [NSSet class] ? [all copy] : all;
    }
    if (is_public(c, [NSDictionary class], [NSMutableDictionary class])) {
        int count = 0;
        [self decodeValueOfObjCType:"i" at:&count];
        NSMutableDictionary *all = [NSMutableDictionary dictionary];
        _objects[place] = all;
        while (count-- > 0) {
            id key = [self decodeObject], value = [self decodeObject];
            if (key && value) all[key] = value;
        }
        return c == [NSDictionary class] ? [all copy] : all;
    }
    if (is_public(c, [NSData class], [NSMutableData class])) {
        NSData *data = [self decodeDataObject];
        return c == [NSData class] ? [data copy] : data;
    }
    if (c == [NSDate class]) {
        double t = 0;
        [self decodeValueOfObjCType:"d" at:&t];
        return [NSDate dateWithTimeIntervalSinceReferenceDate:t];
    }
    if (c == [NSNull class]) return [NSNull null];
    if (c == [NSURL class]) {
        char relative = 0;
        [self decodeValueOfObjCType:"c" at:&relative];
        NSURL *base = relative ? [self decodeObject] : nil;
        NSString *text = [self decodeObject];
        return text ? [NSURL URLWithString:text relativeToURL:base] : nil;
    }
    if (c == [NSNumber class] || c == [NSValue class]) {
        [self _bn_types:"*"];
        NSData *type = [self _bn_cString:[self _bn_byte]];
        if (!type || strpbrk(type.bytes, "@#:*%+^?!b")) INCONSISTENT(@"*** NSUnarchiver: a value of a type that cannot be archived");
        NSUInteger size, align;
        type_after(type.bytes, &size, &align);
        [self _bn_types:type.bytes];
        /* a value takes at least its own bytes' worth of archive when it is an array */
        if (size > 1 << 20) INCONSISTENT(@"*** NSUnarchiver: a value of %lu bytes", (unsigned long)size);
        NSMutableData *bytes = [NSMutableData dataWithLength:MAX(size, 1)];
        [self _bn_value:bytes.mutableBytes type:type.bytes];
        return c == [NSValue class] ? [NSValue valueWithBytes:bytes.bytes objCType:type.bytes]
                                    : [self _bn_number:bytes.bytes type:*(const char *)type.bytes];
    }
    if (is_public(c, [NSAttributedString class], [NSMutableAttributedString class])) {
        NSString *text = [self decodeObject] ?: @"";
        NSMutableAttributedString *all = [[NSMutableAttributedString alloc] initWithString:text];
        NSMutableArray<NSDictionary *> *known = [NSMutableArray array];
        for (NSUInteger at = 0; at < text.length;) {
            int number = 0;
            unsigned int length = 0;
            [self decodeValuesOfObjCTypes:"iI", &number, &length];
            if (number == (int)known.count + 1) [known addObject:[self decodeObject] ?: @{}];
            if (number < 1 || number > (int)known.count || !length || length > text.length - at)
                INCONSISTENT(@"*** NSUnarchiver: a run of attributes does not fit its text");
            [all setAttributes:known[(NSUInteger)number - 1] range:NSMakeRange(at, length)];
            at += length;
        }
        return c == [NSAttributedString class] ? [all copy] : all;
    }
    *public = NO;
    return nil;
}
- (NSNumber *)_bn_number:(const void *)p type:(char)type {
    switch (type) {
    case 'B': return @(*(const bool *)p);
    case 'c': return @(*(const char *)p);
    case 'C': return @(*(const unsigned char *)p);
    case 's': return @(*(const short *)p);
    case 'S': return @(*(const unsigned short *)p);
    case 'i': return @(*(const int *)p);
    case 'I': return @(*(const unsigned int *)p);
    case 'l': case 'q': return @(*(const long long *)p);
    case 'L': case 'Q': return @(*(const unsigned long long *)p);
    case 'f': return @(*(const float *)p);
    case 'd': return @(*(const double *)p);
    }
    INCONSISTENT(@"*** NSUnarchiver: a number of type %c", type);
    return nil;
}
- (NSData *)_bn_cString:(int)head {
    if (head == TAG_NIL) return nil;
    if (head != TAG_NEW) return [self _bn_again:head of:[NSData class]];
    NSData *s = [self _bn_shared:[self _bn_byte]] ?: [NSData dataWithBytes:"" length:1];
    [_objects addObject:s];
    return s;
}
/* The next group must hold these types; long and long long are the same. */
- (void)_bn_types:(const char *)wanted {
    const char *found = [self _bn_shared:[self _bn_byte]].bytes ?: "";
    const char *w = wanted, *f = found;
    for (; *w && *f; w++, f++) {
        char a = *w == 'l' ? 'q' : *w == 'L' ? 'Q' : *w, b = *f == 'l' ? 'q' : *f == 'L' ? 'Q' : *f;
        if (a != b) break;
    }
    if (*w || *f) INCONSISTENT(@"*** NSUnarchiver: the archive holds type '%s' where '%s' was expected", found, wanted);
}
/* Reads the first value of `type` into `p`, or past it when p is NULL;
 * returns the rest of the types. An object belongs to the caller. */
- (const char *)_bn_value:(void *)p type:(const char *)type {
    NSUInteger size, align;
    const char *rest = type_after(type, &size, &align);
    type = unqualified(type);
    switch (*type) {
    case '@': {
        id o = [self _bn_object:[self _bn_byte]];
        if (p) *(void **)p = o ? bn_retain((__bridge void *)o) : NULL;
        break;
    }
    case '#': {
        BNArchivedClass *c = [self _bn_class:[self _bn_byte]];
        if (p) *(void **)p = c ? (__bridge void *)NSClassFromString(c->name) : NULL;
        break;
    }
    case ':': {
        NSData *s = [self _bn_shared:[self _bn_byte]];
        if (p) *(SEL *)p = s ? sel_registerName(s.bytes) : NULL;
        break;
    }
    case '*': case '%': {
        NSData *s = *type == '*' ? [self _bn_cString:[self _bn_byte]] : [self _bn_shared:[self _bn_byte]];
        if (p) *(char **)p = s ? strdup(s.bytes) : NULL;
        break;
    }
    case '+': {
        NSData *s = [self _bn_text:[self _bn_byte]];
        if (p) *(char **)p = s ? strndup(s.bytes, s.length) : NULL;
        break;
    }
    case 'c': case 'C': case 'B': {
        const void *b = [self _bn_take:1];
        if (p) memcpy(p, b, 1);
        break;
    }
    case 's': case 'i': case 'l': case 'q': {
        int64_t v = [self _bn_integer:[self _bn_byte]];
        if (p) memcpy(p, &v, size);
        break;
    }
    case 'S': case 'I': case 'L': case 'Q': {
        uint64_t v = [self _bn_unsigned:[self _bn_byte]];
        if (p) memcpy(p, &v, size);
        break;
    }
    case 'f': case 'd': {
        int head = [self _bn_byte];
        double d;
        float f;
        if (head != TAG_FLOAT) {
            d = (double)[self _bn_integer:head];
            f = (float)d;
        } else if (*type == 'f') {
            uint32_t bits = (uint32_t)[self _bn_bits:4];
            memcpy(&f, &bits, 4);
            d = f;
        } else {
            uint64_t bits = [self _bn_bits:8];
            memcpy(&d, &bits, 8);
            f = (float)d;
        }
        if (p) memcpy(p, *type == 'f' ? (void *)&f : (void *)&d, size);
        break;
    }
    case '[': {
        char *element;
        unsigned long n = strtoul(type + 1, &element, 10);
        if (*element == 'c' || *element == 'C') {
            const void *b = [self _bn_take:n];
            if (p) memcpy(p, b, n);
            break;
        }
        for (unsigned long i = 0; i < n; i++) [self _bn_value:p ? (char *)p + i * (size / n) : NULL type:element];
        break;
    }
    case '{': {
        const char *field = fields_of(type);
        if (!field) INCONSISTENT(@"*** NSUnarchiver: type %s does not say what it holds", type);
        for (NSUInteger at = 0; *field && *field != '}';) {
            type_after(field, &size, &align);
            at = (at + align - 1) / align * align;
            field = [self _bn_value:p ? (char *)p + at : NULL type:field];
            at += size;
        }
        break;
    }
    default: INCONSISTENT(@"*** NSUnarchiver: type %s cannot be unarchived", type);
    }
    return rest;
}
- (void)decodeValueOfObjCType:(const char *)type at:(void *)data {
    [self _bn_types:type];
    [self _bn_value:data type:type];
}
- (void)decodeValuesOfObjCTypes:(const char *)types, ... {
    [self _bn_types:types];
    va_list args;
    va_start(args, types);
    while (*types) types = [self _bn_value:va_arg(args, void *) type:types];
    va_end(args);
}
- (id)decodeObject {
    [self _bn_types:"@"];
    return [self _bn_object:[self _bn_byte]];
}
- (void *)decodeBytesWithReturnedLength:(NSUInteger *)length {
    [self _bn_types:"+"];
    __autoreleasing NSData *data = [self _bn_text:[self _bn_byte]];
    *length = data.length;
    return (void *)data.bytes;
}
- (id)decodeObjectForKey:(NSString *)key {
    [NSException raise:NSInvalidArgumentException format:@"*** -decodeObjectForKey: (%@): NSUnarchiver reads no keys", key];
    return nil;
}
@end
