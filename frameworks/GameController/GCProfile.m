/* A controller's inputs, by name: buttons, sticks and direction pads. A
 * change runs the handlers of the element, of the pad it belongs to and of
 * the profile, on the controller's queue. */
#import "GCProfile.h"

NSString *const GCInputButtonA = @"Button A", *const GCInputButtonB = @"Button B", *const GCInputButtonX = @"Button X", *const GCInputButtonY = @"Button Y",
               *const GCInputDirectionPad = @"Direction Pad", *const GCInputLeftThumbstick = @"Left Thumbstick",
               *const GCInputRightThumbstick = @"Right Thumbstick", *const GCInputLeftShoulder = @"Left Shoulder",
               *const GCInputRightShoulder = @"Right Shoulder", *const GCInputLeftTrigger = @"Left Trigger",
               *const GCInputRightTrigger = @"Right Trigger", *const GCInputLeftThumbstickButton = @"Left Thumbstick Button",
               *const GCInputRightThumbstickButton = @"Right Thumbstick Button", *const GCInputButtonHome = @"Button Home",
               *const GCInputButtonMenu = @"Button Menu", *const GCInputButtonOptions = @"Button Options",
               *const GCInputXboxPaddleOne = @"Paddle 1", *const GCInputXboxPaddleTwo = @"Paddle 2", *const GCInputXboxPaddleThree = @"Paddle 3",
               *const GCInputXboxPaddleFour = @"Paddle 4", *const GCInputDualShockTouchpadOne = @"Touchpad 1",
               *const GCInputDualShockTouchpadTwo = @"Touchpad 2", *const GCInputDualShockTouchpadButton = @"Touchpad Button";

static void later(GCControllerElement *e, void (^call)(void)) {
    dispatch_async(e->_profile.device.handlerQueue ?: dispatch_get_main_queue(), call);
}

@implementation GCControllerElement
- (GCControllerElement *)collection { return _collection; }
- (BOOL)isAnalog { return _analog; }
- (NSSet<NSString *> *)aliases { return _name ? [NSSet setWithObject:_name] : [NSSet set]; }
- (NSString *)description { return [NSString stringWithFormat:@"<%@ %p '%@'>", [self class], (void *)self, _name]; }
@end

@implementation GCControllerButtonInput
- (BOOL)isPressed { return _value > 0; }
- (BOOL)isTouched { return _value > 0; }
- (BOOL)take:(float)value {
    value = MIN(MAX(value, 0), 1);
    if (value == _value) return NO;
    BOOL was = self.pressed;
    _value = value;
    BOOL is = self.pressed;
    GCControllerButtonValueChangedHandler changed = self.valueChangedHandler, pressed = self.pressedChangedHandler;
    if (changed) later(self, ^{ changed(self, value, is); });
    if (pressed && is != was) later(self, ^{ pressed(self, value, is); });
    return YES;
}
- (void)setValue:(float)value {
    if ([self take:value]) [_profile elementChanged:self];
}
@end
@implementation GCControllerAxisInput
- (BOOL)take:(float)value {
    value = MIN(MAX(value, -1), 1);
    if (value == _value) return NO;
    _value = value;
    GCControllerAxisValueChangedHandler changed = self.valueChangedHandler;
    if (changed) later(self, ^{ changed(self, value); });
    return YES;
}
- (void)setValue:(float)value {
    GCControllerDirectionPad *pad = (GCControllerDirectionPad *)_collection;
    if (pad) [pad setValueForXAxis:pad.xAxis == self ? value : pad.xAxis.value yAxis:pad.yAxis == self ? value : pad.yAxis.value];
    else if ([self take:value]) [_profile elementChanged:self];
}
@end
@implementation GCControllerDirectionPad
- (void)setValueForXAxis:(float)x yAxis:(float)y {
    BOOL moved = [_xAxis take:x];
    if (![_yAxis take:y] && !moved) return;
    x = _xAxis.value;
    y = _yAxis.value;
    [_up take:y];
    [_down take:-y];
    [_right take:x];
    [_left take:-x];
    GCControllerDirectionPadValueChangedHandler changed = self.valueChangedHandler;
    if (changed) later(self, ^{ changed(self, x, y); });
    [_profile elementChanged:self];
}
- (instancetype)init {
    if ((self = [super init])) {
        _analog = YES;
        _xAxis = [GCControllerAxisInput new];
        _yAxis = [GCControllerAxisInput new];
        _up = [GCControllerButtonInput new];
        _down = [GCControllerButtonInput new];
        _left = [GCControllerButtonInput new];
        _right = [GCControllerButtonInput new];
    }
    return self;
}
- (NSArray<GCControllerElement *> *)parts { return @[ _xAxis, _yAxis, _up, _down, _left, _right ]; }
- (void)joinProfile:(GCPhysicalInputProfile *)profile named:(NSString *)name {
    NSArray *suffixes = @[ @"X Axis", @"Y Axis", @"Up", @"Down", @"Left", @"Right" ];
    [self.parts enumerateObjectsUsingBlock:^(GCControllerElement *e, NSUInteger i, BOOL *stop) {
        e->_collection = self;
        e->_profile = profile;
        e->_analog = self->_analog;
        e->_name = [NSString stringWithFormat:@"%@ %@", name, suffixes[i]];
    }];
}
@end

@implementation GCPhysicalInputProfile {
@protected
    NSMutableDictionary<NSString *, GCControllerElement *> *_named;
}
- (instancetype)initWithController:(GCController *)controller {
    if ((self = [super init])) {
        _device = controller;
        _named = [NSMutableDictionary dictionary];
    }
    return self;
}
- (void)add:(Class)kind named:(NSArray<NSString *> *)names analog:(BOOL)analog {
    for (NSString *name in names) {
        GCControllerElement *e = [kind new];
        e->_profile = self;
        e->_name = name;
        e->_analog = analog;
        if (kind == [GCControllerDirectionPad class]) [(GCControllerDirectionPad *)e joinProfile:self named:name];
        _named[name] = e;
    }
}
- (void)elementChanged:(GCControllerElement *)element { _lastEventTimestamp = NSProcessInfo.processInfo.systemUptime; }
- (NSDictionary *)kind:(Class)kind {
    NSMutableDictionary *d = [NSMutableDictionary dictionary];
    for (NSString *name in _named)
        if ([_named[name] isKindOfClass:kind]) d[name] = _named[name];
    return d;
}
- (NSDictionary *)elements { return [_named copy]; }
- (NSDictionary *)buttons { return [self kind:[GCControllerButtonInput class]]; }
- (NSDictionary *)axes { return [self kind:[GCControllerAxisInput class]]; }
- (NSDictionary *)dpads { return [self kind:[GCControllerDirectionPad class]]; }
/* These have the parts of the pads too. */
- (NSSet *)all:(Class)kind {
    NSMutableSet *all = [NSMutableSet set];
    for (GCControllerElement *e in _named.allValues) {
        NSArray *each = [e isKindOfClass:[GCControllerDirectionPad class]] ? [[(GCControllerDirectionPad *)e parts] arrayByAddingObject:e] : @[ e ];
        for (GCControllerElement *one in each)
            if ([one isKindOfClass:kind]) [all addObject:one];
    }
    return all;
}
- (NSSet *)allElements { return [self all:[GCControllerElement class]]; }
- (NSSet *)allButtons { return [self all:[GCControllerButtonInput class]]; }
- (NSSet *)allAxes { return [self all:[GCControllerAxisInput class]]; }
- (NSSet *)allDpads { return [self all:[GCControllerDirectionPad class]]; }
- (GCControllerElement *)objectForKeyedSubscript:(NSString *)key { return _named[key]; }
- (instancetype)capture {
    GCPhysicalInputProfile *p = [[[self class] alloc] initWithController:nil];
    [p setStateFromPhysicalInput:self];
    return p;
}
- (void)setStateFromPhysicalInput:(GCPhysicalInputProfile *)from {
    for (NSString *name in _named) {
        GCControllerElement *mine = _named[name], *theirs = from->_named[name];
        if ([theirs isKindOfClass:[GCControllerDirectionPad class]]) {
            GCControllerDirectionPad *pad = (GCControllerDirectionPad *)theirs;
            [(GCControllerDirectionPad *)mine setValueForXAxis:pad.xAxis.value yAxis:pad.yAxis.value];
        } else if (theirs) {
            [(GCControllerButtonInput *)mine setValue:((GCControllerButtonInput *)theirs).value];
        }
    }
}
@end

#define BUTTON(property, name) - (GCControllerButtonInput *)property { return (GCControllerButtonInput *)_named[name]; }
#define PAD(property, name) - (GCControllerDirectionPad *)property { return (GCControllerDirectionPad *)_named[name]; }
@implementation GCExtendedGamepad
- (instancetype)initWithController:(GCController *)controller {
    if ((self = [super initWithController:controller])) {
        Class button = [GCControllerButtonInput class], pad = [GCControllerDirectionPad class];
        [self add:button named:@[ GCInputButtonA, GCInputButtonB, GCInputButtonX, GCInputButtonY, GCInputLeftShoulder, GCInputRightShoulder,
                                  GCInputLeftTrigger, GCInputRightTrigger ] analog:YES];
        [self add:button named:@[ GCInputButtonMenu, GCInputButtonOptions, GCInputLeftThumbstickButton, GCInputRightThumbstickButton ] analog:NO];
        [self add:pad named:@[ GCInputDirectionPad, GCInputLeftThumbstick, GCInputRightThumbstick ] analog:YES];
    }
    return self;
}
- (GCController *)controller { return self.device; }
- (void)elementChanged:(GCControllerElement *)element {
    [super elementChanged:element];
    void (^changed)(GCExtendedGamepad *, GCControllerElement *) = self.valueChangedHandler;
    if (changed) later(element, ^{ changed(self, element); });
}
- (void)setStateFromExtendedGamepad:(GCExtendedGamepad *)from { [self setStateFromPhysicalInput:from]; }
BUTTON(buttonA, GCInputButtonA)
BUTTON(buttonB, GCInputButtonB)
BUTTON(buttonX, GCInputButtonX)
BUTTON(buttonY, GCInputButtonY)
BUTTON(buttonMenu, GCInputButtonMenu)
BUTTON(buttonOptions, GCInputButtonOptions)
BUTTON(buttonHome, GCInputButtonHome)
BUTTON(leftShoulder, GCInputLeftShoulder)
BUTTON(rightShoulder, GCInputRightShoulder)
BUTTON(leftTrigger, GCInputLeftTrigger)
BUTTON(rightTrigger, GCInputRightTrigger)
BUTTON(leftThumbstickButton, GCInputLeftThumbstickButton)
BUTTON(rightThumbstickButton, GCInputRightThumbstickButton)
PAD(dpad, GCInputDirectionPad)
PAD(leftThumbstick, GCInputLeftThumbstick)
PAD(rightThumbstick, GCInputRightThumbstick)
@end

#define TOUCHPAD                                                                                                       \
    -(instancetype)initWithController : (GCController *)controller {                                                   \
        if ((self = [super initWithController:controller])) {                                                          \
            [self add:[GCControllerButtonInput class] named:@[ GCInputDualShockTouchpadButton ] analog:NO];            \
            [self add:[GCControllerDirectionPad class]                                                                 \
                named:@[ GCInputDualShockTouchpadOne, GCInputDualShockTouchpadTwo ]                                    \
               analog:YES];                                                                                            \
        }                                                                                                              \
        return self;                                                                                                   \
    }                                                                                                                  \
    BUTTON(touchpadButton, GCInputDualShockTouchpadButton)                                                             \
    PAD(touchpadPrimary, GCInputDualShockTouchpadOne)                                                                  \
    PAD(touchpadSecondary, GCInputDualShockTouchpadTwo)
@implementation GCDualShockGamepad
TOUCHPAD
@end
@implementation GCDualSenseGamepad
TOUCHPAD
@end
@implementation GCXboxGamepad
- (instancetype)initWithController:(GCController *)controller {
    if ((self = [super initWithController:controller]))
        [self add:[GCControllerButtonInput class] named:@[ GCInputXboxPaddleOne, GCInputXboxPaddleTwo, GCInputXboxPaddleThree, GCInputXboxPaddleFour ]
           analog:NO];
    return self;
}
BUTTON(paddleButton1, GCInputXboxPaddleOne)
BUTTON(paddleButton2, GCInputXboxPaddleTwo)
BUTTON(paddleButton3, GCInputXboxPaddleThree)
BUTTON(paddleButton4, GCInputXboxPaddleFour)
@end
