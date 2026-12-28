/* Tab views (frameworks/AppKit/AppKitTabView.m), combo buttons
 * (AppKitComboButton.m) and path controls (AppKitPathControl.m). */
#ifndef BITTEN_APPKIT_TABVIEW_H
#define BITTEN_APPKIT_TABVIEW_H
#import <AppKit/AppKitCells.h>

#pragma clang assume_nonnull begin

typedef NS_ENUM(NSUInteger, NSTabViewType) {
    NSTopTabsBezelBorder, NSLeftTabsBezelBorder, NSBottomTabsBezelBorder, NSRightTabsBezelBorder,
    NSNoTabsBezelBorder, NSNoTabsLineBorder, NSNoTabsNoBorder
};
typedef NS_ENUM(NSUInteger, NSTabPosition) {
    NSTabPositionNone, NSTabPositionTop, NSTabPositionLeft, NSTabPositionBottom, NSTabPositionRight
};
typedef NS_ENUM(NSUInteger, NSTabViewBorderType) {
    NSTabViewBorderTypeNone, NSTabViewBorderTypeLine, NSTabViewBorderTypeBezel
};
typedef NS_ENUM(NSUInteger, NSTabState) { NSSelectedTab, NSBackgroundTab, NSPressedTab };

@class NSTabView, NSTabViewItem;
@protocol NSTabViewDelegate <NSObject>
@optional
- (BOOL)tabView:(NSTabView *)tabView shouldSelectTabViewItem:(nullable NSTabViewItem *)item;
- (void)tabView:(NSTabView *)tabView willSelectTabViewItem:(nullable NSTabViewItem *)item;
- (void)tabView:(NSTabView *)tabView didSelectTabViewItem:(nullable NSTabViewItem *)item;
- (void)tabViewDidChangeNumberOfTabViewItems:(NSTabView *)tabView;
@end

@interface NSTabViewItem : NSObject
+ (instancetype)tabViewItemWithViewController:(NSViewController *)controller;
- (instancetype)initWithIdentifier:(nullable id)identifier;
@property (nullable, strong) id identifier;
@property (copy) NSString *label;
@property (nullable, copy) NSString *toolTip;
@property (nullable, strong) NSImage *image;
@property (nullable, strong) NSView *view;
@property (nullable, strong) NSViewController *viewController;
@property (nullable, weak) NSView *initialFirstResponder;
@property (strong) NSColor *color;
@property (nullable, readonly, weak) NSTabView *tabView;
@property (readonly) NSTabState tabState;
@end

@interface NSTabView : NSView
@property (copy) NSArray<NSTabViewItem *> *tabViewItems;
@property (readonly) NSInteger numberOfTabViewItems;
@property (nullable, readonly, strong) NSTabViewItem *selectedTabViewItem;
@property (nullable, weak) id<NSTabViewDelegate> delegate;
@property NSTabViewType tabViewType;
@property NSTabPosition tabPosition;
@property NSTabViewBorderType tabViewBorderType;
@property (strong) NSFont *font;
@property NSControlSize controlSize;
@property BOOL allowsTruncatedLabels, drawsBackground;
@property (readonly) NSRect contentRect;
@property (readonly) NSSize minimumSize;
- (void)addTabViewItem:(NSTabViewItem *)item;
- (void)insertTabViewItem:(NSTabViewItem *)item atIndex:(NSInteger)index;
- (void)removeTabViewItem:(NSTabViewItem *)item;
- (NSTabViewItem *)tabViewItemAtIndex:(NSInteger)index;
- (NSInteger)indexOfTabViewItem:(NSTabViewItem *)item;
- (NSInteger)indexOfTabViewItemWithIdentifier:(id)identifier;
- (nullable NSTabViewItem *)tabViewItemAtPoint:(NSPoint)point;
- (void)selectTabViewItem:(nullable NSTabViewItem *)item;
- (void)selectTabViewItemAtIndex:(NSInteger)index;
- (void)selectTabViewItemWithIdentifier:(id)identifier;
- (void)takeSelectedTabViewItemFromSender:(nullable id)sender;
- (void)selectFirstTabViewItem:(nullable id)sender;
- (void)selectLastTabViewItem:(nullable id)sender;
- (void)selectNextTabViewItem:(nullable id)sender;
- (void)selectPreviousTabViewItem:(nullable id)sender;
@end

typedef NS_ENUM(NSInteger, NSComboButtonStyle) { NSComboButtonStyleSplit, NSComboButtonStyleUnified };
@interface NSComboButton : NSControl
+ (instancetype)comboButtonWithTitle:(NSString *)title menu:(nullable NSMenu *)menu target:(nullable id)target action:(nullable SEL)action;
+ (instancetype)comboButtonWithImage:(NSImage *)image menu:(nullable NSMenu *)menu target:(nullable id)target action:(nullable SEL)action;
+ (instancetype)comboButtonWithTitle:(NSString *)title image:(NSImage *)image menu:(nullable NSMenu *)menu target:(nullable id)target action:(nullable SEL)action;
@property (copy) NSString *title;
@property (nullable, strong) NSImage *image;
@property NSImageScaling imageScaling;
@property NSComboButtonStyle style;
@end

typedef NS_ENUM(NSInteger, NSPathStyle) { NSPathStyleStandard = 0, NSPathStylePopUp = 2 };
@interface NSPathControlItem : NSObject
@property (copy) NSString *title;
@property (copy) NSAttributedString *attributedTitle;
@property (nullable, strong) NSImage *image;
@property (nullable, readonly, copy) NSURL *URL;
@end
@interface NSPathCell : NSActionCell
@property (nullable, copy) NSURL *URL;
@property NSPathStyle pathStyle;
@end
@interface NSPathControl : NSControl
@property (nullable, copy) NSURL *URL;
@property NSPathStyle pathStyle;
@property (copy) NSArray<NSPathControlItem *> *pathItems;
@property (nullable, readonly) NSPathControlItem *clickedPathItem;
@property (nullable, weak) id delegate;
@property (nullable) SEL doubleAction;
@property (nullable, copy) NSArray<NSString *> *allowedTypes;
@property (nullable, copy) NSString *placeholderString;
@property (nullable, copy) NSColor *backgroundColor;
@property (getter=isEditable) BOOL editable;
@end

#pragma clang assume_nonnull end
#endif
