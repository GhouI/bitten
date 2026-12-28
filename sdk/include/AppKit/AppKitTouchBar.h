/* bitten SDK: AppKit Touch Bar model (NSTouchBar and NSTouchBarItem hierarchy). */
#ifndef BITTEN_APPKIT_TOUCHBAR_H
#define BITTEN_APPKIT_TOUCHBAR_H
#import <AppKit/AppKitClasses.h>

#pragma clang assume_nonnull begin

typedef NSString *NSTouchBarItemIdentifier NS_TYPED_EXTENSIBLE_ENUM;
typedef NSString *NSTouchBarCustomizationIdentifier NS_TYPED_EXTENSIBLE_ENUM;
typedef float NSTouchBarItemPriority NS_TYPED_EXTENSIBLE_ENUM;

static const NSTouchBarItemPriority NSTouchBarItemPriorityHigh = 1000;
static const NSTouchBarItemPriority NSTouchBarItemPriorityNormal = 0;
static const NSTouchBarItemPriority NSTouchBarItemPriorityLow = -1000;

APPKIT_EXTERN NSTouchBarItemIdentifier const NSTouchBarItemIdentifierFixedSpaceSmall;
APPKIT_EXTERN NSTouchBarItemIdentifier const NSTouchBarItemIdentifierFixedSpaceLarge;
APPKIT_EXTERN NSTouchBarItemIdentifier const NSTouchBarItemIdentifierFlexibleSpace;
APPKIT_EXTERN NSTouchBarItemIdentifier const NSTouchBarItemIdentifierOtherItemsProxy;

@class NSTouchBar, NSTouchBarItem;

@protocol NSTouchBarProvider <NSObject>
@property (strong, readonly, nullable) NSTouchBar *touchBar;
@end

@protocol NSTouchBarDelegate <NSObject>
@optional
- (nullable NSTouchBarItem *)touchBar:(NSTouchBar *)touchBar makeItemForIdentifier:(NSTouchBarItemIdentifier)identifier;
@end

@interface NSResponder (NSTouchBarProvider) <NSTouchBarProvider>
@property (nullable, strong) NSTouchBar *touchBar;
- (nullable NSTouchBar *)makeTouchBar;
@end

@interface NSTouchBar : NSObject <NSCoding>
- (instancetype)init;
- (nullable instancetype)initWithCoder:(NSCoder *)coder;
@property (nullable, weak) id<NSTouchBarDelegate> delegate;
@property (copy) NSArray<NSTouchBarItemIdentifier> *defaultItemIdentifiers;
@property (readonly, copy) NSArray<NSTouchBarItemIdentifier> *itemIdentifiers;
@property (nullable, copy) NSTouchBarItemIdentifier principalItemIdentifier;
@property (nullable, copy) NSTouchBarItemIdentifier escapeKeyReplacementItemIdentifier;
@property (copy) NSSet<NSTouchBarItem *> *templateItems;
@property (nullable, copy) NSTouchBarCustomizationIdentifier customizationIdentifier;
@property (copy) NSArray<NSTouchBarItemIdentifier> *customizationAllowedItemIdentifiers;
@property (copy) NSArray<NSTouchBarItemIdentifier> *customizationRequiredItemIdentifiers;
@property (readonly, getter=isVisible) BOOL visible;
- (nullable NSTouchBarItem *)itemForIdentifier:(NSTouchBarItemIdentifier)identifier;
@end

@interface NSTouchBarItem : NSObject <NSCoding>
- (instancetype)initWithIdentifier:(NSTouchBarItemIdentifier)identifier;
- (nullable instancetype)initWithCoder:(NSCoder *)coder;
@property (readonly, copy) NSTouchBarItemIdentifier identifier;
@property NSTouchBarItemPriority visibilityPriority;
@property (nullable, readonly, strong) NSView *view;
@property (nullable, readonly, strong) NSViewController *viewController;
@property (readonly, copy) NSString *customizationLabel;
@property (readonly, getter=isVisible) BOOL visible;
@end

@interface NSCustomTouchBarItem : NSTouchBarItem
@property (nullable, strong) NSView *view;
@property (nullable, strong) NSViewController *viewController;
@property (copy) NSString *customizationLabel;
@end

@interface NSGroupTouchBarItem : NSTouchBarItem
+ (instancetype)groupItemWithIdentifier:(NSTouchBarItemIdentifier)identifier
                                  items:(NSArray<NSTouchBarItem *> *)items;
+ (instancetype)alertStyleGroupItemWithIdentifier:(NSTouchBarItemIdentifier)identifier;
@property (strong) NSTouchBar *groupTouchBar;
@property (copy) NSString *customizationLabel;
@property BOOL prefersEqualWidths;
@property CGFloat preferredItemWidth;
@property NSUserInterfaceLayoutDirection groupUserInterfaceLayoutDirection;
@end

@interface NSPopoverTouchBarItem : NSTouchBarItem
@property (strong) NSTouchBar *popoverTouchBar;
@property (copy) NSString *customizationLabel;
@property (strong) NSView *collapsedRepresentation;
@property (nullable, strong) NSImage *collapsedRepresentationImage;
@property (nullable, copy) NSString *collapsedRepresentationLabel;
@property (nullable, strong) NSTouchBar *pressAndHoldTouchBar;
@property BOOL showsCloseButton;
- (void)showPopover:(nullable id)sender;
- (void)dismissPopover:(nullable id)sender;
- (NSGestureRecognizer *)makeStandardActivatePopoverGestureRecognizer;
@end

#pragma clang assume_nonnull end
#endif
