/* bitten SDK: GameController: controllers, and the profiles of one a program makes itself. */
#ifndef BITTEN_GAMECONTROLLER_H
#define BITTEN_GAMECONTROLLER_H
#import <Foundation/Foundation.h>

#pragma clang assume_nonnull begin

@class GCController, GCControllerElement, GCControllerButtonInput, GCControllerAxisInput, GCControllerDirectionPad, GCPhysicalInputProfile;
typedef NS_ENUM(NSInteger, GCControllerPlayerIndex) {
    GCControllerPlayerIndexUnset = -1, GCControllerPlayerIndex1 = 0, GCControllerPlayerIndex2, GCControllerPlayerIndex3, GCControllerPlayerIndex4
};
extern NSString *const GCControllerDidConnectNotification, *const GCControllerDidDisconnectNotification;
extern NSString *const GCInputButtonA, *const GCInputButtonB, *const GCInputButtonX, *const GCInputButtonY, *const GCInputDirectionPad,
    *const GCInputLeftThumbstick, *const GCInputRightThumbstick, *const GCInputLeftShoulder, *const GCInputRightShoulder,
    *const GCInputLeftTrigger, *const GCInputRightTrigger, *const GCInputLeftThumbstickButton, *const GCInputRightThumbstickButton,
    *const GCInputButtonHome, *const GCInputButtonMenu, *const GCInputButtonOptions, *const GCInputXboxPaddleOne, *const GCInputXboxPaddleTwo,
    *const GCInputXboxPaddleThree, *const GCInputXboxPaddleFour, *const GCInputDualShockTouchpadOne, *const GCInputDualShockTouchpadTwo,
    *const GCInputDualShockTouchpadButton;
typedef NSString *GCHapticsLocality;
extern GCHapticsLocality const GCHapticsLocalityDefault, GCHapticsLocalityAll, GCHapticsLocalityHandles, GCHapticsLocalityLeftHandle,
    GCHapticsLocalityRightHandle, GCHapticsLocalityTriggers, GCHapticsLocalityLeftTrigger, GCHapticsLocalityRightTrigger;
extern const float GCHapticDurationInfinite;

@interface GCColor : NSObject <NSCopying, NSSecureCoding>
- (instancetype)initWithRed:(float)red green:(float)green blue:(float)blue;
@property (readonly) float red, green, blue;
@end

@interface GCControllerElement : NSObject
@property (nullable, weak, readonly) GCControllerElement *collection;
@property (readonly, getter=isAnalog) BOOL analog;
@property (nullable, strong) NSString *sfSymbolsName, *localizedName;
@property (readonly) NSSet<NSString *> *aliases;
@end
typedef void (^GCControllerButtonValueChangedHandler)(GCControllerButtonInput *button, float value, BOOL pressed);
@interface GCControllerButtonInput : GCControllerElement
@property (nullable, copy) GCControllerButtonValueChangedHandler valueChangedHandler, pressedChangedHandler;
@property (readonly) float value;
@property (readonly, getter=isPressed) BOOL pressed;
@property (readonly, getter=isTouched) BOOL touched;
- (void)setValue:(float)value;
@end
typedef void (^GCControllerAxisValueChangedHandler)(GCControllerAxisInput *axis, float value);
@interface GCControllerAxisInput : GCControllerElement
@property (nullable, copy) GCControllerAxisValueChangedHandler valueChangedHandler;
@property (readonly) float value;
- (void)setValue:(float)value;
@end
typedef void (^GCControllerDirectionPadValueChangedHandler)(GCControllerDirectionPad *dpad, float xValue, float yValue);
@interface GCControllerDirectionPad : GCControllerElement
@property (nullable, copy) GCControllerDirectionPadValueChangedHandler valueChangedHandler;
@property (readonly) GCControllerAxisInput *xAxis, *yAxis;
@property (readonly) GCControllerButtonInput *up, *down, *left, *right;
- (void)setValueForXAxis:(float)xAxis yAxis:(float)yAxis;
@end

@interface GCPhysicalInputProfile : NSObject
@property (nullable, readonly, weak) GCController *device;
@property (readonly) NSTimeInterval lastEventTimestamp;
@property (readonly) NSDictionary<NSString *, GCControllerElement *> *elements;
@property (readonly) NSDictionary<NSString *, GCControllerButtonInput *> *buttons;
@property (readonly) NSDictionary<NSString *, GCControllerAxisInput *> *axes;
@property (readonly) NSDictionary<NSString *, GCControllerDirectionPad *> *dpads;
@property (readonly) NSSet<GCControllerElement *> *allElements;
@property (readonly) NSSet<GCControllerButtonInput *> *allButtons;
@property (readonly) NSSet<GCControllerAxisInput *> *allAxes;
@property (readonly) NSSet<GCControllerDirectionPad *> *allDpads;
- (nullable __kindof GCControllerElement *)objectForKeyedSubscript:(NSString *)key;
- (instancetype)capture;
- (void)setStateFromPhysicalInput:(GCPhysicalInputProfile *)physicalInput;
@end
@interface GCExtendedGamepad : GCPhysicalInputProfile
@property (nullable, readonly, weak) GCController *controller;
@property (nullable, copy) void (^valueChangedHandler)(GCExtendedGamepad *gamepad, GCControllerElement *element);
@property (readonly) GCControllerDirectionPad *dpad, *leftThumbstick, *rightThumbstick;
@property (readonly) GCControllerButtonInput *buttonA, *buttonB, *buttonX, *buttonY, *buttonMenu, *leftShoulder, *rightShoulder, *leftTrigger,
    *rightTrigger;
@property (nullable, readonly) GCControllerButtonInput *buttonOptions, *buttonHome, *leftThumbstickButton, *rightThumbstickButton;
- (void)setStateFromExtendedGamepad:(GCExtendedGamepad *)extendedGamepad;
@end
@interface GCDualShockGamepad : GCExtendedGamepad
@property (readonly) GCControllerButtonInput *touchpadButton;
@property (readonly) GCControllerDirectionPad *touchpadPrimary, *touchpadSecondary;
@end
@interface GCDualSenseGamepad : GCExtendedGamepad
@property (readonly) GCControllerButtonInput *touchpadButton;
@property (readonly) GCControllerDirectionPad *touchpadPrimary, *touchpadSecondary;
@end
@interface GCXboxGamepad : GCExtendedGamepad
@property (nullable, readonly) GCControllerButtonInput *paddleButton1, *paddleButton2, *paddleButton3, *paddleButton4;
@end

@interface GCController : NSObject
@property (class, nullable, readonly) GCController *current;
@property (class) BOOL shouldMonitorBackgroundEvents;
+ (NSArray<GCController *> *)controllers;
+ (void)startWirelessControllerDiscoveryWithCompletionHandler:(nullable void (^)(void))completionHandler;
+ (void)stopWirelessControllerDiscovery;
+ (GCController *)controllerWithExtendedGamepad;
- (GCController *)capture;
@property dispatch_queue_t handlerQueue;
@property (nullable, copy, readonly) NSString *vendorName;
@property (readonly) NSString *productCategory;
@property (nullable, copy) void (^controllerPausedHandler)(GCController *controller);
@property (readonly, getter=isAttachedToDevice) BOOL attachedToDevice;
@property (readonly, getter=isSnapshot) BOOL snapshot;
@property (nonatomic) GCControllerPlayerIndex playerIndex;
@property (nullable, readonly) id battery, motion, light, haptics, gamepad, microGamepad;
@property (nullable, readonly) GCExtendedGamepad *extendedGamepad;
@property (readonly) GCPhysicalInputProfile *physicalInputProfile;
@end

#pragma clang assume_nonnull end
#endif
