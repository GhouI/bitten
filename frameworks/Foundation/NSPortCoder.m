/* NSPortCoder: arguments and results of distributed objects as bytes.
 *
 * An object is a tag and what the tag says. A plain object goes as a number
 * the receiver makes a proxy for; strings, numbers, dates, data and
 * collections are copied unless the method says byref; other objects are
 * copied where it says bycopy and they can be coded. A coded object is its
 * class name and the values its -encodeWithCoder: wrote, each either under a
 * key or in turn. */
#import "FoundationInternal.h"
#import "NSPortInternal.h"

enum {
    T_NIL, T_MINE, T_YOURS, T_THIRD, T_STRING, T_DATA, T_NUMBER, T_DECIMAL, T_DATE, T_ARRAY, T_DICTIONARY, T_SET,
    T_NULL, T_VALUE, T_URL, T_CLASS, T_PORT, T_CODED, T_AGAIN, /* an object already in this message */
    T_MUTABLE = 0x80
};
enum { V_END, V_KEYED, V_NEXT };

extern void *bn_retain(void *obj) __asm__("_objc_retain");
extern void *bn_autorelease(void *obj) __asm__("_objc_autorelease");

@implementation NSObject (NSDistributedObjects)
- (Class)classForPortCoder { return self.classForCoder; }
- (id)replacementObjectForPortCoder:(NSPortCoder *)coder {
    if (coder.isBycopy && [self respondsToSelector:@selector(encodeWithCoder:)]) return self;
    return [NSDistantObject proxyWithLocal:self connection:coder.connection];
}
@end
#define COPIED_UNLESS_BYREF(cls) \
    @implementation cls (BittenPortCoding) \
    - (id)replacementObjectForPortCoder:(NSPortCoder *)coder { \
        return coder.isByref ? [NSDistantObject proxyWithLocal:self connection:coder.connection] : self; \
    } \
    @end
COPIED_UNLESS_BYREF(NSString)
COPIED_UNLESS_BYREF(NSValue)
COPIED_UNLESS_BYREF(NSDate)
COPIED_UNLESS_BYREF(NSData)
COPIED_UNLESS_BYREF(NSArray)
COPIED_UNLESS_BYREF(NSDictionary)
COPIED_UNLESS_BYREF(NSSet)
COPIED_UNLESS_BYREF(NSURL)
COPIED_UNLESS_BYREF(NSNull)
COPIED_UNLESS_BYREF(NSPort)

@interface NSConnection (BittenPortCoder)
- (NSDistantObject *)_bn_proxyFor:(uint64_t)number;
- (uint64_t)_bn_export:(id)object;
- (id)_bn_exportedObject:(uint64_t)number;
- (void)_bn_adopt:(uint64_t)number;
+ (id)_bn_localObject:(uint64_t)number;
@end
@interface NSDistantObject (BittenPortCoder)
- (id)_bn_local;
- (uint64_t)_bn_number;
@end

/* What a coded object wrote, while it is being read. */
@interface BNCodedValues : NSObject {
  @public
    NSMutableDictionary *keyed;
    NSMutableArray *inTurn;
    NSUInteger next;
}
@end
@implementation BNCodedValues
@end

static const char *unqualified(const char *t) {
    while (*t && strchr("rnNoORVA", *t)) t++;
    return t;
}
/* Whether a struct's bytes mean the same in another process. */
static BOOL is_flat(const char *t) {
    BOOL quoted = NO;
    for (; *t; t++) {
        if (*t == '"') quoted = !quoted;
        if (quoted) continue;
        if ((*t == '{' || *t == '(') && strchr(t, '=')) t = strchr(t, '='); /* past the name */
        else if (strchr("@#:*^", *t)) return NO;
    }
    return YES;
}

@implementation NSPortCoder {
    NSConnection *_connection;
    BOOL _bycopy, _byref;
    NSMutableData *_out;
    NSData *_in;
    size_t _at;
    NSMapTable *_sent;          /* object -> its place among those sent */
    uint64_t _sentCount;
    NSMutableArray *_received;  /* the same places */
    BNCodedValues *_values;
    id _kept;
    BOOL _coding;               /* inside -encodeWithCoder: */
}
- (instancetype)_bn_initWriting:(NSConnection *)connection {
    if ((self = [super init])) {
        _connection = connection;
        _out = [NSMutableData data];
    }
    return self;
}
- (instancetype)_bn_initReading:(NSData *)data at:(size_t)offset connection:(NSConnection *)connection {
    if ((self = [super init])) {
        _connection = connection;
        _in = data;
        _at = offset;
        _received = [NSMutableArray array];
    }
    return self;
}
- (NSMutableData *)_bn_data { return _out; }
/* Something that must last as long as the reading. */
- (void)_bn_keep:(id)object { _kept = object; }
- (NSConnection *)connection { return _connection; }
- (BOOL)isBycopy { return _bycopy; }
- (BOOL)isByref { return _byref; }

/* ---- bytes ---- */
- (void)_bn_putByte:(uint8_t)b { [_out appendBytes:&b length:1]; }
- (void)_bn_putNumber:(uint64_t)n { [_out appendBytes:&n length:8]; }
- (void)_bn_putBytes:(const void *)bytes length:(size_t)length { [_out appendBytes:bytes length:length]; }
- (void)_bn_putBlock:(const void *)bytes length:(size_t)length {
    [self _bn_putNumber:length];
    [_out appendBytes:bytes length:length];
}
- (void)_bn_putString:(const char *)s { [self _bn_putBlock:s length:strlen(s)]; }

- (const void *)_bn_take:(uint64_t)length {
    if (length > _in.length || _at > _in.length - length)
        [NSException raise:NSPortReceiveException format:@"message is shorter than its contents"];
    const void *p = (const char *)_in.bytes + _at;
    _at += length;
    return p;
}
- (uint8_t)_bn_byte { return *(const uint8_t *)[self _bn_take:1]; }
- (uint64_t)_bn_number {
    uint64_t n;
    memcpy(&n, [self _bn_take:8], 8);
    return n;
}
- (NSData *)_bn_bytes {
    uint64_t length = [self _bn_number];
    return [NSData dataWithBytes:[self _bn_take:length] length:length];
}
- (NSString *)_bn_string { return [[NSString alloc] initWithData:[self _bn_bytes] encoding:NSUTF8StringEncoding] ?: @""; }
- (NSData *)_bn_rest { return [_in subdataWithRange:NSMakeRange(_at, _in.length - _at)]; }

/* ---- objects ---- */
- (void)_bn_putObject:(id)object bycopy:(BOOL)bycopy byref:(BOOL)byref {
    BOOL savedCopy = _bycopy, savedRef = _byref;
    _bycopy = bycopy;
    _byref = byref;
    [self _bn_put:object];
    _bycopy = savedCopy;
    _byref = savedRef;
}
- (void)_bn_putReference:(NSDistantObject *)proxy {
    id local = [proxy _bn_local];
    NSConnection *of = proxy.connectionForProxy;
    if (local) {
        [self _bn_putByte:T_MINE];
        [self _bn_putNumber:[_connection _bn_export:local]];
    } else if (of == _connection) {
        [self _bn_putByte:T_YOURS];
        [self _bn_putNumber:[proxy _bn_number]];
    } else { /* an object of a third process */
        [self _bn_putByte:T_THIRD];
        [self _bn_putNumber:[of.sendPort _bn_number]];
        [self _bn_putString:[of.sendPort _bn_address].UTF8String];
        [self _bn_putNumber:[proxy _bn_number]];
    }
}
static BOOL is_proxy(id object) { return [object isProxy]; }

- (void)_bn_put:(id)original {
    if (!original) {
        [self _bn_putByte:T_NIL];
        return;
    }
    if (object_isClass(original)) {
        [self _bn_putByte:T_CLASS];
        [self _bn_putString:class_getName(original)];
        return;
    }
    if (object_getClass(original) == [NSDistantObject class]) {
        [self _bn_putReference:original];
        return;
    }
    id object = is_proxy(original) ? [NSDistantObject proxyWithLocal:original connection:_connection]
                                   : [original replacementObjectForPortCoder:self];
    if (!object) {
        [self _bn_putByte:T_NIL];
        return;
    }
    if (object_getClass(object) == [NSDistantObject class]) {
        [self _bn_putReference:object];
        return;
    }
    if ([object isKindOfClass:[NSString class]]) {
        NSData *utf8 = [object dataUsingEncoding:NSUTF8StringEncoding];
        [self _bn_putByte:T_STRING | ([object isKindOfClass:[NSMutableString class]] ? T_MUTABLE : 0)];
        [self _bn_putByte:utf8 != nil];
        if (!utf8) utf8 = [object dataUsingEncoding:NSUTF16LittleEndianStringEncoding]; /* half a surrogate pair */
        [self _bn_putBlock:utf8.bytes length:utf8.length];
        return;
    }
    if ([object isKindOfClass:[NSData class]]) {
        [self _bn_putByte:T_DATA | ([object isKindOfClass:[NSMutableData class]] ? T_MUTABLE : 0)];
        [self _bn_putBlock:[object bytes] length:[object length]];
        return;
    }
    if ([object isKindOfClass:[NSDecimalNumber class]]) {
        [self _bn_putByte:T_DECIMAL];
        [self _bn_putString:[object stringValue].UTF8String];
        return;
    }
    if ([object isKindOfClass:[NSNumber class]]) {
        char type = object == (id)kCFBooleanTrue || object == (id)kCFBooleanFalse ? 'B' : *[object objCType];
        uint64_t bits = 0;
        if (type == 'd' || type == 'f') {
            double d = [object doubleValue];
            memcpy(&bits, &d, 8);
        } else {
            bits = strchr("QLISC", type) ? [object unsignedLongLongValue] : (uint64_t)[object longLongValue];
        }
        [self _bn_putByte:T_NUMBER];
        [self _bn_putByte:(uint8_t)type];
        [self _bn_putNumber:bits];
        return;
    }
    if ([object isKindOfClass:[NSDate class]]) {
        double t = [object timeIntervalSinceReferenceDate];
        [self _bn_putByte:T_DATE];
        [self _bn_putBytes:&t length:8];
        return;
    }
    if ([object isKindOfClass:[NSNull class]]) {
        [self _bn_putByte:T_NULL];
        return;
    }
    if ([object isKindOfClass:[NSURL class]]) {
        [self _bn_putByte:T_URL];
        [self _bn_putString:[object absoluteString].UTF8String];
        return;
    }
    if ([object isKindOfClass:[NSPort class]]) {
        [self _bn_putByte:T_PORT];
        [self _bn_putNumber:[object _bn_number]];
        [self _bn_putString:[object _bn_address].UTF8String];
        return;
    }
    if ([object isKindOfClass:[NSValue class]]) {
        const char *type = [object objCType];
        if (!is_flat(type))
            [NSException raise:NSInvalidArgumentException format:@"a value of type %s means nothing to another process", type];
        NSUInteger size;
        NSGetSizeAndAlignment(type, &size, NULL);
        NSMutableData *bytes = [NSMutableData dataWithLength:size];
        [object getValue:bytes.mutableBytes];
        [self _bn_putByte:T_VALUE];
        [self _bn_putString:type];
        [self _bn_putBlock:bytes.bytes length:size];
        return;
    }

    /* From here on an object that comes again is told by its place. */
    if (!_sent)
        _sent = [[NSMapTable alloc] initWithKeyOptions:NSPointerFunctionsStrongMemory | NSPointerFunctionsObjectPointerPersonality
                                          valueOptions:NSPointerFunctionsStrongMemory capacity:0];
    NSNumber *place = [_sent objectForKey:object];
    if (place) {
        [self _bn_putByte:T_AGAIN];
        [self _bn_putNumber:place.unsignedLongLongValue];
        return;
    }
    [_sent setObject:@(_sentCount++) forKey:object];
    if ([object isKindOfClass:[NSArray class]] || [object isKindOfClass:[NSSet class]]) {
        BOOL set = [object isKindOfClass:[NSSet class]];
        BOOL mutable = [object isKindOfClass:set ? [NSMutableSet class] : [NSMutableArray class]];
        [self _bn_putByte:(set ? T_SET : T_ARRAY) | (mutable ? T_MUTABLE : 0)];
        [self _bn_putNumber:[object count]];
        for (id o in object) [self _bn_put:o];
        return;
    }
    if ([object isKindOfClass:[NSDictionary class]]) {
        [self _bn_putByte:T_DICTIONARY | ([object isKindOfClass:[NSMutableDictionary class]] ? T_MUTABLE : 0)];
        [self _bn_putNumber:[object count]];
        for (id key in object) {
            [self _bn_put:key];
            [self _bn_put:[object objectForKey:key]];
        }
        return;
    }
    if (![object respondsToSelector:@selector(encodeWithCoder:)])
        [NSException raise:NSInvalidArgumentException format:@"%@ cannot be sent bycopy: it does not conform to NSCoding",
                                                             [object class]];
    [self _bn_putByte:T_CODED];
    [self _bn_putString:class_getName([object classForPortCoder])];
    BOOL outer = _coding;
    _coding = YES;
    [object encodeWithCoder:self];
    _coding = outer;
    [self _bn_putByte:V_END];
}

- (id)_bn_again:(uint64_t)place {
    if (place >= _received.count) [NSException raise:NSPortReceiveException format:@"reference to an object not sent"];
    return _received[place];
}
- (id)_bn_coded {
    NSString *name = [self _bn_string];
    Class cls = NSClassFromString(name);
    if (![cls instancesRespondToSelector:@selector(initWithCoder:)])
        [NSException raise:NSInvalidUnarchiveOperationException format:@"class %@ is not known here or cannot be decoded", name];
    id object = [cls alloc];
    NSUInteger place = _received.count;
    [_received addObject:object ?: [NSNull null]];
    BNCodedValues *values = [BNCodedValues new], *outer = _values;
    values->keyed = [NSMutableDictionary dictionary];
    values->inTurn = [NSMutableArray array];
    uint8_t kind;
    while ((kind = [self _bn_byte]) != V_END) {
        NSString *key = kind == V_KEYED ? [self _bn_string] : nil;
        id value = [self _bn_object] ?: [NSNull null];
        if (key) values->keyed[key] = value;
        else [values->inTurn addObject:value];
    }
    _values = values;
    object = [object initWithCoder:self];
    object = [object awakeAfterUsingCoder:self];
    _values = outer;
    _received[place] = object ?: [NSNull null];
    return object;
}
- (id)_bn_object {
    uint8_t tag = [self _bn_byte];
    BOOL mutable = (tag & T_MUTABLE) != 0;
    switch (tag & ~T_MUTABLE) {
    case T_NIL: return nil;
    case T_MINE: return [_connection _bn_proxyFor:[self _bn_number]];
    case T_YOURS: {
        uint64_t number = [self _bn_number];
        id object = [_connection _bn_exportedObject:number];
        if (!object) [NSException raise:NSObjectInaccessibleException format:@"no object %llu", (unsigned long long)number];
        return object;
    }
    case T_THIRD: {
        uint64_t port = [self _bn_number];
        NSString *address = [self _bn_string];
        uint64_t number = [self _bn_number];
        NSPort *to = [NSPort _bn_portWithNumber:port address:address];
        if (!to || [to _bn_isLocal]) { /* one of our own, by way of others */
            id object = [NSConnection _bn_localObject:number];
            if (!object) [NSException raise:NSObjectInaccessibleException format:@"no object %llu", (unsigned long long)number];
            return object;
        }
        NSConnection *third = [NSConnection connectionWithReceivePort:_connection.receivePort sendPort:to];
        if (!third) [NSException raise:NSObjectNotAvailableException format:@"cannot reach the process of a passed object"];
        [third _bn_adopt:number];
        return [third _bn_proxyFor:number];
    }
    case T_STRING: {
        NSStringEncoding encoding = [self _bn_byte] ? NSUTF8StringEncoding : NSUTF16LittleEndianStringEncoding;
        NSData *data = [self _bn_bytes];
        return [[mutable ? [NSMutableString class] : [NSString class] alloc] initWithData:data encoding:encoding];
    }
    case T_DATA: {
        NSData *data = [self _bn_bytes];
        return mutable ? [NSMutableData dataWithData:data] : data;
    }
    case T_DECIMAL: return [NSDecimalNumber decimalNumberWithString:[self _bn_string]];
    case T_NUMBER: {
        char type = (char)[self _bn_byte];
        uint64_t bits = [self _bn_number];
        double d;
        memcpy(&d, &bits, 8);
        switch (type) {
        case 'B': return bits ? @YES : @NO;
        case 'c': return @((char)bits);
        case 'C': return @((unsigned char)bits);
        case 's': return @((short)bits);
        case 'S': return @((unsigned short)bits);
        case 'i': return @((int)bits);
        case 'I': return @((unsigned int)bits);
        case 'f': return @((float)d);
        case 'd': return @(d);
        case 'Q': case 'L': return @((unsigned long long)bits);
        default: return @((long long)bits);
        }
    }
    case T_DATE: {
        double t;
        memcpy(&t, [self _bn_take:8], 8);
        return [NSDate dateWithTimeIntervalSinceReferenceDate:t];
    }
    case T_NULL: return [NSNull null];
    case T_URL: return [NSURL URLWithString:[self _bn_string]];
    case T_CLASS: {
        NSString *name = [self _bn_string];
        Class cls = NSClassFromString(name);
        if (!cls) [NSException raise:NSObjectNotAvailableException format:@"class %@ is not known here", name];
        return cls;
    }
    case T_PORT: {
        uint64_t number = [self _bn_number];
        return [NSPort _bn_portWithNumber:number address:[self _bn_string]];
    }
    case T_VALUE: {
        NSString *type = [self _bn_string];
        NSData *bytes = [self _bn_bytes];
        NSUInteger size;
        NSGetSizeAndAlignment(type.UTF8String, &size, NULL);
        if (size != bytes.length || !is_flat(type.UTF8String))
            [NSException raise:NSPortReceiveException format:@"malformed value"];
        return [NSValue valueWithBytes:bytes.bytes objCType:type.UTF8String];
    }
    case T_AGAIN: return [self _bn_again:[self _bn_number]];
    case T_ARRAY: case T_SET: {
        BOOL set = (tag & ~T_MUTABLE) == T_SET;
        NSUInteger place = _received.count;
        id all = set ? [NSMutableSet set] : [NSMutableArray array];
        [_received addObject:all];
        for (uint64_t n = [self _bn_number]; n; n--) [all addObject:[self _bn_object] ?: [NSNull null]];
        if (!mutable) all = [all copy];
        _received[place] = all;
        return all;
    }
    case T_DICTIONARY: {
        NSUInteger place = _received.count;
        id all = [NSMutableDictionary dictionary];
        [_received addObject:all];
        for (uint64_t n = [self _bn_number]; n; n--) {
            id key = [self _bn_object], value = [self _bn_object];
            if (key && value) [all setObject:value forKey:key];
        }
        if (!mutable) all = [all copy];
        _received[place] = all;
        return all;
    }
    case T_CODED: return [self _bn_coded];
    }
    [NSException raise:NSPortReceiveException format:@"malformed message (tag %u)", tag];
    return nil;
}

/* ---- values ---- */
- (void)_bn_putValue:(const void *)value type:(const char *)type {
    BOOL copy = NO, ref = NO;
    for (; *type && strchr("rnNoORVA", *type); type++) {
        if (*type == 'O') copy = YES;
        if (*type == 'R') ref = YES;
    }
    switch (*type) {
    case '@':
        if (type[1] == '?') [NSException raise:NSInvalidArgumentException format:@"a block cannot be sent to another process"];
        [self _bn_putObject:*(const __unsafe_unretained id *)value bycopy:copy byref:ref];
        return;
    case '#': [self _bn_put:*(const __unsafe_unretained id *)value]; return;
    case ':': {
        SEL s = *(const SEL *)value;
        [self _bn_putString:s ? sel_getName(s) : ""];
        return;
    }
    case '*': {
        const char *s = *(const char *const *)value;
        [self _bn_putByte:s != NULL];
        if (s) [self _bn_putString:s];
        return;
    }
    }
    if (!is_flat(type)) [NSException raise:NSInvalidArgumentException format:@"type %s cannot be sent to another process", type];
    NSUInteger size;
    NSGetSizeAndAlignment(type, &size, NULL);
    [self _bn_putBytes:value length:size];
}
- (void)_bn_getValue:(void *)value type:(const char *)type {
    type = unqualified(type);
    switch (*type) {
    case '@': case '#': {
        if (type[1] == '?') [NSException raise:NSInvalidArgumentException format:@"a block cannot come from another process"];
        id object = [self _bn_object];
        void *kept = (__bridge void *)object;
        if (kept) bn_autorelease(bn_retain(kept));
        *(void **)value = kept;
        return;
    }
    case ':': {
        NSString *name = [self _bn_string];
        *(SEL *)value = name.length ? NSSelectorFromString(name) : NULL;
        return;
    }
    case '*': {
        void *text = NULL;
        if ([self _bn_byte]) {
            NSMutableData *s = [[self _bn_bytes] mutableCopy];
            [s appendBytes:"" length:1];
            text = s.mutableBytes;
            bn_autorelease(bn_retain((__bridge void *)s));
        }
        *(void **)value = text;
        return;
    }
    }
    if (!is_flat(type)) [NSException raise:NSInvalidArgumentException format:@"type %s cannot come from another process", type];
    NSUInteger size;
    NSGetSizeAndAlignment(type, &size, NULL);
    memcpy(value, [self _bn_take:size], size);
}

/* ---- NSCoder, for objects that code themselves ---- */
- (id)_bn_nextInTurn {
    if (!_values) return [self _bn_object];
    if (_values->next >= _values->inTurn.count)
        [NSException raise:NSInvalidUnarchiveOperationException format:@"more values decoded than were encoded"];
    id value = _values->inTurn[_values->next++];
    return value == [NSNull null] ? nil : value;
}
- (void)encodeObject:(id)object {
    BOOL coding = _coding;
    if (coding) [self _bn_putByte:V_NEXT];
    _coding = NO;
    [self _bn_put:object];
    _coding = coding;
}
/* Anything but an object travels as the bytes of its value. */
- (void)encodeValueOfObjCType:(const char *)type at:(const void *)address {
    if (*unqualified(type) == '@') {
        [self encodeObject:*(const __unsafe_unretained id *)address];
        return;
    }
    NSPortCoder *value = [[NSPortCoder alloc] _bn_initWriting:_connection];
    [value _bn_putValue:address type:type];
    [self encodeObject:[value _bn_data]];
}
- (void)decodeValueOfObjCType:(const char *)type at:(void *)data {
    if (*unqualified(type) == '@') { /* the caller owns what it gets */
        id object = [self decodeObject];
        *(void **)data = object ? bn_retain((__bridge void *)object) : NULL;
        return;
    }
    NSData *bytes = [self decodeObject];
    [[[NSPortCoder alloc] _bn_initReading:bytes at:0 connection:_connection] _bn_getValue:data type:type];
}
- (void)decodeValueOfObjCType:(const char *)type at:(void *)data size:(NSUInteger)size {
    NSUInteger needed;
    NSGetSizeAndAlignment(type, &needed, NULL);
    if (needed > size) [NSException raise:NSInvalidArgumentException format:@"%lu bytes are too few for type %s", (unsigned long)size, type];
    [self decodeValueOfObjCType:type at:data];
}
- (id)decodeObject { return [self _bn_nextInTurn]; }
- (void)encodeRootObject:(id)object { [self encodeObject:object]; }
- (void)encodeConditionalObject:(id)object { [self encodeObject:object]; }
- (void)encodeBycopyObject:(id)object { [self _bn_putObject:object bycopy:YES byref:NO]; }
- (void)encodeByrefObject:(id)object { [self _bn_putObject:object bycopy:NO byref:YES]; }
- (void)encodePortObject:(NSPort *)port { [self encodeObject:port]; }
- (NSPort *)decodePortObject { return [self decodeObject]; }
- (void)encodeDataObject:(NSData *)data { [self encodeObject:data]; }
- (NSData *)decodeDataObject { return [self decodeObject]; }
- (void)encodeBytes:(const void *)bytes length:(NSUInteger)length { [self encodeObject:[NSData dataWithBytes:bytes length:length]]; }
- (void *)decodeBytesWithReturnedLength:(NSUInteger *)length {
    NSData *data = [self decodeObject];
    *length = data.length;
    if (data) bn_autorelease(bn_retain((__bridge void *)data));
    return (void *)data.bytes;
}
- (NSInteger)versionForClassName:(NSString *)name { return 0; }

- (void)encodeObject:(id)object forKey:(NSString *)key {
    [self _bn_putByte:V_KEYED];
    [self _bn_putString:key.UTF8String];
    BOOL coding = _coding;
    _coding = NO;
    [self _bn_put:object];
    _coding = coding;
}
- (BOOL)containsValueForKey:(NSString *)key { return _values->keyed[key] != nil; }
- (id)decodeObjectForKey:(NSString *)key {
    id value = _values->keyed[key];
    return value == [NSNull null] ? nil : value;
}
@end
