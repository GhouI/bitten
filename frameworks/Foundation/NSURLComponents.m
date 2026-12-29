/* NSURLComponents and NSURLQueryItem, the Objective-C counterparts of
 * swift/URLComponents.swift: the parts are kept as they are in the URL. */
#import "FoundationInternal.h"
#include <ctype.h>

@implementation NSURLQueryItem
- (instancetype)initWithName:(NSString *)name value:(NSString *)value {
    if ((self = [super init])) {
        _name = [name copy];
        _value = [value copy];
    }
    return self;
}
+ (instancetype)queryItemWithName:(NSString *)name value:(NSString *)value { return [[self alloc] initWithName:name value:value]; }
- (id)copyWithZone:(NSZone *)zone { return self; }
- (NSUInteger)hash { return _name.hash ^ _value.hash; }
- (BOOL)isEqual:(id)other {
    if (![other isKindOfClass:[NSURLQueryItem class]]) return NO;
    NSURLQueryItem *o = other;
    return [_name isEqualToString:o->_name] && (_value == o->_value || [_value isEqualToString:o->_value]);
}
- (NSString *)description {
    return [NSString stringWithFormat:@"<NSURLQueryItem %p> {name = %@, value = %@}", (__bridge void *)self, _name, _value];
}
@end

static NSString *encode(NSString *s, NSCharacterSet *allowed) { return [s stringByAddingPercentEncodingWithAllowedCharacters:allowed]; }
static NSString *decode(NSString *s) { return s.stringByRemovingPercentEncoding; }
static NSCharacterSet *without(NSCharacterSet *set, NSString *characters) {
    NSMutableCharacterSet *less = [set mutableCopy];
    [less removeCharactersInString:characters];
    return less;
}
static NSCharacterSet *item_allowed(void) {
    static NSCharacterSet *set;
    static dispatch_once_t once;
    dispatch_once(&once, ^{ set = without([NSCharacterSet URLQueryAllowedCharacterSet], @"&="); });
    return set;
}

@implementation NSURLComponents {
    NSString *_scheme, *_user, *_password, *_host, *_path, *_query, *_fragment;
    NSNumber *_port;
}

/* RFC 3986: scheme ":" "//" authority path "?" query "#" fragment */
- (BOOL)_bn_parse:(NSString *)string {
    const char *u = string.UTF8String;
    for (const char *c = u; c && *c; c++) {
        unsigned char b = (unsigned char)*c;
        if (b <= ' ' || b > '~' || strchr("\"<>\\^`{|}", b)) return NO;
        if (b == '%' && !(isxdigit((unsigned char)c[1]) && isxdigit((unsigned char)c[2]))) return NO;
    }
    if (!u) return NO;
    NSString *rest = string;
    NSRange at = [rest rangeOfString:@"#"];
    if (at.location != NSNotFound) {
        _fragment = [rest substringFromIndex:at.location + 1];
        rest = [rest substringToIndex:at.location];
    }
    at = [rest rangeOfString:@"?"];
    if (at.location != NSNotFound) {
        _query = [rest substringFromIndex:at.location + 1];
        rest = [rest substringToIndex:at.location];
    }
    size_t n = isalpha((unsigned char)*u) ? 1 : 0;
    while (n && n < rest.length && (isalnum((unsigned char)u[n]) || strchr("+-.", u[n]))) n++;
    if (n && n < rest.length && u[n] == ':') {
        _scheme = [rest substringToIndex:n];
        rest = [rest substringFromIndex:n + 1];
    }
    if ([rest hasPrefix:@"//"]) {
        rest = [rest substringFromIndex:2];
        at = [rest rangeOfString:@"/"];
        NSString *authority = at.location == NSNotFound ? rest : [rest substringToIndex:at.location];
        rest = at.location == NSNotFound ? @"" : [rest substringFromIndex:at.location];
        at = [authority rangeOfString:@"@" options:NSBackwardsSearch];
        if (at.location != NSNotFound) {
            _user = [authority substringToIndex:at.location];
            authority = [authority substringFromIndex:at.location + 1];
            at = [_user rangeOfString:@":"];
            if (at.location != NSNotFound) {
                _password = [_user substringFromIndex:at.location + 1];
                _user = [_user substringToIndex:at.location];
            }
        }
        at = [authority rangeOfString:@":" options:NSBackwardsSearch];
        if (at.location != NSNotFound && !([authority hasPrefix:@"["] && [authority rangeOfString:@"]"].location > at.location)) {
            NSString *port = [authority substringFromIndex:at.location + 1];
            for (NSUInteger i = 0; i < port.length; i++)
                if (![port characterAtIndex:i] || [port characterAtIndex:i] < '0' || [port characterAtIndex:i] > '9') return NO;
            if (port.length) _port = @(port.integerValue);
            authority = [authority substringToIndex:at.location];
        }
        _host = authority;
    }
    _path = rest;
    return YES;
}
- (instancetype)init {
    if ((self = [super init])) _path = @"";
    return self;
}
- (instancetype)initWithString:(NSString *)string { return [self initWithString:string encodingInvalidCharacters:YES]; }
- (instancetype)initWithString:(NSString *)string encodingInvalidCharacters:(BOOL)encode {
    if (!string || !(self = [self init])) return nil;
    if ([self _bn_parse:string]) return self;
    NSURL *encoded = encode ? [[NSURL alloc] initWithString:string encodingInvalidCharacters:YES] : nil;
    _scheme = _user = _password = _host = _query = _fragment = nil;
    _port = nil;
    /* a host is not encoded: "exa mple.com" is no URL at all */
    return encoded && [self _bn_parse:encoded.absoluteString] && ([_host hasPrefix:@"["] || ![_host containsString:@"%"]) ? self : nil;
}
- (instancetype)initWithURL:(NSURL *)url resolvingAgainstBaseURL:(BOOL)resolve {
    return [self initWithString:resolve ? url.absoluteString : url.relativeString];
}
+ (instancetype)componentsWithString:(NSString *)string { return [[self alloc] initWithString:string]; }
+ (instancetype)componentsWithString:(NSString *)string encodingInvalidCharacters:(BOOL)encode {
    return [[self alloc] initWithString:string encodingInvalidCharacters:encode];
}
+ (instancetype)componentsWithURL:(NSURL *)url resolvingAgainstBaseURL:(BOOL)resolve {
    return [[self alloc] initWithURL:url resolvingAgainstBaseURL:resolve];
}

- (NSString *)scheme { return _scheme; }
- (void)setScheme:(NSString *)scheme {
    for (NSUInteger i = 0; i < scheme.length; i++) {
        unichar c = [scheme characterAtIndex:i];
        if (c >= 128 || !(isalpha(c) || (i && (isdigit(c) || c == '+' || c == '-' || c == '.'))))
            BNRaise("NSInvalidArgumentException", "-[NSURLComponents setScheme:]: invalid characters in scheme");
    }
    _scheme = [scheme copy];
}
- (NSNumber *)port { return _port; }
- (void)setPort:(NSNumber *)port {
    if (port && port.integerValue < 0) BNRaise("NSInvalidArgumentException", "-[NSURLComponents setPort:]: negative port number");
    _port = [port copy];
}
#define PART(member, name, Name, allowed)                                                          \
    -(NSString *)name { return decode(member); }                                                   \
    -(void)set##Name:(NSString *)value { member = encode(value, allowed); }                        \
    -(NSString *)percentEncoded##Name { return member; }                                           \
    -(void)setPercentEncoded##Name:(NSString *)value { member = [value copy]; }
PART(_user, user, User, [NSCharacterSet URLUserAllowedCharacterSet])
PART(_password, password, Password, [NSCharacterSet URLPasswordAllowedCharacterSet])
PART(_query, query, Query, [NSCharacterSet URLQueryAllowedCharacterSet])
PART(_fragment, fragment, Fragment, [NSCharacterSet URLFragmentAllowedCharacterSet])
- (NSString *)path { return decode(_path); }
- (void)setPath:(NSString *)path { _path = encode(path, [NSCharacterSet URLPathAllowedCharacterSet]) ?: @""; }
- (NSString *)percentEncodedPath { return _path; }
- (void)setPercentEncodedPath:(NSString *)path { _path = [path copy] ?: @""; }
/* An address in brackets stays as it is. */
- (NSString *)host { return decode(_host); }
- (void)setHost:(NSString *)host {
    if ([host hasPrefix:@"["] && [host hasSuffix:@"]"]) _host = [host copy];
    else _host = encode(host, without([NSCharacterSet URLHostAllowedCharacterSet], @":[]"));
}
- (NSString *)percentEncodedHost { return _host; }
- (void)setPercentEncodedHost:(NSString *)host { _host = [host copy]; }
- (NSString *)encodedHost { return _host; }
- (void)setEncodedHost:(NSString *)host { _host = [host copy]; }

- (NSArray<NSURLQueryItem *> *)percentEncodedQueryItems {
    if (!_query) return nil;
    NSMutableArray *items = [NSMutableArray array];
    for (NSString *pair in _query.length ? [_query componentsSeparatedByString:@"&"] : @[]) {
        NSRange equal = [pair rangeOfString:@"="];
        [items addObject:equal.location == NSNotFound
                             ? [NSURLQueryItem queryItemWithName:pair value:nil]
                             : [NSURLQueryItem queryItemWithName:[pair substringToIndex:equal.location]
                                                           value:[pair substringFromIndex:equal.location + 1]]];
    }
    return items;
}
- (void)setPercentEncodedQueryItems:(NSArray<NSURLQueryItem *> *)items {
    NSMutableArray *pairs = [NSMutableArray array];
    for (NSURLQueryItem *item in items) [pairs addObject:item.value ? [NSString stringWithFormat:@"%@=%@", item.name, item.value] : item.name];
    _query = items ? [pairs componentsJoinedByString:@"&"] : nil;
}
- (NSArray<NSURLQueryItem *> *)queryItems {
    NSArray *encoded = self.percentEncodedQueryItems;
    NSMutableArray *items = encoded ? [NSMutableArray array] : nil;
    for (NSURLQueryItem *item in encoded)
        [items addObject:[NSURLQueryItem queryItemWithName:decode(item.name) ?: item.name value:decode(item.value) ?: item.value]];
    return items;
}
- (void)setQueryItems:(NSArray<NSURLQueryItem *> *)items {
    NSMutableArray *encoded = items ? [NSMutableArray array] : nil;
    for (NSURLQueryItem *item in items)
        [encoded addObject:[NSURLQueryItem queryItemWithName:encode(item.name, item_allowed()) value:encode(item.value, item_allowed())]];
    self.percentEncodedQueryItems = encoded;
}

- (NSString *)string {
    BOOL authority = _host || _user || _password || _port;
    if (authority ? _path.length && ![_path hasPrefix:@"/"] : [_path hasPrefix:@"//"]) return nil;
    NSMutableString *out = [NSMutableString string];
    if (_scheme) [out appendFormat:@"%@:", _scheme];
    if (authority) {
        [out appendString:@"//"];
        if (_user || _password) [out appendString:_user ?: @""];
        if (_password) [out appendFormat:@":%@", _password];
        if (_user || _password) [out appendString:@"@"];
        if (_host) [out appendString:_host];
        if (_port) [out appendFormat:@":%@", _port];
    }
    [out appendString:_path];
    if (_query) [out appendFormat:@"?%@", _query];
    if (_fragment) [out appendFormat:@"#%@", _fragment];
    return out;
}
- (NSURL *)URL { return [self URLRelativeToURL:nil]; }
- (NSURL *)URLRelativeToURL:(NSURL *)base {
    NSString *string = self.string;
    return string ? [NSURL URLWithString:string relativeToURL:base] : nil;
}

- (id)copyWithZone:(NSZone *)zone {
    NSURLComponents *copy = [[self class] new];
    copy->_scheme = _scheme;
    copy->_user = _user;
    copy->_password = _password;
    copy->_host = _host;
    copy->_port = _port;
    copy->_path = _path;
    copy->_query = _query;
    copy->_fragment = _fragment;
    return copy;
}
static BOOL same(id a, id b) { return a == b || [a isEqual:b]; }
- (BOOL)isEqual:(id)other {
    if (![other isKindOfClass:[NSURLComponents class]]) return NO;
    NSURLComponents *o = other;
    return same(_scheme, o->_scheme) && same(_user, o->_user) && same(_password, o->_password) && same(_host, o->_host) &&
           same(_port, o->_port) && same(_path, o->_path) && same(_query, o->_query) && same(_fragment, o->_fragment);
}
- (NSUInteger)hash { return _scheme.hash ^ _host.hash ^ _path.hash ^ _query.hash; }
- (NSString *)description {
    return [NSString stringWithFormat:@"<NSURLComponents %p> {scheme = %@, user = %@, password = %@, host = %@, port = %@, path = %@, query = %@, "
                                      @"fragment = %@}", (__bridge void *)self, _scheme, _user, _password, _host, _port, _path, _query, _fragment];
}
@end
