/* LocalAuthentication with nothing to authenticate with, and the panels
 * that show a certificate. */
#import <LocalAuthentication/LocalAuthentication.h>
#import <SecurityInterface/SecurityInterface.h>
#include <stdio.h>

#define CHECK(x) do { if (!(x)) { fprintf(stderr, "%s:%d: %s\n", __FILE__, __LINE__, #x); return 1; } } while (0)
CFTypeRef SecCertificateCreateWithData(CFAllocatorRef, CFDataRef), SecPolicyCreateBasicX509(void);
int SecTrustCreateWithCertificates(CFTypeRef, CFTypeRef, SecTrustRef *);

static NSError *asked(LAContext *context, LAPolicy policy) {
    dispatch_semaphore_t done = dispatch_semaphore_create(0);
    __block NSError *why;
    [context evaluatePolicy:policy localizedReason:@"to test" reply:^(BOOL success, NSError *error) {
      if (!success) why = error;
      dispatch_semaphore_signal(done);
    }];
    return dispatch_semaphore_wait(done, dispatch_time(DISPATCH_TIME_NOW, 10 * NSEC_PER_SEC)) ? nil : why;
}
@interface Sheet : NSObject
@property NSInteger response;
@property void *context;
@end
@implementation Sheet
- (void)panel:(id)panel ended:(NSInteger)response context:(void *)context { _response = response; _context = context; }
@end
static NSButton *titled(NSView *in, NSString *title) {
    for (NSButton *b in in.subviews)
        if ([b isKindOfClass:[NSButton class]] && [b.title isEqual:title] && !b.hidden) return b;
    return nil;
}
static NSString *text_in(NSView *view) {
    if ([view isKindOfClass:[NSTextView class]]) return [(NSTextView *)view string];
    for (NSView *v in view.subviews) {
        NSString *found = text_in(v);
        if (found) return found;
    }
    return nil;
}

int main(void) {
    @autoreleasepool {
        LAContext *context = [LAContext new];
        NSError *error = nil;
        CHECK(![context canEvaluatePolicy:LAPolicyDeviceOwnerAuthenticationWithBiometrics error:&error] && [error.domain isEqual:@"com.apple.LocalAuthentication"]);
        CHECK(error.code == LAErrorBiometryNotAvailable && context.biometryType == LABiometryTypeNone && !context.evaluatedPolicyDomainState);
        CHECK(![context canEvaluatePolicy:LAPolicyDeviceOwnerAuthentication error:&error] && error.code == LAErrorPasscodeNotSet);
        CHECK(asked(context, LAPolicyDeviceOwnerAuthenticationWithWatch).code == LAErrorWatchNotAvailable);
        BOOL threw = NO;
        @try { [context evaluatePolicy:LAPolicyDeviceOwnerAuthentication localizedReason:@"" reply:^(BOOL s, NSError *e) {}]; }
        @catch (NSException *e) { threw = [e.name isEqual:NSInvalidArgumentException]; }
        CHECK(threw && [context setCredential:[NSData data] type:LACredentialTypeApplicationPassword]);
        CHECK([context isCredentialSet:LACredentialTypeApplicationPassword] && ![context isCredentialSet:LACredentialTypeSmartCardPIN]);
        [context invalidate];
        CHECK(asked(context, LAPolicyDeviceOwnerAuthentication).code == LAErrorInvalidContext);

        [NSApplication sharedApplication];
        /* CN=Test Root, as in tests/c/trust.c */
        NSData *der = [[NSData alloc] initWithBase64EncodedString:
            @"MIIBWzCCAQGgAwIBAgIBATAKBggqhkjOPQQDAjAUMRIwEAYDVQQDDAlUZXN0IFJvb3QwIBcNMjAwMTAxMDAwMDAwWhgPMjEyMDAxMDEwMDAwMDBaMBQxEjAQBgNVBAMMCV"
             "Rlc3QgUm9vdDBZMBMGByqGSM49AgEGCCqGSM49AwEHA0IABNFh34mpJ9v1I/K/Uy/j8mKzoekWaf9QZ8/1sX1fkbputysw7mIp8KmAMHoV6JJiUFeq8Kk6RosQZvmTVqoM"
             "X1mjQjBAMA8GA1UdEwEB/wQFMAMBAf8wDgYDVR0PAQH/BAQDAgIEMB0GA1UdDgQWBBQ00sod9mNaFHneyRhwx/jrPfVgwjAKBggqhkjOPQQDAgNIADBFAiEAqKqPuecg4V"
             "1BL7WD4v527uCrMdx0CpIG8wGzIJjTIdECIGgFwZcaWMr6ZmzTgu1V/+LdsHkJc9rPDYikUX9yoDgM" options:0];
        id certificate = (__bridge_transfer id)SecCertificateCreateWithData(NULL, (__bridge CFDataRef)der);
        SecTrustRef trust = NULL;
        CHECK(certificate && !SecTrustCreateWithCertificates((__bridge CFTypeRef)certificate, SecPolicyCreateBasicX509(), &trust));
        SFCertificateTrustPanel *panel = [SFCertificateTrustPanel sharedCertificateTrustPanel];
        CHECK([panel isKindOfClass:[NSPanel class]] && panel == [SFCertificateTrustPanel sharedCertificateTrustPanel] && (id)panel != [SFCertificatePanel sharedCertificatePanel]);
        panel.informativeText = @"Nobody signed it.";
        __block NSString *shown;
        void (^press)(NSString *) = ^(NSString *title) {
          NSTimer *t = [NSTimer timerWithTimeInterval:0.05 repeats:NO block:^(NSTimer *timer) {
            shown = text_in(panel.contentView);
            [titled(panel.contentView, title) performClick:nil];
          }];
          [[NSRunLoop currentRunLoop] addTimer:t forMode:NSModalPanelRunLoopMode];
          [[NSRunLoop currentRunLoop] addTimer:t forMode:NSDefaultRunLoopMode];
        };
        press(@"Continue");
        CHECK([panel runModalForTrust:trust message:@"Go on?"] == NSModalResponseOK);
        CHECK([shown hasPrefix:@"Test Root"] && [shown containsString:@"Not After"] && [shown containsString:@"id-ecPublicKey"]);
        press(@"Cancel");
        CHECK([panel runModalForTrust:trust message:@"Go on?"] == NSModalResponseCancel);

        NSWindow *window = [[NSWindow alloc] initWithContentRect:NSMakeRect(0, 0, 300, 200) styleMask:NSWindowStyleMaskTitled backing:NSBackingStoreBuffered defer:NO];
        [window makeKeyAndOrderFront:nil];
        Sheet *sheet = [Sheet new];
        sheet.response = -1;
        press(@"Continue");
        [panel beginSheetForWindow:window modalDelegate:sheet didEndSelector:@selector(panel:ended:context:) contextInfo:&shown trust:trust message:@"Go on?"];
        for (int i = 0; i < 200 && sheet.response == -1; i++) [[NSRunLoop currentRunLoop] runUntilDate:[NSDate dateWithTimeIntervalSinceNow:0.02]];
        CHECK(sheet.response == NSModalResponseOK && sheet.context == (void *)&shown);
    }
    puts("authentication: ok");
    return 0;
}
