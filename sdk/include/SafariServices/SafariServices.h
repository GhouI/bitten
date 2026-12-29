/* bitten SDK: SafariServices: an app's Safari extension, without Safari. */
#ifndef BITTEN_SAFARISERVICES_H
#define BITTEN_SAFARISERVICES_H
#import <Foundation/Foundation.h>

#pragma clang assume_nonnull begin

extern NSErrorDomain const SFErrorDomain;
typedef NS_ENUM(NSInteger, SFErrorCode) { SFErrorNoExtensionFound = 1, SFErrorNoAttachmentFound = 2, SFErrorLoadingInterrupted = 3 };
@interface SFSafariApplication : NSObject
+ (void)getActiveWindowWithCompletionHandler:(void (^)(id _Nullable activeWindow))completionHandler;
+ (void)getAllWindowsWithCompletionHandler:(void (^)(NSArray *windows))completionHandler;
+ (void)openWindowWithURL:(NSURL *)url completionHandler:(void (^_Nullable)(id _Nullable window))completionHandler;
+ (void)setToolbarItemsNeedUpdate;
+ (void)showPreferencesForExtensionWithIdentifier:(NSString *)identifier completionHandler:(void (^_Nullable)(NSError *_Nullable error))completionHandler;
+ (void)dispatchMessageWithName:(NSString *)messageName toExtensionWithIdentifier:(NSString *)identifier
                       userInfo:(nullable NSDictionary<NSString *, id> *)userInfo
              completionHandler:(void (^_Nullable)(NSError *_Nullable error))completionHandler;
@end
@interface SFSafariExtensionHandler : NSObject
- (void)messageReceivedWithName:(NSString *)messageName fromPage:(id)page userInfo:(nullable NSDictionary<NSString *, id> *)userInfo;
- (void)messageReceivedFromContainingAppWithName:(NSString *)messageName userInfo:(nullable NSDictionary<NSString *, id> *)userInfo;
- (void)toolbarItemClickedInWindow:(id)window;
- (void)validateToolbarItemInWindow:(id)window validationHandler:(void (^)(BOOL enabled, NSString *badgeText))validationHandler;
- (void)contextMenuItemSelectedWithCommand:(NSString *)command inPage:(id)page userInfo:(nullable NSDictionary<NSString *, id> *)userInfo;
- (void)validateContextMenuItemWithCommand:(NSString *)command inPage:(id)page userInfo:(nullable NSDictionary<NSString *, id> *)userInfo
                         validationHandler:(void (^)(BOOL shouldHide, NSString *_Nullable text))validationHandler;
@end

#pragma clang assume_nonnull end
#endif
