/* What programs set web views up with is kept, starts as on macOS, and is
 * found by the names programs set by key. */
#import <WebKit/WebKit.h>
#include <stdio.h>
#include <stdlib.h>

#define CHECK(...) do { if (!(__VA_ARGS__)) { printf("FAIL %s:%d: %s\n", __FILE__, __LINE__, #__VA_ARGS__); exit(1); } } while (0)

static void spin(BOOL (^done)(void)) {
    for (int i = 0; i < 300 && !done(); i++) [NSRunLoop.currentRunLoop runUntilDate:[NSDate dateWithTimeIntervalSinceNow:0.01]];
    CHECK(done());
}
static BOOL refuses(void (^block)(void)) {
    @try { block(); } @catch (NSException *e) { return [e.name isEqualToString:NSInvalidArgumentException]; }
    return NO;
}

@interface Handler : NSObject <WKScriptMessageHandler, WKHTTPCookieStoreObserver>
@property int changes;
@end
@implementation Handler
- (void)userContentController:(WKUserContentController *)c didReceiveScriptMessage:(WKScriptMessage *)m {}
- (void)cookiesDidChangeInCookieStore:(WKHTTPCookieStore *)store { self.changes++; }
@end

static NSHTTPCookie *cookie(NSString *name, NSString *domain) {
    return [NSHTTPCookie cookieWithProperties:@{NSHTTPCookieName: name, NSHTTPCookieValue: @"v", NSHTTPCookieDomain: domain, NSHTTPCookiePath: @"/"}];
}
static NSArray *kept(WKHTTPCookieStore *store) {
    __block NSArray *all = nil;
    [store getAllCookies:^(NSArray *cookies) { all = cookies; }];
    CHECK(!all); /* answered later, never at once */
    spin(^BOOL { return all != nil; });
    return all;
}

static void preferences(void) {
    WKPreferences *p = [WKPreferences new];
    CHECK(p.javaScriptEnabled && p.javaScriptCanOpenWindowsAutomatically && p.fraudulentWebsiteWarningEnabled && p.textInteractionEnabled);
    CHECK(!p.tabFocusesLinks && !p.elementFullscreenEnabled && !p.shouldPrintBackgrounds && p.inactiveSchedulingPolicy == WKInactiveSchedulingPolicySuspend);
    for (NSString *key in @[@"allowsPictureInPictureMediaPlayback", @"fullScreenEnabled", @"tabFocusesLinks", @"developerExtrasEnabled",
                            @"javaScriptCanAccessClipboard", @"DOMPasteAllowed", @"allowFileAccessFromFileURLs"])
        [p setValue:@YES forKey:key];
    CHECK(p.tabFocusesLinks && p.elementFullscreenEnabled && [[p valueForKey:@"developerExtrasEnabled"] boolValue]);
    CHECK([[p valueForKey:@"allowsPictureInPictureMediaPlayback"] boolValue]);
    p.minimumFontSize = 11;
    WKPreferences *back = [NSKeyedUnarchiver unarchivedObjectOfClass:WKPreferences.class
        fromData:[NSKeyedArchiver archivedDataWithRootObject:p requiringSecureCoding:YES error:NULL] error:NULL];
    CHECK(back.minimumFontSize == 11 && back.tabFocusesLinks && back.javaScriptEnabled && !back.shouldPrintBackgrounds);
}

static void configuration(void) {
    WKWebViewConfiguration *c = [WKWebViewConfiguration new];
    CHECK(!c.suppressesIncrementalRendering && c.allowsAirPlayForMediaPlayback && c.upgradeKnownHostsToHTTPS && c.processPool);
    CHECK(c.mediaTypesRequiringUserActionForPlayback == WKAudiovisualMediaTypeNone && c.defaultWebpagePreferences.allowsContentJavaScript);
    c.suppressesIncrementalRendering = YES;
    c.mediaTypesRequiringUserActionForPlayback = WKAudiovisualMediaTypeAll;
    c.defaultWebpagePreferences.allowsContentJavaScript = NO;
    [c setValue:@NO forKey:@"drawsBackground"];
    WKWebViewConfiguration *copy = [c copy];
    CHECK(copy.suppressesIncrementalRendering && copy.mediaTypesRequiringUserActionForPlayback == WKAudiovisualMediaTypeAll);
    CHECK(copy.processPool == c.processPool && copy.preferences == c.preferences && copy.userContentController == c.userContentController);
    CHECK(copy.defaultWebpagePreferences != c.defaultWebpagePreferences && !copy.defaultWebpagePreferences.allowsContentJavaScript);
    c.defaultWebpagePreferences = nil;
    CHECK(c.defaultWebpagePreferences.allowsContentJavaScript);
    copy.suppressesIncrementalRendering = NO;
    CHECK(c.suppressesIncrementalRendering);

    CHECK([WKWebView handlesURLScheme:@"HTTPS"] && ![WKWebView handlesURLScheme:@"tauri"]);
    CHECK(refuses(^{ [(id)c setURLSchemeHandler:[NSObject new] forURLScheme:@"http"]; }));

    WKWebView *view = [[WKWebView alloc] initWithFrame:NSMakeRect(0, 0, 300, 100) configuration:c];
    CHECK(view.magnification == 1 && view.pageZoom == 1 && ![[view valueForKey:@"drawsBackground"] boolValue] && !view.inspectable);
    [view loadHTMLString:@"<title>T</title><p>One fish two Fish</p>" baseURL:[NSURL URLWithString:@"https://a.example/"]];
    CHECK(view.hasOnlySecureContent && [view.backForwardList.currentItem.title isEqual:@"T"] && !view.backForwardList.backItem);

    __block int found = -1;
    void (^find)(NSString *, WKFindConfiguration *) = ^(NSString *what, WKFindConfiguration *how) {
        found = -1;
        [view findString:what withConfiguration:how completionHandler:^(WKFindResult *r) { found = r.matchFound; }];
        spin(^BOOL { return found >= 0; });
    };
    WKFindConfiguration *once = [WKFindConfiguration new];
    CHECK(once.wraps);
    once.wraps = NO;
    find(@"fish", once); CHECK(found == 1);
    find(@"fish", once); CHECK(found == 1);
    find(@"fish", once); CHECK(found == 0);
    find(@"fish", nil); CHECK(found == 1);
    find(@"bird", nil); CHECK(found == 0);

    __block NSImage *image = nil;
    WKSnapshotConfiguration *shot = [WKSnapshotConfiguration new];
    shot.snapshotWidth = @150;
    [view takeSnapshotWithConfiguration:shot completionHandler:^(NSImage *i, NSError *e) { image = i; }];
    spin(^BOOL { return image != nil; });
    CHECK(NSEqualSizes(image.size, NSMakeSize(150, 50)));
}

static void handlers(void) {
    WKUserContentController *c = [WKUserContentController new];
    Handler *h = [Handler new];
    [c addScriptMessageHandler:h name:@"ipc"];
    CHECK(refuses(^{ [c addScriptMessageHandler:h name:@"ipc"]; }));
    CHECK(refuses(^{ [c addScriptMessageHandler:h contentWorld:WKContentWorld.pageWorld name:@"ipc"]; }));
    [c addScriptMessageHandler:h contentWorld:WKContentWorld.defaultClientWorld name:@"ipc"];
    [c removeScriptMessageHandlerForName:@"ipc"];
    [c addScriptMessageHandler:h name:@"ipc"];
    CHECK(refuses(^{ [c addScriptMessageHandler:h contentWorld:WKContentWorld.defaultClientWorld name:@"ipc"]; }));
    [c removeAllScriptMessageHandlers];
    [c addScriptMessageHandler:h contentWorld:WKContentWorld.defaultClientWorld name:@"ipc"];
}

static void stores(void) {
    NSUUID *id1 = [NSUUID UUID];
    WKWebsiteDataStore *store = [WKWebsiteDataStore dataStoreForIdentifier:id1];
    CHECK(store.persistent && [store.identifier isEqual:id1] && [WKWebsiteDataStore dataStoreForIdentifier:id1] == store);
    CHECK(!WKWebsiteDataStore.defaultDataStore.identifier && [WKWebsiteDataStore.allWebsiteDataTypes containsObject:WKWebsiteDataTypeLocalStorage]);
    WKHTTPCookieStore *cookies = store.httpCookieStore;
    Handler *watcher = [Handler new];
    [cookies addObserver:watcher];
    __block int done = 0;
    [cookies setCookie:cookie(@"a", @".one.example") completionHandler:^{ done++; }];
    [cookies setCookie:cookie(@"a", @".one.example") completionHandler:nil]; /* takes the first's place */
    [cookies setCookie:cookie(@"b", @"two.example") completionHandler:^{ done++; }];
    spin(^BOOL { return done == 2; });
    CHECK(kept(cookies).count == 2 && watcher.changes == 3 && kept(WKWebsiteDataStore.nonPersistentDataStore.httpCookieStore).count == 0);

    __block NSArray<WKWebsiteDataRecord *> *records = nil;
    [store fetchDataRecordsOfTypes:WKWebsiteDataStore.allWebsiteDataTypes completionHandler:^(NSArray *r) { records = r; }];
    spin(^BOOL { return records != nil; });
    CHECK(records.count == 2);
    WKWebsiteDataRecord *one = [records[0].displayName isEqual:@"one.example"] ? records[0] : records[1];
    CHECK([one.displayName isEqual:@"one.example"] && [one.dataTypes containsObject:WKWebsiteDataTypeCookies]);
    [store removeDataOfTypes:one.dataTypes forDataRecords:@[one] completionHandler:^{ done++; }];
    spin(^BOOL { return done == 3; });
    CHECK(kept(cookies).count == 1 && [[kept(cookies)[0] name] isEqual:@"b"]);
    [cookies deleteCookie:cookie(@"b", @"two.example") completionHandler:^{ done++; }];
    spin(^BOOL { return done == 4; });
    CHECK(kept(cookies).count == 0);

    __block NSError *failed = nil;
    [WKWebsiteDataStore removeDataStoreForIdentifier:id1 completionHandler:^(NSError *e) { failed = e; done++; }];
    spin(^BOOL { return done == 5; });
    CHECK(!failed && [WKWebsiteDataStore dataStoreForIdentifier:id1] != store);
}

int main(void) {
    @autoreleasepool {
        preferences();
        configuration();
        handlers();
        stores();
    }
    puts("webkit_settings ok");
    return 0;
}
