/* What the user is doing, as a window, a view and a document hold it, and the
 * arguments a program was started with after it took its array apart. */
#import <AppKit/AppKit.h>
#include <stdio.h>
#include <stdlib.h>

#define CHECK(c) do { if (!(c)) { printf("FAIL %s:%d: %s\n", __FILE__, __LINE__, #c); exit(1); } } while (0)

@interface NSDocument : NSObject
@property (copy) NSURL *fileURL;
@property (strong) NSUserActivity *userActivity;
- (void)updateUserActivityState:(NSUserActivity *)activity;
@end

int main(int argc, char **argv) {
    @autoreleasepool {
        NSString *name = [NSString stringWithUTF8String:argv[0]];
        char *first = argv[0];
        argv[0] = NULL;
        CHECK([NSProcessInfo processInfo].arguments.count == (NSUInteger)argc && [[NSProcessInfo processInfo].arguments[0] isEqual:name]);
        argv[0] = first;

        [NSApplication sharedApplication];
        NSUserActivity *activity = [[NSUserActivity alloc] initWithActivityType:@"org.bitten.reading"];
        NSWindow *window = [[NSWindow alloc] initWithContentRect:NSMakeRect(0, 0, 100, 100) styleMask:0 backing:NSBackingStoreBuffered defer:YES];
        CHECK(!window.userActivity && !window.contentView.userActivity);
        window.userActivity = activity;
        CHECK(window.userActivity == activity && !window.contentView.userActivity);
        [window updateUserActivityState:activity];
        CHECK(!activity.userInfo.count);
        window.userActivity = nil;
        CHECK(!window.userActivity);

        CHECK(!activity.supportsContinuationStreams && !activity.eligibleForPrediction && !activity.expirationDate);
        NSDocument *document = [NSDocument new];
        document.userActivity = activity;
        CHECK(!activity.needsSave);
        document.fileURL = [NSURL fileURLWithPath:@"/tmp/a.txt"];
        CHECK(activity.needsSave);
        [document updateUserActivityState:activity];
        CHECK([activity.userInfo[NSUserActivityDocumentURLKey] isEqual:document.fileURL]);

        dispatch_semaphore_t done = dispatch_semaphore_create(0);
        __block BOOL refused = NO;
        [activity getContinuationStreamsWithCompletionHandler:^(NSInputStream *in, NSOutputStream *out, NSError *error) {
            refused = !in && !out && [error.domain isEqual:NSCocoaErrorDomain] && error.code == NSUserActivityConnectionUnavailableError;
            dispatch_semaphore_signal(done);
        }];
        CHECK(!dispatch_semaphore_wait(done, dispatch_time(DISPATCH_TIME_NOW, 5 * NSEC_PER_SEC)) && refused);
        [NSUserActivity deleteAllSavedUserActivitiesWithCompletionHandler:^{ dispatch_semaphore_signal(done); }];
        CHECK(!dispatch_semaphore_wait(done, dispatch_time(DISPATCH_TIME_NOW, 5 * NSEC_PER_SEC)));
        [activity invalidate];
        [activity becomeCurrent];
        puts("user activity ok");
    }
    return 0;
}
