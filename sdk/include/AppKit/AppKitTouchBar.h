#ifndef BITTEN_APPKIT_TOUCHBAR_H
#define BITTEN_APPKIT_TOUCHBAR_H
#import <AppKit/AppKitClasses.h>

#pragma clang assume_nonnull begin
typedef NSString *NSTouchBarItemIdentifier;
typedef NSString *NSTouchBarCustomizationIdentifier;
extern NSTouchBarItemIdentifier const NSTouchBarItemIdentifierFixedSpaceSmall;
extern NSTouchBarItemIdentifier const NSTouchBarItemIdentifierFixedSpaceLarge;
extern NSTouchBarItemIdentifier const NSTouchBarItemIdentifierFlexibleSpace;
extern NSTouchBarItemIdentifier const NSTouchBarItemIdentifierOtherItemsProxy;

@protocol NSTouchBarDelegate <NSObject>
- (nullable NSTouchBarItem *)touchBar:(NSTouchBar *)touchBar makeItemForIdentifier:(NSTouchBarItemIdentifier)identifier;
@end
@interface NSResponder (BittenTouchBar)
@property(nullable, strong) NSTouchBar *touchBar;
- (nullable NSTouchBar *)makeTouchBar;
@end
@interface NSTouchBar (BittenTouchBar)
@property(nullable, weak) id<NSTouchBarDelegate> delegate;
@property(copy) NSArray<NSTouchBarItemIdentifier> *defaultItemIdentifiers;
@property(readonly, copy) NSArray<NSTouchBarItemIdentifier> *itemIdentifiers;
@property(nullable, copy) NSTouchBarCustomizationIdentifier customizationIdentifier;
@property(copy) NSArray<NSTouchBarItemIdentifier> *customizationAllowedItemIdentifiers;
- (nullable NSTouchBarItem *)itemForIdentifier:(NSTouchBarItemIdentifier)identifier;
@end
@interface NSTouchBarItem (BittenTouchBar)
- (instancetype)initWithIdentifier:(NSTouchBarItemIdentifier)identifier;
@property(readonly, copy) NSTouchBarItemIdentifier identifier;
@property(nullable, readonly, strong) NSView *view;
@end
@interface NSCustomTouchBarItem (BittenTouchBar)
@property(nullable, strong) NSView *view;
@property(copy) NSString *customizationLabel;
@end

extern NSImageName const NSImageNameTouchBarPlayTemplate;
extern NSImageName const NSImageNameTouchBarPauseTemplate;
extern NSImageName const NSImageNameTouchBarQuickLookTemplate;
#pragma clang assume_nonnull end
#endif
