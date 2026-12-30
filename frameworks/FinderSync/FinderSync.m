/* Finder extensions, with no Finder to run them (see the header). */
#import <FinderSync/FinderSync.h>

@implementation FIFinderSyncController
@synthesize directoryURLs = _directories;
+ (instancetype)defaultController {
    static FIFinderSyncController *controller;
    static dispatch_once_t once;
    dispatch_once(&once, ^{ controller = [self new]; });
    return controller;
}
- (NSSet<NSURL *> *)directoryURLs { return _directories ?: [NSSet set]; }
- (void)setDirectoryURLs:(NSSet<NSURL *> *)directories { _directories = [directories copy]; }
/* Badges are for Finder's windows. */
- (void)setBadgeImage:(NSImage *)image label:(NSString *)label forBadgeIdentifier:(NSString *)badge {}
- (void)setBadgeIdentifier:(NSString *)badge forURL:(NSURL *)url {}
/* Both are nil but while Finder shows a menu. */
- (NSURL *)targetedURL { return nil; }
- (NSArray<NSURL *> *)selectedItemURLs { return nil; }
/* These are for the items of an extension that is in use. */
static void refuse(NSURL *url, void (^completion)(NSError *)) {
    NSError *error = [NSError errorWithDomain:NSCocoaErrorDomain code:3328 /* NSFeatureUnsupportedError */ userInfo:url ? @{NSURLErrorKey: url} : nil];
    dispatch_async(dispatch_get_global_queue(0, 0), ^{ if (completion) completion(error); });
}
- (NSDate *)lastUsedDateForItemWithURL:(NSURL *)url { return nil; }
- (void)setLastUsedDate:(NSDate *)date forItemWithURL:(NSURL *)url completion:(void (^)(NSError *))completion { refuse(url, completion); }
- (NSData *)tagDataForItemWithURL:(NSURL *)url { return nil; }
- (void)setTagData:(NSData *)data forItemWithURL:(NSURL *)url completion:(void (^)(NSError *))completion { refuse(url, completion); }
+ (BOOL)isExtensionEnabled { return NO; }
+ (void)showExtensionManagementInterface { NSLog(@"FinderSync: there is no Finder, and no settings for its extensions"); }
@end

@implementation FIFinderSync
@end
