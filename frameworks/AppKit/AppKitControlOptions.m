/* Settings of controls that programs make and that change nothing bitten
 * draws yet: they keep their values, so what is set can be read. */
#import <AppKit/AppKit.h>
#import <objc/runtime.h>

#define OPTION(type, getter, setter, initial) \
    - (type)getter { \
        NSNumber *n = objc_getAssociatedObject(self, @selector(getter)); \
        return n ? (type)n.integerValue : (initial); \
    } \
    - (void)setter:(type)value { \
        objc_setAssociatedObject(self, @selector(getter), @(value), OBJC_ASSOCIATION_RETAIN_NONATOMIC); \
    }
#define TEXT_OPTION(getter, setter) \
    - (NSString *)getter { return objc_getAssociatedObject(self, @selector(getter)); } \
    - (void)setter:(NSString *)value { \
        objc_setAssociatedObject(self, @selector(getter), value, OBJC_ASSOCIATION_COPY_NONATOMIC); \
    }

@implementation NSButton (BittenOptions)
OPTION(NSInteger, maxAcceleratorLevel, setMaxAcceleratorLevel, 1)
@end
@implementation NSControl (BittenOptions)
OPTION(BOOL, allowsExpansionToolTips, setAllowsExpansionToolTips, NO)
@end
@implementation NSTextField (BittenOptions)
TEXT_OPTION(contentType, setContentType)
@end
@implementation NSTextView (BittenOptions)
TEXT_OPTION(contentType, setContentType)
@end
@implementation NSSlider (BittenOptions)
- (CGFloat)knobThickness { return [[self.cell valueForKey:@"knobThickness"] doubleValue]; }
@end
@implementation NSTokenField (BittenOptions)
OPTION(NSUInteger, tokenStyle, setTokenStyle, 0)
@end
@implementation NSApplication (BittenOptions)
/* There is no Touch Bar to customise. */
- (void)toggleTouchBarCustomizationPalette:(id)sender {}
@end

@implementation NSWindowController (BittenAutosave)
- (NSString *)windowFrameAutosaveName { return objc_getAssociatedObject(self, @selector(windowFrameAutosaveName)) ?: @""; }
- (void)setWindowFrameAutosaveName:(NSString *)name {
    objc_setAssociatedObject(self, @selector(windowFrameAutosaveName), name, OBJC_ASSOCIATION_COPY_NONATOMIC);
    if (self.isWindowLoaded) [self.window setFrameAutosaveName:name ?: @""];
}
@end
