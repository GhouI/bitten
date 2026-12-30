/* Finder extensions. There is no Finder here to load one, so a program's own
 * is never enabled and is asked for nothing, as on a Mac where it is off. */
#ifndef BITTEN_FINDERSYNC_H
#define BITTEN_FINDERSYNC_H
#import <AppKit/AppKit.h>
#pragma clang assume_nonnull begin

typedef NS_ENUM(NSUInteger, FIMenuKind) {
    FIMenuKindContextualMenuForItems, FIMenuKindContextualMenuForContainer, FIMenuKindContextualMenuForSidebar, FIMenuKindToolbarItemMenu,
};

@protocol FIFinderSync <NSObject>
@optional
- (nullable NSMenu *)menuForMenuKind:(FIMenuKind)menu;
- (void)beginObservingDirectoryAtURL:(NSURL *)url;
- (void)endObservingDirectoryAtURL:(NSURL *)url;
- (void)requestBadgeIdentifierForURL:(NSURL *)url;
@property (readonly, copy) NSString *toolbarItemName, *toolbarItemToolTip;
@property (readonly, copy) NSImage *toolbarItemImage;
@end

@interface FIFinderSyncController : NSObject
+ (instancetype)defaultController;
@property (null_resettable, copy) NSSet<NSURL *> *directoryURLs;
- (void)setBadgeImage:(NSImage *)image label:(nullable NSString *)label forBadgeIdentifier:(NSString *)badgeID;
- (void)setBadgeIdentifier:(NSString *)badgeID forURL:(NSURL *)url;
- (nullable NSURL *)targetedURL;
- (nullable NSArray<NSURL *> *)selectedItemURLs;
- (nullable NSDate *)lastUsedDateForItemWithURL:(NSURL *)itemURL;
- (void)setLastUsedDate:(NSDate *)lastUsedDate forItemWithURL:(NSURL *)itemURL completion:(void (^)(NSError *_Nullable))completion;
- (nullable NSData *)tagDataForItemWithURL:(NSURL *)itemURL;
- (void)setTagData:(nullable NSData *)tagData forItemWithURL:(NSURL *)itemURL completion:(void (^)(NSError *_Nullable))completion;
@property (class, readonly, getter=isExtensionEnabled) BOOL extensionEnabled;
+ (void)showExtensionManagementInterface;
@end

@interface FIFinderSync : NSObject <FIFinderSync>
@end

#pragma clang assume_nonnull end
#endif
