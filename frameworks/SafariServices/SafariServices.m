/* SafariServices where there is no Safari: it has no windows, and no
 * extension in it can be found. The handler is what an extension derives its
 * own from, so its methods do what one that overrides nothing does. */
#import <SafariServices/SafariServices.h>

NSErrorDomain const SFErrorDomain = @"SFErrorDomain";

static void answer(void (^handler)(id), id with) {
    if (handler) dispatch_async(dispatch_get_main_queue(), ^{ handler(with); });
}
static NSError *no_extension(void) { return [NSError errorWithDomain:SFErrorDomain code:SFErrorNoExtensionFound userInfo:nil]; }

@implementation SFSafariApplication
+ (void)getActiveWindowWithCompletionHandler:(void (^)(id))handler { answer(handler, nil); }
+ (void)getAllWindowsWithCompletionHandler:(void (^)(NSArray *))handler { answer(handler, @[]); }
+ (void)openWindowWithURL:(NSURL *)url completionHandler:(void (^)(id))handler { answer(handler, nil); }
+ (void)setToolbarItemsNeedUpdate {}
+ (void)showPreferencesForExtensionWithIdentifier:(NSString *)identifier completionHandler:(void (^)(NSError *))handler {
    answer(handler, no_extension());
}
+ (void)dispatchMessageWithName:(NSString *)name toExtensionWithIdentifier:(NSString *)identifier userInfo:(NSDictionary *)info
              completionHandler:(void (^)(NSError *))handler {
    answer(handler, no_extension());
}
@end

@implementation SFSafariExtensionHandler
- (void)messageReceivedWithName:(NSString *)name fromPage:(id)page userInfo:(NSDictionary *)info {}
- (void)messageReceivedFromContainingAppWithName:(NSString *)name userInfo:(NSDictionary *)info {}
- (void)toolbarItemClickedInWindow:(id)window {}
- (void)validateToolbarItemInWindow:(id)window validationHandler:(void (^)(BOOL, NSString *))handler { handler(YES, @""); }
- (void)contextMenuItemSelectedWithCommand:(NSString *)command inPage:(id)page userInfo:(NSDictionary *)info {}
- (void)validateContextMenuItemWithCommand:(NSString *)command inPage:(id)page userInfo:(NSDictionary *)info
                         validationHandler:(void (^)(BOOL, NSString *))handler {
    handler(NO, nil);
}
@end
