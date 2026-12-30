/* A Finder extension's controller, where no Finder runs the extension. */
#import <FinderSync/FinderSync.h>
#include <stdio.h>
#include <stdlib.h>

#define CHECK(...) do { if (!(__VA_ARGS__)) { printf("FAIL %s:%d: %s\n", __FILE__, __LINE__, #__VA_ARGS__); exit(1); } } while (0)

@interface Extension : FIFinderSync
@end
@implementation Extension
- (NSMenu *)menuForMenuKind:(FIMenuKind)kind { return [[NSMenu alloc] initWithTitle:@""]; }
@end

int main(void) {
    @autoreleasepool {
        FIFinderSyncController *c = FIFinderSyncController.defaultController;
        CHECK(c && c == FIFinderSyncController.defaultController && !FIFinderSyncController.extensionEnabled);
        CHECK(c.directoryURLs.count == 0 && !c.targetedURL && !c.selectedItemURLs);
        NSSet *folders = [NSSet setWithObject:[NSURL fileURLWithPath:@"/"]];
        c.directoryURLs = folders;
        CHECK([c.directoryURLs isEqual:folders]);
        [c setBadgeImage:[[NSImage alloc] initWithSize:NSMakeSize(8, 8)] label:@"new" forBadgeIdentifier:@"n"];
        [c setBadgeIdentifier:@"n" forURL:[NSURL fileURLWithPath:@"/tmp"]];
        __block NSError *refused = nil;
        dispatch_semaphore_t done = dispatch_semaphore_create(0);
        [c setTagData:[NSData data] forItemWithURL:[NSURL fileURLWithPath:@"/tmp"] completion:^(NSError *e) { refused = e; dispatch_semaphore_signal(done); }];
        CHECK(!dispatch_semaphore_wait(done, dispatch_time(DISPATCH_TIME_NOW, 5 * NSEC_PER_SEC)) && refused);
        CHECK([[Extension new] conformsToProtocol:@protocol(FIFinderSync)]);
    }
    puts("finder_sync ok");
    return 0;
}
