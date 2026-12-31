/* QuickLookUI's preview panel. It shows what a QuickLook generator makes of
 * the current item, and pictures, text and web pages by itself. */
#ifndef BITTEN_QUICKLOOKUI_H
#define BITTEN_QUICKLOOKUI_H
#import <AppKit/AppKit.h>

#pragma clang assume_nonnull begin

@protocol QLPreviewItem <NSObject>
@property (nullable, readonly) NSURL *previewItemURL;
@optional
@property (nullable, readonly) NSString *previewItemTitle;
@property (nullable, readonly) id previewItemDisplayState;
@end

@interface NSURL (QLPreviewConvenienceAdditions) <QLPreviewItem>
@end

@class QLPreviewPanel;
@protocol QLPreviewPanelDataSource <NSObject>
- (NSInteger)numberOfPreviewItemsInPreviewPanel:(QLPreviewPanel *)panel;
- (nullable id<QLPreviewItem>)previewPanel:(QLPreviewPanel *)panel previewItemAtIndex:(NSInteger)index;
@end
@protocol QLPreviewPanelDelegate <NSWindowDelegate>
@optional
- (BOOL)previewPanel:(QLPreviewPanel *)panel handleEvent:(NSEvent *)event;
- (NSRect)previewPanel:(QLPreviewPanel *)panel sourceFrameOnScreenForPreviewItem:(id<QLPreviewItem>)item;
@end

/* What an object in the responder chain answers to have the panel show its
 * items: the panel asks each in turn, and the first that accepts sets the
 * data source and delegate when its control begins. */
@interface NSObject (QLPreviewPanelController)
- (BOOL)acceptsPreviewPanelControl:(QLPreviewPanel *)panel;
- (void)beginPreviewPanelControl:(QLPreviewPanel *)panel;
- (void)endPreviewPanelControl:(QLPreviewPanel *)panel;
@end

typedef NS_ENUM(NSUInteger, QLPreviewViewStyle) { QLPreviewViewStyleNormal = 0, QLPreviewViewStyleCompact = 1 };
@interface QLPreviewView : NSView
- (nullable instancetype)initWithFrame:(NSRect)frame style:(QLPreviewViewStyle)style;
@property (nullable, retain) id<QLPreviewItem> previewItem;
@property (nullable, retain) id displayState;
@property BOOL shouldCloseWithWindow, autostarts;
- (void)refreshPreviewItem;
- (void)close; /* for good: it shows nothing from then on */
@end

@interface QLPreviewPanel : NSPanel
+ (nullable QLPreviewPanel *)sharedPreviewPanel;
+ (BOOL)sharedPreviewPanelExists;
@property (nullable, weak) id<QLPreviewPanelDataSource> dataSource;
@property (nullable, weak) id<QLPreviewPanelDelegate> delegate;
@property (nullable, readonly) id currentController;
@property (nullable, retain) id displayState;
@property NSInteger currentPreviewItemIndex;
@property (nullable, readonly) id<QLPreviewItem> currentPreviewItem;
@property (readonly, getter=isInFullScreenMode) BOOL inFullScreenMode;
- (void)reloadData;
- (void)refreshCurrentPreviewItem;
- (void)updateController;
- (BOOL)enterFullScreenMode:(nullable NSScreen *)screen withOptions:(nullable NSDictionary *)options;
- (void)exitFullScreenModeWithOptions:(nullable NSDictionary *)options;
@end

#pragma clang assume_nonnull end
#endif
