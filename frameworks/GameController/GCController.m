/* GameController. No game controller is ever connected here, so a program
 * finds none; one it makes itself (a snapshot) holds and reports values as
 * on macOS. */
#import <GameController/GameController.h>
#import "GCProfile.h"

NSString *const GCControllerDidConnectNotification = @"GCControllerDidConnectNotification",
               *const GCControllerDidDisconnectNotification = @"GCControllerDidDisconnectNotification";
GCHapticsLocality const GCHapticsLocalityDefault = @"Default", GCHapticsLocalityAll = @"All", GCHapticsLocalityHandles = @"Handles",
                        GCHapticsLocalityLeftHandle = @"Left Handle", GCHapticsLocalityRightHandle = @"Right Handle",
                        GCHapticsLocalityTriggers = @"Triggers", GCHapticsLocalityLeftTrigger = @"Left Trigger",
                        GCHapticsLocalityRightTrigger = @"Right Trigger";
const float GCHapticDurationInfinite = 1000000;

@implementation GCColor
+ (BOOL)supportsSecureCoding { return YES; }
- (instancetype)initWithRed:(float)red green:(float)green blue:(float)blue {
    if ((self = [super init])) {
        _red = red;
        _green = green;
        _blue = blue;
    }
    return self;
}
- (instancetype)initWithCoder:(NSCoder *)c {
    return [self initWithRed:[c decodeFloatForKey:@"red"] green:[c decodeFloatForKey:@"green"] blue:[c decodeFloatForKey:@"blue"]];
}
- (void)encodeWithCoder:(NSCoder *)c {
    [c encodeFloat:_red forKey:@"red"];
    [c encodeFloat:_green forKey:@"green"];
    [c encodeFloat:_blue forKey:@"blue"];
}
- (id)copyWithZone:(NSZone *)zone { return self; }
- (BOOL)isEqual:(id)o {
    GCColor *c = o;
    return [o isKindOfClass:[GCColor class]] && c->_red == _red && c->_green == _green && c->_blue == _blue;
}
- (NSUInteger)hash { return (NSUInteger)(_red * 255) << 16 | (NSUInteger)(_green * 255) << 8 | (NSUInteger)(_blue * 255); }
@end

static BOOL monitors_background;
@implementation GCController {
    GCExtendedGamepad *_gamepad;
}
+ (NSArray<GCController *> *)controllers { return @[]; }
+ (GCController *)current { return nil; }
+ (BOOL)shouldMonitorBackgroundEvents { return monitors_background; }
+ (void)setShouldMonitorBackgroundEvents:(BOOL)monitor { monitors_background = monitor; }
/* A search that finds nothing ends. */
+ (void)startWirelessControllerDiscoveryWithCompletionHandler:(void (^)(void))handler {
    if (handler) dispatch_async(dispatch_get_main_queue(), handler);
}
+ (void)stopWirelessControllerDiscovery {}
+ (GCController *)controllerWithExtendedGamepad {
    GCController *c = [self new];
    c->_gamepad = [[GCExtendedGamepad alloc] initWithController:c];
    return c;
}
- (instancetype)init {
    if ((self = [super init])) {
        _handlerQueue = dispatch_get_main_queue();
        _playerIndex = GCControllerPlayerIndexUnset;
    }
    return self;
}
- (GCController *)capture {
    GCController *c = [GCController controllerWithExtendedGamepad];
    [c->_gamepad setStateFromPhysicalInput:_gamepad];
    return c;
}
- (void)setPlayerIndex:(GCControllerPlayerIndex)index { _playerIndex = MAX(index, GCControllerPlayerIndexUnset); }
- (NSString *)vendorName { return nil; }
- (NSString *)productCategory { return @"MFi"; }
- (BOOL)isAttachedToDevice { return NO; }
- (BOOL)isSnapshot { return YES; }
- (id)battery { return nil; }
- (id)motion { return nil; }
- (id)light { return nil; }
- (id)haptics { return nil; }
- (id)gamepad { return nil; }
- (id)microGamepad { return nil; }
- (GCExtendedGamepad *)extendedGamepad { return _gamepad; }
- (GCPhysicalInputProfile *)physicalInputProfile { return _gamepad; }
@end
