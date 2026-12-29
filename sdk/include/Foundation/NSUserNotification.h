/* bitten SDK: NSUserNotification, notifications before the UserNotifications
 * framework. Included from Foundation.h. */
#ifndef BITTEN_FOUNDATION_NSUSERNOTIFICATION_H
#define BITTEN_FOUNDATION_NSUSERNOTIFICATION_H

#pragma clang assume_nonnull begin

@class NSUserNotificationCenter;

typedef NS_ENUM(NSInteger, NSUserNotificationActivationType) {
    NSUserNotificationActivationTypeNone = 0,
    NSUserNotificationActivationTypeContentsClicked = 1,
    NSUserNotificationActivationTypeActionButtonClicked = 2,
    NSUserNotificationActivationTypeReplied = 3,
    NSUserNotificationActivationTypeAdditionalActionClicked = 4,
} NS_SWIFT_NAME(NSUserNotification.ActivationType);

@interface NSUserNotificationAction : NSObject <NSCopying>
+ (instancetype)actionWithIdentifier:(nullable NSString *)identifier title:(nullable NSString *)title;
@property (nullable, readonly, copy) NSString *identifier;
@property (nullable, readonly, copy) NSString *title;
@end

@interface NSUserNotification : NSObject <NSCopying>
@property (nullable, copy) NSString *title;
@property (nullable, copy) NSString *subtitle;
@property (nullable, copy) NSString *informativeText;
@property (copy) NSString *actionButtonTitle;
@property (nullable, copy) NSDictionary<NSString *, id> *userInfo;
@property (nullable, copy) NSDate *deliveryDate;
@property (nullable, readonly, copy) NSDate *actualDeliveryDate;
@property (readonly, getter=isPresented) BOOL presented;
@property (readonly, getter=isRemote) BOOL remote;
@property (nullable, copy) NSString *soundName;
@property BOOL hasActionButton;
@property (readonly) NSUserNotificationActivationType activationType;
@property (copy) NSString *otherButtonTitle;
@property (nullable, copy) NSString *identifier;
@property (nullable, copy) id contentImage;
@property BOOL hasReplyButton;
@property (nullable, copy) NSString *responsePlaceholder;
@property (nullable, copy) NSArray<NSUserNotificationAction *> *additionalActions;
@property (nullable, readonly, copy) NSUserNotificationAction *additionalActivationAction;
@end

extern NSString *const NSUserNotificationDefaultSoundName;

@protocol NSUserNotificationCenterDelegate <NSObject>
@optional
- (void)userNotificationCenter:(NSUserNotificationCenter *)center didDeliverNotification:(NSUserNotification *)notification;
- (void)userNotificationCenter:(NSUserNotificationCenter *)center didActivateNotification:(NSUserNotification *)notification;
- (BOOL)userNotificationCenter:(NSUserNotificationCenter *)center shouldPresentNotification:(NSUserNotification *)notification;
@end

@interface NSUserNotificationCenter : NSObject
@property (class, readonly, strong) NSUserNotificationCenter *defaultUserNotificationCenter NS_SWIFT_NAME(default);
@property (nullable, assign) id<NSUserNotificationCenterDelegate> delegate;
@property (copy) NSArray<NSUserNotification *> *scheduledNotifications;
- (void)scheduleNotification:(NSUserNotification *)notification;
- (void)removeScheduledNotification:(NSUserNotification *)notification;
@property (readonly, copy) NSArray<NSUserNotification *> *deliveredNotifications;
- (void)deliverNotification:(NSUserNotification *)notification;
- (void)removeDeliveredNotification:(NSUserNotification *)notification;
- (void)removeAllDeliveredNotifications;
@end

#pragma clang assume_nonnull end
#endif
