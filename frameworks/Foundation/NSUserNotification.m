/* NSUserNotification and its center, which shows nothing. */
#import "FoundationInternal.h"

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
