// The ways a server can ask who is there, each its own constant, kept by the
// protection space that has it.
#import <Foundation/Foundation.h>
#include <stdio.h>
#include <stdlib.h>

#define CHECK(...) do { if (!(__VA_ARGS__)) { printf("FAIL %s:%d: %s\n", __FILE__, __LINE__, #__VA_ARGS__); exit(1); } } while (0)
extern const CFStringRef kCFErrorDomainCFNetwork;

int main(void) {
    @autoreleasepool {
        NSArray *methods = @[
            NSURLAuthenticationMethodDefault, NSURLAuthenticationMethodHTTPBasic, NSURLAuthenticationMethodHTTPDigest, NSURLAuthenticationMethodHTMLForm,
            NSURLAuthenticationMethodNTLM, NSURLAuthenticationMethodNegotiate, NSURLAuthenticationMethodClientCertificate, NSURLAuthenticationMethodServerTrust
        ];
        CHECK([NSSet setWithArray:methods].count == methods.count);
        for (NSString *method in methods) {
            NSURLProtectionSpace *space = [[NSURLProtectionSpace alloc] initWithHost:@"example.com" port:443 protocol:@"https" realm:@"r" authenticationMethod:method];
            CHECK([space.authenticationMethod isEqual:method] && [method.lowercaseString hasPrefix:@"nsurlauthenticationmethod"]);
        }
        CHECK([(__bridge NSString *)kCFErrorDomainCFNetwork isEqual:@"kCFErrorDomainCFNetwork"]);
        puts("authentication methods: ok");
    }
    return 0;
}
