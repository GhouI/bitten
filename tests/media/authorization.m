/* Single sign-on, Sign in with Apple, saved passwords and security keys: what
 * requests hold, and what a Mac that has none of them answers. */
#import <AuthenticationServices/AuthenticationServices.h>
#include <stdio.h>

#define CHECK(...) do { if (!(__VA_ARGS__)) { fprintf(stderr, "%s:%d: %s\n", __FILE__, __LINE__, #__VA_ARGS__); return 1; } } while (0)

@interface Asker : NSObject <ASAuthorizationControllerDelegate>
@property NSError *error;
@end
@implementation Asker
- (void)authorizationController:(ASAuthorizationController *)c didCompleteWithError:(NSError *)error { _error = error; }
@end

int main(void) {
    @autoreleasepool {
        NSURL *url = [NSURL URLWithString:@"https://login.example.com/"];
        ASAuthorizationSingleSignOnProvider *sso = [ASAuthorizationSingleSignOnProvider authorizationProviderWithIdentityProviderURL:url];
        CHECK([sso.url isEqual:url] && !sso.canPerformAuthorization);
        ASAuthorizationSingleSignOnRequest *request = [sso createRequest];
        CHECK(request.provider == sso && [request.requestedOperation isEqual:ASAuthorizationOperationImplicit] && request.userInterfaceEnabled);
        request.requestedOperation = ASAuthorizationOperationLogin;
        request.state = @"abc";
        request.userInterfaceEnabled = NO;
        request.authorizationOptions = @[ [NSURLQueryItem queryItemWithName:@"a" value:@"b"] ];
        ASAuthorizationSingleSignOnRequest *copy = [request copy];
        CHECK(copy != request && copy.provider == sso && [copy.state isEqual:@"abc"] && !copy.userInterfaceEnabled && !copy.nonce);
        CHECK([copy.requestedOperation isEqual:ASAuthorizationOperationLogin] && [copy.authorizationOptions isEqual:request.authorizationOptions]);

        Asker *asker = [Asker new];
        ASAuthorizationController *controller = [[ASAuthorizationController alloc] initWithAuthorizationRequests:@[ request ]];
        controller.delegate = asker;
        [controller performRequests];
        for (int i = 0; i < 100 && !asker.error; i++) [[NSRunLoop mainRunLoop] runUntilDate:[NSDate dateWithTimeIntervalSinceNow:0.05]];
        CHECK([asker.error.domain isEqual:ASAuthorizationErrorDomain] && asker.error.code == ASAuthorizationErrorFailed);

        dispatch_semaphore_t done = dispatch_semaphore_create(0);
        __block NSInteger state = -1;
        ASAuthorizationAppleIDProvider *apple = [ASAuthorizationAppleIDProvider new];
        [apple getCredentialStateForUserID:@"x" completion:^(ASAuthorizationAppleIDProviderCredentialState s, NSError *e) {
          state = e ? -2 : s;
          dispatch_semaphore_signal(done);
        }];
        CHECK(!dispatch_semaphore_wait(done, dispatch_time(DISPATCH_TIME_NOW, 5 * NSEC_PER_SEC)) && state == ASAuthorizationAppleIDProviderCredentialNotFound);
        CHECK([apple createRequest].provider == apple && [[ASAuthorizationPasswordProvider new] createRequest]);

        ASPasswordCredential *password = [ASPasswordCredential credentialWithUser:@"me" password:@"secret"];
        NSData *data = [NSKeyedArchiver archivedDataWithRootObject:password requiringSecureCoding:YES error:NULL];
        password = [NSKeyedUnarchiver unarchivedObjectOfClass:[ASPasswordCredential class] fromData:data error:NULL];
        CHECK([password.user isEqual:@"me"] && [password.password isEqual:@"secret"]);

        NSData *bytes = [@"challenge" dataUsingEncoding:NSUTF8StringEncoding];
        ASAuthorizationSecurityKeyPublicKeyCredentialProvider *key = [[ASAuthorizationSecurityKeyPublicKeyCredentialProvider alloc] initWithRelyingPartyIdentifier:@"example.com"];
        ASAuthorizationSecurityKeyPublicKeyCredentialRegistrationRequest *making = [key createCredentialRegistrationRequestWithChallenge:bytes displayName:@"Me" name:@"me" userID:bytes];
        making.credentialParameters = @[ [[ASAuthorizationPublicKeyCredentialParameters alloc] initWithAlgorithm:-7] ];
        making = [making copy];
        CHECK([making.relyingPartyIdentifier isEqual:@"example.com"] && making.credentialParameters.firstObject.algorithm == -7 && [making.displayName isEqual:@"Me"]);
        ASAuthorizationSecurityKeyPublicKeyCredentialAssertionRequest *using = [key createCredentialAssertionRequestWithChallenge:bytes];
        using.allowedCredentials = @[ [[ASAuthorizationSecurityKeyPublicKeyCredentialDescriptor alloc] initWithCredentialID:bytes
                                          transports:ASAuthorizationAllSupportedPublicKeyCredentialDescriptorTransports()] ];
        using = [using copy];
        CHECK(using.allowedCredentials.firstObject.transports.count == 3 && [using.challenge isEqual:bytes]);
        puts("authorization: ok");
    }
    return 0;
}
