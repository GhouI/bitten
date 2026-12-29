// WebKit without an engine: HTML to text, navigation delegates, content
// rule lists, user scripts, the legacy WebView, and drawing.
#import <WebKit/WebKit.h>
#include <stdio.h>
#include <stdlib.h>
#include <unistd.h>

#define CHECK(c) do { if (!(c)) { printf("FAIL %s:%d: %s\n", __FILE__, __LINE__, #c); exit(1); } } while (0)

static BOOL spin(BOOL (^done)(void)) {
    for (int i = 0; i < 300 && !done(); i++)
        [[NSRunLoop currentRunLoop] runUntilDate:[NSDate dateWithTimeIntervalSinceNow:0.01]];
    return done();
}

@interface Nav : NSObject <WKNavigationDelegate>
@property int finished, failed;
@end
@implementation Nav
- (void)webView:(WKWebView *)w didFinishNavigation:(WKNavigation *)n { self.finished++; }
- (void)webView:(WKWebView *)w didFailProvisionalNavigation:(WKNavigation *)n withError:(NSError *)e { self.failed++; }
@end

@interface Legacy : NSObject
@property int loaded;
@end
@implementation Legacy
- (void)webView:(WebView *)v didFinishLoadForFrame:(WebFrame *)f {
    if (!f.parentFrame) self.loaded++;
}
@end

static int ink_of(NSView *view) {
    int w = (int)view.bounds.size.width, h = (int)view.bounds.size.height, ink = 0;
    uint8_t *px = calloc((size_t)(w * h), 4);
    CGColorSpaceRef rgb = CGColorSpaceCreateDeviceRGB();
    CGContextRef cg = CGBitmapContextCreate(px, (size_t)w, (size_t)h, 8, (size_t)w * 4, rgb, kCGImageAlphaPremultipliedLast);
    CGContextTranslateCTM(cg, 0, h);
    CGContextScaleCTM(cg, 1, -1);
    [NSGraphicsContext setCurrentContext:[NSGraphicsContext graphicsContextWithCGContext:cg flipped:YES]];
    [view drawRect:view.bounds];
    for (int i = 0; i < w * h; i++) if (px[i * 4] < 128) ink++;
    CGContextRelease(cg);
    CGColorSpaceRelease(rgb);
    free(px);
    return ink;
}

int main(void) {
    @autoreleasepool {
        WKWebViewConfiguration *config = [WKWebViewConfiguration new];
        WKUserScript *script = [[WKUserScript alloc] initWithSource:@"document.body.style.color='red'"
                                                      injectionTime:WKUserScriptInjectionTimeAtDocumentEnd
                                                   forMainFrameOnly:YES];
        [config.userContentController addUserScript:script];
        CHECK(config.userContentController.userScripts.count == 1);
        __block WKContentRuleList *rules = nil;
        __block NSError *ruleError = nil;
        [[WKContentRuleListStore defaultStore] compileContentRuleListForIdentifier:@"block"
            encodedContentRuleList:@"[{\"trigger\":{\"url-filter\":\".*\"},\"action\":{\"type\":\"block\"}}]"
            completionHandler:^(WKContentRuleList *l, NSError *e) { rules = l; }];
        [[WKContentRuleListStore defaultStore] compileContentRuleListForIdentifier:@"bad" encodedContentRuleList:@"{"
            completionHandler:^(WKContentRuleList *l, NSError *e) { ruleError = e; }];
        CHECK(spin(^{ return (BOOL)(rules != nil && ruleError != nil); }));
        CHECK([rules.identifier isEqualToString:@"block"]);
        [config.userContentController addContentRuleList:rules];

        WKWebView *web = [[WKWebView alloc] initWithFrame:NSMakeRect(0, 0, 300, 200) configuration:config];
        Nav *nav = [Nav new];
        web.navigationDelegate = nav;
        [web setValue:@NO forKey:@"drawsBackground"];
        [web loadHTMLString:@"<html><head><title>Release &amp; notes</title><style>p{}</style></head>"
                             "<body><h1>Version 2</h1><p>Fixed   a <b>crash</b> &lt;sometimes&gt;.</p>"
                             "<ul><li>One</li><li>Two&#33;</li></ul><script>alert(1)</script></body></html>"
                    baseURL:nil];
        CHECK([web._bn_text isEqualToString:@"Version 2\nFixed a crash <sometimes>.\n• One\n• Two!"]);
        CHECK([web.title isEqualToString:@"Release & notes"]);
        CHECK(spin(^{ return (BOOL)(nav.finished == 1); }));
        WKWebView *list = [WKWebView new];
        [list loadHTMLString:@"<ul><li>\n <p>First</p>\n<p>more</p></li><li><div><p>Second</p></div></li></ul>" baseURL:nil];
        CHECK([list._bn_text isEqualToString:@"• First\nmore\n• Second"]);
        __block NSError *jsError = nil;
        [web evaluateJavaScript:@"1+1" completionHandler:^(id r, NSError *e) { jsError = e; }];
        CHECK(spin(^{ return (BOOL)(jsError != nil); }));
        NSString *path = [NSString stringWithFormat:@"/tmp/bitten-webkit-%d.html", getpid()];
        [@"<p>From a file</p>" writeToFile:path atomically:YES encoding:NSUTF8StringEncoding error:NULL];
        [web loadFileURL:[NSURL fileURLWithPath:path] allowingReadAccessToURL:[NSURL fileURLWithPath:@"/tmp"]];
        CHECK([web._bn_text isEqualToString:@"From a file"]);
        CHECK(spin(^{ return (BOOL)(nav.finished == 2); }));
        [web loadFileURL:[NSURL fileURLWithPath:@"/nonexistent.html"] allowingReadAccessToURL:[NSURL fileURLWithPath:@"/"]];
        CHECK(spin(^{ return (BOOL)(nav.failed == 1); }));

        /* Drawing: text reaches the bitmap. */
        [web loadHTMLString:@"<p>Ink ink ink ink</p>" baseURL:nil];
        uint8_t *px = calloc(300 * 200, 4);
        CGColorSpaceRef rgb = CGColorSpaceCreateDeviceRGB();
        CGContextRef cg = CGBitmapContextCreate(px, 300, 200, 8, 300 * 4, rgb, kCGImageAlphaPremultipliedLast);
        CGContextTranslateCTM(cg, 0, 200);
        CGContextScaleCTM(cg, 1, -1);
        [NSGraphicsContext setCurrentContext:[NSGraphicsContext graphicsContextWithCGContext:cg flipped:YES]];
        [web drawRect:web.bounds];
        int ink = 0;
        for (int i = 0; i < 300 * 200; i++) if (px[i * 4 + 3] > 100) ink++;
        CHECK(ink > 30);

        /* the legacy WebView */
        WebView *old = [[WebView alloc] initWithFrame:NSMakeRect(0, 0, 100, 100) frameName:nil groupName:nil];
        Legacy *legacy = [Legacy new];
        old.frameLoadDelegate = legacy;
        WebPreferences *prefs = [[WebPreferences alloc] initWithIdentifier:@"x"];
        prefs.javaScriptEnabled = NO;
        prefs.plugInsEnabled = NO;
        old.preferences = prefs;
        CHECK(!old.preferences.isJavaScriptEnabled);
        [old.mainFrame loadHTMLString:@"<div>Hello<br>there</div>" baseURL:nil];
        CHECK([old._bn_text isEqualToString:@"Hello\nthere"]);
        CHECK(spin(^{ return (BOOL)(legacy.loaded == 1); }));
        [old stopLoading:nil];

        /* pages that come as data */
        NSURL *site = [NSURL URLWithString:@"https://example.org/"];
        [old.mainFrame loadData:[@"<p>Caf\u00e9 &amp; <b>notes</b></p>" dataUsingEncoding:NSUTF8StringEncoding] MIMEType:@"text/html"
               textEncodingName:@"utf-8" baseURL:site];
        CHECK([old._bn_text isEqualToString:@"Caf\u00e9 & notes"]);
        CHECK(spin(^{ return (BOOL)(legacy.loaded == 2); }));
        NSData *latin = [NSData dataWithBytes:"<i>Caf\xe9</i>" length:11];
        [old.mainFrame loadData:latin MIMEType:nil textEncodingName:@"iso-8859-1" baseURL:nil];
        CHECK([old._bn_text isEqualToString:@"Caf\u00e9"]);
        [old.mainFrame loadData:[@"a < b & <i>c" dataUsingEncoding:NSUTF8StringEncoding] MIMEType:@"text/plain" textEncodingName:nil baseURL:nil];
        CHECK([old._bn_text isEqualToString:@"a < b & <i>c"]);
        [web loadData:latin MIMEType:@"text/html" characterEncodingName:@"iso-8859-1" baseURL:site];
        CHECK([web._bn_text isEqualToString:@"Caf\u00e9"]);

        /* preferences, shared by identifier */
        WebPreferences *standard = WebPreferences.standardPreferences;
        CHECK(!standard.identifier && [[WebPreferences alloc] initWithIdentifier:nil] == standard);
        CHECK([standard.standardFontFamily isEqualToString:@"Times"] && standard.defaultFontSize == 16);
        WebView *notes = [[WebView alloc] initWithFrame:NSMakeRect(0, 0, 200, 100)];
        CHECK(notes.preferences == standard && !notes.preferencesIdentifier);
        notes.preferencesIdentifier = @"org.example.updater";
        WebPreferences *own = notes.preferences;
        CHECK(own != standard && [own.identifier isEqualToString:@"org.example.updater"]);
        CHECK([notes.preferencesIdentifier isEqualToString:@"org.example.updater"]);
        CHECK([[WebPreferences alloc] initWithIdentifier:@"org.example.updater"] == own);
        CHECK([WebPreferences new] != [WebPreferences new]);
        old.preferencesIdentifier = @"org.example.updater";
        CHECK(old.preferences == own);
        own.javaEnabled = YES;
        CHECK(!own.isJavaEnabled);
        CHECK(standard.autosaves && !own.autosaves);
        CHECK(own.loadsImagesAutomatically && own.allowsAnimatedImages && own.allowsAnimatedImageLooping);
        CHECK(!own.userStyleSheetEnabled && !own.userStyleSheetLocation);
        own.autosaves = own.userStyleSheetEnabled = YES;
        own.loadsImagesAutomatically = own.allowsAnimatedImages = own.allowsAnimatedImageLooping = NO;
        own.userStyleSheetLocation = [NSURL fileURLWithPath:@"/tmp/style.css"];
        CHECK(own.autosaves && own.userStyleSheetEnabled && [own.userStyleSheetLocation.path isEqualToString:@"/tmp/style.css"]);
        CHECK(!own.loadsImagesAutomatically && !own.allowsAnimatedImages && !own.allowsAnimatedImageLooping);
        CHECK(standard.loadsImagesAutomatically && !standard.userStyleSheetEnabled);
        [notes.mainFrame loadHTMLString:@"<p>Ink ink</p>" baseURL:nil];
        int plain = ink_of(notes);
        own.standardFontFamily = @"-apple-system-font";
        own.defaultFontSize = 40;
        CHECK([own.standardFontFamily isEqualToString:@"-apple-system-font"] && own.defaultFontSize == 40);
        CHECK(standard.defaultFontSize == 16);
        CHECK(plain > 30 && ink_of(notes) > 2 * plain);
        notes.preferencesIdentifier = nil;
        CHECK(notes.preferences == standard && ink_of(notes) == plain);

        /* the types a WebView takes for HTML */
        NSArray<NSString *> *types = WebView.MIMETypesShownAsHTML;
        for (NSString *type in @[@"text/html", @"text/plain", @"text/xml", @"application/xhtml+xml", @"application/xml",
                                 @"application/json", @"text/javascript", @"image/svg+xml"])
            CHECK([types containsObject:type] && [WebView canShowMIMETypeAsHTML:type]);
        CHECK([NSSet setWithArray:types].count == types.count);
        CHECK(![types containsObject:@"image/png"] && ![types containsObject:@"application/pdf"]);
        CHECK([WebView canShowMIMETypeAsHTML:@"text/x-unheard-of"]);
        CHECK(![WebView canShowMIMETypeAsHTML:@"application/pdf"] && ![WebView canShowMIMETypeAsHTML:@"image/png"]);
        CHECK(![WebView canShowMIMETypeAsHTML:@"text"] && ![WebView canShowMIMETypeAsHTML:@""]);
        CHECK(![WebView canShowMIMETypeAsHTML:nil]);
        /* a program adds its own to the built-in ones, */
        NSMutableArray *more = [[types arrayByAddingObject:@"application/x-notes"] mutableCopy];
        CHECK(![WebView canShowMIMETypeAsHTML:@"application/x-notes"]);
        WebView.MIMETypesShownAsHTML = more;
        [more addObject:@"application/x-later"];
        CHECK([WebView.MIMETypesShownAsHTML containsObject:@"application/x-notes"]);
        CHECK(WebView.MIMETypesShownAsHTML.count == types.count + 1);
        CHECK([WebView canShowMIMETypeAsHTML:@"application/x-notes"] && [WebView canShowMIMETypeAsHTML:@"text/html"]);
        /* or replaces them */
        WebView.MIMETypesShownAsHTML = @[@"text/html", @"application/x-notes", @"text/html"];
        CHECK(WebView.MIMETypesShownAsHTML.count == 2);
        CHECK([WebView.MIMETypesShownAsHTML containsObject:@"text/html"]);
        CHECK([WebView.MIMETypesShownAsHTML containsObject:@"application/x-notes"]);
        CHECK(![WebView canShowMIMETypeAsHTML:@"text/plain"] && ![WebView canShowMIMETypeAsHTML:@"application/xml"]);
        WebView.MIMETypesShownAsHTML = types;
        CHECK([[NSSet setWithArray:WebView.MIMETypesShownAsHTML] isEqualToSet:[NSSet setWithArray:types]]);

        CHECK(WKContentWorld.pageWorld == WKContentWorld.pageWorld && WKContentWorld.pageWorld != WKContentWorld.defaultClientWorld);
        CHECK(!WKContentWorld.pageWorld.name && [WKContentWorld worldWithName:@"mine"] == [WKContentWorld worldWithName:@"mine"]);
        CHECK([[WKContentWorld worldWithName:@"mine"].name isEqualToString:@"mine"]);
        CHECK(config.websiteDataStore == WKWebsiteDataStore.defaultDataStore && config.websiteDataStore.persistent);
        config.websiteDataStore = WKWebsiteDataStore.nonPersistentDataStore;
        CHECK(!config.websiteDataStore.persistent && ((WKWebViewConfiguration *)[config copy]).websiteDataStore == config.websiteDataStore);
        __block NSArray *kept = nil;
        [config.websiteDataStore fetchDataRecordsOfTypes:WKWebsiteDataStore.allWebsiteDataTypes completionHandler:^(NSArray *records) { kept = records; }];
        CHECK(!kept && spin(^{ return (BOOL)(kept != nil); }) && kept.count == 0);
    }
    printf("webkit ok\n");
    return 0;
}
