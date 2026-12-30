/* Credentials, protection spaces and authentication challenges. */
#import "FoundationInternal.h"

NSString *const NSURLProtectionSpaceHTTP = @"http", *const NSURLProtectionSpaceHTTPS = @"https", *const NSURLProtectionSpaceFTP = @"ftp";
NSString *const NSURLProtectionSpaceHTTPProxy = @"http", *const NSURLProtectionSpaceHTTPSProxy = @"https";
NSString *const NSURLProtectionSpaceFTPProxy = @"ftp", *const NSURLProtectionSpaceSOCKSProxy = @"SOCKS";
NSString *const NSURLAuthenticationMethodDefault = @"NSURLAuthenticationMethodDefault";
NSString *const NSURLAuthenticationMethodHTTPBasic = @"NSURLAuthenticationMethodHTTPBasic";
NSString *const NSURLAuthenticationMethodHTTPDigest = @"NSURLAuthenticationMethodHTTPDigest";
NSString *const NSURLAuthenticationMethodServerTrust = @"NSURLAuthenticationMethodServerTrust";
NSString *const NSURLAuthenticationMethodClientCertificate = @"NSURLAuthenticationMethodClientCertificate";
NSString *const NSURLAuthenticationMethodHTMLForm = @"NSURLAuthenticationMethodHTMLForm";
NSString *const NSURLAuthenticationMethodNTLM = @"NSURLAuthenticationMethodNTLM";
NSString *const NSURLAuthenticationMethodNegotiate = @"NSURLAuthenticationMethodNegotiate";

@implementation NSURLCredential {
    NSString *_user, *_password;
    NSURLCredentialPersistence _persistence;
}
+ (NSURLCredential *)credentialWithUser:(NSString *)u password:(NSString *)p persistence:(NSURLCredentialPersistence)x {
    return [[self alloc] initWithUser:u password:p persistence:x];
}
- (instancetype)initWithUser:(NSString *)u password:(NSString *)p persistence:(NSURLCredentialPersistence)x {
    if ((self = [super init])) {
        _user = [u copy];
        _password = [p copy];
        _persistence = x;
    }
    return self;
}
+ (NSURLCredential *)credentialForTrust:(id)trust { return [[self alloc] initWithTrust:trust]; }
- (instancetype)initWithTrust:(id)trust { return [super init]; }
- (id)copyWithZone:(NSZone *)zone { return self; }
- (NSString *)user { return _user; }
- (NSString *)password { return _password; }
- (BOOL)hasPassword { return _password != nil; }
- (NSURLCredentialPersistence)persistence { return _persistence; }
@end

@implementation NSURLProtectionSpace {
    NSString *_host, *_protocol, *_realm, *_method;
    NSInteger _port;
}
- (instancetype)initWithHost:(NSString *)h port:(NSInteger)p protocol:(NSString *)proto realm:(NSString *)r
        authenticationMethod:(NSString *)m {
    if ((self = [super init])) {
        _host = [h copy];
        _port = p;
        _protocol = [proto copy];
        _realm = [r copy];
        _method = [m copy] ?: NSURLAuthenticationMethodDefault;
    }
    return self;
}
- (id)copyWithZone:(NSZone *)zone { return self; }
- (NSString *)host { return _host; }
- (NSInteger)port { return _port; }
- (NSString *)protocol { return _protocol; }
- (NSString *)realm { return _realm; }
- (NSString *)authenticationMethod { return _method; }
- (id)serverTrust { return nil; }
@end

@implementation NSURLAuthenticationChallenge {
    NSURLProtectionSpace *_space;
    NSURLCredential *_proposed;
    NSInteger _failures;
    NSURLResponse *_failureResponse;
    NSError *_error;
    id<NSURLAuthenticationChallengeSender> _sender;
}
- (instancetype)initWithProtectionSpace:(NSURLProtectionSpace *)space proposedCredential:(NSURLCredential *)credential
                   previousFailureCount:(NSInteger)count failureResponse:(NSURLResponse *)response error:(NSError *)error
                                 sender:(id<NSURLAuthenticationChallengeSender>)sender {
    if ((self = [super init])) {
        _space = space;
        _proposed = credential;
        _failures = count;
        _failureResponse = response;
        _error = error;
        _sender = sender;
    }
    return self;
}
- (instancetype)initWithAuthenticationChallenge:(NSURLAuthenticationChallenge *)c sender:(id<NSURLAuthenticationChallengeSender>)sender {
    return [self initWithProtectionSpace:c.protectionSpace proposedCredential:c.proposedCredential
                    previousFailureCount:c.previousFailureCount failureResponse:c.failureResponse error:c.error sender:sender];
}
- (NSURLProtectionSpace *)protectionSpace { return _space; }
- (NSURLCredential *)proposedCredential { return _proposed; }
- (NSInteger)previousFailureCount { return _failures; }
- (NSURLResponse *)failureResponse { return _failureResponse; }
- (NSError *)error { return _error; }
- (id<NSURLAuthenticationChallengeSender>)sender { return _sender; }
@end
