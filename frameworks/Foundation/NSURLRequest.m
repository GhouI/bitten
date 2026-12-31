/* NSURLRequest and NSMutableURLRequest, archiving them, and looking up headers
 * by name. */
#import "NSURLSessionInternal.h"

/* ---- headers ---- */

/* The value of a header, its name matched without regard to case. */
NSString *BNHeaderValue(NSDictionary *h, NSString *name) {
    NSString *v = h[name];
    if (v) return v;
    for (NSString *k in h)
        if ([k caseInsensitiveCompare:name] == NSOrderedSame) return h[k];
    return nil;
}
NSString *BNHeaderKey(NSDictionary *h, NSString *name) {
    for (NSString *k in h)
        if ([k caseInsensitiveCompare:name] == NSOrderedSame) return k;
    return nil;
}

/* ---- requests ---- */

@implementation NSURLRequest {
@protected
    NSURL *_URL, *_mainDocumentURL;
    NSURLRequestCachePolicy _cachePolicy;
    NSTimeInterval _timeoutInterval;
    NSURLRequestNetworkServiceType _networkServiceType;
    NSURLRequestAttribution _attribution;
    NSString *_HTTPMethod;
    NSMutableDictionary<NSString *, NSString *> *_headers;
    NSData *_HTTPBody;
    NSInputStream *_HTTPBodyStream;
    NSMutableDictionary<NSString *, id> *_protocolProperties;
    BOOL _allowsCellular, _allowsExpensive, _allowsConstrained, _http3, _dnssec, _cookies, _pipelining;
}
+ (instancetype)requestWithURL:(NSURL *)u { return [[self alloc] initWithURL:u]; }
+ (instancetype)requestWithURL:(NSURL *)u cachePolicy:(NSURLRequestCachePolicy)p timeoutInterval:(NSTimeInterval)t {
    return [[self alloc] initWithURL:u cachePolicy:p timeoutInterval:t];
}
- (instancetype)init { return [self initWithURL:(NSURL *_Nonnull)nil]; }
- (instancetype)initWithURL:(NSURL *)u { return [self initWithURL:u cachePolicy:NSURLRequestUseProtocolCachePolicy timeoutInterval:60]; }
- (instancetype)initWithURL:(NSURL *)u cachePolicy:(NSURLRequestCachePolicy)p timeoutInterval:(NSTimeInterval)t {
    if ((self = [super init])) {
        _URL = [u copy];
        _cachePolicy = p;
        _timeoutInterval = t;
        _HTTPMethod = @"GET";
        _headers = [NSMutableDictionary dictionary];
        _allowsCellular = _allowsExpensive = _allowsConstrained = _cookies = YES;
    }
    return self;
}
- (void)_bn_copyInto:(NSURLRequest *)r {
    r->_URL = _URL;
    r->_mainDocumentURL = _mainDocumentURL;
    r->_cachePolicy = _cachePolicy;
    r->_timeoutInterval = _timeoutInterval;
    r->_networkServiceType = _networkServiceType;
    r->_attribution = _attribution;
    r->_HTTPMethod = _HTTPMethod;
    r->_headers = [NSMutableDictionary dictionaryWithDictionary:_headers];
    r->_HTTPBody = _HTTPBody;
    r->_HTTPBodyStream = _HTTPBodyStream;
    if (_protocolProperties) r->_protocolProperties = [NSMutableDictionary dictionaryWithDictionary:_protocolProperties];
    r->_allowsCellular = _allowsCellular;
    r->_allowsExpensive = _allowsExpensive;
    r->_allowsConstrained = _allowsConstrained;
    r->_http3 = _http3;
    r->_dnssec = _dnssec;
    r->_cookies = _cookies;
    r->_pipelining = _pipelining;
}
- (id)copyWithZone:(NSZone *)zone {
    if ([self isMemberOfClass:[NSURLRequest class]]) return self;
    NSURLRequest *r = [[NSURLRequest alloc] initWithURL:_URL];
    [self _bn_copyInto:r];
    return r;
}
- (id)mutableCopyWithZone:(NSZone *)zone {
    NSMutableURLRequest *r = [[NSMutableURLRequest alloc] initWithURL:_URL];
    [self _bn_copyInto:r];
    return r;
}
- (NSURL *)URL { return _URL; }
- (NSURLRequestCachePolicy)cachePolicy { return _cachePolicy; }
- (NSTimeInterval)timeoutInterval { return _timeoutInterval; }
- (NSURL *)mainDocumentURL { return _mainDocumentURL; }
- (NSURLRequestNetworkServiceType)networkServiceType { return _networkServiceType; }
- (BOOL)allowsCellularAccess { return _allowsCellular; }
- (BOOL)allowsExpensiveNetworkAccess { return _allowsExpensive; }
- (BOOL)allowsConstrainedNetworkAccess { return _allowsConstrained; }
- (BOOL)assumesHTTP3Capable { return _http3; }
- (NSURLRequestAttribution)attribution { return _attribution; }
- (BOOL)requiresDNSSECValidation { return _dnssec; }
- (NSString *)HTTPMethod { return _HTTPMethod; }
- (NSDictionary<NSString *, NSString *> *)allHTTPHeaderFields { return _headers.count ? [_headers copy] : nil; }
- (NSString *)valueForHTTPHeaderField:(NSString *)f { return BNHeaderValue(_headers, f); }
- (NSData *)HTTPBody { return _HTTPBody; }
- (NSInputStream *)HTTPBodyStream { return _HTTPBodyStream; }
- (BOOL)HTTPShouldHandleCookies { return _cookies; }
- (BOOL)HTTPShouldUsePipelining { return _pipelining; }
- (id)_bn_protocolProperty:(NSString *)key { return _protocolProperties[key]; }
- (BOOL)isEqual:(id)o {
    if (![o isKindOfClass:[NSURLRequest class]]) return NO;
    NSURLRequest *r = o;
    return (r->_URL == _URL || [r->_URL isEqual:_URL]) && [r->_HTTPMethod isEqual:_HTTPMethod] &&
           [r->_headers isEqual:_headers] && (r->_HTTPBody == _HTTPBody || [r->_HTTPBody isEqual:_HTTPBody]) &&
           r->_cachePolicy == _cachePolicy && r->_timeoutInterval == _timeoutInterval;
}
- (NSUInteger)hash { return _URL.hash ^ _HTTPMethod.hash; }
- (NSString *)description {
    return [NSString stringWithFormat:@"<%@: %p> { URL: %@ }", [self class], (void *)self, _URL.absoluteString];
}

/* ---- archiving ---- */

/* Everything a request holds, NSURLProtocol's properties too, as macOS does.
 * A keyed coder gets each value under its name, another the whole dictionary.
 * The names are swift-corelibs-foundation's where it has one, not those of
 * macOS, which are not documented. */
- (NSDictionary<NSString *, id> *)_bn_codedValues {
    NSMutableDictionary<NSString *, id> *d = [NSMutableDictionary dictionaryWithDictionary:@{
        @"NS._cachePolicy" : @(_cachePolicy),
        @"NS._timeoutInterval" : @(_timeoutInterval),
        @"NS._networkServiceType" : @(_networkServiceType),
        @"NS.httpMethod" : _HTTPMethod,
        @"NS.attribution" : @(_attribution),
        @"NS.allowsCellularAccess" : @(_allowsCellular),
        @"NS.allowsExpensiveNetworkAccess" : @(_allowsExpensive),
        @"NS.allowsConstrainedNetworkAccess" : @(_allowsConstrained),
        @"NS.assumesHTTP3Capable" : @(_http3),
        @"NS.requiresDNSSECValidation" : @(_dnssec),
        @"NS.httpShouldHandleCookies" : @(_cookies),
        @"NS.httpShouldUsePipelining" : @(_pipelining),
    }];
    if (_URL) d[@"NS.url"] = _URL;
    if (_mainDocumentURL) d[@"NS.mainDocumentURL"] = _mainDocumentURL;
    if (_headers.count) d[@"NS._allHTTPHeaderFields"] = [_headers copy];
    if (_HTTPBody) d[@"NS.httpBody"] = _HTTPBody;
    if (_protocolProperties.count) d[@"NS.protocolProperties"] = [_protocolProperties copy];
    return d;
}
+ (BOOL)supportsSecureCoding { return YES; }
- (void)encodeWithCoder:(NSCoder *)coder {
    NSDictionary<NSString *, id> *values = [self _bn_codedValues];
    if (!coder.allowsKeyedCoding) {
        [coder encodeObject:values];
        return;
    }
    for (NSString *key in values) [coder encodeObject:values[key] forKey:key];
}
/* What is missing, or not of its class, stays as it is in a new request. */
- (instancetype)initWithCoder:(NSCoder *)coder {
    BOOL keyed = coder.allowsKeyedCoding;
    id all = keyed ? nil : [coder decodeObject];
    if (![all isKindOfClass:[NSDictionary class]]) all = nil;
    id (^value)(NSString *, Class) = ^id(NSString *key, Class c) {
        /* Named to a secure coder, a class makes any other an error. Only a URL needs naming. */
        id v = !keyed ? all[key] : c == [NSURL class] ? [coder decodeObjectOfClass:c forKey:key] : [coder decodeObjectForKey:key];
        return [v isKindOfClass:c] ? v : nil;
    };
    if (!(self = [self initWithURL:value(@"NS.url", [NSURL class])])) return nil;
    NSNumber *n;
    Class number = [NSNumber class];
    if ((n = value(@"NS._cachePolicy", number))) _cachePolicy = n.unsignedIntegerValue;
    if ((n = value(@"NS._timeoutInterval", number))) _timeoutInterval = n.doubleValue;
    if ((n = value(@"NS._networkServiceType", number))) _networkServiceType = n.unsignedIntegerValue;
    if ((n = value(@"NS.attribution", number))) _attribution = n.unsignedIntegerValue;
    if ((n = value(@"NS.allowsCellularAccess", number))) _allowsCellular = n.boolValue;
    if ((n = value(@"NS.allowsExpensiveNetworkAccess", number))) _allowsExpensive = n.boolValue;
    if ((n = value(@"NS.allowsConstrainedNetworkAccess", number))) _allowsConstrained = n.boolValue;
    if ((n = value(@"NS.assumesHTTP3Capable", number))) _http3 = n.boolValue;
    if ((n = value(@"NS.requiresDNSSECValidation", number))) _dnssec = n.boolValue;
    if ((n = value(@"NS.httpShouldHandleCookies", number))) _cookies = n.boolValue;
    if ((n = value(@"NS.httpShouldUsePipelining", number))) _pipelining = n.boolValue;
    NSString *method = value(@"NS.httpMethod", [NSString class]);
    if (method.length) _HTTPMethod = [method copy];
    _mainDocumentURL = value(@"NS.mainDocumentURL", [NSURL class]);
    _HTTPBody = [value(@"NS.httpBody", [NSData class]) copy];
    NSDictionary *headers = value(@"NS._allHTTPHeaderFields", [NSDictionary class]);
    for (id k in headers)
        if ([k isKindOfClass:[NSString class]] && [headers[k] isKindOfClass:[NSString class]]) _headers[k] = headers[k];
    NSDictionary *properties = value(@"NS.protocolProperties", [NSDictionary class]);
    if (properties.count) _protocolProperties = [NSMutableDictionary dictionaryWithDictionary:properties];
    return self;
}
@end

@implementation NSMutableURLRequest
@dynamic URL, cachePolicy, timeoutInterval, mainDocumentURL, networkServiceType, allowsCellularAccess,
    allowsExpensiveNetworkAccess, allowsConstrainedNetworkAccess, assumesHTTP3Capable, attribution,
    requiresDNSSECValidation, HTTPMethod, allHTTPHeaderFields, HTTPBody, HTTPBodyStream, HTTPShouldHandleCookies, HTTPShouldUsePipelining;
- (id)copyWithZone:(NSZone *)zone {
    NSURLRequest *r = [[NSURLRequest alloc] initWithURL:_URL];
    [self _bn_copyInto:r];
    return r;
}
- (void)setURL:(NSURL *)u { _URL = [u copy]; }
- (void)setCachePolicy:(NSURLRequestCachePolicy)p { _cachePolicy = p; }
- (void)setTimeoutInterval:(NSTimeInterval)t { _timeoutInterval = t; }
- (void)setMainDocumentURL:(NSURL *)u { _mainDocumentURL = [u copy]; }
- (void)setNetworkServiceType:(NSURLRequestNetworkServiceType)t { _networkServiceType = t; }
- (void)setAllowsCellularAccess:(BOOL)b { _allowsCellular = b; }
- (void)setAllowsExpensiveNetworkAccess:(BOOL)b { _allowsExpensive = b; }
- (void)setAllowsConstrainedNetworkAccess:(BOOL)b { _allowsConstrained = b; }
- (void)setAssumesHTTP3Capable:(BOOL)b { _http3 = b; }
- (void)setAttribution:(NSURLRequestAttribution)a { _attribution = a; }
- (void)setRequiresDNSSECValidation:(BOOL)b { _dnssec = b; }
- (void)setHTTPMethod:(NSString *)m { _HTTPMethod = m.length ? [m copy] : @"GET"; }
- (void)setAllHTTPHeaderFields:(NSDictionary<NSString *, NSString *> *)h {
    _headers = [NSMutableDictionary dictionary];
    for (NSString *k in h) [self setValue:h[k] forHTTPHeaderField:k];
}
- (void)setValue:(NSString *)v forHTTPHeaderField:(NSString *)f {
    NSString *k = BNHeaderKey(_headers, f);
    if (k) [_headers removeObjectForKey:k];
    if (v) _headers[f] = [v copy];
}
- (void)addValue:(NSString *)v forHTTPHeaderField:(NSString *)f {
    NSString *k = BNHeaderKey(_headers, f);
    if (k) _headers[k] = [NSString stringWithFormat:@"%@,%@", _headers[k], v];
    else _headers[f] = [v copy];
}
/* A request has one body: data or a stream. */
- (void)setHTTPBody:(NSData *)b {
    _HTTPBody = [b copy];
    _HTTPBodyStream = nil;
}
- (void)setHTTPBodyStream:(NSInputStream *)s {
    _HTTPBodyStream = s;
    _HTTPBody = nil;
}
- (void)setHTTPShouldHandleCookies:(BOOL)b { _cookies = b; }
- (void)setHTTPShouldUsePipelining:(BOOL)b { _pipelining = b; }
- (void)_bn_setProtocolProperty:(id)value forKey:(NSString *)key {
    if (!_protocolProperties) _protocolProperties = [NSMutableDictionary dictionary];
    if (value) _protocolProperties[key] = value;
    else [_protocolProperties removeObjectForKey:key];
}
@end
