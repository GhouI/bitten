/* NSHTTPCookie and the storage a session keeps them in. */
#import "NSURLSessionInternal.h"
#include <time.h>

NSHTTPCookiePropertyKey const NSHTTPCookieName = @"Name", NSHTTPCookieValue = @"Value", NSHTTPCookieDomain = @"Domain",
                              NSHTTPCookiePath = @"Path", NSHTTPCookieExpires = @"Expires", NSHTTPCookieSecure = @"Secure",
                              NSHTTPCookieMaximumAge = @"Max-Age", NSHTTPCookieOriginURL = @"OriginURL",
                              NSHTTPCookieVersion = @"Version";

static NSDate *http_date(NSString *s) {
    const char *u = s.UTF8String;
    if (!u) return nil;
    static const char *formats[] = {"%a, %d %b %Y %H:%M:%S", "%a, %d-%b-%Y %H:%M:%S", "%A, %d-%b-%y %H:%M:%S",
                                    "%a %b %d %H:%M:%S %Y"};
    for (size_t i = 0; i < sizeof formats / sizeof *formats; i++) {
        struct tm tm = {0};
        if (strptime(u, formats[i], &tm)) return [NSDate dateWithTimeIntervalSince1970:(double)timegm(&tm)];
    }
    return nil;
}

@implementation NSHTTPCookie {
    NSDictionary *_props;
    NSDate *_expires;
}
+ (NSHTTPCookie *)cookieWithProperties:(NSDictionary *)p { return [[self alloc] initWithProperties:p]; }
- (instancetype)initWithProperties:(NSDictionary *)p {
    NSString *name = p[NSHTTPCookieName], *value = p[NSHTTPCookieValue], *path = p[NSHTTPCookiePath];
    NSString *domain = p[NSHTTPCookieDomain];
    if (!domain) domain = [p[NSHTTPCookieOriginURL] isKindOfClass:[NSURL class]] ? [p[NSHTTPCookieOriginURL] host]
                                                                                 : [NSURL URLWithString:p[NSHTTPCookieOriginURL] ?: @""].host;
    if (!name || !value || !domain || !path) return nil;
    if ((self = [super init])) {
        _props = [p copy];
        id e = p[NSHTTPCookieExpires];
        if ([e isKindOfClass:[NSDate class]]) _expires = e;
        else if ([e isKindOfClass:[NSString class]]) _expires = http_date(e);
        id age = p[NSHTTPCookieMaximumAge];
        if (age) _expires = [NSDate dateWithTimeIntervalSinceNow:[age doubleValue]];
        NSMutableDictionary *m = [_props mutableCopy];
        m[NSHTTPCookieDomain] = domain;
        _props = m;
    }
    return self;
}
- (NSDictionary *)properties { return _props; }
- (NSString *)name { return _props[NSHTTPCookieName]; }
- (NSString *)value { return _props[NSHTTPCookieValue]; }
- (NSString *)domain { return _props[NSHTTPCookieDomain]; }
- (NSString *)path { return _props[NSHTTPCookiePath]; }
- (NSDate *)expiresDate { return _expires; }
- (BOOL)isSecure { return [_props[NSHTTPCookieSecure] boolValue] || [_props[NSHTTPCookieSecure] isEqual:@"TRUE"]; }
- (BOOL)isSessionOnly { return _expires == nil; }
- (BOOL)isHTTPOnly { return [_props[@"HttpOnly"] boolValue] || [_props[@"HttpOnly"] isEqual:@"TRUE"]; }
- (BOOL)isEqual:(id)o {
    if (![o isKindOfClass:[NSHTTPCookie class]]) return NO;
    NSHTTPCookie *c = o;
    return [c.name isEqual:self.name] && [c.domain caseInsensitiveCompare:self.domain] == NSOrderedSame &&
           [c.path isEqual:self.path];
}
- (NSUInteger)hash { return self.name.hash ^ self.domain.lowercaseString.hash; }
- (NSString *)description {
    return [NSString stringWithFormat:@"<NSHTTPCookie %@=%@; domain=%@; path=%@>", self.name, self.value, self.domain, self.path];
}
+ (NSDictionary *)requestHeaderFieldsWithCookies:(NSArray<NSHTTPCookie *> *)cookies {
    if (!cookies.count) return @{};
    NSMutableArray *parts = [NSMutableArray array];
    for (NSHTTPCookie *c in cookies) [parts addObject:[NSString stringWithFormat:@"%@=%@", c.name, c.value]];
    return @{@"Cookie" : [parts componentsJoinedByString:@"; "]};
}
static BOOL ends_with_expires_weekday(NSString *s) {
    NSString *low = s.lowercaseString;
    static const char *days[] = {
        "expires=mon", "expires=tue", "expires=wed", "expires=thu", "expires=fri", "expires=sat", "expires=sun",
        "expires=monday", "expires=tuesday", "expires=wednesday", "expires=thursday",
        "expires=friday", "expires=saturday", "expires=sunday"
    };
    for (size_t i = 0; i < sizeof days / sizeof *days; i++) {
        if ([low hasSuffix:@(days[i])]) return YES;
    }
    return NO;
}
/* Set-Cookie lines; several may be folded into one header with commas. */
+ (NSArray<NSHTTPCookie *> *)cookiesWithResponseHeaderFields:(NSDictionary *)headers forURL:(NSURL *)url {
    NSString *all = BNHeaderValue(headers, @"Set-Cookie");
    if (!all.length) return @[];
    NSMutableArray *lines = [NSMutableArray array];
    for (NSString *chunk in [all componentsSeparatedByString:@"\n"]) {
        /* split on commas that start a new name=value (not inside an Expires date) */
        NSMutableString *cur = [NSMutableString string];
        for (NSString *piece in [chunk componentsSeparatedByString:@","]) {
            NSString *t = [piece stringByTrimmingCharactersInSet:[NSCharacterSet whitespaceCharacterSet]];
            NSRange eq = [t rangeOfString:@"="], semi = [t rangeOfString:@";"];
            BOOL starts = cur.length && eq.location != NSNotFound && (semi.location == NSNotFound || eq.location < semi.location) &&
                          !ends_with_expires_weekday(cur) && [t rangeOfString:@" "].location > eq.location;
            if (starts) {
                [lines addObject:[cur copy]];
                [cur setString:t];
            } else {
                if (cur.length) [cur appendString:@","];
                [cur appendString:cur.length ? piece : t];
            }
        }
        if (cur.length) [lines addObject:cur];
    }
    NSMutableArray *out = [NSMutableArray array];
    for (NSString *line in lines) {
        NSArray *parts = [line componentsSeparatedByString:@";"];
        NSString *first = [parts[0] stringByTrimmingCharactersInSet:[NSCharacterSet whitespaceCharacterSet]];
        NSRange eq = [first rangeOfString:@"="];
        if (eq.location == NSNotFound || eq.location == 0) continue;
        NSMutableDictionary *p = [NSMutableDictionary dictionary];
        p[NSHTTPCookieName] = [first substringToIndex:eq.location];
        p[NSHTTPCookieValue] = [first substringFromIndex:eq.location + 1];
        p[NSHTTPCookieDomain] = url.host ?: @"";
        NSString *dir = url.path.length ? url.path : @"/";
        if (![dir hasSuffix:@"/"]) dir = [dir stringByDeletingLastPathComponent];
        p[NSHTTPCookiePath] = dir.length ? dir : @"/";
        for (NSUInteger i = 1; i < parts.count; i++) {
            NSString *a = [parts[i] stringByTrimmingCharactersInSet:[NSCharacterSet whitespaceCharacterSet]];
            NSRange e = [a rangeOfString:@"="];
            NSString *k = (e.location == NSNotFound ? a : [a substringToIndex:e.location]).lowercaseString;
            NSString *v = e.location == NSNotFound ? @"" : [a substringFromIndex:e.location + 1];
            if ([k isEqual:@"domain"] && v.length) p[NSHTTPCookieDomain] = [v hasPrefix:@"."] ? v : [@"." stringByAppendingString:v];
            else if ([k isEqual:@"path"] && v.length) p[NSHTTPCookiePath] = v;
            else if ([k isEqual:@"expires"]) p[NSHTTPCookieExpires] = v;
            else if ([k isEqual:@"max-age"]) p[NSHTTPCookieMaximumAge] = v;
            else if ([k isEqual:@"secure"]) p[NSHTTPCookieSecure] = @"TRUE";
            else if ([k isEqual:@"httponly"]) p[@"HttpOnly"] = @"TRUE";
        }
        NSHTTPCookie *c = [NSHTTPCookie cookieWithProperties:p];
        if (c) [out addObject:c];
    }
    return out;
}
- (BOOL)_bn_matchesURL:(NSURL *)u {
    NSString *host = u.host.lowercaseString, *d = self.domain.lowercaseString;
    if (!host) return NO;
    BOOL domainOK = [d hasPrefix:@"."] ? ([host hasSuffix:d] || [host isEqual:[d substringFromIndex:1]]) : [host isEqual:d];
    NSString *path = u.path.length ? u.path : @"/";
    NSString *cp = self.path.length ? self.path : @"/";
    BOOL pathOK = [path isEqualToString:cp] ||
                  ([path hasPrefix:cp] && ([cp hasSuffix:@"/"] || (path.length > cp.length && [path characterAtIndex:cp.length] == '/')));
    BOOL secureOK = !self.isSecure || [u.scheme.lowercaseString isEqual:@"https"] || [u.scheme.lowercaseString isEqual:@"wss"];
    BOOL alive = !_expires || _expires.timeIntervalSinceNow > 0;
    return domainOK && pathOK && secureOK && alive;
}
@end

@implementation NSHTTPCookieStorage {
    NSMutableArray<NSHTTPCookie *> *_cookies;
}
@synthesize cookieAcceptPolicy = _cookieAcceptPolicy;
+ (NSHTTPCookieStorage *)sharedHTTPCookieStorage {
    static NSHTTPCookieStorage *s;
    static dispatch_once_t once;
    dispatch_once(&once, ^{ s = [NSHTTPCookieStorage new]; });
    return s;
}
- (instancetype)init {
    if ((self = [super init])) _cookies = [NSMutableArray array];
    return self;
}
- (NSArray<NSHTTPCookie *> *)cookies {
    @synchronized(self) { return [_cookies copy]; }
}
- (void)setCookie:(NSHTTPCookie *)c {
    if (!c || _cookieAcceptPolicy == NSHTTPCookieAcceptPolicyNever) return;
    @synchronized(self) {
        [_cookies removeObject:c];
        if (!c.expiresDate || c.expiresDate.timeIntervalSinceNow > 0) [_cookies addObject:c];
    }
}
- (void)deleteCookie:(NSHTTPCookie *)c {
    @synchronized(self) { [_cookies removeObject:c]; }
}
- (void)removeCookiesSinceDate:(NSDate *)date {
    @synchronized(self) { [_cookies removeAllObjects]; }
}
- (NSArray<NSHTTPCookie *> *)cookiesForURL:(NSURL *)u {
    NSMutableArray *out = [NSMutableArray array];
    @synchronized(self) {
        for (NSHTTPCookie *c in _cookies)
            if ([c _bn_matchesURL:u]) [out addObject:c];
    }
    [out sortUsingComparator:^NSComparisonResult(NSHTTPCookie *a, NSHTTPCookie *b) {
        return a.path.length > b.path.length ? NSOrderedAscending : a.path.length < b.path.length ? NSOrderedDescending : NSOrderedSame;
    }];
    return out;
}
- (void)setCookies:(NSArray<NSHTTPCookie *> *)cookies forURL:(NSURL *)u mainDocumentURL:(NSURL *)m {
    for (NSHTTPCookie *c in cookies) [self setCookie:c];
}
@end
