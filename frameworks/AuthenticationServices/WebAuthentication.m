/* Signing in on a web page: what an app asks a browser for, and what a
 * browser is asked. No browser here takes such requests from bitten's
 * programs, so a session ends as one the person declined does. */
#import <AuthenticationServices/AuthenticationServices.h>

NSErrorDomain const ASWebAuthenticationSessionErrorDomain = @"com.apple.AuthenticationServices.WebAuthenticationSession";

@interface ASWebAuthenticationSessionCallback (BittenScheme)
- (NSString *)_bn_customScheme;
@end
@implementation ASWebAuthenticationSessionCallback {
    NSString *_scheme, *_host, *_path;
}
+ (BOOL)supportsSecureCoding { return YES; }
+ (instancetype)callbackWithCustomScheme:(NSString *)scheme {
    ASWebAuthenticationSessionCallback *c = [self new];
    c->_scheme = [scheme copy];
    return c;
}
+ (instancetype)callbackWithHTTPSHost:(NSString *)host path:(NSString *)path {
    ASWebAuthenticationSessionCallback *c = [self callbackWithCustomScheme:@"https"];
    c->_host = [host copy];
    c->_path = [path copy];
    return c;
}
- (NSString *)_bn_customScheme { return _host ? nil : _scheme; }
- (BOOL)matchesURL:(NSURL *)url {
    if (!url.scheme || [url.scheme caseInsensitiveCompare:_scheme] != NSOrderedSame) return NO;
    if (!_host) return YES;
    NSString *path = url.path.length ? url.path : @"/", *wanted = _path;
    if (![wanted hasPrefix:@"/"]) wanted = [@"/" stringByAppendingString:wanted ?: @""];
    return url.host && [url.host caseInsensitiveCompare:_host] == NSOrderedSame && [path isEqualToString:wanted];
}
- (instancetype)initWithCoder:(NSCoder *)c {
    if (!(self = [super init])) return nil;
    _scheme = [c decodeObjectOfClass:[NSString class] forKey:@"scheme"];
    _host = [c decodeObjectOfClass:[NSString class] forKey:@"host"];
    _path = [c decodeObjectOfClass:[NSString class] forKey:@"path"];
    return self;
}
- (void)encodeWithCoder:(NSCoder *)c {
    [c encodeObject:_scheme forKey:@"scheme"];
    [c encodeObject:_host forKey:@"host"];
    [c encodeObject:_path forKey:@"path"];
}
@end

@implementation ASWebAuthenticationSession {
    void (^_completion)(NSURL *, NSError *);
    BOOL _started;
}
- (instancetype)initWithURL:(NSURL *)url callback:(ASWebAuthenticationSessionCallback *)callback
          completionHandler:(ASWebAuthenticationSessionCompletionHandler)handler {
    if ((self = [super init])) _completion = [handler copy];
    return self;
}
- (instancetype)initWithURL:(NSURL *)url callbackURLScheme:(NSString *)scheme
          completionHandler:(ASWebAuthenticationSessionCompletionHandler)handler {
    return [self initWithURL:url callback:[ASWebAuthenticationSessionCallback callbackWithCustomScheme:scheme] completionHandler:handler];
}
- (BOOL)canStart { return !_started && self.presentationContextProvider != nil; }
/* Once only. */
- (BOOL)start {
    if (_started) return NO;
    _started = YES;
    BOOL placed = self.presentationContextProvider != nil;
    [self _bn_end:placed ? ASWebAuthenticationSessionErrorCodeCanceledLogin : ASWebAuthenticationSessionErrorCodePresentationContextNotProvided];
    return placed;
}
- (void)cancel {
    if (_started) [self _bn_end:ASWebAuthenticationSessionErrorCodeCanceledLogin];
}
- (void)_bn_end:(ASWebAuthenticationSessionErrorCode)code {
    dispatch_async(dispatch_get_main_queue(), ^{
        void (^completion)(NSURL *, NSError *) = self->_completion;
        self->_completion = nil;
        if (completion) completion(nil, [NSError errorWithDomain:ASWebAuthenticationSessionErrorDomain code:code userInfo:nil]);
    });
}
@end

@implementation ASWebAuthenticationSessionRequest
+ (BOOL)supportsSecureCoding { return YES; }
- (NSString *)callbackURLScheme { return [_callback _bn_customScheme]; }
- (void)completeWithCallbackURL:(NSURL *)url {
    id<ASWebAuthenticationSessionRequestDelegate> d = self.delegate;
    if ([d respondsToSelector:@selector(authenticationSessionRequest:didCompleteWithCallbackURL:)])
        [d authenticationSessionRequest:self didCompleteWithCallbackURL:url];
}
- (void)cancelWithError:(NSError *)error {
    id<ASWebAuthenticationSessionRequestDelegate> d = self.delegate;
    if ([d respondsToSelector:@selector(authenticationSessionRequest:didCancelWithError:)])
        [d authenticationSessionRequest:self didCancelWithError:error];
}
- (id)copyWithZone:(NSZone *)zone {
    ASWebAuthenticationSessionRequest *r = [[self class] new];
    r->_URL = _URL;
    r->_UUID = _UUID;
    r->_callback = _callback;
    r->_additionalHeaderFields = _additionalHeaderFields;
    r->_shouldUseEphemeralSession = _shouldUseEphemeralSession;
    r.delegate = self.delegate;
    return r;
}
- (instancetype)initWithCoder:(NSCoder *)c {
    if (!(self = [super init])) return nil;
    _URL = [c decodeObjectOfClass:[NSURL class] forKey:@"URL"];
    _UUID = [c decodeObjectOfClass:[NSUUID class] forKey:@"UUID"];
    _callback = [c decodeObjectOfClass:[ASWebAuthenticationSessionCallback class] forKey:@"callback"];
    _additionalHeaderFields = [c decodeObjectOfClasses:[NSSet setWithObjects:[NSDictionary class], [NSString class], nil]
                                                forKey:@"additionalHeaderFields"];
    _shouldUseEphemeralSession = [c decodeBoolForKey:@"shouldUseEphemeralSession"];
    return self;
}
- (void)encodeWithCoder:(NSCoder *)c {
    [c encodeObject:_URL forKey:@"URL"];
    [c encodeObject:_UUID forKey:@"UUID"];
    [c encodeObject:_callback forKey:@"callback"];
    [c encodeObject:_additionalHeaderFields forKey:@"additionalHeaderFields"];
    [c encodeBool:_shouldUseEphemeralSession forKey:@"shouldUseEphemeralSession"];
}
@end

@implementation ASWebAuthenticationSessionWebBrowserSessionManager
+ (ASWebAuthenticationSessionWebBrowserSessionManager *)sharedManager {
    static ASWebAuthenticationSessionWebBrowserSessionManager *shared;
    static dispatch_once_t once;
    dispatch_once(&once, ^{ shared = [self new]; });
    return shared;
}
- (BOOL)wasLaunchedByAuthenticationServices { return NO; }
@end
