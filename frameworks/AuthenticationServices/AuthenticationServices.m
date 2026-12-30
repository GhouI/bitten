/* AuthenticationServices on a Mac that is not set up for passkeys: requests
 * are what a program fills in, a browser is not allowed the platform's
 * credentials, and performing a request fails. */
#import "Requests.h"

NSErrorDomain const ASAuthorizationErrorDomain = @"com.apple.AuthenticationServices.AuthorizationError";
ASAuthorizationPublicKeyCredentialUserVerificationPreference const ASAuthorizationPublicKeyCredentialUserVerificationPreferencePreferred = @"preferred",
    ASAuthorizationPublicKeyCredentialUserVerificationPreferenceRequired = @"required",
    ASAuthorizationPublicKeyCredentialUserVerificationPreferenceDiscouraged = @"discouraged";
ASAuthorizationPublicKeyCredentialAttestationKind const ASAuthorizationPublicKeyCredentialAttestationKindNone = @"none",
    ASAuthorizationPublicKeyCredentialAttestationKindDirect = @"direct", ASAuthorizationPublicKeyCredentialAttestationKindEnterprise = @"enterprise",
    ASAuthorizationPublicKeyCredentialAttestationKindIndirect = @"indirect";

@implementation ASAuthorizationRequest
- (id)copyWithZone:(NSZone *)zone {
    ASAuthorizationRequest *r = [[self class] new];
    r.provider = _provider;
    return r;
}
@end
@implementation ASAuthorization
@end

@implementation ASAuthorizationController {
    BOOL _performing;
}
- (instancetype)initWithAuthorizationRequests:(NSArray<ASAuthorizationRequest *> *)requests {
    if ((self = [super init])) _authorizationRequests = [requests copy];
    return self;
}
- (void)performRequests { [self end:ASAuthorizationErrorFailed]; }
/* A program that wants only what is there now hears that there is nothing. */
- (void)performRequestsWithOptions:(ASAuthorizationControllerRequestOptions)options {
    [self end:options & ASAuthorizationControllerRequestOptionPreferImmediatelyAvailableCredentials ? ASAuthorizationErrorCanceled
                                                                                                    : ASAuthorizationErrorFailed];
}
- (void)performAutoFillAssistedRequests { _performing = YES; } /* until a credential is chosen, or it is cancelled */
- (void)cancel {
    if (!_performing) return;
    _performing = NO;
    [self tell:ASAuthorizationErrorCanceled];
}
- (void)end:(ASAuthorizationError)code {
    if (_performing) return;
    _performing = YES;
    dispatch_async(dispatch_get_main_queue(), ^{
        if (!self->_performing) return;
        self->_performing = NO;
        [self tell:code];
    });
}
- (void)tell:(ASAuthorizationError)code {
    id<ASAuthorizationControllerDelegate> d = self.delegate;
    if ([d respondsToSelector:@selector(authorizationController:didCompleteWithError:)])
        [d authorizationController:self didCompleteWithError:[NSError errorWithDomain:ASAuthorizationErrorDomain code:code userInfo:nil]];
}
@end

@implementation ASAuthorizationPlatformPublicKeyCredentialDescriptor
- (instancetype)initWithCredentialID:(NSData *)identifier {
    if ((self = [super init])) _credentialID = [identifier copy];
    return self;
}
- (id)copyWithZone:(NSZone *)zone { return [[[self class] alloc] initWithCredentialID:_credentialID]; }
- (BOOL)isEqual:(id)o { return [o isKindOfClass:[self class]] && [[o credentialID] isEqual:_credentialID]; }
- (NSUInteger)hash { return _credentialID.hash; }
@end
@implementation ASAuthorizationPublicKeyCredentialLargeBlobRegistrationInput
- (instancetype)initWithSupportRequirement:(NSInteger)requirement {
    if ((self = [super init])) _supportRequirement = requirement;
    return self;
}
@end
@implementation ASAuthorizationPublicKeyCredentialLargeBlobAssertionInput
- (instancetype)initWithOperation:(NSInteger)operation {
    if ((self = [super init])) _operation = operation;
    return self;
}
@end
@implementation ASAuthorizationPublicKeyCredentialPRFAssertionInputValues
- (instancetype)initWithSaltInput1:(NSData *)one saltInput2:(NSData *)two {
    if ((self = [super init])) {
        _saltInput1 = [one copy];
        _saltInput2 = [two copy];
    }
    return self;
}
@end
@implementation ASAuthorizationPublicKeyCredentialPRFRegistrationInput
+ (instancetype)checkForSupport { return [[self alloc] initWithInputValues:nil]; }
- (instancetype)initWithInputValues:(ASAuthorizationPublicKeyCredentialPRFAssertionInputValues *)values {
    if ((self = [super init])) {
        _inputValues = values;
        _shouldCheckForSupport = !values;
    }
    return self;
}
@end
@implementation ASAuthorizationPublicKeyCredentialPRFAssertionInput
- (instancetype)initWithInputValues:(ASAuthorizationPublicKeyCredentialPRFAssertionInputValues *)values perCredentialInputValues:(NSDictionary *)each {
    if (!values && !each) return nil;
    if ((self = [super init])) {
        _inputValues = values;
        _perCredentialInputValues = [each copy];
    }
    return self;
}
@end

@implementation ASAuthorizationPlatformPublicKeyCredentialRegistrationRequest
- (NSString *)relyingPartyIdentifier { return ((ASAuthorizationPlatformPublicKeyCredentialProvider *)self.provider).relyingPartyIdentifier; }
- (id)copyWithZone:(NSZone *)zone {
    ASAuthorizationPlatformPublicKeyCredentialRegistrationRequest *r = [super copyWithZone:zone];
    r.challenge = _challenge;
    r.userID = _userID;
    r.name = _name;
    r.displayName = _displayName;
    r.userVerificationPreference = _userVerificationPreference;
    r.attestationPreference = _attestationPreference;
    r.excludedCredentials = _excludedCredentials;
    r.largeBlob = _largeBlob;
    r.prf = _prf;
    r.shouldShowHybridTransport = _shouldShowHybridTransport;
    r.requestStyle = _requestStyle;
    return r;
}
@end
@implementation ASAuthorizationPlatformPublicKeyCredentialAssertionRequest
- (NSString *)relyingPartyIdentifier { return ((ASAuthorizationPlatformPublicKeyCredentialProvider *)self.provider).relyingPartyIdentifier; }
- (id)copyWithZone:(NSZone *)zone {
    ASAuthorizationPlatformPublicKeyCredentialAssertionRequest *r = [super copyWithZone:zone];
    r.challenge = _challenge;
    r.userVerificationPreference = _userVerificationPreference;
    r.allowedCredentials = _allowedCredentials;
    r.largeBlob = _largeBlob;
    r.prf = _prf;
    r.shouldShowHybridTransport = _shouldShowHybridTransport;
    return r;
}
@end
@implementation ASAuthorizationPlatformPublicKeyCredentialProvider
- (instancetype)initWithRelyingPartyIdentifier:(NSString *)identifier {
    if ((self = [super init])) _relyingPartyIdentifier = [identifier copy];
    return self;
}
- (ASAuthorizationPlatformPublicKeyCredentialRegistrationRequest *)createCredentialRegistrationRequestWithChallenge:(NSData *)challenge
                                                                                                     name:(NSString *)name userID:(NSData *)userID {
    ASAuthorizationPlatformPublicKeyCredentialRegistrationRequest *r = [ASAuthorizationPlatformPublicKeyCredentialRegistrationRequest new];
    r.provider = self;
    r.challenge = challenge;
    r.name = name;
    r.userID = userID;
    r.userVerificationPreference = ASAuthorizationPublicKeyCredentialUserVerificationPreferencePreferred;
    r.attestationPreference = ASAuthorizationPublicKeyCredentialAttestationKindNone;
    r.shouldShowHybridTransport = YES;
    return r;
}
- (ASAuthorizationPlatformPublicKeyCredentialAssertionRequest *)createCredentialAssertionRequestWithChallenge:(NSData *)challenge {
    ASAuthorizationPlatformPublicKeyCredentialAssertionRequest *r = [ASAuthorizationPlatformPublicKeyCredentialAssertionRequest new];
    r.provider = self;
    r.challenge = challenge;
    r.allowedCredentials = @[];
    r.userVerificationPreference = ASAuthorizationPublicKeyCredentialUserVerificationPreferencePreferred;
    r.shouldShowHybridTransport = YES;
    return r;
}
@end
/* Only the system makes these, of a credential it has. */
@implementation ASAuthorizationPlatformPublicKeyCredentialRegistration
@end
@implementation ASAuthorizationPlatformPublicKeyCredentialAssertion
@end

@implementation ASAuthorizationWebBrowserPublicKeyCredentialManager
+ (BOOL)isDeviceConfiguredForPasskeys { return NO; }
- (ASAuthorizationWebBrowserPublicKeyCredentialManagerAuthorizationState)authorizationStateForPlatformCredentials {
    return ASAuthorizationWebBrowserPublicKeyCredentialManagerAuthorizationStateDenied;
}
- (void)requestAuthorizationForPublicKeyCredentials:(void (^)(ASAuthorizationWebBrowserPublicKeyCredentialManagerAuthorizationState))handler {
    dispatch_async(dispatch_get_main_queue(), ^{ handler(self.authorizationStateForPlatformCredentials); });
}
- (void)platformCredentialsForRelyingParty:(NSString *)party completionHandler:(void (^)(NSArray *))handler {
    dispatch_async(dispatch_get_main_queue(), ^{ handler(@[]); });
}
@end
