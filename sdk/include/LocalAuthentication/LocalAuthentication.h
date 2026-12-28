/* bitten SDK: LocalAuthentication on a machine without a fingerprint
 * reader, a paired watch or a login password to ask for. Every policy
 * fails, with the error macOS gives for what is missing. */
#ifndef BITTEN_LOCALAUTHENTICATION_H
#define BITTEN_LOCALAUTHENTICATION_H
#import <Foundation/Foundation.h>
#import <Security/SecAccessControl.h>

#pragma clang assume_nonnull begin

typedef NS_ENUM(NSInteger, LAPolicy) {
    LAPolicyDeviceOwnerAuthenticationWithBiometrics = 1,
    LAPolicyDeviceOwnerAuthentication = 2,
    LAPolicyDeviceOwnerAuthenticationWithWatch = 3,
    LAPolicyDeviceOwnerAuthenticationWithBiometricsOrWatch = 4,
};
extern NSErrorDomain const LAErrorDomain;
typedef NS_ENUM(NSInteger, LAError) {
    LAErrorAuthenticationFailed = -1,
    LAErrorUserCancel = -2,
    LAErrorUserFallback = -3,
    LAErrorSystemCancel = -4,
    LAErrorPasscodeNotSet = -5,
    LAErrorTouchIDNotAvailable = -6,
    LAErrorBiometryNotAvailable = -6,
    LAErrorBiometryNotEnrolled = -7,
    LAErrorBiometryLockout = -8,
    LAErrorAppCancel = -9,
    LAErrorInvalidContext = -10,
    LAErrorWatchNotAvailable = -11,
    LAErrorBiometryNotPaired = -12,
    LAErrorBiometryDisconnected = -13,
    LAErrorNotInteractive = -1004,
};
typedef NS_ENUM(NSInteger, LABiometryType) { LABiometryTypeNone, LABiometryTypeTouchID, LABiometryTypeFaceID, LABiometryTypeOpticID = 4 };
typedef NS_ENUM(NSInteger, LACredentialType) { LACredentialTypeApplicationPassword = 0, LACredentialTypeSmartCardPIN = -3 };
typedef NS_ENUM(NSInteger, LAAccessControlOperation) {
    LAAccessControlOperationCreateItem,
    LAAccessControlOperationUseItem,
    LAAccessControlOperationCreateKey,
    LAAccessControlOperationUseKeySign,
    LAAccessControlOperationUseKeyDecrypt,
    LAAccessControlOperationUseKeyKeyExchange,
};

@interface LAContext : NSObject
- (BOOL)canEvaluatePolicy:(LAPolicy)policy error:(NSError *__autoreleasing _Nullable *_Nullable)error;
- (void)evaluatePolicy:(LAPolicy)policy localizedReason:(NSString *)reason reply:(void (^)(BOOL success, NSError *_Nullable error))reply;
- (void)evaluateAccessControl:(SecAccessControlRef)control
                    operation:(LAAccessControlOperation)operation
              localizedReason:(NSString *)reason
                        reply:(void (^)(BOOL success, NSError *_Nullable error))reply;
- (void)invalidate;
- (BOOL)setCredential:(nullable NSData *)credential type:(LACredentialType)type;
- (BOOL)isCredentialSet:(LACredentialType)type;
@property (nullable, nonatomic, copy) NSString *localizedFallbackTitle, *localizedCancelTitle;
@property (nonatomic, copy) NSString *localizedReason;
@property (nonatomic) BOOL interactionNotAllowed;
@property (nonatomic) NSTimeInterval touchIDAuthenticationAllowableReuseDuration;
@property (nullable, nonatomic, readonly) NSData *evaluatedPolicyDomainState;
@property (nonatomic, readonly) LABiometryType biometryType;
@end

#pragma clang assume_nonnull end
#endif
