/* Requests for a security key, single sign-on, an Apple account or a saved
 * password. This Mac has no sign-on extension, no account and no key to read,
 * so providers say so and ASAuthorizationController fails such requests. */
#import "Requests.h"
#import <objc/runtime.h>
#include <stdlib.h>
#include <string.h>

/* ---- physical security keys ---- */

ASAuthorizationPublicKeyCredentialResidentKeyPreference const ASAuthorizationPublicKeyCredentialResidentKeyPreferenceDiscouraged = @"discouraged",
    ASAuthorizationPublicKeyCredentialResidentKeyPreferencePreferred = @"preferred",
    ASAuthorizationPublicKeyCredentialResidentKeyPreferenceRequired = @"required";
ASAuthorizationSecurityKeyPublicKeyCredentialDescriptorTransport const ASAuthorizationSecurityKeyPublicKeyCredentialDescriptorTransportUSB = @"usb",
    ASAuthorizationSecurityKeyPublicKeyCredentialDescriptorTransportNFC = @"nfc",
    ASAuthorizationSecurityKeyPublicKeyCredentialDescriptorTransportBluetooth = @"ble";
NSArray *ASAuthorizationAllSupportedPublicKeyCredentialDescriptorTransports(void) {
    return @[ ASAuthorizationSecurityKeyPublicKeyCredentialDescriptorTransportUSB, ASAuthorizationSecurityKeyPublicKeyCredentialDescriptorTransportNFC,
              ASAuthorizationSecurityKeyPublicKeyCredentialDescriptorTransportBluetooth ];
}

/* Every property the class of `from` adds to ASAuthorizationRequest's. */
static id copy_request(ASAuthorizationRequest *from) {
    ASAuthorizationRequest *r = [[from class] new];
    r.provider = from.provider;
    for (Class c = [from class]; c != [ASAuthorizationRequest class]; c = class_getSuperclass(c)) {
        unsigned n = 0;
        objc_property_t *all = class_copyPropertyList(c, &n);
        for (unsigned i = 0; i < n; i++) {
            BOOL fixed = strstr(property_getAttributes(all[i]), ",R") != NULL;
            NSString *key = @(property_getName(all[i]));
            if (!fixed) [r setValue:[from valueForKey:key] forKey:key];
        }
        free(all);
    }
    return r;
}

@implementation ASAuthorizationPublicKeyCredentialParameters
+ (BOOL)supportsSecureCoding { return YES; }
- (instancetype)initWithAlgorithm:(ASCOSEAlgorithmIdentifier)algorithm {
    if ((self = [super init])) _algorithm = algorithm;
    return self;
}
- (instancetype)initWithCoder:(NSCoder *)c { return [self initWithAlgorithm:[c decodeIntegerForKey:@"algorithm"]]; }
- (void)encodeWithCoder:(NSCoder *)c { [c encodeInteger:_algorithm forKey:@"algorithm"]; }
- (id)copyWithZone:(NSZone *)zone { return self; }
- (BOOL)isEqual:(id)o { return [o isKindOfClass:[self class]] && [o algorithm] == _algorithm; }
- (NSUInteger)hash { return (NSUInteger)_algorithm; }
@end
@implementation ASAuthorizationSecurityKeyPublicKeyCredentialDescriptor
- (instancetype)initWithCredentialID:(NSData *)identifier transports:(NSArray *)transports {
    if ((self = [super init])) {
        _credentialID = [identifier copy];
        _transports = [transports copy];
    }
    return self;
}
- (id)copyWithZone:(NSZone *)zone { return [[[self class] alloc] initWithCredentialID:_credentialID transports:_transports]; }
- (BOOL)isEqual:(id)o {
    return [o isKindOfClass:[self class]] && [[o credentialID] isEqual:_credentialID] && [[o transports] isEqual:_transports];
}
- (NSUInteger)hash { return _credentialID.hash; }
@end
@implementation ASAuthorizationSecurityKeyPublicKeyCredentialRegistrationRequest
- (NSString *)relyingPartyIdentifier { return ((ASAuthorizationSecurityKeyPublicKeyCredentialProvider *)self.provider).relyingPartyIdentifier; }
- (id)copyWithZone:(NSZone *)zone { return copy_request(self); }
@end
@implementation ASAuthorizationSecurityKeyPublicKeyCredentialAssertionRequest
- (NSString *)relyingPartyIdentifier { return ((ASAuthorizationSecurityKeyPublicKeyCredentialProvider *)self.provider).relyingPartyIdentifier; }
- (id)copyWithZone:(NSZone *)zone { return copy_request(self); }
@end
@implementation ASAuthorizationSecurityKeyPublicKeyCredentialProvider
- (instancetype)initWithRelyingPartyIdentifier:(NSString *)identifier {
    if ((self = [super init])) _relyingPartyIdentifier = [identifier copy];
    return self;
}
- (ASAuthorizationSecurityKeyPublicKeyCredentialRegistrationRequest *)createCredentialRegistrationRequestWithChallenge:(NSData *)challenge
                                                             displayName:(NSString *)displayName name:(NSString *)name userID:(NSData *)userID {
    ASAuthorizationSecurityKeyPublicKeyCredentialRegistrationRequest *r = [ASAuthorizationSecurityKeyPublicKeyCredentialRegistrationRequest new];
    r.provider = self;
    r.challenge = challenge;
    r.displayName = displayName;
    r.name = name;
    r.userID = userID;
    r.userVerificationPreference = ASAuthorizationPublicKeyCredentialUserVerificationPreferencePreferred;
    r.attestationPreference = ASAuthorizationPublicKeyCredentialAttestationKindNone;
    r.residentKeyPreference = ASAuthorizationPublicKeyCredentialResidentKeyPreferenceDiscouraged;
    r.credentialParameters = @[];
    r.excludedCredentials = @[];
    return r;
}
- (ASAuthorizationSecurityKeyPublicKeyCredentialAssertionRequest *)createCredentialAssertionRequestWithChallenge:(NSData *)challenge {
    ASAuthorizationSecurityKeyPublicKeyCredentialAssertionRequest *r = [ASAuthorizationSecurityKeyPublicKeyCredentialAssertionRequest new];
    r.provider = self;
    r.challenge = challenge;
    r.userVerificationPreference = ASAuthorizationPublicKeyCredentialUserVerificationPreferencePreferred;
    r.allowedCredentials = @[];
    return r;
}
@end
/* Only the system makes these, of a key that answered. */
@implementation ASAuthorizationSecurityKeyPublicKeyCredentialRegistration
@end
@implementation ASAuthorizationSecurityKeyPublicKeyCredentialAssertion
@end

/* ---- single sign-on and Sign in with Apple ---- */

ASAuthorizationOpenIDOperation const ASAuthorizationOperationImplicit = @"implicit", ASAuthorizationOperationLogin = @"login",
    ASAuthorizationOperationRefresh = @"refresh", ASAuthorizationOperationLogout = @"logout";
ASAuthorizationScope const ASAuthorizationScopeFullName = @"full_name", ASAuthorizationScopeEmail = @"email";
NSNotificationName const ASAuthorizationAppleIDProviderCredentialRevokedNotification = @"ASAuthorizationAppleIDProviderCredentialRevokedNotification";

@implementation ASAuthorizationOpenIDRequest
- (instancetype)init {
    if ((self = [super init])) _requestedOperation = ASAuthorizationOperationImplicit;
    return self;
}
- (id)copyWithZone:(NSZone *)zone { return copy_request(self); }
@end
@implementation ASAuthorizationSingleSignOnRequest
- (instancetype)init {
    if ((self = [super init])) {
        _authorizationOptions = @[];
        _userInterfaceEnabled = YES;
    }
    return self;
}
@end
@implementation ASAuthorizationSingleSignOnProvider
+ (instancetype)authorizationProviderWithIdentityProviderURL:(NSURL *)url {
    ASAuthorizationSingleSignOnProvider *p = [self new];
    p->_url = [url copy];
    return p;
}
- (ASAuthorizationSingleSignOnRequest *)createRequest {
    ASAuthorizationSingleSignOnRequest *r = [ASAuthorizationSingleSignOnRequest new];
    r.provider = self;
    return r;
}
- (BOOL)canPerformAuthorization { return NO; } /* no extension is registered for any identity provider */
@end
@implementation ASAuthorizationAppleIDRequest
@end
@implementation ASAuthorizationAppleIDProvider
- (ASAuthorizationAppleIDRequest *)createRequest {
    ASAuthorizationAppleIDRequest *r = [ASAuthorizationAppleIDRequest new];
    r.provider = self;
    return r;
}
- (void)getCredentialStateForUserID:(NSString *)userID completion:(void (^)(ASAuthorizationAppleIDProviderCredentialState, NSError *))completion {
    dispatch_async(dispatch_get_global_queue(0, 0), ^{ completion(ASAuthorizationAppleIDProviderCredentialNotFound, nil); });
}
@end
/* Only a sign-in that succeeded makes these two. */
#define FROM_THE_SYSTEM \
    + (BOOL)supportsSecureCoding { return YES; } \
    - (instancetype)initWithCoder:(NSCoder *)c { return nil; } \
    - (void)encodeWithCoder:(NSCoder *)c {} \
    - (id)copyWithZone:(NSZone *)zone { return self; }
@implementation ASAuthorizationSingleSignOnCredential
FROM_THE_SYSTEM
@end
@implementation ASAuthorizationAppleIDCredential
FROM_THE_SYSTEM
@end

/* ---- saved passwords ---- */

@implementation ASAuthorizationPasswordRequest
@end
@implementation ASAuthorizationPasswordProvider
- (ASAuthorizationPasswordRequest *)createRequest {
    ASAuthorizationPasswordRequest *r = [ASAuthorizationPasswordRequest new];
    r.provider = self;
    return r;
}
@end
@implementation ASPasswordCredential
+ (BOOL)supportsSecureCoding { return YES; }
+ (instancetype)credentialWithUser:(NSString *)user password:(NSString *)password { return [[self alloc] initWithUser:user password:password]; }
- (instancetype)initWithUser:(NSString *)user password:(NSString *)password {
    if ((self = [super init])) {
        _user = [user copy];
        _password = [password copy];
    }
    return self;
}
- (instancetype)initWithCoder:(NSCoder *)c {
    return [self initWithUser:[c decodeObjectOfClass:[NSString class] forKey:@"user"] password:[c decodeObjectOfClass:[NSString class] forKey:@"password"]];
}
- (void)encodeWithCoder:(NSCoder *)c {
    [c encodeObject:_user forKey:@"user"];
    [c encodeObject:_password forKey:@"password"];
}
- (id)copyWithZone:(NSZone *)zone { return self; }
@end
