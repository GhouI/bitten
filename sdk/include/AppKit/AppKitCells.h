/* bitten SDK: AppKit cells. Controls here draw themselves; their cells
 * hold the state programs configure through them and can draw on their
 * own (drawWithFrame:inView:). */
#import <AppKit/AppKitCore.h>

#pragma clang assume_nonnull begin
typedef NS_ENUM(NSUInteger, NSCellType) { NSNullCellType = 0, NSTextCellType = 1, NSImageCellType = 2 };

@interface NSCell : NSObject <NSCopying, NSCoding>
@property NSUserInterfaceLayoutDirection userInterfaceLayoutDirection;
- (instancetype)init;
- (instancetype)initTextCell:(NSString *)string;
- (instancetype)initImageCell:(nullable NSImage *)image;
@property NSCellType type;
@property (nullable, copy) id objectValue;
@property BOOL sendsActionOnEndEditing;
@property (copy) NSString *stringValue;
@property (copy) NSAttributedString *attributedStringValue;
@property (copy) NSString *title;
@property (nullable, strong) NSImage *image;
@property (nullable, strong) NSFont *font;
@property NSTextAlignment alignment;
@property NSLineBreakMode lineBreakMode;
@property BOOL wraps, scrollable, usesSingleLineMode, truncatesLastVisibleLine;
@property (getter=isEnabled) BOOL enabled;
@property (getter=isEditable) BOOL editable;
@property (getter=isSelectable) BOOL selectable;
@property (getter=isBordered) BOOL bordered;
@property (getter=isBezeled) BOOL bezeled;
@property (getter=isHighlighted) BOOL highlighted;
@property NSControlStateValue state;
@property BOOL allowsMixedState;
@property (readonly) NSInteger nextState;
- (void)setNextState;
@property NSInteger tag;
@property (nullable, weak) id target;
@property (nullable) SEL action;
@property (nullable, strong) id representedObject;
@property NSControlSize controlSize;
@property NSFocusRingType focusRingType;
@property (class, readonly) NSFocusRingType defaultFocusRingType;
- (void)drawFocusRingMaskWithFrame:(NSRect)cellFrame inView:(NSView *)controlView;
- (NSRect)focusRingMaskBoundsForFrame:(NSRect)cellFrame inView:(NSView *)controlView;
@property (nullable, weak) NSView *controlView;
@property double doubleValue;
@property NSInteger integerValue;
@property int intValue;
@property float floatValue;
@property (readonly) NSSize cellSize;
- (NSSize)cellSizeForBounds:(NSRect)bounds;
- (NSRect)drawingRectForBounds:(NSRect)rect;
- (NSRect)titleRectForBounds:(NSRect)rect;
- (NSRect)imageRectForBounds:(NSRect)rect;
- (void)drawWithFrame:(NSRect)cellFrame inView:(NSView *)controlView;
- (void)drawInteriorWithFrame:(NSRect)cellFrame inView:(NSView *)controlView;
@end

@interface NSActionCell : NSCell
@end

@interface NSImageCell : NSCell
@end

/* A stepper's value lives in its control; a cell on its own holds one too. */
@interface NSStepperCell : NSActionCell
@property double minValue, maxValue, increment;
@property BOOL valueWraps, autorepeat;
@end

@interface NSButtonCell : NSActionCell
@property NSBezelStyle bezelStyle;
@property NSCellImagePosition imagePosition;
@property (nullable, copy) NSString *alternateTitle;
@property (nullable, strong) NSImage *alternateImage;
@property (nullable, copy) NSColor *backgroundColor;
@property BOOL imageDimsWhenDisabled, showsBorderOnlyWhileMouseInside;
@property (copy) NSString *keyEquivalent;
@property NSEventModifierFlags keyEquivalentModifierMask;
- (void)drawImage:(NSImage *)image withFrame:(NSRect)frame inView:(NSView *)controlView;
- (NSRect)drawTitle:(NSAttributedString *)title withFrame:(NSRect)frame inView:(NSView *)controlView;
- (void)drawBezelWithFrame:(NSRect)frame inView:(NSView *)controlView;
- (void)setButtonType:(NSButtonType)type;
@end

@interface NSPopUpButtonCell : NSButtonCell
- (void)performClickWithFrame:(NSRect)frame inView:(NSView *)controlView;
- (instancetype)initTextCell:(NSString *)title pullsDown:(BOOL)flag;
@property BOOL pullsDown, autoenablesItems, usesItemFromMenu, altersStateOfSelectedItem;
@property NSRectEdge preferredEdge;
@property (nullable, strong) NSMenu *menu;
@property (readonly) NSArray<NSMenuItem *> *itemArray;
@property (readonly) NSArray<NSString *> *itemTitles;
@property (readonly) NSInteger numberOfItems, indexOfSelectedItem, selectedTag;
@property (readonly, nullable) NSMenuItem *selectedItem, *lastItem;
@property (readonly, nullable) NSString *titleOfSelectedItem;
- (void)addItemWithTitle:(NSString *)title;
- (void)addItemsWithTitles:(NSArray<NSString *> *)titles;
- (void)insertItemWithTitle:(NSString *)title atIndex:(NSInteger)index;
- (void)removeAllItems;
- (void)removeItemAtIndex:(NSInteger)index;
- (void)removeItemWithTitle:(NSString *)title;
- (nullable NSMenuItem *)itemAtIndex:(NSInteger)index;
- (nullable NSMenuItem *)itemWithTitle:(NSString *)title;
- (NSString *)itemTitleAtIndex:(NSInteger)index;
- (NSInteger)indexOfItem:(NSMenuItem *)item;
- (NSInteger)indexOfItemWithTitle:(NSString *)title;
- (NSInteger)indexOfItemWithTag:(NSInteger)tag;
- (NSInteger)indexOfItemWithRepresentedObject:(nullable id)object;
- (void)selectItemAtIndex:(NSInteger)index;
- (void)selectItem:(nullable NSMenuItem *)item;
- (void)selectItemWithTitle:(NSString *)title;
- (BOOL)selectItemWithTag:(NSInteger)tag;
- (void)synchronizeTitleAndSelectedItem;
@end

@interface NSTextFieldCell : NSActionCell
@property NSTextFieldBezelStyle bezelStyle;
@property (nullable, copy) NSColor *textColor, *backgroundColor;
@property BOOL drawsBackground;
@property (nullable, copy) NSString *placeholderString;
@property (nullable, copy) NSAttributedString *placeholderAttributedString;
@end

@interface NSCell (BittenAccessibility) <NSAccessibility>
@property (nullable, copy) NSString *accessibilityLabel;
@property (nullable, copy) NSString *accessibilityTitle;
@property (nullable, copy) NSString *accessibilityHelp;
@property (nullable, strong) id accessibilityValue;
@property (nullable, copy) NSAccessibilityRole accessibilityRole;
@property (nullable, copy) NSString *accessibilitySubrole;
@property (nullable, copy) NSString *accessibilityRoleDescription;
@property (nullable, copy) NSString *accessibilityIdentifier;
@property (nullable, copy) NSString *accessibilityPlaceholderValue;
@property (nullable, copy) NSString *accessibilityValueDescription;
@property (nullable, copy) NSArray *accessibilityChildren;
@property (nullable, copy) NSArray *accessibilityCustomActions;
@property (nullable, copy) NSArray *accessibilitySelectedChildren;
@property (nullable, weak) id accessibilityParent;
@property (nullable, strong) id accessibilityMinValue;
@property (nullable, strong) id accessibilityMaxValue;
@property (nullable, copy) NSArray *accessibilityRows;
@property (nullable, copy) NSArray *accessibilitySelectedRows;
@property (nullable, copy) NSArray *accessibilityVisibleRows;
@property (nullable, copy) NSString *accessibilitySelectedText;
@property (nullable, strong) NSNumber *accessibilityOrientation;
@property (nullable, strong) NSNumber *accessibilityIndex;
@property (getter=isAccessibilityElement) BOOL accessibilityElement;
@property (getter=isAccessibilityEnabled) BOOL accessibilityEnabled;
@property (getter=isAccessibilityHidden) BOOL accessibilityHidden;
@property (getter=isAccessibilitySelected) BOOL accessibilitySelected;
@property (getter=isAccessibilityFocused) BOOL accessibilityFocused;
@property (getter=isAccessibilityExpanded) BOOL accessibilityExpanded;
@property (readonly) NSRect accessibilityFrame;
- (BOOL)accessibilityPerformPress;
- (BOOL)accessibilityPerformIncrement;
- (BOOL)accessibilityPerformDecrement;
- (nullable id)accessibilityHitTest:(NSPoint)point;
@property (nullable, readonly) id accessibilityFocusedUIElement;
@end
#pragma clang assume_nonnull end
