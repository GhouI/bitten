/* NSURLResponse and NSHTTPURLResponse. */
#import "NSURLSessionInternal.h"

NSString *BNMIMETypeForExtension(NSString *ext) {
    static NSDictionary *m;
    static dispatch_once_t once;
    dispatch_once(&once, ^{
        m = @{@"html" : @"text/html", @"htm" : @"text/html", @"txt" : @"text/plain", @"css" : @"text/css",
              @"js" : @"text/javascript", @"json" : @"application/json", @"xml" : @"application/xml",
              @"png" : @"image/png", @"jpg" : @"image/jpeg", @"jpeg" : @"image/jpeg", @"gif" : @"image/gif",
              @"svg" : @"image/svg+xml", @"pdf" : @"application/pdf", @"zip" : @"application/zip",
              @"md" : @"text/markdown", @"csv" : @"text/csv", @"mp4" : @"video/mp4", @"mp3" : @"audio/mpeg",
              @"wasm" : @"application/wasm", @"plist" : @"application/x-plist", @"webp" : @"image/webp"};
    });
    return m[ext.lowercaseString] ?: @"application/octet-stream";
}

@implementation NSURLResponse {
@protected
    NSURL *_URL;
    NSString *_MIMEType, *_textEncodingName;
    long long _expected;
}
- (instancetype)initWithURL:(NSURL *)u MIMEType:(NSString *)m expectedContentLength:(NSInteger)n textEncodingName:(NSString *)t {
    if ((self = [super init])) {
        _URL = [u copy];
        _MIMEType = [m copy];
        _expected = n;
        _textEncodingName = [t copy];
    }
    return self;
}
- (id)copyWithZone:(NSZone *)zone { return self; }
- (NSURL *)URL { return _URL; }
- (NSString *)MIMEType { return _MIMEType; }
- (long long)expectedContentLength { return _expected; }
- (NSString *)textEncodingName { return _textEncodingName; }
- (NSString *)suggestedFilename {
    NSString *name = _URL.lastPathComponent;
    if (!name.length || [name isEqual:@"/"]) name = _URL.host.length ? _URL.host : @"Unknown";
    return name;
}
- (NSString *)description {
    return [NSString stringWithFormat:@"<%@: %p> { URL: %@ }", [self class], (void *)self, _URL.absoluteString];
}
@end

@implementation NSHTTPURLResponse {
    NSInteger _status;
    NSDictionary *_headers;
}
- (instancetype)initWithURL:(NSURL *)url statusCode:(NSInteger)status HTTPVersion:(NSString *)version
               headerFields:(NSDictionary<NSString *, NSString *> *)headers {
    NSString *type = BNHeaderValue(headers, @"Content-Type");
    NSString *mime = nil, *charset = nil;
    if (type) {
        NSArray *parts = [type componentsSeparatedByString:@";"];
        mime = [[parts[0] stringByTrimmingCharactersInSet:[NSCharacterSet whitespaceCharacterSet]] lowercaseString];
        for (NSUInteger i = 1; i < parts.count; i++) {
            NSString *p = [parts[i] stringByTrimmingCharactersInSet:[NSCharacterSet whitespaceCharacterSet]];
            if ([p.lowercaseString hasPrefix:@"charset="])
                charset = [[p substringFromIndex:8] stringByTrimmingCharactersInSet:[NSCharacterSet characterSetWithCharactersInString:@"\""]];
        }
    }
    NSString *len = BNHeaderValue(headers, @"Content-Length");
    NSString *enc = BNHeaderValue(headers, @"Content-Encoding");
    long long n = len && (!enc || [enc isEqual:@"identity"]) ? len.longLongValue : -1;
    if ((self = [super initWithURL:url MIMEType:mime expectedContentLength:(NSInteger)n textEncodingName:charset])) {
        _status = status;
        _headers = [headers copy] ?: @{};
    }
    return self;
}
- (NSInteger)statusCode { return _status; }
- (NSDictionary *)allHeaderFields { return _headers; }
- (NSString *)valueForHTTPHeaderField:(NSString *)f { return BNHeaderValue(_headers, f); }
- (NSString *)suggestedFilename {
    NSString *cd = BNHeaderValue(_headers, @"Content-Disposition");
    NSRange r = cd ? [cd rangeOfString:@"filename="] : NSMakeRange(NSNotFound, 0);
    if (r.location != NSNotFound) {
        NSString *name = [cd substringFromIndex:NSMaxRange(r)];
        name = [[name componentsSeparatedByString:@";"][0]
            stringByTrimmingCharactersInSet:[NSCharacterSet characterSetWithCharactersInString:@"\" "]];
        if (name.length) return name.lastPathComponent;
    }
    return [super suggestedFilename];
}
+ (NSString *)localizedStringForStatusCode:(NSInteger)code {
    static NSDictionary *t;
    static dispatch_once_t once;
    dispatch_once(&once, ^{
        t = @{@100 : @"continue", @101 : @"switching protocols", @200 : @"no error", @201 : @"created", @202 : @"accepted",
              @203 : @"non-authoritative information", @204 : @"no content", @205 : @"reset content",
              @206 : @"partial content", @300 : @"multiple choices", @301 : @"moved permanently", @302 : @"found",
              @303 : @"see other", @304 : @"not modified", @305 : @"needs proxy", @307 : @"temporarily redirected",
              @308 : @"permanent redirect", @400 : @"bad request", @401 : @"unauthorized", @402 : @"payment required",
              @403 : @"forbidden", @404 : @"not found", @405 : @"method not allowed", @406 : @"unacceptable",
              @407 : @"proxy authentication required", @408 : @"request timed out", @409 : @"conflict",
              @410 : @"no longer exists", @411 : @"length required", @412 : @"precondition failed",
              @413 : @"request too large", @414 : @"requested URL too long", @415 : @"unsupported media type",
              @416 : @"requested range not satisfiable", @417 : @"expectation failed", @422 : @"unprocessable request",
              @429 : @"too many requests", @500 : @"internal server error", @501 : @"unimplemented",
              @502 : @"bad gateway", @503 : @"service unavailable", @504 : @"gateway timed out",
              @505 : @"unsupported version"};
    });
    NSString *s = t[@(code)];
    if (s) return s;
    if (code >= 100 && code < 200) return @"informational";
    if (code < 300) return @"success";
    if (code < 400) return @"redirected";
    if (code < 500) return @"client error";
    return @"server error";
}
@end
