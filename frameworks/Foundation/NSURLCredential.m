/* Credentials, protection spaces and authentication challenges. */
#import "FoundationInternal.h"

NSString *const NSURLProtectionSpaceHTTP = @"http", *const NSURLProtectionSpaceHTTPS = @"https";
NSString *const NSURLAuthenticationMethodDefault = @"NSURLAuthenticationMethodDefault";
NSString *const NSURLAuthenticationMethodHTTPBasic = @"NSURLAuthenticationMethodHTTPBasic";
NSString *const NSURLAuthenticationMethodHTTPDigest = @"NSURLAuthenticationMethodHTTPDigest";
NSString *const NSURLAuthenticationMethodServerTrust = @"NSURLAuthenticationMethodServerTrust";
NSString *const NSURLAuthenticationMethodClientCertificate = @"NSURLAuthenticationMethodClientCertificate";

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

@implementation NSURLAuthenticationChallenge
- (NSURLProtectionSpace *)protectionSpace { return nil; }
- (NSURLCredential *)proposedCredential { return nil; }
- (NSInteger)previousFailureCount { return 0; }
- (NSURLResponse *)failureResponse { return nil; }
- (NSError *)error { return nil; }
@end
