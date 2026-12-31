// NSMetadataQuery: finding files by what is known of them, and hearing of changes.
#import <Foundation/Foundation.h>
#include <stdio.h>
#include <stdlib.h>
#include <unistd.h>

#define CHECK(...) do { if (!(__VA_ARGS__)) { printf("FAIL %s:%d: %s\n", __FILE__, __LINE__, #__VA_ARGS__); exit(1); } } while (0)

static NSString *root;
static void put(NSString *name, NSString *text) {
    NSString *path = [root stringByAppendingPathComponent:name];
    [[NSFileManager defaultManager] createDirectoryAtPath:path.stringByDeletingLastPathComponent withIntermediateDirectories:YES attributes:nil error:NULL];
    CHECK([text writeToFile:path atomically:NO encoding:NSUTF8StringEncoding error:NULL]);
}
static BOOL until(BOOL (^done)(void)) {
    NSDate *end = [NSDate dateWithTimeIntervalSinceNow:20];
    while (!done() && end.timeIntervalSinceNow > 0) [[NSRunLoop currentRunLoop] runMode:NSDefaultRunLoopMode beforeDate:[NSDate dateWithTimeIntervalSinceNow:.05]];
    return done();
}
static NSMetadataQuery *query(NSString *format, ...) {
    va_list list;
    va_start(list, format);
    NSMetadataQuery *q = [NSMetadataQuery new];
    q.predicate = [NSPredicate predicateWithFormat:format arguments:list];
    va_end(list);
    q.searchScopes = @[ [NSURL fileURLWithPath:root] ];
    q.sortDescriptors = @[ [NSSortDescriptor sortDescriptorWithKey:NSMetadataItemFSNameKey ascending:YES] ];
    q.notificationBatchingInterval = .1;
    return q;
}
static NSArray *names(NSMetadataQuery *q) {
    NSMutableArray *all = [NSMutableArray array];
    for (NSUInteger i = 0; i < q.resultCount; i++) [all addObject:[q valueOfAttribute:NSMetadataItemFSNameKey forResultAtIndex:i]];
    return all;
}
static NSArray *gathered(NSMetadataQuery *q) {
    CHECK([q startQuery] && q.started && until(^{ return (BOOL)!q.gathering; }));
    return names(q);
}

@interface Names : NSObject <NSMetadataQueryDelegate>
@end
@implementation Names
- (id)metadataQuery:(NSMetadataQuery *)query replacementObjectForResultObject:(NSMetadataItem *)result {
    return [[result valueForAttribute:NSMetadataItemFSNameKey] mutableCopy];
}
- (id)metadataQuery:(NSMetadataQuery *)query replacementValueForAttribute:(NSString *)attribute value:(id)value {
    return [attribute isEqual:NSMetadataItemFSNameKey] ? [value uppercaseString] : value;
}
@end

int main(void) {
    @autoreleasepool {
        root = [NSTemporaryDirectory() stringByAppendingPathComponent:[NSString stringWithFormat:@"metadata-query-%d", getpid()]];
        put(@"b report.txt", @"1");
        put(@"deep/er/A Report.txt", @"22");
        put(@"deep/notes.md", @"3");
        put(@".hidden/report.txt", @"4");
        put(@"Thing.app/Contents/Info.plist", @"{ CFBundleIdentifier = org.example.thing; }");
        put(@"Thing.app/Contents/report.txt", @"5");

        // By name, without what is hidden or inside a package.
        NSMetadataQuery *q = query(@"%K CONTAINS[cd] %@", NSMetadataItemFSNameKey, @"report");
        __block int began = 0, ended = 0;
        id one = [[NSNotificationCenter defaultCenter] addObserverForName:NSMetadataQueryDidStartGatheringNotification object:q queue:nil usingBlock:^(NSNotification *n) { began++; }];
        id two = [[NSNotificationCenter defaultCenter] addObserverForName:NSMetadataQueryDidFinishGatheringNotification object:q queue:nil usingBlock:^(NSNotification *n) {
            CHECK(began == ended + 1 && NSThread.isMainThread && !q.gathering);
            ended++;
        }];
        CHECK(!q.started && [gathered(q) isEqual:@[ @"A Report.txt", @"b report.txt" ]] && began == 1 && ended == 1);
        CHECK(![q startQuery] && !q.stopped);
        NSMetadataItem *first = q.results[0];
        CHECK([[first valueForAttribute:NSMetadataItemPathKey] isEqual:[root stringByAppendingPathComponent:@"deep/er/A Report.txt"]]);
        CHECK([[first valueForAttribute:NSMetadataItemFSSizeKey] isEqual:@2] && [q indexOfResult:first] == 0 && [q resultAtIndex:0] == first);
        CHECK([[[first valueForAttribute:NSMetadataItemURLKey] path] isEqual:[first valueForAttribute:NSMetadataItemPathKey]]);
        [q stopQuery];
        CHECK(q.stopped && q.resultCount == 2);
        CHECK([gathered(q) count] == 2 && ended == 2); // again from the start
        [q stopQuery];
        [[NSNotificationCenter defaultCenter] removeObserver:one];
        [[NSNotificationCenter defaultCenter] removeObserver:two];
        CHECK(![[NSMetadataQuery new] startQuery]);

        // By kind and by bundle.
        q = query(@"%K == 'com.apple.application-bundle'", NSMetadataItemContentTypeTreeKey);
        q.predicate = [NSPredicate predicateWithFormat:@"ANY %K == 'public.item' AND %K == 'org.example.thing'", NSMetadataItemContentTypeTreeKey, NSMetadataItemCFBundleIdentifierKey];
        CHECK([gathered(q) isEqual:@[ @"Thing.app" ]]);
        [q stopQuery];
        // An attribute that no file here has, and one of another kind than what it is compared with.
        CHECK(gathered(query(@"kMDItemAlbum == 'x'")).count == 0 && gathered(query(@"kMDItemFSSize BEGINSWITH 'x'")).count == 0);

        // Value lists, groups and the items to look at.
        q = query(@"%K LIKE '*.*'", NSMetadataItemFSNameKey);
        q.valueListAttributes = @[ NSMetadataItemFSSizeKey ];
        q.groupingAttributes = @[ NSMetadataItemContentTypeKey, NSMetadataItemFSSizeKey ];
        q.searchItems = @[ [NSURL fileURLWithPath:[root stringByAppendingPathComponent:@"b report.txt"]], first,
                           [[NSMetadataItem alloc] initWithURL:[NSURL fileURLWithPath:[root stringByAppendingPathComponent:@"deep/notes.md"]]] ];
        CHECK([gathered(q) isEqual:@[ @"A Report.txt", @"b report.txt", @"notes.md" ]]);
        NSArray<NSMetadataQueryAttributeValueTuple *> *sizes = q.valueLists[NSMetadataItemFSSizeKey];
        CHECK(sizes.count == 2 && [sizes[0].value isEqual:@2] && sizes[0].count == 1 && [sizes[1].value isEqual:@1] && sizes[1].count == 2);
        NSArray<NSMetadataQueryResultGroup *> *groups = q.groupedResults;
        CHECK(groups.count == 2 && [groups[0].value isEqual:@"public.plain-text"] && groups[0].resultCount == 2 && [groups[0].attribute isEqual:NSMetadataItemContentTypeKey]);
        CHECK(groups[0].subgroups.count == 2 && [groups[0].subgroups[1].value isEqual:@1] && [groups[0].subgroups[1] resultAtIndex:0] == [q resultAtIndex:1]);
        CHECK(groups[0].subgroups[1].subgroups == nil);
        [q stopQuery];

        // A delegate's own objects, which stay the same ones.
        Names *delegate = [Names new];
        q = query(@"%K ENDSWITH '.md'", NSMetadataItemFSNameKey);
        q.delegate = delegate;
        CHECK([gathered(q) isEqual:@[ @"NOTES.MD" ]] && [q.results isEqual:@[ @"notes.md" ]] && q.results[0] == [q resultAtIndex:0]);
        [q stopQuery];

        // Changes after the gathering: a file added, changed and removed, and a folder taken away.
        q = query(@"%K CONTAINS[c] 'report'", NSMetadataItemFSNameKey);
        __block NSMutableArray *added = [NSMutableArray array], *changed = [NSMutableArray array], *removed = [NSMutableArray array];
        id updates = [[NSNotificationCenter defaultCenter] addObserverForName:NSMetadataQueryDidUpdateNotification object:q queue:nil usingBlock:^(NSNotification *n) {
            [added addObjectsFromArray:n.userInfo[NSMetadataQueryUpdateAddedItemsKey]];
            [changed addObjectsFromArray:n.userInfo[NSMetadataQueryUpdateChangedItemsKey]];
            [removed addObjectsFromArray:n.userInfo[NSMetadataQueryUpdateRemovedItemsKey]];
        }];
        CHECK(gathered(q).count == 2);
        put(@"new/c report.txt", @"6");
        put(@"new/other.txt", @"7");
        put(@"new/.hidden report.txt", @"8");
        CHECK(until(^{ return (BOOL)(added.count > 0); }) && [names(q) isEqual:@[ @"A Report.txt", @"b report.txt", @"c report.txt" ]]);
        put(@"b report.txt", @"longer");
        CHECK(until(^{ return (BOOL)[[changed valueForKey:NSMetadataItemFSNameKey] containsObject:@"b report.txt"]; }) && q.resultCount == 3);
        [q disableUpdates];
        CHECK([[NSFileManager defaultManager] removeItemAtPath:[root stringByAppendingPathComponent:@"b report.txt"] error:NULL]);
        CHECK(rename([root stringByAppendingPathComponent:@"new"].UTF8String, [root stringByAppendingPathComponent:@".new"].UTF8String) == 0);
        NSDate *wait = [NSDate dateWithTimeIntervalSinceNow:.6];
        until(^{ return (BOOL)(wait.timeIntervalSinceNow < 0); });
        CHECK(q.resultCount == 3 && !removed.count);
        [q enableUpdates];
        CHECK(until(^{ return (BOOL)(removed.count == 2); }) && [names(q) isEqual:@[ @"A Report.txt" ]]);
        [q stopQuery];
        put(@"d report.txt", @"9");
        wait = [NSDate dateWithTimeIntervalSinceNow:.4];
        until(^{ return (BOOL)(wait.timeIntervalSinceNow < 0); });
        CHECK(q.resultCount == 1);
        [[NSNotificationCenter defaultCenter] removeObserver:updates];

        // On another thread's run loop, which has nothing else to wait for.
        __block NSArray *found = nil;
        NSThread *thread = [[NSThread alloc] initWithBlock:^{
            NSMetadataQuery *q = query(@"%K CONTAINS[c] 'report'", NSMetadataItemFSNameKey);
            NSThread *here = NSThread.currentThread;
            id end = [[NSNotificationCenter defaultCenter] addObserverForName:NSMetadataQueryDidFinishGatheringNotification object:q queue:nil usingBlock:^(NSNotification *n) {
                CHECK(NSThread.currentThread == here);
                [q disableUpdates];
                [q stopQuery];
                CFRunLoopStop(CFRunLoopGetCurrent());
            }];
            CHECK([q startQuery]);
            CFRunLoopRun();
            [[NSNotificationCenter defaultCenter] removeObserver:end];
            found = names(q);
        }];
        [thread start];
        CHECK(until(^{ return thread.finished; }) && [found isEqual:@[ @"A Report.txt", @"d report.txt" ]]);

        // On an operation queue.
        q = query(@"%K CONTAINS[c] 'report'", NSMetadataItemFSNameKey);
        NSOperationQueue *queue = q.operationQueue = [NSOperationQueue new];
        queue.maxConcurrentOperationCount = 1;
        dispatch_semaphore_t done = dispatch_semaphore_create(0);
        id end = [[NSNotificationCenter defaultCenter] addObserverForName:NSMetadataQueryDidFinishGatheringNotification object:q queue:nil usingBlock:^(NSNotification *n) {
            CHECK(NSOperationQueue.currentQueue == queue && q.resultCount == 2);
            dispatch_semaphore_signal(done);
        }];
        [queue addOperationWithBlock:^{ CHECK([q startQuery]); }];
        CHECK(!dispatch_semaphore_wait(done, dispatch_time(DISPATCH_TIME_NOW, 20 * NSEC_PER_SEC)));
        [q stopQuery];
        [[NSNotificationCenter defaultCenter] removeObserver:end];

        // Nothing is in iCloud here, and that is an answer too.
        q = query(@"%K LIKE '*'", NSMetadataItemFSNameKey);
        q.searchScopes = @[ NSMetadataQueryUbiquitousDocumentsScope ];
        CHECK(gathered(q).count == 0);

        [[NSFileManager defaultManager] removeItemAtPath:root error:NULL];
        printf("metadata query ok\n");
    }
    return 0;
}
