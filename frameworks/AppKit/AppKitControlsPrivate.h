/* What AppKitControlsExtra.m implements for the classes the generated
 * header only names. */
#import <AppKit/AppKit.h>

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
@interface NSObject (BittenDeclaredBinding)
- (void)bind:(NSString *)binding toObject:(id)observable withKeyPath:(NSString *)keyPath options:(NSDictionary *)options;
@end
