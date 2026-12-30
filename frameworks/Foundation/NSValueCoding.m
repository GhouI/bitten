/* How Foundation's value classes archive themselves, under the keys that
 * swift-corelibs-foundation, Apple's open Foundation, uses. NSKeyedArchiver
 * and NSArchiver write strings, data, numbers, dates, URLs and collections in
 * forms of their own; for those, what is here serves other coders. */
#import "FoundationInternal.h"

/* The class a collection archives as: the public one, not that of its
 * storage. What cannot change is its own copy. */
#define PUBLIC_CLASS(kind) - (Class)classForCoder { return [self copy] == self ? [NS##kind class] : [NSMutable##kind class]; }

static void put(NSCoder *coder, id object, NSString *key) {
    if (coder.allowsKeyedCoding) [coder encodeObject:object forKey:key];
    else [coder encodeObject:object];
}
static id get(NSCoder *coder, Class class, NSString *key) {
    id object = coder.allowsKeyedCoding ? [coder decodeObjectOfClasses:BNClassesToDecode(coder, @[ NSStringFromClass(class) ]) forKey:key]
                                        : [coder decodeObject];
    return !object || [object isKindOfClass:class] ? object : nil;
}
static void need_keys(NSCoder *coder, id object) {
    if (!coder.allowsKeyedCoding)
        [NSException raise:NSInvalidArgumentException format:@"*** -[%@ encodeWithCoder:]: only keyed coders are supported", [object class]];
}
static NSData *bytes(NSCoder *coder, NSString *key) {
    NSUInteger length = 0;
    const uint8_t *found = coder.allowsKeyedCoding ? [coder decodeBytesForKey:key returnedLength:&length] : NULL;
    return found ? [NSData dataWithBytes:found length:length] : nil;
}

@implementation NSString (NSSecureCoding)
+ (BOOL)supportsSecureCoding { return YES; }
PUBLIC_CLASS(String)
- (void)encodeWithCoder:(NSCoder *)coder {
    need_keys(coder, self);
    NSData *utf8 = [self dataUsingEncoding:NSUTF8StringEncoding allowLossyConversion:YES];
    [coder encodeBytes:utf8.bytes length:utf8.length forKey:@"NS.bytes"];
}
- (instancetype)initWithCoder:(NSCoder *)coder {
    NSString *string = [coder containsValueForKey:@"NS.string"] ? get(coder, [NSString class], @"NS.string") : nil;
    if (string) return [self initWithString:string];
    NSData *utf8 = bytes(coder, @"NS.bytes");
    return [self initWithData:utf8 ?: [NSData data] encoding:NSUTF8StringEncoding];
}
@end

@implementation NSData (NSSecureCoding)
+ (BOOL)supportsSecureCoding { return YES; }
PUBLIC_CLASS(Data)
- (void)encodeWithCoder:(NSCoder *)coder {
    need_keys(coder, self);
    [coder encodeBytes:self.bytes length:self.length forKey:@"NS.bytes"];
}
- (instancetype)initWithCoder:(NSCoder *)coder {
    NSData *data = [coder containsValueForKey:@"NS.data"] ? get(coder, [NSData class], @"NS.data") : nil;
    return [self initWithData:data ?: bytes(coder, @"NS.bytes") ?: [NSData data]];
}
@end

@implementation NSDate (NSSecureCoding)
+ (BOOL)supportsSecureCoding { return YES; }
- (Class)classForCoder { return [NSDate class]; }
- (void)encodeWithCoder:(NSCoder *)coder {
    need_keys(coder, self);
    [coder encodeDouble:self.timeIntervalSinceReferenceDate forKey:@"NS.time"];
}
- (instancetype)initWithCoder:(NSCoder *)coder { return [self initWithTimeIntervalSinceReferenceDate:[coder decodeDoubleForKey:@"NS.time"]]; }
@end

@implementation NSURL (NSSecureCoding)
+ (BOOL)supportsSecureCoding { return YES; }
- (Class)classForCoder { return [NSURL class]; }
- (void)encodeWithCoder:(NSCoder *)coder {
    put(coder, self.baseURL, @"NS.base");
    put(coder, self.relativeString, @"NS.relative");
}
- (instancetype)initWithCoder:(NSCoder *)coder {
    NSURL *base = get(coder, [NSURL class], @"NS.base");
    NSString *relative = get(coder, [NSString class], @"NS.relative");
    return relative ? [self initWithString:relative relativeToURL:base] : nil;
}
@end

/* Points, sizes, rectangles, ranges and insets; no other C value has a form
 * in a keyed archive. */
enum { POINT = 1, SIZE = 2, RECT = 3, RANGE = 4, INSETS = 12 };
@implementation NSValue (NSSecureCoding)
+ (BOOL)supportsSecureCoding { return YES; }
- (Class)classForCoder { return [NSValue class]; }
- (void)encodeWithCoder:(NSCoder *)coder {
    need_keys(coder, self);
    const char *type = self.objCType;
    if (!strcmp(type, @encode(NSPoint))) {
        [coder encodeInteger:POINT forKey:@"NS.special"];
        [coder encodeObject:NSStringFromPoint(self.pointValue) forKey:@"NS.pointval"];
    } else if (!strcmp(type, @encode(NSSize))) {
        [coder encodeInteger:SIZE forKey:@"NS.special"];
        [coder encodeObject:NSStringFromSize(self.sizeValue) forKey:@"NS.sizeval"];
    } else if (!strcmp(type, @encode(NSRect))) {
        [coder encodeInteger:RECT forKey:@"NS.special"];
        [coder encodeObject:NSStringFromRect(self.rectValue) forKey:@"NS.rectval"];
    } else if (!strcmp(type, @encode(NSRange))) {
        [coder encodeInteger:RANGE forKey:@"NS.special"];
        [coder encodeObject:@(self.rangeValue.location) forKey:@"NS.rangeval.location"];
        [coder encodeObject:@(self.rangeValue.length) forKey:@"NS.rangeval.length"];
    } else if (!strcmp(type, @encode(NSEdgeInsets))) {
        NSEdgeInsets e = self.edgeInsetsValue;
        [coder encodeInteger:INSETS forKey:@"NS.special"];
        [coder encodeDouble:e.top forKey:@"NS.edgeval.top"];
        [coder encodeDouble:e.left forKey:@"NS.edgeval.left"];
        [coder encodeDouble:e.bottom forKey:@"NS.edgeval.bottom"];
        [coder encodeDouble:e.right forKey:@"NS.edgeval.right"];
    } else {
        [NSException raise:NSInvalidArgumentException format:@"*** -[%@ encodeWithCoder:]: a value of type %s cannot be archived", [coder class], type];
    }
}
- (instancetype)initWithCoder:(NSCoder *)coder {
    union { NSPoint point; NSSize size; NSRect rect; NSRange range; NSEdgeInsets insets; } v;
    const char *type;
    switch ([coder decodeIntegerForKey:@"NS.special"]) {
    case POINT: v.point = NSPointFromString([coder decodeObjectForKey:@"NS.pointval"]), type = @encode(NSPoint); break;
    case SIZE: v.size = NSSizeFromString([coder decodeObjectForKey:@"NS.sizeval"]), type = @encode(NSSize); break;
    case RECT: v.rect = NSRectFromString([coder decodeObjectForKey:@"NS.rectval"]), type = @encode(NSRect); break;
    case RANGE:
        v.range = NSMakeRange([[coder decodeObjectForKey:@"NS.rangeval.location"] unsignedIntegerValue],
                              [[coder decodeObjectForKey:@"NS.rangeval.length"] unsignedIntegerValue]);
        type = @encode(NSRange);
        break;
    case INSETS:
        v.insets = NSEdgeInsetsMake([coder decodeDoubleForKey:@"NS.edgeval.top"], [coder decodeDoubleForKey:@"NS.edgeval.left"],
                                    [coder decodeDoubleForKey:@"NS.edgeval.bottom"], [coder decodeDoubleForKey:@"NS.edgeval.right"]);
        type = @encode(NSEdgeInsets);
        break;
    default: return nil;
    }
    return (id)[NSValue valueWithBytes:&v objCType:type];
}
@end

@implementation NSNumber (NSSecureCoding)
+ (BOOL)supportsSecureCoding { return YES; }
- (Class)classForCoder { return [NSNumber class]; }
- (void)encodeWithCoder:(NSCoder *)coder {
    need_keys(coder, self);
    if (CFGetTypeID((__bridge CFTypeRef)self) == CFBooleanGetTypeID()) [coder encodeBool:self.boolValue forKey:@"NS.boolval"];
    else if (CFNumberIsFloatType((__bridge CFNumberRef)self)) [coder encodeDouble:self.doubleValue forKey:@"NS.dblval"];
    else [coder encodeInt64:self.longLongValue forKey:@"NS.intval"];
}
- (instancetype)initWithCoder:(NSCoder *)coder {
    if ([coder containsValueForKey:@"NS.number"]) return get(coder, [NSNumber class], @"NS.number");
    if ([coder containsValueForKey:@"NS.boolval"]) return (id)@([coder decodeBoolForKey:@"NS.boolval"]);
    if ([coder containsValueForKey:@"NS.intval"]) return (id)@([coder decodeInt64ForKey:@"NS.intval"]);
    return [coder containsValueForKey:@"NS.dblval"] ? (id)@([coder decodeDoubleForKey:@"NS.dblval"]) : nil;
}
@end

enum { LITTLE_ENDIAN_FIRST = 1, BIG_ENDIAN_FIRST = 2 }; /* NSHostByteOrder */
@implementation NSDecimalNumber (NSSecureCoding)
+ (BOOL)supportsSecureCoding { return YES; }
- (Class)classForCoder { return [NSDecimalNumber class]; }
- (void)encodeWithCoder:(NSCoder *)coder {
    need_keys(coder, self);
    NSDecimal d = self.decimalValue;
    [coder encodeInt:d._exponent forKey:@"NS.exponent"];
    [coder encodeInt:(int)d._length forKey:@"NS.length"];
    [coder encodeBool:d._isNegative forKey:@"NS.negative"];
    [coder encodeBool:d._isCompact forKey:@"NS.compact"];
    [coder encodeInt:LITTLE_ENDIAN_FIRST forKey:@"NS.bo"];
    [coder encodeBytes:(const uint8_t *)d._mantissa length:sizeof d._mantissa forKey:@"NS.mantissa"];
}
- (instancetype)initWithCoder:(NSCoder *)coder {
    NSData *mantissa = bytes(coder, @"NS.mantissa");
    NSDecimal d = {0};
    if (mantissa.length != sizeof d._mantissa) return nil;
    d._exponent = [coder decodeIntForKey:@"NS.exponent"];
    d._length = (unsigned)[coder decodeIntForKey:@"NS.length"];
    if (d._length > NSDecimalMaxSize) return nil;
    d._isNegative = [coder decodeBoolForKey:@"NS.negative"];
    d._isCompact = [coder decodeBoolForKey:@"NS.compact"];
    memcpy(d._mantissa, mantissa.bytes, sizeof d._mantissa);
    if ([coder decodeIntForKey:@"NS.bo"] == BIG_ENDIAN_FIRST)
        for (int i = 0; i < NSDecimalMaxSize; i++) d._mantissa[i] = __builtin_bswap16(d._mantissa[i]);
    return [self initWithDecimal:d];
}
@end

static void put_list(NSCoder *coder, NSArray *list, NSString *prefix) {
    NSUInteger i = 0;
    for (id object in list) [coder encodeObject:object forKey:[NSString stringWithFormat:@"%@.%lu", prefix, (unsigned long)i++]];
}
static NSArray *get_list(NSCoder *coder, NSString *whole, NSString *prefix) {
    if ([coder containsValueForKey:whole]) return get(coder, [NSArray class], whole);
    NSMutableArray *list = [NSMutableArray array];
    for (id object; (object = [coder decodeObjectForKey:[NSString stringWithFormat:@"%@.%lu", prefix, (unsigned long)list.count]]);) [list addObject:object];
    return list;
}
@implementation NSArray (NSSecureCoding)
+ (BOOL)supportsSecureCoding { return YES; }
PUBLIC_CLASS(Array)
- (void)encodeWithCoder:(NSCoder *)coder { need_keys(coder, self); put_list(coder, self, @"NS.object"); }
- (instancetype)initWithCoder:(NSCoder *)coder { return [self initWithArray:get_list(coder, @"NS.objects", @"NS.object") ?: @[]]; }
@end
@implementation NSSet (NSSecureCoding)
+ (BOOL)supportsSecureCoding { return YES; }
PUBLIC_CLASS(Set)
- (void)encodeWithCoder:(NSCoder *)coder { need_keys(coder, self); put_list(coder, self.allObjects, @"NS.object"); }
- (instancetype)initWithCoder:(NSCoder *)coder { return [self initWithArray:get_list(coder, @"NS.objects", @"NS.object") ?: @[]]; }
@end
@implementation NSDictionary (NSSecureCoding)
+ (BOOL)supportsSecureCoding { return YES; }
PUBLIC_CLASS(Dictionary)
- (void)encodeWithCoder:(NSCoder *)coder {
    need_keys(coder, self);
    NSMutableArray *keys = [NSMutableArray array], *objects = [NSMutableArray array];
    for (id key in self) {
        [keys addObject:key];
        [objects addObject:self[key]];
    }
    put_list(coder, keys, @"NS.key");
    put_list(coder, objects, @"NS.object");
}
- (instancetype)initWithCoder:(NSCoder *)coder {
    NSArray *keys = get_list(coder, @"NS.keys", @"NS.key"), *objects = get_list(coder, @"NS.objects", @"NS.object");
    return keys.count == objects.count ? [self initWithObjects:objects ?: @[] forKeys:keys ?: @[]] : nil;
}
@end

/* Their classes do the coding themselves. */
@implementation NSOrderedSet (NSSecureCoding)
+ (BOOL)supportsSecureCoding { return YES; }
@end
@implementation NSCharacterSet (Coding)
@end

@implementation NSNull (NSSecureCoding)
+ (BOOL)supportsSecureCoding { return YES; }
- (Class)classForCoder { return [NSNull class]; }
- (void)encodeWithCoder:(NSCoder *)coder {}
- (instancetype)initWithCoder:(NSCoder *)coder { return (id)[NSNull null]; }
@end

@implementation NSUUID (NSSecureCoding)
+ (BOOL)supportsSecureCoding { return YES; }
- (void)encodeWithCoder:(NSCoder *)coder {
    need_keys(coder, self);
    uint8_t raw[16];
    [self getUUIDBytes:raw];
    [coder encodeBytes:raw length:sizeof raw forKey:@"NS.uuidbytes"];
}
- (instancetype)initWithCoder:(NSCoder *)coder {
    NSData *raw = bytes(coder, @"NS.uuidbytes");
    return raw.length == 16 ? [self initWithUUIDBytes:raw.bytes] : nil;
}
@end

@implementation NSLocale (NSSecureCoding)
+ (BOOL)supportsSecureCoding { return YES; }
- (Class)classForCoder { return [NSLocale class]; }
- (void)encodeWithCoder:(NSCoder *)coder { put(coder, self.localeIdentifier, @"NS.identifier"); }
- (instancetype)initWithCoder:(NSCoder *)coder {
    NSString *identifier = get(coder, [NSString class], @"NS.identifier");
    return identifier ? [self initWithLocaleIdentifier:identifier] : nil;
}
@end

@implementation NSTimeZone (NSSecureCoding)
+ (BOOL)supportsSecureCoding { return YES; }
- (Class)classForCoder { return [NSTimeZone class]; }
- (void)encodeWithCoder:(NSCoder *)coder {
    put(coder, self.name, @"NS.name");
    put(coder, self.data, @"NS.data");
}
- (instancetype)initWithCoder:(NSCoder *)coder {
    NSString *name = get(coder, [NSString class], @"NS.name");
    NSData *data = get(coder, [NSData class], @"NS.data");
    if (!name) return nil;
    return data.length ? [self initWithName:name data:data] : [self initWithName:name];
}
@end

@implementation NSCalendar (NSSecureCoding)
+ (BOOL)supportsSecureCoding { return YES; }
- (Class)classForCoder { return [NSCalendar class]; }
- (void)encodeWithCoder:(NSCoder *)coder {
    need_keys(coder, self);
    [coder encodeObject:self.calendarIdentifier forKey:@"NS.identifier"];
    [coder encodeObject:self.timeZone forKey:@"NS.timezone"];
    [coder encodeObject:self.locale forKey:@"NS.locale"];
    [coder encodeInteger:(NSInteger)self.firstWeekday forKey:@"NS.firstwkdy"];
    [coder encodeInteger:(NSInteger)self.minimumDaysInFirstWeek forKey:@"NS.mindays"];
}
- (instancetype)initWithCoder:(NSCoder *)coder {
    NSString *identifier = get(coder, [NSString class], @"NS.identifier");
    if (!identifier || !(self = [self initWithCalendarIdentifier:identifier])) return nil;
    NSTimeZone *zone = get(coder, [NSTimeZone class], @"NS.timezone");
    NSLocale *locale = get(coder, [NSLocale class], @"NS.locale");
    if (zone) self.timeZone = zone;
    if (locale) self.locale = locale;
    self.firstWeekday = (NSUInteger)[coder decodeIntegerForKey:@"NS.firstwkdy"];
    self.minimumDaysInFirstWeek = (NSUInteger)[coder decodeIntegerForKey:@"NS.mindays"];
    return self;
}
@end

static const struct { NSCalendarUnit unit; const char *key; } date_units[] = {
    {NSCalendarUnitEra, "NS.era"}, {NSCalendarUnitYear, "NS.year"}, {NSCalendarUnitQuarter, "NS.quarter"}, {NSCalendarUnitMonth, "NS.month"},
    {NSCalendarUnitDay, "NS.day"}, {NSCalendarUnitHour, "NS.hour"}, {NSCalendarUnitMinute, "NS.minute"}, {NSCalendarUnitSecond, "NS.second"},
    {NSCalendarUnitNanosecond, "NS.nanosec"}, {NSCalendarUnitWeekOfYear, "NS.weekOfYear"}, {NSCalendarUnitWeekOfMonth, "NS.weekOfMonth"},
    {NSCalendarUnitYearForWeekOfYear, "NS.yearForWOY"}, {NSCalendarUnitWeekday, "NS.weekday"}, {NSCalendarUnitWeekdayOrdinal, "NS.weekdayOrdinal"}};
@implementation NSDateComponents (NSSecureCoding)
+ (BOOL)supportsSecureCoding { return YES; }
- (void)encodeWithCoder:(NSCoder *)coder {
    need_keys(coder, self);
    for (size_t i = 0; i < sizeof date_units / sizeof *date_units; i++)
        [coder encodeInteger:[self valueForComponent:date_units[i].unit] forKey:@(date_units[i].key)];
    [coder encodeBool:self.leapMonth forKey:@"NS.isLeapMonth"];
    [coder encodeObject:self.calendar forKey:@"NS.calendar"];
    [coder encodeObject:self.timeZone forKey:@"NS.timezone"];
}
- (instancetype)initWithCoder:(NSCoder *)coder {
    if (!(self = [self init])) return nil;
    for (size_t i = 0; i < sizeof date_units / sizeof *date_units; i++)
        if ([coder containsValueForKey:@(date_units[i].key)])
            [self setValue:[coder decodeIntegerForKey:@(date_units[i].key)] forComponent:date_units[i].unit];
    if ([coder decodeBoolForKey:@"NS.isLeapMonth"]) self.leapMonth = YES;
    self.calendar = get(coder, [NSCalendar class], @"NS.calendar");
    self.timeZone = get(coder, [NSTimeZone class], @"NS.timezone");
    return self;
}
@end

@implementation NSNotification (NSCoding)
- (void)encodeWithCoder:(NSCoder *)coder {
    put(coder, self.name, @"NS.name");
    put(coder, self.object, @"NS.object");
    put(coder, self.userInfo, @"NS.userinfo");
}
- (instancetype)initWithCoder:(NSCoder *)coder {
    NSString *name = get(coder, [NSString class], @"NS.name");
    id object = get(coder, [NSObject class], @"NS.object");
    NSDictionary *info = get(coder, [NSDictionary class], @"NS.userinfo");
    return name ? [self initWithName:name object:object userInfo:info] : nil;
}
@end

@implementation NSException (NSSecureCoding)
+ (BOOL)supportsSecureCoding { return YES; }
- (void)encodeWithCoder:(NSCoder *)coder {
    put(coder, self.name, @"NS.name");
    put(coder, self.reason, @"NS.reason");
    put(coder, self.userInfo, @"NS.userinfo");
}
- (instancetype)initWithCoder:(NSCoder *)coder {
    NSString *name = get(coder, [NSString class], @"NS.name"), *reason = get(coder, [NSString class], @"NS.reason");
    NSDictionary *info = get(coder, [NSDictionary class], @"NS.userinfo");
    return name ? [self initWithName:name reason:reason userInfo:info] : nil;
}
@end

@implementation NSRegularExpression (NSSecureCoding)
+ (BOOL)supportsSecureCoding { return YES; }
- (void)encodeWithCoder:(NSCoder *)coder {
    need_keys(coder, self);
    [coder encodeObject:self.pattern forKey:@"NSPattern"];
    [coder encodeInteger:(NSInteger)self.options forKey:@"NSOptions"];
}
- (instancetype)initWithCoder:(NSCoder *)coder {
    NSString *pattern = get(coder, [NSString class], @"NSPattern");
    return pattern ? [self initWithPattern:pattern options:(NSRegularExpressionOptions)[coder decodeIntegerForKey:@"NSOptions"] error:NULL] : nil;
}
@end

@implementation NSURLQueryItem (NSSecureCoding)
+ (BOOL)supportsSecureCoding { return YES; }
- (void)encodeWithCoder:(NSCoder *)coder {
    put(coder, self.name, @"NS.name");
    put(coder, self.value, @"NS.value");
}
- (instancetype)initWithCoder:(NSCoder *)coder {
    NSString *name = get(coder, [NSString class], @"NS.name"), *value = get(coder, [NSString class], @"NS.value");
    return name ? [self initWithName:name value:value] : nil;
}
@end

@implementation NSURLResponse (NSSecureCoding)
+ (BOOL)supportsSecureCoding { return YES; }
- (void)encodeWithCoder:(NSCoder *)coder {
    need_keys(coder, self);
    [coder encodeObject:self.URL forKey:@"NS.url"];
    [coder encodeObject:self.MIMEType forKey:@"NS.mimeType"];
    [coder encodeInt64:self.expectedContentLength forKey:@"NS.expectedContentLength"];
    [coder encodeObject:self.textEncodingName forKey:@"NS.textEncodingName"];
}
- (instancetype)initWithCoder:(NSCoder *)coder {
    return [self initWithURL:get(coder, [NSURL class], @"NS.url") MIMEType:get(coder, [NSString class], @"NS.mimeType")
       expectedContentLength:[coder decodeIntegerForKey:@"NS.expectedContentLength"] textEncodingName:get(coder, [NSString class], @"NS.textEncodingName")];
}
@end
@implementation NSHTTPURLResponse (NSSecureCoding)
+ (BOOL)supportsSecureCoding { return YES; }
- (void)encodeWithCoder:(NSCoder *)coder {
    [super encodeWithCoder:coder];
    [coder encodeInteger:self.statusCode forKey:@"NS.statusCode"];
    [coder encodeObject:self.allHeaderFields forKey:@"NS.allHeaderFields"];
}
- (instancetype)initWithCoder:(NSCoder *)coder {
    return [self initWithURL:get(coder, [NSURL class], @"NS.url") statusCode:[coder decodeIntegerForKey:@"NS.statusCode"] HTTPVersion:nil
                headerFields:get(coder, [NSDictionary class], @"NS.allHeaderFields")];
}
@end
