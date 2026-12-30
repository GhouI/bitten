/* bitten SDK: menu item badges, the search toolbar item and the cells of text
 * attachments. */
#ifndef BITTEN_APPKIT_ITEMS_H
#define BITTEN_APPKIT_ITEMS_H
#import <AppKit/AppKitCore.h>
#import <AppKit/AppKitCells.h>
#import <AppKit/AppKitClasses.h>

#pragma clang assume_nonnull begin

typedef NS_ENUM(NSInteger, NSMenuItemBadgeType) {
    NSMenuItemBadgeTypeNone = 0,
    NSMenuItemBadgeTypeUpdates,
    NSMenuItemBadgeTypeNewItems,
    NSMenuItemBadgeTypeAlerts,
};
@interface NSMenuItemBadge : NSObject <NSCopying>
+ (instancetype)updatesWithCount:(NSInteger)count;
+ (instancetype)newItemsWithCount:(NSInteger)count;
+ (instancetype)alertsWithCount:(NSInteger)count;
- (instancetype)initWithCount:(NSInteger)count;
- (instancetype)initWithCount:(NSInteger)count type:(NSMenuItemBadgeType)type;
- (instancetype)initWithString:(NSString *)string;
@property (readonly) NSInteger itemCount;
@property (readonly) NSMenuItemBadgeType type;
@property (nullable, readonly) NSString *stringValue;
@end
@interface NSMenuItem (NSMenuItemBadge)
@property (nullable, copy) NSMenuItemBadge *badge;
@end

@interface NSSearchToolbarItem : NSToolbarItem
@property (strong) NSSearchField *searchField;
@property BOOL resignsFirstResponderWithCancel;
@property (nonatomic) CGFloat preferredWidthForSearchField;
- (void)beginSearchInteraction;
- (void)endSearchInteraction;
@end

@protocol NSTextAttachmentCell <NSObject>
- (void)drawWithFrame:(NSRect)cellFrame inView:(nullable NSView *)controlView;
- (BOOL)wantsToTrackMouse;
- (void)highlight:(BOOL)flag withFrame:(NSRect)cellFrame inView:(nullable NSView *)controlView;
- (BOOL)trackMouse:(NSEvent *)event inRect:(NSRect)cellFrame ofView:(nullable NSView *)controlView untilMouseUp:(BOOL)flag;
- (NSSize)cellSize;
- (NSPoint)cellBaselineOffset;
@property (nullable, assign) NSTextAttachment *attachment;
- (void)drawWithFrame:(NSRect)cellFrame inView:(nullable NSView *)controlView characterIndex:(NSUInteger)charIndex;
- (void)drawWithFrame:(NSRect)cellFrame inView:(nullable NSView *)controlView characterIndex:(NSUInteger)charIndex
        layoutManager:(NSLayoutManager *)layoutManager;
- (BOOL)wantsToTrackMouseForEvent:(NSEvent *)event inRect:(NSRect)cellFrame ofView:(nullable NSView *)controlView
                  atCharacterIndex:(NSUInteger)charIndex;
- (BOOL)trackMouse:(NSEvent *)event inRect:(NSRect)cellFrame ofView:(nullable NSView *)controlView
    atCharacterIndex:(NSUInteger)charIndex untilMouseUp:(BOOL)flag;
- (NSRect)cellFrameForTextContainer:(NSTextContainer *)textContainer proposedLineFragment:(NSRect)lineFrag
                      glyphPosition:(NSPoint)position characterIndex:(NSUInteger)charIndex;
@end
@interface NSTextAttachmentCell : NSCell <NSTextAttachmentCell>
@end

/* A panel to run with -runModalForWindow:, which answers as NSRunAlertPanel does. */
APPKIT_EXTERN id NSGetAlertPanel(NSString *_Nullable title, NSString *_Nullable format, NSString *_Nullable defaultButton,
                                 NSString *_Nullable alternateButton, NSString *_Nullable otherButton, ...);
APPKIT_EXTERN void NSReleaseAlertPanel(_Null_unspecified id panel);
APPKIT_EXTERN void NSAccessibilityRaiseBadArgumentException(id _Nullable element, NSString *_Nullable attribute, id _Nullable value);

/* The puff of smoke; Swift sees a struct, so not NS_ENUM. */
typedef enum NSAnimationEffect : NSUInteger { NSAnimationEffectDisappearingItemDefault = 0, NSAnimationEffectPoof = 10 } NSAnimationEffect;
/* A size of zero is the usual one. didEnd is -animationEffectDidEnd:(void *)context. */
APPKIT_EXTERN void NSShowAnimationEffect(NSAnimationEffect effect, NSPoint center, NSSize size, _Nullable id delegate, _Nullable SEL didEnd, void *_Nullable context);

/* A file that is made only when it is dropped: a drag carries the promise of
 * it, and what receives the drag has the provider's delegate write it. Within
 * this program only. */
@class NSFilePromiseProvider;
@protocol NSFilePromiseProviderDelegate <NSObject>
- (NSString *)filePromiseProvider:(NSFilePromiseProvider *)filePromiseProvider fileNameForType:(NSString *)fileType;
- (void)filePromiseProvider:(NSFilePromiseProvider *)filePromiseProvider writePromiseToURL:(NSURL *)url
          completionHandler:(void (^)(NSError *_Nullable errorOrNil))completionHandler;
@optional
- (NSOperationQueue *)operationQueueForFilePromiseProvider:(NSFilePromiseProvider *)filePromiseProvider;
@end
@interface NSFilePromiseProvider : NSObject <NSPasteboardWriting>
- (instancetype)initWithFileType:(NSString *)fileType delegate:(id<NSFilePromiseProviderDelegate>)delegate;
@property (copy) NSString *fileType;
@property (nullable, weak) id<NSFilePromiseProviderDelegate> delegate;
@property (nullable, strong) id userInfo;
@end
@interface NSFilePromiseReceiver : NSObject <NSPasteboardReading>
@property (class, readonly, copy) NSArray<NSString *> *readableDraggedTypes;
@property (readonly, copy) NSArray<NSString *> *fileTypes;
@property (readonly, copy) NSArray<NSString *> *fileNames; /* known once the files are asked for */
- (void)receivePromisedFilesAtDestination:(NSURL *)destinationDir options:(NSDictionary *)options operationQueue:(NSOperationQueue *)operationQueue
                                   reader:(void (^)(NSURL *fileURL, NSError *_Nullable errorOrNil))reader;
@end

@interface NSWindow (BittenWindowMore)
@property NSSize minFullScreenContentSize, maxFullScreenContentSize;
@property (readonly, getter=isResizable) BOOL resizable;
@property (readonly, getter=isMiniaturizable) BOOL miniaturizable;
@property (readonly, getter=isZoomable) BOOL zoomable;
@property (readonly, getter=isFloatingPanel) BOOL floatingPanel;
@property (readonly, getter=isModalPanel) BOOL modalPanel;
@property (readonly) BOOL hasCloseBox, hasTitleBar;
- (void)setIsMiniaturized:(BOOL)flag;
- (void)setIsZoomed:(BOOL)flag;
+ (void)removeFrameUsingName:(NSString *)name;
- (void)insertTitlebarAccessoryViewController:(NSTitlebarAccessoryViewController *)childViewController atIndex:(NSInteger)index;
- (void)trackEventsMatchingMask:(NSEventMask)mask timeout:(NSTimeInterval)timeout mode:(NSRunLoopMode)mode
                        handler:(void (^)(NSEvent *_Nullable event, BOOL *stop))trackingHandler;
@property (null_resettable, weak) NSObject<NSAppearanceCustomization> *appearanceSource;
@end

#pragma clang assume_nonnull end
#endif
