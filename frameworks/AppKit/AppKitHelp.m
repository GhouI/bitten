/* NSHelpManager. */
#import <AppKit/AppKit.h>

/* There is no help viewer: anchors and books are accepted and not shown. */
@interface NSHelpManager : NSObject
@end

@implementation NSHelpManager
+ (NSHelpManager *)sharedHelpManager {
    static NSHelpManager *m;
    static dispatch_once_t once;
    dispatch_once(&once, ^{ m = [NSHelpManager new]; });
    return m;
}
- (void)openHelpAnchor:(NSString *)anchor inBook:(NSString *)book {}
- (void)findString:(NSString *)query inBook:(NSString *)book {}
- (BOOL)registerBooksInBundle:(NSBundle *)bundle { return NO; }
@end
