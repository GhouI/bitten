/* What AppKitControlsExtra.m implements for the classes the generated
 * header only names. */
#import <AppKit/AppKit.h>

/* A stepper's value lives in its control; a cell on its own holds one too. */
@interface NSStepperCell : NSActionCell
@property double minValue, maxValue, increment;
@property BOOL valueWraps, autorepeat;
@end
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
@interface NSTableColumn (BittenDeclared)
- (instancetype)initWithIdentifier:(NSString *)identifier;
@property (copy) NSString *identifier, *title, *headerToolTip;
@property CGFloat width, minWidth, maxWidth;
@property NSUInteger resizingMask;
@property (getter=isHidden) BOOL hidden;
@property (getter=isEditable) BOOL editable;
@property (strong) id sortDescriptorPrototype, headerCell, dataCell;
@end
@interface NSTableView (BittenDeclared)
@property (weak) id dataSource, delegate;
@property CGFloat rowHeight;
@property NSSize intercellSpacing;
@property (strong) NSColor *backgroundColor, *gridColor;
@property BOOL allowsColumnReordering, allowsColumnResizing, allowsEmptySelection, allowsMultipleSelection,
    allowsColumnSelection, usesAlternatingRowBackgroundColors, allowsTypeSelect;
@property NSUInteger gridStyleMask;
@property NSInteger selectionHighlightStyle, columnAutoresizingStyle, style, rowSizeStyle;
@property (strong) NSView *headerView, *cornerView;
@property (copy) NSString *autosaveName;
- (void)addTableColumn:(NSTableColumn *)column;
- (void)registerNib:(id)nib forIdentifier:(NSString *)identifier;
@end
@interface NSOutlineView (BittenDeclared)
@property CGFloat indentationPerLevel;
@property (weak) id outlineTableColumn;
@end
@interface NSUserDefaultsController (BittenDeclared)
+ (NSUserDefaultsController *)sharedUserDefaultsController;
@end
@interface NSObject (BittenDeclaredBinding)
- (void)bind:(NSString *)binding toObject:(id)observable withKeyPath:(NSString *)keyPath options:(NSDictionary *)options;
@end
