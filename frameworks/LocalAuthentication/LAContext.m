/* LAContext where there is nobody to ask and nothing to ask with (see the
 * header). */
#import <LocalAuthentication/LocalAuthentication.h>

NSErrorDomain const LAErrorDomain = @"com.apple.LocalAuthentication";

static NSError *error(LAError code, NSString *text) {
    return [NSError errorWithDomain:LAErrorDomain code:code userInfo:@{NSLocalizedDescriptionKey : text}];
}

@implementation LAContext {
    NSMutableDictionary<NSNumber *, NSData *> *_credentials;
    BOOL _invalid;
}
- (instancetype)init {
    if ((self = [super init])) {
        _credentials = [NSMutableDictionary dictionary];
        _localizedReason = @"";
    }
    return self;
}
- (NSError *)whyNot:(LAPolicy)policy {
    @synchronized(self) {
        if (_invalid) return error(LAErrorInvalidContext, @"The context is invalid.");
    }
    switch (policy) {
    case LAPolicyDeviceOwnerAuthenticationWithBiometrics:
    case LAPolicyDeviceOwnerAuthenticationWithBiometricsOrWatch:
        return error(LAErrorBiometryNotAvailable, @"Biometry is not available on this device.");
    case LAPolicyDeviceOwnerAuthenticationWithWatch: return error(LAErrorWatchNotAvailable, @"No companion device is available.");
    case LAPolicyDeviceOwnerAuthentication: return error(LAErrorPasscodeNotSet, @"Passcode not set.");
    }
    [NSException raise:NSInvalidArgumentException format:@"Unknown policy: %ld", (long)policy];
    return nil;
}
- (BOOL)canEvaluatePolicy:(LAPolicy)policy error:(NSError **)out {
    NSError *why = [self whyNot:policy];
    if (out) *out = why;
    return NO;
}
/* The answer comes on a queue of the framework's own. */
static void answer(void (^reply)(BOOL, NSError *), NSError *why) {
    dispatch_async(dispatch_get_global_queue(0, 0), ^{ reply(NO, why); });
}
static void check(NSString *reason) {
    if (!reason.length) [NSException raise:NSInvalidArgumentException format:@"Non-empty localizedReason must be provided."];
}
- (void)evaluatePolicy:(LAPolicy)policy localizedReason:(NSString *)reason reply:(void (^)(BOOL, NSError *))reply {
    check(reason);
    answer(reply, [self whyNot:policy]);
}
/* What an item may ask for comes down to the owner's authentication. */
- (void)evaluateAccessControl:(SecAccessControlRef)control
                    operation:(LAAccessControlOperation)operation
              localizedReason:(NSString *)reason
                        reply:(void (^)(BOOL, NSError *))reply {
    check(reason);
    answer(reply, [self whyNot:LAPolicyDeviceOwnerAuthentication]);
}
- (void)invalidate {
    @synchronized(self) { _invalid = YES; }
}
- (BOOL)setCredential:(NSData *)credential type:(LACredentialType)type {
    if (type != LACredentialTypeApplicationPassword && type != LACredentialTypeSmartCardPIN) return NO;
    @synchronized(self) {
        if (_invalid) return NO;
        _credentials[@(type)] = [credential copy];
    }
    return YES;
}
- (BOOL)isCredentialSet:(LACredentialType)type {
    @synchronized(self) { return _credentials[@(type)] != nil; }
}
- (NSData *)evaluatedPolicyDomainState { return nil; }
- (LABiometryType)biometryType { return LABiometryTypeNone; }
@end
