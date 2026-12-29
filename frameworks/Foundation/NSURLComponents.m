/* NSURLComponents and NSURLQueryItem: a URL string taken apart per RFC 3986.
 * Each part is kept as it stands in the URL, percent-encoded. */
#import "FoundationInternal.h"

@implementation NSURLQueryItem {
    NSString *_name, *_value;
}
+ (instancetype)queryItemWithName:(NSString *)name value:(NSString *)value { return [[self alloc] initWithName:name value:value]; }
- (instancetype)init { return [self initWithName:@"" value:nil]; }
- (instancetype)initWithName:(NSString *)name value:(NSString *)value {
    if ((self = [super init])) {
        _name = [name copy];
        _value = [value copy];
    }
    return self;
}
- (NSString *)name { return _name; }
- (NSString *)value { return _value; }
- (id)copyWithZone:(NSZone *)zone { return self; }
- (BOOL)isEqual:(id)o {
    if (![o isKindOfClass:[NSURLQueryItem class]]) return NO;
    NSURLQueryItem *i = o;
    return [i->_name isEqual:_name] && (i->_value == _value || [i->_value isEqual:_value]);
}
- (NSUInteger)hash { return _name.hash ^ _value.hash * 31; }
- (NSString *)description {
    return [NSString stringWithFormat:@"<%@ %p> {name = %@, value = %@}", [self class], (void *)self, _name, _value];
}
@end

enum { SCHEME, USER, PASSWORD, HOST, PORT, PATH, QUERY, FRAGMENT, PARTS };

static BOOL is_hex(unichar c) { return (c >= '0' && c <= '9') || (c >= 'a' && c <= 'f') || (c >= 'A' && c <= 'F'); }
static BOOL is_letter(unichar c) { return (c >= 'a' && c <= 'z') || (c >= 'A' && c <= 'Z'); }
/* Whether a character may stand in a URL; "%" only where it starts an escape. */
static BOOL is_valid_at(NSString *s, NSUInteger i) {
    unichar c = [s characterAtIndex:i];
    if (c == '%') return i + 2 < s.length && is_hex([s characterAtIndex:i + 1]) && is_hex([s characterAtIndex:i + 2]);
    return c > 0x20 && c < 0x7f && !strchr("\"<>\\^`{|}", c);
}
static BOOL is_valid(NSString *s) {
    for (NSUInteger i = 0; i < s.length; i++)
        if (!is_valid_at(s, i)) return NO;
    return YES;
}
static NSString *encode_invalid(NSString *s) {
    NSMutableString *out = [NSMutableString string];
    for (NSUInteger i = 0; i < s.length;) {
        NSRange r = [s rangeOfComposedCharacterSequenceAtIndex:i];
        NSString *c = [s substringWithRange:r];
        if (r.length == 1 && is_valid_at(s, i)) [out appendString:c];
        else
            for (const char *b = c.UTF8String; *b; b++) [out appendFormat:@"%%%02X", (unsigned char)*b];
        i += r.length;
    }
    return out;
}
static BOOL is_scheme(NSString *s) {
    if (!s.length || !is_letter([s characterAtIndex:0])) return NO;
    for (NSUInteger i = 1; i < s.length; i++) {
        unichar c = [s characterAtIndex:i];
        if (!is_letter(c) && !(c >= '0' && c <= '9') && c != '+' && c != '-' && c != '.') return NO;
    }
    return YES;
}
/* Cuts s at the first (or last) of a character: what follows it, s keeping the rest. */
static NSString *cut(NSString **s, NSString *at, NSStringCompareOptions options) {
    NSRange r = [*s rangeOfString:at options:options];
    if (r.location == NSNotFound) return nil;
    NSString *after = [*s substringFromIndex:NSMaxRange(r)];
    *s = [*s substringToIndex:r.location];
    return after;
}

@implementation NSURLComponents {
    NSString *_parts[PARTS];
}
- (instancetype)init {
    if ((self = [super init])) _parts[PATH] = @"";
    return self;
}
+ (instancetype)componentsWithURL:(NSURL *)url resolvingAgainstBaseURL:(BOOL)resolve {
    return [[self alloc] initWithURL:url resolvingAgainstBaseURL:resolve];
}
+ (instancetype)componentsWithString:(NSString *)s { return [[self alloc] initWithString:s]; }
+ (instancetype)componentsWithString:(NSString *)s encodingInvalidCharacters:(BOOL)encode {
    return [[self alloc] initWithString:s encodingInvalidCharacters:encode];
}
- (instancetype)initWithURL:(NSURL *)url resolvingAgainstBaseURL:(BOOL)resolve {
    return [self initWithString:resolve ? url.absoluteString : url.relativeString];
}
- (instancetype)initWithString:(NSString *)s { return [self initWithString:s encodingInvalidCharacters:YES]; }
- (instancetype)initWithString:(NSString *)s encodingInvalidCharacters:(BOOL)encode {
    if (!s || !(self = [self init])) return nil;
    BOOL valid = is_valid(s);
    if (!valid && !encode) return nil;
    NSString *rest = valid ? s : encode_invalid(s);
    _parts[FRAGMENT] = cut(&rest, @"#", 0);
    _parts[QUERY] = cut(&rest, @"?", 0);
    NSRange colon = [rest rangeOfString:@":"];
    if (colon.location != NSNotFound && is_scheme([rest substringToIndex:colon.location])) {
        _parts[SCHEME] = [rest substringToIndex:colon.location];
        rest = [rest substringFromIndex:NSMaxRange(colon)];
    }
    if ([rest hasPrefix:@"//"]) {
        NSString *authority = [rest substringFromIndex:2];
        NSRange slash = [authority rangeOfString:@"/"];
        rest = slash.location == NSNotFound ? @"" : [authority substringFromIndex:slash.location];
        if (slash.location != NSNotFound) authority = [authority substringToIndex:slash.location];
        NSString *user = authority, *host = cut(&user, @"@", NSBackwardsSearch);
        if (host) {
            _parts[PASSWORD] = cut(&user, @":", 0);
            _parts[USER] = user;
        } else {
            host = authority;
        }
        /* an IP literal's own colons are inside its brackets */
        NSRange close = [host hasPrefix:@"["] ? [host rangeOfString:@"]"] : NSMakeRange(NSNotFound, 0);
        NSString *tail = close.location == NSNotFound ? host : [host substringFromIndex:NSMaxRange(close)];
        NSString *port = cut(&tail, @":", NSBackwardsSearch);
        for (NSUInteger i = 0; i < port.length; i++)
            if ([port characterAtIndex:i] < '0' || [port characterAtIndex:i] > '9') return nil;
        if (port.length) _parts[PORT] = port;
        _parts[HOST] = close.location == NSNotFound ? tail : [[host substringToIndex:NSMaxRange(close)] stringByAppendingString:tail];
        /* a host is not encoded: "exa mple.com" is no URL at all */
        if (!valid && [_parts[HOST] rangeOfString:@"%"].location != NSNotFound && [s rangeOfString:_parts[HOST]].location == NSNotFound)
            return nil;
    }
    _parts[PATH] = rest;
    return self;
}
- (id)copyWithZone:(NSZone *)zone {
    NSURLComponents *c = [NSURLComponents new];
    for (int i = 0; i < PARTS; i++) c->_parts[i] = _parts[i];
    return c;
}
- (BOOL)isEqual:(id)o {
    if (![o isKindOfClass:[NSURLComponents class]]) return NO;
    NSURLComponents *c = o;
    for (int i = 0; i < PARTS; i++)
        if (c->_parts[i] != _parts[i] && ![c->_parts[i] isEqual:_parts[i]]) return NO;
    return YES;
}
- (NSUInteger)hash {
    NSUInteger h = 0;
    for (int i = 0; i < PARTS; i++) h = h * 31 + _parts[i].hash;
    return h;
}
- (NSString *)description {
    static const char *const names[PARTS] = {"scheme", "user", "password", "host", "port", "path", "query", "fragment"};
    NSMutableString *s = [NSMutableString stringWithFormat:@"<%@ %p> {", [self class], (void *)self];
    for (int i = 0; i < PARTS; i++) [s appendFormat:@"%s%s = %@", i ? ", " : "", names[i], _parts[i]];
    [s appendString:@"}"];
    return s;
}

/* The string, and where each part is in it. */
- (NSString *)_bn_string:(NSRange *)ranges {
    for (int i = 0; ranges && i < PARTS; i++) ranges[i] = NSMakeRange(NSNotFound, 0);
    NSMutableString *out = [NSMutableString string];
    void (^add)(int) = ^(int part) {
        if (ranges) ranges[part] = NSMakeRange(out.length, self->_parts[part].length);
        [out appendString:self->_parts[part]];
    };
    if (_parts[SCHEME]) {
        add(SCHEME);
        [out appendString:@":"];
    }
    if (_parts[HOST] || _parts[USER] || _parts[PASSWORD] || _parts[PORT]) {
        [out appendString:@"//"];
        if (_parts[USER] || _parts[PASSWORD]) {
            if (_parts[USER]) add(USER);
            if (_parts[PASSWORD]) {
                [out appendString:@":"];
                add(PASSWORD);
            }
            [out appendString:@"@"];
        }
        if (_parts[HOST]) add(HOST);
        if (_parts[PORT]) {
            [out appendString:@":"];
            add(PORT);
        }
        /* a path after an authority starts with "/" */
        if (_parts[PATH].length && ![_parts[PATH] hasPrefix:@"/"]) return nil;
    } else if ([_parts[PATH] hasPrefix:@"//"]) {
        return nil; /* it would read as an authority */
    }
    add(PATH);
    if (_parts[QUERY]) {
        [out appendString:@"?"];
        add(QUERY);
    }
    if (_parts[FRAGMENT]) {
        [out appendString:@"#"];
        add(FRAGMENT);
    }
    return out;
}
- (NSString *)string { return [self _bn_string:NULL]; }
- (NSURL *)URL { return [self URLRelativeToURL:nil]; }
- (NSURL *)URLRelativeToURL:(NSURL *)base {
    NSString *s = self.string;
    return s ? [NSURL URLWithString:s relativeToURL:base] : nil;
}
- (NSRange)_bn_range:(int)part {
    NSRange ranges[PARTS];
    return [self _bn_string:ranges] ? ranges[part] : NSMakeRange(NSNotFound, 0);
}
- (NSRange)rangeOfScheme { return [self _bn_range:SCHEME]; }
- (NSRange)rangeOfUser { return [self _bn_range:USER]; }
- (NSRange)rangeOfPassword { return [self _bn_range:PASSWORD]; }
- (NSRange)rangeOfHost { return [self _bn_range:HOST]; }
- (NSRange)rangeOfPort { return [self _bn_range:PORT]; }
- (NSRange)rangeOfPath { return [self _bn_range:PATH]; }
- (NSRange)rangeOfQuery { return [self _bn_range:QUERY]; }
- (NSRange)rangeOfFragment { return [self _bn_range:FRAGMENT]; }

- (NSString *)scheme { return _parts[SCHEME]; }
- (void)setScheme:(NSString *)s {
    if (s && !is_scheme(s)) BNRaise("NSInvalidArgumentException", "*** -[NSURLComponents setScheme:]: invalid characters in scheme");
    _parts[SCHEME] = [s copy];
}
- (NSNumber *)port { return _parts[PORT] ? @(_parts[PORT].longLongValue) : nil; }
- (void)setPort:(NSNumber *)n {
    if (n && n.longLongValue < 0) BNRaise("NSInvalidArgumentException", "*** -[NSURLComponents setPort:]: port number cannot be negative");
    _parts[PORT] = n ? [NSString stringWithFormat:@"%lld", n.longLongValue] : nil;
}

#define DECODED(part, get, set, allowed)                                                                               \
    -(NSString *)get { return _parts[part].stringByRemovingPercentEncoding; }                                          \
    -(void)set:(NSString *)s { _parts[part] = [s stringByAddingPercentEncodingWithAllowedCharacters:allowed]; }
DECODED(USER, user, setUser, [NSCharacterSet URLUserAllowedCharacterSet])
DECODED(PASSWORD, password, setPassword, [NSCharacterSet URLPasswordAllowedCharacterSet])
DECODED(QUERY, query, setQuery, [NSCharacterSet URLQueryAllowedCharacterSet])
DECODED(FRAGMENT, fragment, setFragment, [NSCharacterSet URLFragmentAllowedCharacterSet])
- (NSString *)path { return _parts[PATH].stringByRemovingPercentEncoding ?: _parts[PATH]; }
- (void)setPath:(NSString *)s {
    _parts[PATH] = [s stringByAddingPercentEncodingWithAllowedCharacters:[NSCharacterSet URLPathAllowedCharacterSet]] ?: @"";
}
- (NSString *)host { return _parts[HOST].stringByRemovingPercentEncoding; }
- (void)setHost:(NSString *)s {
    /* An IP literal keeps its brackets and colons. */
    if ([s hasPrefix:@"["] && [s hasSuffix:@"]"]) {
        _parts[HOST] = [s copy];
        return;
    }
    NSMutableCharacterSet *allowed = [[NSCharacterSet URLHostAllowedCharacterSet] mutableCopy];
    [allowed removeCharactersInString:@":[]"];
    _parts[HOST] = [s stringByAddingPercentEncodingWithAllowedCharacters:allowed];
}

static NSString *encoded(NSString *s, const char *method) {
    if (s && !is_valid(s)) BNRaise("NSInvalidArgumentException", "*** -[NSURLComponents %s]: invalid characters in it", method);
    return [s copy];
}
#define ENCODED(part, get, set)                                                                                        \
    -(NSString *)get { return _parts[part]; }                                                                          \
    -(void)set:(NSString *)s { _parts[part] = encoded(s, #set ":"); }
ENCODED(USER, percentEncodedUser, setPercentEncodedUser)
ENCODED(PASSWORD, percentEncodedPassword, setPercentEncodedPassword)
ENCODED(HOST, percentEncodedHost, setPercentEncodedHost)
ENCODED(HOST, encodedHost, setEncodedHost)
ENCODED(QUERY, percentEncodedQuery, setPercentEncodedQuery)
ENCODED(FRAGMENT, percentEncodedFragment, setPercentEncodedFragment)
- (NSString *)percentEncodedPath { return _parts[PATH]; }
- (void)setPercentEncodedPath:(NSString *)s { _parts[PATH] = encoded(s, "setPercentEncodedPath:") ?: @""; }

- (NSArray<NSURLQueryItem *> *)_bn_items:(NSString * (^)(NSString *))read {
    NSString *q = _parts[QUERY];
    if (!q) return nil;
    NSMutableArray *items = [NSMutableArray array];
    if (q.length)
        for (NSString *pair in [q componentsSeparatedByString:@"&"]) {
            NSString *name = pair, *value = cut(&name, @"=", 0);
            [items addObject:[NSURLQueryItem queryItemWithName:read(name) value:value ? read(value) : nil]];
        }
    return items;
}
- (void)_bn_setItems:(NSArray<NSURLQueryItem *> *)items write:(NSString * (^)(NSString *))write {
    NSMutableArray *pairs = items ? [NSMutableArray array] : nil;
    for (NSURLQueryItem *i in items)
        [pairs addObject:i.value ? [NSString stringWithFormat:@"%@=%@", write(i.name), write((NSString *)i.value)] : write(i.name)];
    _parts[QUERY] = [pairs componentsJoinedByString:@"&"];
}
- (NSArray<NSURLQueryItem *> *)queryItems {
    return [self _bn_items:^(NSString *s) { return s.stringByRemovingPercentEncoding ?: s; }];
}
- (void)setQueryItems:(NSArray<NSURLQueryItem *> *)items {
    NSMutableCharacterSet *allowed = [[NSCharacterSet URLQueryAllowedCharacterSet] mutableCopy];
    [allowed removeCharactersInString:@"&="];
    [self _bn_setItems:items write:^(NSString *s) { return [s stringByAddingPercentEncodingWithAllowedCharacters:allowed]; }];
}
- (NSArray<NSURLQueryItem *> *)percentEncodedQueryItems {
    return [self _bn_items:^(NSString *s) { return s; }];
}
- (void)setPercentEncodedQueryItems:(NSArray<NSURLQueryItem *> *)items {
    [self _bn_setItems:items write:^(NSString *s) { return encoded(s, "setPercentEncodedQueryItems:"); }];
}
@end
