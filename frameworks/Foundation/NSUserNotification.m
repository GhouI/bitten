/* NSUserNotification and its center. As in UserNotifications there is no
 * notification server: a delivered notification is written to standard error
 * and kept, and scheduled ones are delivered when their time comes. */
#import "FoundationInternal.h"

NSString *const NSUserNotificationDefaultSoundName = @"DefaultSoundName";

@implementation NSUserNotificationAction {
    NSString *_identifier, *_title;
}
+ (instancetype)actionWithIdentifier:(NSString *)identifier title:(NSString *)title {
    NSUserNotificationAction *a = [self new];
    a->_identifier = [identifier copy];
    a->_title = [title copy];
    return a;
}
- (NSString *)identifier { return _identifier; }
- (NSString *)title { return _title; }
- (id)copyWithZone:(NSZone *)zone { return self; }
@end

@implementation NSUserNotification {
@public
    NSDate *_delivered;
    BOOL _presented;
}
- (instancetype)init {
    if ((self = [super init])) {
        _hasActionButton = YES;
        _actionButtonTitle = _otherButtonTitle = @"";
    }
    return self;
}
- (id)copyWithZone:(NSZone *)zone {
    NSUserNotification *n = [NSUserNotification new];
    n.title = _title;
    n.subtitle = _subtitle;
    n.informativeText = _informativeText;
    n.actionButtonTitle = _actionButtonTitle;
    n.userInfo = _userInfo;
    n.deliveryDate = _deliveryDate;
    n.soundName = _soundName;
    n.hasActionButton = _hasActionButton;
    n.otherButtonTitle = _otherButtonTitle;
    n.identifier = _identifier;
    n->_contentImage = _contentImage;
    n.hasReplyButton = _hasReplyButton;
    n.responsePlaceholder = _responsePlaceholder;
    n.additionalActions = _additionalActions;
    n->_delivered = _delivered;
    n->_presented = _presented;
    return n;
}
/* One with the same identifier is the same notification. */
- (BOOL)isEqual:(id)o {
    if (self == o) return YES;
    return [o isKindOfClass:[NSUserNotification class]] && _identifier && [[o identifier] isEqual:_identifier];
}
- (NSUInteger)hash { return _identifier ? _identifier.hash : [super hash]; }
- (NSDate *)actualDeliveryDate { return _delivered; }
- (BOOL)isPresented { return _presented; }
- (BOOL)isRemote { return NO; }
- (NSUserNotificationActivationType)activationType { return NSUserNotificationActivationTypeNone; }
- (NSUserNotificationAction *)additionalActivationAction { return nil; }
@end

@implementation NSUserNotificationCenter {
    NSMutableArray<NSUserNotification *> *_scheduled, *_delivered;
}
+ (NSUserNotificationCenter *)defaultUserNotificationCenter {
    static NSUserNotificationCenter *shared;
    static dispatch_once_t once;
    dispatch_once(&once, ^{
        shared = [self new];
        shared->_scheduled = [NSMutableArray array];
        shared->_delivered = [NSMutableArray array];
    });
    return shared;
}
- (NSArray<NSUserNotification *> *)deliveredNotifications {
    @synchronized(self) { return [_delivered copy]; }
}
- (NSArray<NSUserNotification *> *)scheduledNotifications {
    @synchronized(self) { return [_scheduled copy]; }
}
- (void)setScheduledNotifications:(NSArray<NSUserNotification *> *)notifications {
    @synchronized(self) { [_scheduled removeAllObjects]; }
    for (NSUserNotification *n in notifications) [self scheduleNotification:n];
}
- (void)scheduleNotification:(NSUserNotification *)notification {
    NSUserNotification *n = [notification copy];
    @synchronized(self) {
        [_scheduled removeObject:n];
        [_scheduled addObject:n];
    }
    double wait = MAX(n.deliveryDate.timeIntervalSinceNow, 0);
    dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(wait * NSEC_PER_SEC)), dispatch_get_main_queue(), ^{
        @synchronized(self) {
            NSUInteger i = [self->_scheduled indexOfObjectIdenticalTo:n];
            if (i == NSNotFound) return; /* taken back since */
            [self->_scheduled removeObjectAtIndex:i];
        }
        [self deliverNotification:n];
    });
}
- (void)removeScheduledNotification:(NSUserNotification *)notification {
    @synchronized(self) { [_scheduled removeObject:notification]; }
}
- (void)deliverNotification:(NSUserNotification *)notification {
    NSUserNotification *n = [notification copy];
    dispatch_async(dispatch_get_main_queue(), ^{
        n->_delivered = [NSDate date];
        @synchronized(self) {
            [self->_delivered removeObject:n];
            [self->_delivered addObject:n];
        }
        id<NSUserNotificationCenterDelegate> d = self.delegate;
        /* The active program's are not shown unless it asks for that. */
        if ([d respondsToSelector:@selector(userNotificationCenter:shouldPresentNotification:)])
            n->_presented = [d userNotificationCenter:self shouldPresentNotification:n];
        fprintf(stderr, "notification: %s%s%s%s%s\n", n.title.UTF8String ?: "", n.subtitle.length ? " - " : "",
                n.subtitle.UTF8String ?: "", n.informativeText.length ? ": " : "", n.informativeText.UTF8String ?: "");
        if ([d respondsToSelector:@selector(userNotificationCenter:didDeliverNotification:)])
            [d userNotificationCenter:self didDeliverNotification:n];
    });
}
- (void)removeDeliveredNotification:(NSUserNotification *)notification {
    @synchronized(self) { [_delivered removeObject:notification]; }
}
- (void)removeAllDeliveredNotifications {
    @synchronized(self) { [_delivered removeAllObjects]; }
}
@end
