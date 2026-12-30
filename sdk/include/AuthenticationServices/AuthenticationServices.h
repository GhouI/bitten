/* bitten SDK: AuthenticationServices: passkeys, on a Mac that has none to offer. */
#ifndef BITTEN_AUTHENTICATIONSERVICES_H
#define BITTEN_AUTHENTICATIONSERVICES_H
#import <Foundation/Foundation.h>

#pragma clang assume_nonnull begin

/* ---- web authentication sessions ---- */

extern NSErrorDomain const ASWebAuthenticationSessionErrorDomain;
typedef NS_ENUM(NSInteger, ASWebAuthenticationSessionErrorCode) {
    ASWebAuthenticationSessionErrorCodeCanceledLogin = 1, ASWebAuthenticationSessionErrorCodePresentationContextNotProvided,
    ASWebAuthenticationSessionErrorCodePresentationContextInvalid,
};
typedef void (^ASWebAuthenticationSessionCompletionHandler)(NSURL *_Nullable callbackURL, NSError *_Nullable error);
@interface ASWebAuthenticationSessionCallback : NSObject <NSSecureCoding>
+ (instancetype)callbackWithCustomScheme:(NSString *)customScheme;
+ (instancetype)callbackWithHTTPSHost:(NSString *)host path:(NSString *)path;
- (BOOL)matchesURL:(NSURL *)url;
@end
@interface ASWebAuthenticationSession : NSObject
- (instancetype)initWithURL:(NSURL *)URL callback:(ASWebAuthenticationSessionCallback *)callback
          completionHandler:(ASWebAuthenticationSessionCompletionHandler)completionHandler;
- (instancetype)initWithURL:(NSURL *)URL callbackURLScheme:(nullable NSString *)callbackURLScheme
          completionHandler:(ASWebAuthenticationSessionCompletionHandler)completionHandler;
@property (nullable, weak) id presentationContextProvider;
@property BOOL prefersEphemeralWebBrowserSession;
@property (nullable, copy) NSDictionary<NSString *, NSString *> *additionalHeaderFields;
@property (readonly) BOOL canStart;
- (BOOL)start;
- (void)cancel;
@end

@class ASWebAuthenticationSessionRequest;
@protocol ASWebAuthenticationSessionRequestDelegate <NSObject>
@optional
- (void)authenticationSessionRequest:(ASWebAuthenticationSessionRequest *)request didCompleteWithCallbackURL:(NSURL *)callbackURL;
- (void)authenticationSessionRequest:(ASWebAuthenticationSessionRequest *)request didCancelWithError:(NSError *)error;
@end
@interface ASWebAuthenticationSessionRequest : NSObject <NSSecureCoding, NSCopying>
@property (readonly) NSUUID *UUID;
@property (readonly) NSURL *URL;
@property (nullable, readonly) NSString *callbackURLScheme;
@property (nullable, readonly) ASWebAuthenticationSessionCallback *callback;
@property (nullable, readonly) NSDictionary<NSString *, NSString *> *additionalHeaderFields;
@property (readonly) BOOL shouldUseEphemeralSession;
@property (nullable, weak) id<ASWebAuthenticationSessionRequestDelegate> delegate;
- (void)completeWithCallbackURL:(NSURL *)url;
- (void)cancelWithError:(NSError *)error;
@end
@protocol ASWebAuthenticationSessionWebBrowserSessionHandling <NSObject>
- (void)beginHandlingWebAuthenticationSessionRequest:(ASWebAuthenticationSessionRequest *)request;
- (void)cancelWebAuthenticationSessionRequest:(ASWebAuthenticationSessionRequest *)request;
@end
@interface ASWebAuthenticationSessionWebBrowserSessionManager : NSObject
@property (class, readonly) ASWebAuthenticationSessionWebBrowserSessionManager *sharedManager;
@property (nullable, strong) id<ASWebAuthenticationSessionWebBrowserSessionHandling> sessionHandler;
@property (readonly) BOOL wasLaunchedByAuthenticationServices;
@end

/* ---- passkeys ---- */

extern NSErrorDomain const ASAuthorizationErrorDomain;
typedef NS_ENUM(NSInteger, ASAuthorizationError) {
    ASAuthorizationErrorUnknown = 1000, ASAuthorizationErrorCanceled, ASAuthorizationErrorInvalidResponse, ASAuthorizationErrorNotHandled,
    ASAuthorizationErrorFailed, ASAuthorizationErrorNotInteractive,
};
typedef NSString *ASAuthorizationPublicKeyCredentialUserVerificationPreference, *ASAuthorizationPublicKeyCredentialAttestationKind;
extern ASAuthorizationPublicKeyCredentialUserVerificationPreference const ASAuthorizationPublicKeyCredentialUserVerificationPreferencePreferred,
    ASAuthorizationPublicKeyCredentialUserVerificationPreferenceRequired, ASAuthorizationPublicKeyCredentialUserVerificationPreferenceDiscouraged;
extern ASAuthorizationPublicKeyCredentialAttestationKind const ASAuthorizationPublicKeyCredentialAttestationKindNone,
    ASAuthorizationPublicKeyCredentialAttestationKindDirect, ASAuthorizationPublicKeyCredentialAttestationKindEnterprise,
    ASAuthorizationPublicKeyCredentialAttestationKindIndirect;

@protocol ASAuthorizationProvider <NSObject>
@end
@protocol ASAuthorizationCredential <NSObject>
@end
@interface ASAuthorizationRequest : NSObject <NSCopying>
@property (readonly) id<ASAuthorizationProvider> provider;
@end
@interface ASAuthorization : NSObject
@property (readonly) id<ASAuthorizationProvider> provider;
@property (readonly) id<ASAuthorizationCredential> credential;
@end

@class ASAuthorizationController;
@protocol ASAuthorizationControllerDelegate <NSObject>
@optional
- (void)authorizationController:(ASAuthorizationController *)controller didCompleteWithAuthorization:(ASAuthorization *)authorization;
- (void)authorizationController:(ASAuthorizationController *)controller didCompleteWithError:(NSError *)error;
@end
typedef NS_OPTIONS(NSUInteger, ASAuthorizationControllerRequestOptions) {
    ASAuthorizationControllerRequestOptionPreferImmediatelyAvailableCredentials = 1,
};
@interface ASAuthorizationController : NSObject
- (instancetype)initWithAuthorizationRequests:(NSArray<ASAuthorizationRequest *> *)requests;
@property (readonly) NSArray<ASAuthorizationRequest *> *authorizationRequests;
@property (nullable, weak) id<ASAuthorizationControllerDelegate> delegate;
@property (nullable, weak) id presentationContextProvider;
- (void)performRequests;
- (void)performRequestsWithOptions:(ASAuthorizationControllerRequestOptions)options;
- (void)performAutoFillAssistedRequests;
- (void)cancel;
@end

@interface ASAuthorizationPlatformPublicKeyCredentialDescriptor : NSObject <NSCopying>
- (instancetype)initWithCredentialID:(NSData *)credentialID;
@property (copy) NSData *credentialID;
@end
@interface ASAuthorizationPublicKeyCredentialLargeBlobRegistrationInput : NSObject
- (instancetype)initWithSupportRequirement:(NSInteger)requirement;
@property NSInteger supportRequirement;
@end
@interface ASAuthorizationPublicKeyCredentialLargeBlobAssertionInput : NSObject
- (instancetype)initWithOperation:(NSInteger)operation;
@property (readonly) NSInteger operation;
@property (nullable, copy) NSData *dataToWrite;
@end
@interface ASAuthorizationPublicKeyCredentialPRFAssertionInputValues : NSObject
- (instancetype)initWithSaltInput1:(NSData *)saltInput1 saltInput2:(nullable NSData *)saltInput2;
@property (readonly) NSData *saltInput1;
@property (nullable, readonly) NSData *saltInput2;
@end
@interface ASAuthorizationPublicKeyCredentialPRFRegistrationInput : NSObject
+ (instancetype)checkForSupport;
- (instancetype)initWithInputValues:(nullable ASAuthorizationPublicKeyCredentialPRFAssertionInputValues *)inputValues;
@property (readonly) BOOL shouldCheckForSupport;
@property (nullable, readonly) ASAuthorizationPublicKeyCredentialPRFAssertionInputValues *inputValues;
@end
@interface ASAuthorizationPublicKeyCredentialPRFAssertionInput : NSObject
- (nullable instancetype)initWithInputValues:(nullable ASAuthorizationPublicKeyCredentialPRFAssertionInputValues *)inputValues
     perCredentialInputValues:(nullable NSDictionary<NSData *, ASAuthorizationPublicKeyCredentialPRFAssertionInputValues *> *)perCredential;
@property (nullable, readonly) ASAuthorizationPublicKeyCredentialPRFAssertionInputValues *inputValues;
@property (nullable, readonly) NSDictionary<NSData *, ASAuthorizationPublicKeyCredentialPRFAssertionInputValues *> *perCredentialInputValues;
@end

@interface ASAuthorizationPlatformPublicKeyCredentialRegistrationRequest : ASAuthorizationRequest
@property (copy) NSData *challenge, *userID;
@property (copy) NSString *name;
@property (nullable, copy) NSString *displayName;
@property (readonly) NSString *relyingPartyIdentifier;
@property (copy) ASAuthorizationPublicKeyCredentialUserVerificationPreference userVerificationPreference;
@property (copy) ASAuthorizationPublicKeyCredentialAttestationKind attestationPreference;
@property (nullable, copy) NSArray<ASAuthorizationPlatformPublicKeyCredentialDescriptor *> *excludedCredentials;
@property (nullable, strong) ASAuthorizationPublicKeyCredentialLargeBlobRegistrationInput *largeBlob;
@property (nullable, strong) ASAuthorizationPublicKeyCredentialPRFRegistrationInput *prf;
@property BOOL shouldShowHybridTransport;
@property NSInteger requestStyle;
@end
@interface ASAuthorizationPlatformPublicKeyCredentialAssertionRequest : ASAuthorizationRequest
@property (copy) NSData *challenge;
@property (readonly) NSString *relyingPartyIdentifier;
@property (copy) ASAuthorizationPublicKeyCredentialUserVerificationPreference userVerificationPreference;
@property (copy) NSArray<ASAuthorizationPlatformPublicKeyCredentialDescriptor *> *allowedCredentials;
@property (nullable, strong) ASAuthorizationPublicKeyCredentialLargeBlobAssertionInput *largeBlob;
@property (nullable, strong) ASAuthorizationPublicKeyCredentialPRFAssertionInput *prf;
@property BOOL shouldShowHybridTransport;
@end
@interface ASAuthorizationPlatformPublicKeyCredentialProvider : NSObject <ASAuthorizationProvider>
- (instancetype)initWithRelyingPartyIdentifier:(NSString *)identifier;
@property (readonly) NSString *relyingPartyIdentifier;
- (ASAuthorizationPlatformPublicKeyCredentialRegistrationRequest *)createCredentialRegistrationRequestWithChallenge:(NSData *)challenge
                                                                                                     name:(NSString *)name userID:(NSData *)userID;
- (ASAuthorizationPlatformPublicKeyCredentialAssertionRequest *)createCredentialAssertionRequestWithChallenge:(NSData *)challenge;
@end
@interface ASAuthorizationPlatformPublicKeyCredentialRegistration : NSObject <ASAuthorizationCredential>
@property (readonly) NSData *credentialID, *rawClientDataJSON;
@property (nullable, readonly) NSData *rawAttestationObject;
@end
@interface ASAuthorizationPlatformPublicKeyCredentialAssertion : NSObject <ASAuthorizationCredential>
@property (readonly) NSData *credentialID, *rawClientDataJSON, *rawAuthenticatorData, *signature, *userID;
@end

typedef NS_ENUM(NSInteger, ASAuthorizationWebBrowserPublicKeyCredentialManagerAuthorizationState) {
    ASAuthorizationWebBrowserPublicKeyCredentialManagerAuthorizationStateAuthorized,
    ASAuthorizationWebBrowserPublicKeyCredentialManagerAuthorizationStateDenied,
    ASAuthorizationWebBrowserPublicKeyCredentialManagerAuthorizationStateNotDetermined,
};
@interface ASAuthorizationWebBrowserPublicKeyCredentialManager : NSObject
@property (class, readonly) BOOL isDeviceConfiguredForPasskeys;
@property (readonly) ASAuthorizationWebBrowserPublicKeyCredentialManagerAuthorizationState authorizationStateForPlatformCredentials;
- (void)requestAuthorizationForPublicKeyCredentials:
    (void (^)(ASAuthorizationWebBrowserPublicKeyCredentialManagerAuthorizationState authorizationState))completionHandler;
- (void)platformCredentialsForRelyingParty:(NSString *)relyingParty completionHandler:(void (^)(NSArray *credentials))completionHandler;
@end

/* ---- physical security keys ---- */

typedef NSString *ASAuthorizationPublicKeyCredentialResidentKeyPreference, *ASAuthorizationSecurityKeyPublicKeyCredentialDescriptorTransport;
typedef NSInteger ASCOSEAlgorithmIdentifier;
extern ASAuthorizationPublicKeyCredentialResidentKeyPreference const ASAuthorizationPublicKeyCredentialResidentKeyPreferenceDiscouraged,
    ASAuthorizationPublicKeyCredentialResidentKeyPreferencePreferred, ASAuthorizationPublicKeyCredentialResidentKeyPreferenceRequired;
extern ASAuthorizationSecurityKeyPublicKeyCredentialDescriptorTransport const ASAuthorizationSecurityKeyPublicKeyCredentialDescriptorTransportUSB,
    ASAuthorizationSecurityKeyPublicKeyCredentialDescriptorTransportNFC, ASAuthorizationSecurityKeyPublicKeyCredentialDescriptorTransportBluetooth;
extern NSArray<ASAuthorizationSecurityKeyPublicKeyCredentialDescriptorTransport> *ASAuthorizationAllSupportedPublicKeyCredentialDescriptorTransports(void);
@interface ASAuthorizationPublicKeyCredentialParameters : NSObject <NSSecureCoding, NSCopying>
- (instancetype)initWithAlgorithm:(ASCOSEAlgorithmIdentifier)algorithm;
@property (readonly) ASCOSEAlgorithmIdentifier algorithm;
@end
@interface ASAuthorizationSecurityKeyPublicKeyCredentialDescriptor : NSObject <NSCopying>
- (instancetype)initWithCredentialID:(NSData *)credentialID transports:(NSArray<ASAuthorizationSecurityKeyPublicKeyCredentialDescriptorTransport> *)transports;
@property (copy) NSData *credentialID;
@property (copy) NSArray<ASAuthorizationSecurityKeyPublicKeyCredentialDescriptorTransport> *transports;
@end
@interface ASAuthorizationSecurityKeyPublicKeyCredentialRegistrationRequest : ASAuthorizationRequest
@property (copy) NSData *challenge, *userID;
@property (copy) NSString *name;
@property (nullable, copy) NSString *displayName;
@property (readonly) NSString *relyingPartyIdentifier;
@property (copy) ASAuthorizationPublicKeyCredentialUserVerificationPreference userVerificationPreference;
@property (copy) ASAuthorizationPublicKeyCredentialAttestationKind attestationPreference;
@property (copy) NSArray<ASAuthorizationPublicKeyCredentialParameters *> *credentialParameters;
@property (copy) NSArray<ASAuthorizationSecurityKeyPublicKeyCredentialDescriptor *> *excludedCredentials;
@property (copy) ASAuthorizationPublicKeyCredentialResidentKeyPreference residentKeyPreference;
@end
@interface ASAuthorizationSecurityKeyPublicKeyCredentialAssertionRequest : ASAuthorizationRequest
@property (copy) NSData *challenge;
@property (readonly) NSString *relyingPartyIdentifier;
@property (copy) ASAuthorizationPublicKeyCredentialUserVerificationPreference userVerificationPreference;
@property (copy) NSArray<ASAuthorizationSecurityKeyPublicKeyCredentialDescriptor *> *allowedCredentials;
@property (nullable, copy) NSString *appID;
@end
@interface ASAuthorizationSecurityKeyPublicKeyCredentialProvider : NSObject <ASAuthorizationProvider>
- (instancetype)initWithRelyingPartyIdentifier:(NSString *)identifier;
@property (readonly) NSString *relyingPartyIdentifier;
- (ASAuthorizationSecurityKeyPublicKeyCredentialRegistrationRequest *)createCredentialRegistrationRequestWithChallenge:(NSData *)challenge
                                                             displayName:(NSString *)displayName name:(NSString *)name userID:(NSData *)userID;
- (ASAuthorizationSecurityKeyPublicKeyCredentialAssertionRequest *)createCredentialAssertionRequestWithChallenge:(NSData *)challenge;
@end
@interface ASAuthorizationSecurityKeyPublicKeyCredentialRegistration : NSObject <ASAuthorizationCredential>
@property (readonly) NSData *credentialID, *rawClientDataJSON;
@property (nullable, readonly) NSData *rawAttestationObject;
@property (readonly) NSArray<ASAuthorizationSecurityKeyPublicKeyCredentialDescriptorTransport> *transports;
@end
@interface ASAuthorizationSecurityKeyPublicKeyCredentialAssertion : NSObject <ASAuthorizationCredential>
@property (readonly) NSData *credentialID, *rawClientDataJSON, *rawAuthenticatorData, *signature, *userID;
@property (readonly) BOOL appID;
@end

/* ---- single sign-on, Sign in with Apple, saved passwords ---- */

typedef NSString *ASAuthorizationOpenIDOperation, *ASAuthorizationScope;
extern ASAuthorizationOpenIDOperation const ASAuthorizationOperationImplicit, ASAuthorizationOperationLogin, ASAuthorizationOperationRefresh,
    ASAuthorizationOperationLogout;
extern ASAuthorizationScope const ASAuthorizationScopeFullName, ASAuthorizationScopeEmail;
@interface ASAuthorizationOpenIDRequest : ASAuthorizationRequest
@property (nullable, copy) NSArray<ASAuthorizationScope> *requestedScopes;
@property (nullable, copy) NSString *state, *nonce;
@property (copy) ASAuthorizationOpenIDOperation requestedOperation;
@end
@interface ASAuthorizationSingleSignOnRequest : ASAuthorizationOpenIDRequest
@property (copy) NSArray<NSURLQueryItem *> *authorizationOptions;
@property (getter=isUserInterfaceEnabled) BOOL userInterfaceEnabled;
@end
@interface ASAuthorizationSingleSignOnProvider : NSObject <ASAuthorizationProvider>
+ (instancetype)authorizationProviderWithIdentityProviderURL:(NSURL *)url;
- (ASAuthorizationSingleSignOnRequest *)createRequest;
@property (readonly) NSURL *url;
@property (readonly) BOOL canPerformAuthorization;
@end
@interface ASAuthorizationSingleSignOnCredential : NSObject <ASAuthorizationCredential, NSCopying, NSSecureCoding>
@property (nullable, readonly) NSString *state;
@property (nullable, readonly) NSData *accessToken, *identityToken;
@property (readonly) NSArray<ASAuthorizationScope> *authorizedScopes;
@property (nullable, readonly) NSHTTPURLResponse *authenticatedResponse;
@property (readonly) NSArray *privateKeys;
@end
@interface ASAuthorizationAppleIDRequest : ASAuthorizationOpenIDRequest
@property (nullable, copy) NSString *user;
@end
typedef NS_ENUM(NSInteger, ASAuthorizationAppleIDProviderCredentialState) {
    ASAuthorizationAppleIDProviderCredentialRevoked, ASAuthorizationAppleIDProviderCredentialAuthorized,
    ASAuthorizationAppleIDProviderCredentialNotFound, ASAuthorizationAppleIDProviderCredentialTransferred,
};
extern NSNotificationName const ASAuthorizationAppleIDProviderCredentialRevokedNotification;
@interface ASAuthorizationAppleIDProvider : NSObject <ASAuthorizationProvider>
- (ASAuthorizationAppleIDRequest *)createRequest;
- (void)getCredentialStateForUserID:(NSString *)userID
                         completion:(void (^)(ASAuthorizationAppleIDProviderCredentialState credentialState, NSError *_Nullable error))completion;
@end
@class NSPersonNameComponents;
typedef NS_ENUM(NSInteger, ASUserDetectionStatus) { ASUserDetectionStatusUnsupported, ASUserDetectionStatusUnknown, ASUserDetectionStatusLikelyReal };
@interface ASAuthorizationAppleIDCredential : NSObject <ASAuthorizationCredential, NSCopying, NSSecureCoding>
@property (readonly) NSString *user;
@property (nullable, readonly) NSString *state, *email;
@property (readonly) NSArray<ASAuthorizationScope> *authorizedScopes;
@property (nullable, readonly) NSData *authorizationCode, *identityToken;
@property (nullable, readonly) NSPersonNameComponents *fullName;
@property (readonly) ASUserDetectionStatus realUserStatus;
@end
@interface ASAuthorizationPasswordRequest : ASAuthorizationRequest
@end
@interface ASAuthorizationPasswordProvider : NSObject <ASAuthorizationProvider>
- (ASAuthorizationPasswordRequest *)createRequest;
@end
@interface ASPasswordCredential : NSObject <ASAuthorizationCredential, NSCopying, NSSecureCoding>
+ (instancetype)credentialWithUser:(NSString *)user password:(NSString *)password;
- (instancetype)initWithUser:(NSString *)user password:(NSString *)password;
@property (readonly) NSString *user, *password;
@end

#pragma clang assume_nonnull end
#endif
