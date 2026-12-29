/* bitten SDK: ServiceManagement: a program's helpers and login items. */
#ifndef BITTEN_SERVICEMANAGEMENT_H
#define BITTEN_SERVICEMANAGEMENT_H
#import <Foundation/Foundation.h>

#pragma clang assume_nonnull begin

typedef NS_ENUM(NSInteger, SMAppServiceStatus) {
    SMAppServiceStatusNotRegistered,
    SMAppServiceStatusEnabled,
    SMAppServiceStatusRequiresApproval,
    SMAppServiceStatusNotFound,
};
@interface SMAppService : NSObject
+ (instancetype)loginItemServiceWithIdentifier:(NSString *)identifier;
@property (class, readonly) SMAppService *mainAppService;
+ (instancetype)agentServiceWithPlistName:(NSString *)plistName;
+ (instancetype)daemonServiceWithPlistName:(NSString *)plistName;
- (BOOL)registerAndReturnError:(NSError **)error;
- (BOOL)unregisterAndReturnError:(NSError **)error;
- (void)unregisterWithCompletionHandler:(void (^)(NSError *_Nullable error))handler;
@property (readonly) SMAppServiceStatus status;
+ (SMAppServiceStatus)statusForLegacyURL:(NSURL *)url;
+ (void)openSystemSettingsLoginItems;
@end

#pragma clang assume_nonnull end
#endif
