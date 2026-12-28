/* The API of the controls that the generated header only names, and what
 * their files share. */
#import <AppKit/AppKit.h>
#import <objc/runtime.h>

/* The state of a control whose class is generated (AppKitClasses.m): an
 * object of boxClass associated with it, made when first asked for. */
static inline id assoc_box(id owner, const void *key, Class boxClass) {
    id box = objc_getAssociatedObject(owner, key);
    if (!box) {
        box = [boxClass new];
        objc_setAssociatedObject(owner, key, box, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    }
    return box;
}

@interface NSStepper (BittenDeclared)
@property double minValue, maxValue, increment;
@property BOOL valueWraps, autorepeat;
@end
@interface NSSlider (BittenDeclared)
@property double minValue, maxValue, altIncrementValue;
@property NSInteger numberOfTickMarks, tickMarkPosition, sliderType;
@property BOOL allowsTickMarkValuesOnly;
@property (getter=isVertical) BOOL vertical;
@end
@interface NSBox (BittenDeclared)
@property NSInteger titlePosition, boxType, borderType;
@property (copy) NSString *title;
@property (strong) NSColor *borderColor, *fillColor;
@property CGFloat borderWidth, cornerRadius;
@property NSSize contentViewMargins;
@property (getter=isTransparent) BOOL transparent;
@property (strong) NSView *contentView;
@end
@interface NSTabViewItem (BittenDeclared)
- (instancetype)initWithIdentifier:(id)identifier;
@property (strong) id identifier;
@property (copy) NSString *label;
@property (strong) NSView *view;
@property (strong) NSImage *image;
@property (strong) NSViewController *viewController;
@end
@interface NSTabView (BittenDeclared)
@property (readonly) NSArray<NSTabViewItem *> *tabViewItems;
@property (readonly) NSTabViewItem *selectedTabViewItem;
@property (strong) NSFont *font;
@property BOOL allowsTruncatedLabels, drawsBackground;
@property NSInteger tabViewType;
- (void)addTabViewItem:(NSTabViewItem *)item;
- (void)selectTabViewItem:(NSTabViewItem *)item;
@end
@interface NSUserDefaultsController (BittenDeclared)
+ (NSUserDefaultsController *)sharedUserDefaultsController;
@end
/* A size made smaller, in proportion, to fit in another. */
static inline NSSize fit(NSSize s, NSSize in) {
    if (s.width <= 0 || s.height <= 0) return in;
    CGFloat k = MIN(in.width / s.width, in.height / s.height);
    return NSMakeSize(s.width * k, s.height * k);
}

@interface NSImage (BittenTemplate) /* AppKitImage.m */
- (void)_bn_drawTemplateInRect:(NSRect)rect color:(NSColor *)color;
@end
