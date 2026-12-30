/* Signing in on a web page, on a machine whose browser takes no such
 * requests: what a session answers, which addresses end one, and what a
 * browser sees. */
#import <AuthenticationServices/AuthenticationServices.h>
#include <stdio.h>

#define CHECK(x) do { if (!(x)) { fprintf(stderr, "%s:%d: %s\n", __FILE__, __LINE__, #x); return 1; } } while (0)

@interface Browser : NSObject <ASWebAuthenticationSessionWebBrowserSessionHandling, ASWebAuthenticationSessionRequestDelegate>
@property NSURL *completed;
@property NSError *cancelled;
@end
@implementation Browser
- (void)beginHandlingWebAuthenticationSessionRequest:(ASWebAuthenticationSessionRequest *)request {}
- (void)cancelWebAuthenticationSessionRequest:(ASWebAuthenticationSessionRequest *)request {}
- (void)authenticationSessionRequest:(ASWebAuthenticationSessionRequest *)request didCompleteWithCallbackURL:(NSURL *)url { _completed = url; }
- (void)authenticationSessionRequest:(ASWebAuthenticationSessionRequest *)request didCancelWithError:(NSError *)error { _cancelled = error; }
- (id)presentationAnchorForWebAuthenticationSession:(ASWebAuthenticationSession *)session { return nil; }
@end

static NSURL *url(NSString *text) { return [NSURL URLWithString:text]; }

int main(void) {
    @autoreleasepool {
        ASWebAuthenticationSessionWebBrowserSessionManager *manager = ASWebAuthenticationSessionWebBrowserSessionManager.sharedManager;
        Browser *browser = [Browser new];
        CHECK(manager && manager == ASWebAuthenticationSessionWebBrowserSessionManager.sharedManager);
        CHECK(!manager.sessionHandler && !manager.wasLaunchedByAuthenticationServices);
        manager.sessionHandler = browser;
        CHECK(manager.sessionHandler == browser);

        ASWebAuthenticationSessionCallback *scheme = [ASWebAuthenticationSessionCallback callbackWithCustomScheme:@"my-app"];
        CHECK([scheme matchesURL:url(@"my-app://done?code=1")] && [scheme matchesURL:url(@"MY-APP:x")] && ![scheme matchesURL:url(@"https://done")]);
        ASWebAuthenticationSessionCallback *https = [ASWebAuthenticationSessionCallback callbackWithHTTPSHost:@"example.com" path:@"/done"];
        CHECK([https matchesURL:url(@"https://EXAMPLE.com/done?code=1")] && ![https matchesURL:url(@"http://example.com/done")]);
        CHECK(![https matchesURL:url(@"https://example.com/other")] && ![https matchesURL:url(@"https://example.org/done")]);
        NSData *data = [NSKeyedArchiver archivedDataWithRootObject:https requiringSecureCoding:YES error:nil];
        ASWebAuthenticationSessionCallback *back = [NSKeyedUnarchiver unarchivedObjectOfClass:[ASWebAuthenticationSessionCallback class] fromData:data error:nil];
        CHECK([back matchesURL:url(@"https://example.com/done")] && ![back matchesURL:url(@"https://example.com/other")]);

        ASWebAuthenticationSessionRequest *request = [ASWebAuthenticationSessionRequest new];
        request.delegate = browser;
        [request completeWithCallbackURL:url(@"my-app://done")];
        [request cancelWithError:[NSError errorWithDomain:ASWebAuthenticationSessionErrorDomain code:ASWebAuthenticationSessionErrorCodeCanceledLogin userInfo:nil]];
        CHECK([browser.completed isEqual:url(@"my-app://done")] && browser.cancelled.code == ASWebAuthenticationSessionErrorCodeCanceledLogin);

        for (int placed = 0; placed < 2; placed++) {
            __block NSError *why;
            __block int calls = 0;
            ASWebAuthenticationSession *session = [[ASWebAuthenticationSession alloc] initWithURL:url(@"https://example.com/login") callbackURLScheme:@"my-app"
                                                                                completionHandler:^(NSURL *u, NSError *e) { if (!u) why = e; calls++; }];
            if (placed) session.presentationContextProvider = browser;
            CHECK(session.canStart == placed && [session start] == placed && !calls && !session.canStart && ![session start]);
            [session cancel];
            for (int i = 0; i < 20; i++) [[NSRunLoop currentRunLoop] runUntilDate:[NSDate dateWithTimeIntervalSinceNow:0.01]];
            CHECK(calls == 1 && [why.domain isEqual:ASWebAuthenticationSessionErrorDomain]);
            CHECK(why.code == (placed ? ASWebAuthenticationSessionErrorCodeCanceledLogin : ASWebAuthenticationSessionErrorCodePresentationContextNotProvided));
        }
    }
    puts("web authentication: ok");
    return 0;
}
