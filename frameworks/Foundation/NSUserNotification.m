/* NSUserNotification and its center, which shows nothing. */
#import "FoundationInternal.h"

@interface NSUserNotificationAction : NSObject <NSCopying>
+ (instancetype)actionWithIdentifier:(NSString *)identifier title:(NSString *)title;
@property (readonly, copy) NSString *identifier, *title;
@end
@implementation NSUserNotificationAction
+ (instancetype)actionWithIdentifier:(NSString *)identifier title:(NSString *)title {
    NSUserNotificationAction *a = [self new];
    a->_identifier = [identifier copy];
    a->_title = [title copy];
    return a;
}
- (id)copyWithZone:(NSZone *)zone { return self; }
@end

@interface NSUserNotification : NSObject
@property (copy) NSString *title;
@property (copy) NSString *subtitle;
@property (copy) NSString *informativeText;
@property (copy) NSString *identifier;
@property (copy) NSDictionary *userInfo;
@property (copy) NSString *soundName;
@property (copy) id contentImage;
@property BOOL hasActionButton;
@property (copy) NSString *actionButtonTitle, *otherButtonTitle;
@property (copy) NSDate *deliveryDate;
@property (copy) NSArray<NSUserNotificationAction *> *additionalActions;
@property (readonly, copy) NSUserNotificationAction *additionalActivationAction;
@end
NSString *const NSUserNotificationDefaultSoundName = @"DefaultSoundName";
@implementation NSUserNotification
@end

@interface NSUserNotificationCenter : NSObject
+ (NSUserNotificationCenter *)defaultUserNotificationCenter;
@property (assign) id delegate;
@property (readonly, copy) NSArray<NSUserNotification *> *deliveredNotifications;
- (void)deliverNotification:(NSUserNotification *)notification;
- (void)removeDeliveredNotification:(NSUserNotification *)notification;
- (void)removeAllDeliveredNotifications;
@end
@implementation NSUserNotificationCenter
+ (NSUserNotificationCenter *)defaultUserNotificationCenter {
    static NSUserNotificationCenter *shared;
    if (!shared) shared = [self new];
    return shared;
}
- (NSArray<NSUserNotification *> *)deliveredNotifications { return @[]; }
- (void)deliverNotification:(NSUserNotification *)notification {}
- (void)removeDeliveredNotification:(NSUserNotification *)notification {}
- (void)removeAllDeliveredNotifications {}
@end
