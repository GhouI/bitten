/* NSAppleEventDescriptor, and descriptors for objects.
 *
 * Descriptors hold their value as AppKit's would: a type code and bytes
 * (UTF-16 for text, native integers and doubles, seconds since 1904 for
 * dates, a URL string for file URLs), or items for lists, records and
 * events (parameters and attributes by keyword). */
#import "NSScriptingInternal.h"

OSErr AEGetDescData(const AEDesc *desc, void *data, long maximumSize);
long AEGetDescDataSize(const AEDesc *desc);
OSErr AEDisposeDesc(AEDesc *desc);
OSErr AECreateDesc(DescType type, const void *data, long size, AEDesc *result);
OSErr AECreateList(const void *factoring, long size, Boolean isRecord, AEDesc *result);
OSErr AECreateAppleEvent(AEEventClass c, AEEventID i, const AEDesc *target, AEReturnID returnID, AETransactionID transaction, AEDesc *result);
OSErr AECountItems(const AEDesc *list, long *count);
OSErr AEGetNthDesc(const AEDesc *list, long index, DescType wanted, AEKeyword *key, AEDesc *result);
OSErr AEPutDesc(AEDesc *list, long index, const AEDesc *desc);
OSErr AEPutParamDesc(AEDesc *event, AEKeyword key, const AEDesc *desc);
OSErr AEPutAttributeDesc(AEDesc *event, AEKeyword key, const AEDesc *desc);
OSErr AEGetAttributeDesc(const AEDesc *event, AEKeyword key, DescType wanted, AEDesc *result);

NSString *BNFourCharString(FourCharCode c) {
    char s[5] = {(char)(c >> 24), (char)(c >> 16), (char)(c >> 8), (char)c, 0};
    return [NSString stringWithFormat:@"'%s'", s];
}

/* ---- descriptors ---- */

static const double kSeconds1904To2001 = 3061152000.0;

@implementation NSAppleEventDescriptor {
    DescType _type;
    NSData *_data;
    NSMutableArray<NSAppleEventDescriptor *> *_items;   /* lists */
    NSMutableArray<NSNumber *> *_keys;                   /* records and events: keywords of _items */
    NSMutableDictionary<NSNumber *, NSAppleEventDescriptor *> *_attributes;
    AEDesc _aedesc;
}

- (instancetype)initWithDescriptorType:(DescType)t bytes:(const void *)bytes length:(NSUInteger)n {
    if ((self = [super init])) {
        _type = t;
        _data = bytes && n ? [NSData dataWithBytes:bytes length:n] : [NSData data];
    }
    return self;
}
- (instancetype)initWithDescriptorType:(DescType)t data:(NSData *)data {
    return [self initWithDescriptorType:t bytes:data.bytes length:data.length];
}
/* The descriptor becomes this object's to dispose of; its data is copied out first. */
- (instancetype)initWithAEDescNoCopy:(const AEDesc *)d {
    if (!d) return [self initWithDescriptorType:typeNull bytes:NULL length:0];
    NSMutableData *data = [NSMutableData dataWithLength:(NSUInteger)AEGetDescDataSize(d)];
    AEGetDescData(d, data.mutableBytes, (long)data.length);
    if (!(self = [self initWithDescriptorType:d->descriptorType data:data])) return nil;
    long count = 0;
    if (AECountItems(d, &count)) count = 0;
    /* a record can have a type of its own, as object specifiers do */
    BOOL keyed = _type == typeAERecord || _type == typeAppleEvent || (count && _type != typeAEList);
    if (keyed) _keys = [NSMutableArray array];
    if (keyed || _type == typeAEList) _items = [NSMutableArray array];
    for (long i = 1; i <= count; i++) {
        AEDesc part;
        AEKeyword key = 0;
        if (AEGetNthDesc(d, i, typeWildCard, &key, &part)) continue;
        [_items addObject:[[NSAppleEventDescriptor alloc] initWithAEDescNoCopy:&part]];
        [_keys addObject:@(key)];
    }
    /* The C interface has no way to ask which attributes there are. */
    static const AEKeyword attributes[] = {keyEventClassAttr, keyEventIDAttr, keyReturnIDAttr, keyTransactionIDAttr, keyAddressAttr,
                                           'from', 'inte', 'subj', 'esrc', 'miss', 'timo', 'spid', 'repq', 'cons'};
    for (size_t i = 0; _type == typeAppleEvent && i < sizeof attributes / sizeof *attributes; i++) {
        AEDesc part;
        if (!AEGetAttributeDesc(d, attributes[i], typeWildCard, &part))
            [self setAttributeDescriptor:[[NSAppleEventDescriptor alloc] initWithAEDescNoCopy:&part] forKeyword:attributes[i]];
    }
    AEDisposeDesc((AEDesc *)d);
    return self;
}
- (instancetype)initListDescriptor {
    if ((self = [self initWithDescriptorType:typeAEList bytes:NULL length:0])) _items = [NSMutableArray array];
    return self;
}
- (instancetype)initRecordDescriptor {
    if ((self = [self initWithDescriptorType:typeAERecord bytes:NULL length:0])) {
        _items = [NSMutableArray array];
        _keys = [NSMutableArray array];
    }
    return self;
}
- (instancetype)initWithEventClass:(AEEventClass)eventClass eventID:(AEEventID)eventID
                  targetDescriptor:(NSAppleEventDescriptor *)target
                          returnID:(AEReturnID)returnID
                     transactionID:(AETransactionID)transactionID {
    if ((self = [self initRecordDescriptor])) {
        _type = typeAppleEvent;
        _attributes = [NSMutableDictionary dictionary];
        static int16_t nextReturnID = 1;
        if (returnID == kAutoGenerateReturnID) returnID = nextReturnID++;
        [self setAttributeDescriptor:[NSAppleEventDescriptor descriptorWithTypeCode:eventClass] forKeyword:keyEventClassAttr];
        [self setAttributeDescriptor:[NSAppleEventDescriptor descriptorWithTypeCode:eventID] forKeyword:keyEventIDAttr];
        int16_t r = returnID;
        [self setAttributeDescriptor:[NSAppleEventDescriptor descriptorWithDescriptorType:typeSInt16 bytes:&r length:2]
                          forKeyword:keyReturnIDAttr];
        [self setAttributeDescriptor:[NSAppleEventDescriptor descriptorWithInt32:transactionID]
                          forKeyword:keyTransactionIDAttr];
        if (target) [self setAttributeDescriptor:target forKeyword:keyAddressAttr];
    }
    return self;
}

+ (NSAppleEventDescriptor *)nullDescriptor { return [[self alloc] initWithDescriptorType:typeNull bytes:NULL length:0]; }
+ (NSAppleEventDescriptor *)descriptorWithDescriptorType:(DescType)t bytes:(const void *)b length:(NSUInteger)n {
    return [[self alloc] initWithDescriptorType:t bytes:b length:n];
}
+ (NSAppleEventDescriptor *)descriptorWithDescriptorType:(DescType)t data:(NSData *)d {
    return [[self alloc] initWithDescriptorType:t data:d];
}
+ (NSAppleEventDescriptor *)descriptorWithBoolean:(Boolean)b {
    uint8_t v = b ? 1 : 0;
    return [self descriptorWithDescriptorType:typeBoolean bytes:&v length:1];
}
+ (NSAppleEventDescriptor *)descriptorWithEnumCode:(OSType)e { return [self descriptorWithDescriptorType:typeEnumerated bytes:&e length:4]; }
+ (NSAppleEventDescriptor *)descriptorWithInt32:(SInt32)i { return [self descriptorWithDescriptorType:typeSInt32 bytes:&i length:4]; }
+ (NSAppleEventDescriptor *)descriptorWithDouble:(double)d {
    return [self descriptorWithDescriptorType:typeIEEE64BitFloatingPoint bytes:&d length:8];
}
+ (NSAppleEventDescriptor *)descriptorWithTypeCode:(OSType)t { return [self descriptorWithDescriptorType:typeType bytes:&t length:4]; }
+ (NSAppleEventDescriptor *)descriptorWithString:(NSString *)s {
    NSUInteger n = s.length;
    unichar *buf = malloc(n * sizeof(unichar) + 1);
    [s getCharacters:buf range:NSMakeRange(0, n)];
    NSAppleEventDescriptor *d = [self descriptorWithDescriptorType:typeUnicodeText bytes:buf length:n * sizeof(unichar)];
    free(buf);
    return d;
}
+ (NSAppleEventDescriptor *)descriptorWithDate:(NSDate *)date {
    int64_t secs = (int64_t)(date.timeIntervalSinceReferenceDate + kSeconds1904To2001);
    return [self descriptorWithDescriptorType:typeLongDateTime bytes:&secs length:8];
}
+ (NSAppleEventDescriptor *)descriptorWithFileURL:(NSURL *)url {
    NSData *d = [url.absoluteString dataUsingEncoding:NSUTF8StringEncoding];
    return [self descriptorWithDescriptorType:typeFileURL data:d];
}
+ (NSAppleEventDescriptor *)appleEventWithEventClass:(AEEventClass)c eventID:(AEEventID)i
                                    targetDescriptor:(NSAppleEventDescriptor *)t
                                            returnID:(AEReturnID)r
                                       transactionID:(AETransactionID)x {
    return [[self alloc] initWithEventClass:c eventID:i targetDescriptor:t returnID:r transactionID:x];
}
+ (NSAppleEventDescriptor *)listDescriptor { return [[self alloc] initListDescriptor]; }
+ (NSAppleEventDescriptor *)recordDescriptor { return [[self alloc] initRecordDescriptor]; }
+ (NSAppleEventDescriptor *)currentProcessDescriptor {
    pid_t p = getpid();
    return [self descriptorWithDescriptorType:typeKernelProcessID bytes:&p length:sizeof p];
}
+ (NSAppleEventDescriptor *)descriptorWithProcessIdentifier:(pid_t)p {
    return [self descriptorWithDescriptorType:typeKernelProcessID bytes:&p length:sizeof p];
}
+ (NSAppleEventDescriptor *)descriptorWithBundleIdentifier:(NSString *)b {
    return [self descriptorWithDescriptorType:typeApplicationBundleID data:[b dataUsingEncoding:NSUTF8StringEncoding]];
}
+ (NSAppleEventDescriptor *)descriptorWithApplicationURL:(NSURL *)u {
    return [self descriptorWithDescriptorType:typeApplicationURL data:[u.absoluteString dataUsingEncoding:NSUTF8StringEncoding]];
}

- (id)copyWithZone:(NSZone *)zone {
    NSAppleEventDescriptor *c = [[NSAppleEventDescriptor alloc] initWithDescriptorType:_type data:_data];
    if (_items) c->_items = [NSMutableArray arrayWithArray:_items];
    if (_keys) c->_keys = [NSMutableArray arrayWithArray:_keys];
    if (_attributes) c->_attributes = [NSMutableDictionary dictionaryWithDictionary:_attributes];
    return c;
}

/* What the C Apple Event Manager would hold, made anew each time as this may
 * have changed since; it stays this object's. */
- (const AEDesc *)aeDesc {
    AEDesc made = {typeNull, NULL};
    if (_type == typeAppleEvent) {
        AECreateAppleEvent(self.eventClass, self.eventID, NULL, self.returnID, self.transactionID, &made);
        for (NSNumber *key in [_attributes.allKeys sortedArrayUsingSelector:@selector(compare:)])
            AEPutAttributeDesc(&made, key.unsignedIntValue, _attributes[key].aeDesc);
    } else if (_items) {
        AECreateList(NULL, 0, _keys != nil, &made);
    } else {
        AECreateDesc(_type, _data.bytes, (long)_data.length, &made);
    }
    for (NSUInteger i = 0; i < _items.count; i++) {
        if (_keys) AEPutParamDesc(&made, _keys[i].unsignedIntValue, _items[i].aeDesc);
        else AEPutDesc(&made, 0, _items[i].aeDesc);
    }
    if (_items) made.descriptorType = _type;
    if (_aedesc.descriptorType) AEDisposeDesc(&_aedesc);
    _aedesc = made;
    return &_aedesc;
}
- (void)dealloc {
    if (_aedesc.descriptorType) AEDisposeDesc(&_aedesc);
}
- (DescType)descriptorType { return _type; }
- (void)_bn_setType:(DescType)t { _type = t; }
- (NSData *)data { return _data ?: [NSData data]; }
- (BOOL)isRecordDescriptor { return _type == typeAERecord || (_keys != nil && _type != typeAppleEvent); }

/* ---- values ---- */

- (Boolean)booleanValue {
    NSAppleEventDescriptor *d = [self coerceToDescriptorType:typeBoolean];
    return d && d->_data.length && ((const uint8_t *)d->_data.bytes)[0];
}
- (OSType)enumCodeValue {
    OSType v = 0;
    if (_data.length >= 4) memcpy(&v, _data.bytes, 4);
    return v;
}
- (OSType)typeCodeValue { return self.enumCodeValue; }
- (SInt32)int32Value {
    NSAppleEventDescriptor *d = [self coerceToDescriptorType:typeSInt32];
    SInt32 v = 0;
    if (d && d->_data.length >= 4) memcpy(&v, d->_data.bytes, 4);
    return v;
}
- (double)doubleValue {
    NSAppleEventDescriptor *d = [self coerceToDescriptorType:typeIEEE64BitFloatingPoint];
    double v = 0;
    if (d && d->_data.length >= 8) memcpy(&v, d->_data.bytes, 8);
    return v;
}
- (NSString *)stringValue {
    NSAppleEventDescriptor *d = [self coerceToDescriptorType:typeUnicodeText];
    if (!d) return nil;
    return [NSString stringWithCharacters:d->_data.bytes length:d->_data.length / sizeof(unichar)];
}
- (NSDate *)dateValue {
    if (_type != typeLongDateTime || _data.length < 8) return nil;
    int64_t secs;
    memcpy(&secs, _data.bytes, 8);
    return [NSDate dateWithTimeIntervalSinceReferenceDate:(double)secs - kSeconds1904To2001];
}
- (NSURL *)fileURLValue {
    if (_type == typeFileURL || _type == typeApplicationURL) {
        NSString *s = [[NSString alloc] initWithData:_data encoding:NSUTF8StringEncoding];
        return s ? [NSURL URLWithString:s] : nil;
    }
    NSString *s = self.stringValue;
    if (!s.length) return nil;
    if ([s hasPrefix:@"file:"]) return [NSURL URLWithString:s];
    return [s hasPrefix:@"/"] ? [NSURL fileURLWithPath:s] : nil;
}

/* Coercions between the plain types. */
- (NSAppleEventDescriptor *)coerceToDescriptorType:(DescType)t {
    if (t == _type || t == typeWildCard) return self;
    const void *b = _data.bytes;
    NSUInteger n = _data.length;
    NSString *text = nil;
    double num = 0;
    BOOL numeric = YES;
    switch (_type) {
    case typeUnicodeText: text = [NSString stringWithCharacters:b length:n / sizeof(unichar)]; break;
    case typeUTF8Text: case typeChar: text = [[NSString alloc] initWithData:_data encoding:NSUTF8StringEncoding]; break;
    case typeUTF16ExternalRepresentation: text = [[NSString alloc] initWithData:_data encoding:NSUTF16StringEncoding]; break;
    case typeSInt32: { int32_t v = 0; if (n >= 4) memcpy(&v, b, 4); num = v; break; }
    case typeSInt16: { int16_t v = 0; if (n >= 2) memcpy(&v, b, 2); num = v; break; }
    case typeUInt32: { uint32_t v = 0; if (n >= 4) memcpy(&v, b, 4); num = v; break; }
    case typeSInt64: { int64_t v = 0; if (n >= 8) memcpy(&v, b, 8); num = (double)v; break; }
    case typeIEEE64BitFloatingPoint: { double v = 0; if (n >= 8) memcpy(&v, b, 8); num = v; break; }
    case typeIEEE32BitFloatingPoint: { float v = 0; if (n >= 4) memcpy(&v, b, 4); num = v; break; }
    case typeBoolean: num = n && ((const uint8_t *)b)[0]; break;
    case typeTrue: num = 1; break;
    case typeFalse: num = 0; break;
    case typeFileURL: text = [[NSString alloc] initWithData:_data encoding:NSUTF8StringEncoding]; break;
    case typeEnumerated: case typeType: case typeKeyword:
        if (t == typeType || t == typeEnumerated || t == typeKeyword)
            return [NSAppleEventDescriptor descriptorWithDescriptorType:t data:_data];
        numeric = NO;
        break;
    default: numeric = NO;
    }
    if (text) {
        switch (t) {
        case typeUnicodeText: return [NSAppleEventDescriptor descriptorWithString:text];
        case typeUTF8Text: case typeChar:
            return [NSAppleEventDescriptor descriptorWithDescriptorType:t data:[text dataUsingEncoding:NSUTF8StringEncoding]];
        case typeSInt32: return [NSAppleEventDescriptor descriptorWithInt32:(SInt32)text.intValue];
        case typeIEEE64BitFloatingPoint: return [NSAppleEventDescriptor descriptorWithDouble:text.doubleValue];
        case typeBoolean:
            return [NSAppleEventDescriptor descriptorWithBoolean:[text.lowercaseString isEqual:@"true"] || text.intValue != 0];
        case typeFileURL: {
            NSURL *u = [text hasPrefix:@"/"] ? [NSURL fileURLWithPath:text] : [NSURL URLWithString:text];
            return u ? [NSAppleEventDescriptor descriptorWithFileURL:u] : nil;
        }
        }
        return nil;
    }
    if (!numeric) return nil;
    switch (t) {
    case typeSInt32: return [NSAppleEventDescriptor descriptorWithInt32:(SInt32)num];
    case typeIEEE64BitFloatingPoint: return [NSAppleEventDescriptor descriptorWithDouble:num];
    case typeBoolean: return [NSAppleEventDescriptor descriptorWithBoolean:num != 0];
    case typeUnicodeText:
        return [NSAppleEventDescriptor descriptorWithString:(_type == typeBoolean || _type == typeTrue || _type == typeFalse)
                                                                ? (num != 0 ? @"true" : @"false")
                                                                : [NSString stringWithFormat:@"%g", num]];
    }
    return nil;
}

/* ---- events ---- */

- (AEEventClass)eventClass { return [self attributeDescriptorForKeyword:keyEventClassAttr].typeCodeValue; }
- (AEEventID)eventID { return [self attributeDescriptorForKeyword:keyEventIDAttr].typeCodeValue; }
- (AEReturnID)returnID {
    NSData *d = [self attributeDescriptorForKeyword:keyReturnIDAttr].data;
    int16_t v = 0;
    if (d.length >= 2) memcpy(&v, d.bytes, 2);
    return v;
}
- (AETransactionID)transactionID { return [self attributeDescriptorForKeyword:keyTransactionIDAttr].int32Value; }

- (void)setParamDescriptor:(NSAppleEventDescriptor *)d forKeyword:(AEKeyword)k { [self setDescriptor:d forKeyword:k]; }
- (NSAppleEventDescriptor *)paramDescriptorForKeyword:(AEKeyword)k { return [self descriptorForKeyword:k]; }
- (void)removeParamDescriptorWithKeyword:(AEKeyword)k { [self removeDescriptorWithKeyword:k]; }
- (void)setAttributeDescriptor:(NSAppleEventDescriptor *)d forKeyword:(AEKeyword)k {
    if (!_attributes) _attributes = [NSMutableDictionary dictionary];
    if (d) _attributes[@(k)] = d;
    else [_attributes removeObjectForKey:@(k)];
}
- (NSAppleEventDescriptor *)attributeDescriptorForKeyword:(AEKeyword)k { return _attributes[@(k)]; }

/* ---- lists and records ---- */

- (NSInteger)numberOfItems { return (NSInteger)_items.count; }
/* Indexes are one-based, as in the Apple Event Manager; 0 appends. */
- (void)insertDescriptor:(NSAppleEventDescriptor *)d atIndex:(NSInteger)i {
    if (!d) return;
    if (!_items) _items = [NSMutableArray array];
    NSUInteger at = i <= 0 || (NSUInteger)i > _items.count ? _items.count : (NSUInteger)i - 1;
    [_items insertObject:d atIndex:at];
    if (_keys) [_keys insertObject:@0 atIndex:at];
}
- (NSAppleEventDescriptor *)descriptorAtIndex:(NSInteger)i {
    if (i < 1 || (NSUInteger)i > _items.count) return nil;
    return _items[(NSUInteger)i - 1];
}
- (void)removeDescriptorAtIndex:(NSInteger)i {
    if (i < 1 || (NSUInteger)i > _items.count) return;
    [_items removeObjectAtIndex:(NSUInteger)i - 1];
    if (_keys) [_keys removeObjectAtIndex:(NSUInteger)i - 1];
}
- (void)setDescriptor:(NSAppleEventDescriptor *)d forKeyword:(AEKeyword)k {
    if (!_items) _items = [NSMutableArray array];
    if (!_keys) {
        _keys = [NSMutableArray array];
        for (NSUInteger i = 0; i < _items.count; i++) [_keys addObject:@0];
    }
    NSUInteger at = [_keys indexOfObject:@(k)];
    if (!d) {
        if (at != NSNotFound) {
            [_items removeObjectAtIndex:at];
            [_keys removeObjectAtIndex:at];
        }
        return;
    }
    if (at != NSNotFound) _items[at] = d;
    else {
        [_items addObject:d];
        [_keys addObject:@(k)];
    }
}
- (NSAppleEventDescriptor *)descriptorForKeyword:(AEKeyword)k {
    NSUInteger at = _keys ? [_keys indexOfObject:@(k)] : NSNotFound;
    return at == NSNotFound ? nil : _items[at];
}
- (void)removeDescriptorWithKeyword:(AEKeyword)k { [self setDescriptor:(id _Nonnull)nil forKeyword:k]; }
- (AEKeyword)keywordForDescriptorAtIndex:(NSInteger)i {
    if (!_keys || i < 1 || (NSUInteger)i > _keys.count) return 0;
    return (AEKeyword)_keys[(NSUInteger)i - 1].unsignedIntValue;
}

- (NSAppleEventDescriptor *)sendEventWithOptions:(NSAppleEventSendOptions)options timeout:(NSTimeInterval)timeout
                                           error:(NSError **)error {
    NSAppleEventDescriptor *target = [self attributeDescriptorForKeyword:keyAddressAttr];
    BOOL toSelf = !target;
    if (target.descriptorType == typeKernelProcessID && target.data.length >= sizeof(pid_t)) {
        pid_t p;
        memcpy(&p, target.data.bytes, sizeof p);
        toSelf = p == getpid();
    } else if (target.descriptorType == typeApplicationBundleID) {
        NSString *b = [[NSString alloc] initWithData:target.data encoding:NSUTF8StringEncoding];
        toSelf = [b isEqual:[NSBundle mainBundle].bundleIdentifier];
    } else if (target.descriptorType == typeProcessSerialNumber) {
        toSelf = YES; /* kCurrentProcess */
    }
    if (!toSelf) {
        if (error) *error = [NSError errorWithDomain:NSOSStatusErrorDomain code:procNotFound userInfo:nil];
        return nil;
    }
    NSAppleEventDescriptor *reply = [[NSAppleEventManager sharedAppleEventManager] _bn_dispatchEvent:self];
    NSAppleEventDescriptor *err = [reply paramDescriptorForKeyword:keyErrorNumber];
    if (err && err.int32Value != 0) {
        if (error) {
            NSString *msg = [reply paramDescriptorForKeyword:keyErrorString].stringValue;
            *error = [NSError errorWithDomain:NSOSStatusErrorDomain code:err.int32Value
                                     userInfo:msg ? @{NSLocalizedDescriptionKey : msg} : nil];
        }
        return nil;
    }
    return reply;
}

- (NSString *)description {
    if (_type == typeAppleEvent) {
        return [NSString stringWithFormat:@"<NSAppleEventDescriptor: %@\\%@ %@>", BNFourCharString(self.eventClass),
                                          BNFourCharString(self.eventID), [self _bn_itemsDescription]];
    }
    if (_items) return [NSString stringWithFormat:@"<NSAppleEventDescriptor: %@>", [self _bn_itemsDescription]];
    NSString *s = self.stringValue;
    if (s && (_type == typeUnicodeText || _type == typeUTF8Text || _type == typeChar))
        return [NSString stringWithFormat:@"<NSAppleEventDescriptor: \"%@\">", s];
    return [NSString stringWithFormat:@"<NSAppleEventDescriptor: %@ (%lu bytes)>", BNFourCharString(_type),
                                      (unsigned long)_data.length];
}
- (NSString *)_bn_itemsDescription {
    NSMutableArray *parts = [NSMutableArray array];
    for (NSUInteger i = 0; i < _items.count; i++) {
        NSString *v = _items[i].description;
        if (_keys && _keys[i].unsignedIntValue) [parts addObject:[NSString stringWithFormat:@"%@:%@", BNFourCharString(_keys[i].unsignedIntValue), v]];
        else [parts addObject:v];
    }
    return [NSString stringWithFormat:@"{ %@ }", [parts componentsJoinedByString:@", "]];
}
@end

/* ---- objects and descriptors ---- */


id BNObjectFromDescriptor(NSAppleEventDescriptor *d) {
    if (!d) return nil;
    switch (d.descriptorType) {
    case typeNull: return nil;
    case typeUnicodeText: case typeUTF8Text: case typeChar: case typeUTF16ExternalRepresentation: return d.stringValue;
    case typeBoolean: case typeTrue: case typeFalse: return @(d.booleanValue != 0);
    case typeSInt16: case typeSInt32: case typeUInt32: return @(d.int32Value);
    case typeSInt64: case typeIEEE64BitFloatingPoint: case typeIEEE32BitFloatingPoint: return @(d.doubleValue);
    case typeLongDateTime: return d.dateValue;
    case typeFileURL: return d.fileURLValue;
    case typeType: case typeEnumerated: case typeKeyword: return @(d.typeCodeValue);
    case typeObjectSpecifier: return [NSScriptObjectSpecifier objectSpecifierWithDescriptor:d];
    case typeAEList: {
        NSMutableArray *a = [NSMutableArray array];
        for (NSInteger i = 1; i <= d.numberOfItems; i++) {
            id o = BNObjectFromDescriptor([d descriptorAtIndex:i]);
            [a addObject:o ?: [NSNull null]];
        }
        return a;
    }
    case typeAERecord: {
        NSMutableDictionary *r = [NSMutableDictionary dictionary];
        for (NSInteger i = 1; i <= d.numberOfItems; i++) {
            id o = BNObjectFromDescriptor([d descriptorAtIndex:i]);
            r[BNFourCharString([d keywordForDescriptorAtIndex:i])] = o ?: [NSNull null];
        }
        return r;
    }
    default: return d;
    }
}

NSAppleEventDescriptor *BNDescriptorFromObject(id o) {
    if (!o || o == [NSNull null]) return [NSAppleEventDescriptor nullDescriptor];
    if ([o isKindOfClass:[NSAppleEventDescriptor class]]) return o;
    if ([o isKindOfClass:[NSString class]]) return [NSAppleEventDescriptor descriptorWithString:o];
    if ([o isKindOfClass:[NSNumber class]]) {
        NSNumber *n = o;
        const char *t = n.objCType;
        if (!strcmp(t, "c") || !strcmp(t, "B")) return [NSAppleEventDescriptor descriptorWithBoolean:n.boolValue];
        if (!strcmp(t, "d") || !strcmp(t, "f")) return [NSAppleEventDescriptor descriptorWithDouble:n.doubleValue];
        long long v = n.longLongValue;
        if (v >= INT32_MIN && v <= INT32_MAX) return [NSAppleEventDescriptor descriptorWithInt32:(SInt32)v];
        return [NSAppleEventDescriptor descriptorWithDouble:n.doubleValue];
    }
    if ([o isKindOfClass:[NSDate class]]) return [NSAppleEventDescriptor descriptorWithDate:o];
    if ([o isKindOfClass:[NSURL class]]) return [NSAppleEventDescriptor descriptorWithFileURL:o];
    if ([o isKindOfClass:[NSArray class]]) {
        NSAppleEventDescriptor *l = [NSAppleEventDescriptor listDescriptor];
        for (id e in o) [l insertDescriptor:BNDescriptorFromObject(e) atIndex:0];
        return l;
    }
    if ([o isKindOfClass:[NSScriptObjectSpecifier class]]) return ((NSScriptObjectSpecifier *)o).descriptor;
    NSScriptObjectSpecifier *spec = [o objectSpecifier];
    if (spec.descriptor) return spec.descriptor;
    return [NSAppleEventDescriptor descriptorWithString:[o description]];
}
