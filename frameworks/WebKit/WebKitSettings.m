/* What a program sets up web views with: preferences, configurations, scripts'
 * message handlers, and what web sites keep. */
#import <WebKit/WebKit.h>
#include <dispatch/dispatch.h>

static void later(void (^block)(void)) { if (block) dispatch_async(dispatch_get_main_queue(), block); }

/* ---- preferences ---- */

/* WebKit's own names for more of them, which programs set by key. */
@interface WKPreferences ()
@property (nonatomic, setter=_setDeveloperExtrasEnabled:) BOOL _developerExtrasEnabled;
@property (nonatomic, setter=_setJavaScriptCanAccessClipboard:) BOOL _javaScriptCanAccessClipboard;
@property (nonatomic, setter=_setDOMPasteAllowed:) BOOL _domPasteAllowed;
@property (nonatomic, setter=_setAllowFileAccessFromFileURLs:) BOOL _allowFileAccessFromFileURLs;
@property (nonatomic, setter=_setLogsPageMessagesToSystemConsoleEnabled:) BOOL _logsPageMessagesToSystemConsoleEnabled;
@property (nonatomic, setter=_setAllowsPictureInPictureMediaPlayback:) BOOL _allowsPictureInPictureMediaPlayback;
@property (nonatomic, setter=_setLoadsImagesAutomatically:) BOOL _loadsImagesAutomatically;
@property (nonatomic, setter=_setHiddenPageDOMTimerThrottlingEnabled:) BOOL _hiddenPageDOMTimerThrottlingEnabled;
@property (nonatomic, setter=_setPageVisibilityBasedProcessSuppressionEnabled:) BOOL _pageVisibilityBasedProcessSuppressionEnabled;
@property (nonatomic, setter=_setMediaDevicesEnabled:) BOOL _mediaDevicesEnabled;
@property (nonatomic, setter=_setMediaCaptureRequiresSecureConnection:) BOOL _mediaCaptureRequiresSecureConnection;
@property (nonatomic, setter=_setWebAudioEnabled:) BOOL _webAudioEnabled;
@property (nonatomic, setter=_setAcceleratedCompositingEnabled:) BOOL _acceleratedCompositingEnabled;
@property (nonatomic, setter=_setShouldAllowUserInstalledFonts:) BOOL _shouldAllowUserInstalledFonts;
@end

static NSArray<NSString *> *preference_keys(void) {
    return @[@"javaScriptEnabled", @"javaScriptCanOpenWindowsAutomatically", @"plugInsEnabled", @"tabFocusesLinks", @"shouldPrintBackgrounds",
             @"minimumFontSize", @"fraudulentWebsiteWarningEnabled", @"textInteractionEnabled", @"siteSpecificQuirksModeEnabled",
             @"elementFullscreenEnabled", @"inactiveSchedulingPolicy"];
}
@implementation WKPreferences
- (instancetype)init {
    if ((self = [super init])) {
        _javaScriptEnabled = _javaScriptCanOpenWindowsAutomatically = _fraudulentWebsiteWarningEnabled = _textInteractionEnabled = YES;
        _siteSpecificQuirksModeEnabled = YES;
        __allowsPictureInPictureMediaPlayback = __loadsImagesAutomatically = __hiddenPageDOMTimerThrottlingEnabled = YES;
        __pageVisibilityBasedProcessSuppressionEnabled = __mediaDevicesEnabled = __mediaCaptureRequiresSecureConnection = YES;
        __webAudioEnabled = __acceleratedCompositingEnabled = __shouldAllowUserInstalledFonts = YES;
    }
    return self;
}
/* Java went out of WebKit; the switch stays off. */
- (BOOL)javaEnabled { return NO; }
- (void)setJavaEnabled:(BOOL)enabled {}
/* its name before it was public */
- (BOOL)_fullScreenEnabled { return _elementFullscreenEnabled; }
- (void)_setFullScreenEnabled:(BOOL)enabled { _elementFullscreenEnabled = enabled; }
+ (BOOL)supportsSecureCoding { return YES; }
- (void)encodeWithCoder:(NSCoder *)coder {
    for (NSString *key in preference_keys()) [coder encodeDouble:[[self valueForKey:key] doubleValue] forKey:key];
}
- (instancetype)initWithCoder:(NSCoder *)coder {
    if ((self = [self init]))
        for (NSString *key in preference_keys())
            if ([coder containsValueForKey:key]) [self setValue:@([coder decodeDoubleForKey:key]) forKey:key];
    return self;
}
@end

@implementation WKWebpagePreferences
- (instancetype)init {
    if ((self = [super init])) _allowsContentJavaScript = YES;
    return self;
}
- (id)copyWithZone:(NSZone *)zone {
    WKWebpagePreferences *c = [WKWebpagePreferences new];
    c->_preferredContentMode = _preferredContentMode;
    c->_allowsContentJavaScript = _allowsContentJavaScript;
    c->_lockdownModeEnabled = _lockdownModeEnabled;
    return c;
}
@end

@implementation WKProcessPool
+ (BOOL)supportsSecureCoding { return YES; }
- (void)encodeWithCoder:(NSCoder *)coder {}
- (instancetype)initWithCoder:(NSCoder *)coder { return [self init]; }
@end

/* ---- the configuration ---- */

@interface WKWebViewConfiguration ()
@property (setter=_setDrawsBackground:) BOOL _drawsBackground;
@property (setter=_setAllowUniversalAccessFromFileURLs:) BOOL _allowUniversalAccessFromFileURLs;
@property (setter=_setApplePayEnabled:) BOOL _applePayEnabled;
@end
@implementation WKWebViewConfiguration {
    NSMutableDictionary *_schemes;
}
@synthesize defaultWebpagePreferences = _pagePreferences;
/* Pages load nothing by themselves here, so a scheme's handler is never asked. */
- (void)setURLSchemeHandler:(id)handler forURLScheme:(NSString *)scheme {
    NSString *key = scheme.lowercaseString;
    if ([WKWebView handlesURLScheme:key])
        [NSException raise:NSInvalidArgumentException format:@"'%@' is a URL scheme that WKWebView handles natively", scheme];
    if (_schemes[key]) [NSException raise:NSInvalidArgumentException format:@"URL scheme '%@' already has a registered URL scheme handler", scheme];
    if (!_schemes) _schemes = [NSMutableDictionary dictionary];
    _schemes[key] = handler;
}
- (id)urlSchemeHandlerForURLScheme:(NSString *)scheme { return _schemes[scheme.lowercaseString]; }
- (instancetype)init {
    if ((self = [super init])) {
        _userContentController = [WKUserContentController new];
        _preferences = [WKPreferences new];
        _websiteDataStore = WKWebsiteDataStore.defaultDataStore;
        _processPool = [WKProcessPool new];
        _pagePreferences = [WKWebpagePreferences new];
        _allowsAirPlayForMediaPlayback = _upgradeKnownHostsToHTTPS = __drawsBackground = __applePayEnabled = YES;
        _writingToolsBehavior = NSWritingToolsBehaviorLimited;
    }
    return self;
}
- (void)setWebsiteDataStore:(WKWebsiteDataStore *)store { _websiteDataStore = store ?: WKWebsiteDataStore.defaultDataStore; }
- (WKWebpagePreferences *)defaultWebpagePreferences { return _pagePreferences; }
- (void)setDefaultWebpagePreferences:(WKWebpagePreferences *)preferences { _pagePreferences = [preferences copy] ?: [WKWebpagePreferences new]; }
/* The copy shares the objects it was set up with, and has values of its own. */
- (id)copyWithZone:(NSZone *)zone {
    WKWebViewConfiguration *c = [WKWebViewConfiguration new];
    for (NSString *key in @[@"websiteDataStore", @"userContentController", @"preferences", @"processPool", @"defaultWebpagePreferences",
                            @"applicationNameForUserAgent", @"suppressesIncrementalRendering", @"allowsAirPlayForMediaPlayback",
                            @"upgradeKnownHostsToHTTPS", @"limitsNavigationsToAppBoundDomains", @"allowsInlinePredictions",
                            @"supportsAdaptiveImageGlyph", @"mediaTypesRequiringUserActionForPlayback", @"userInterfaceDirectionPolicy",
                            @"writingToolsBehavior", @"_drawsBackground", @"_allowUniversalAccessFromFileURLs", @"_applePayEnabled"])
        [c setValue:[self valueForKey:key] forKey:key];
    c->_schemes = [_schemes mutableCopy];
    return c;
}
@end

/* ---- scripts and their messages ---- */

@implementation WKUserContentController {
    NSMutableArray<WKUserScript *> *_scripts;
    NSMutableArray<WKContentRuleList *> *_rules;
    NSMapTable<WKContentWorld *, NSMutableDictionary<NSString *, id> *> *_handlers;
}
- (instancetype)init {
    if ((self = [super init])) {
        _scripts = [NSMutableArray array];
        _rules = [NSMutableArray array];
        _handlers = [NSMapTable strongToStrongObjectsMapTable];
    }
    return self;
}
- (NSArray<WKUserScript *> *)userScripts { return [_scripts copy]; }
- (void)addUserScript:(WKUserScript *)s { if (s) [_scripts addObject:s]; }
- (void)removeAllUserScripts { [_scripts removeAllObjects]; }
- (void)addContentRuleList:(WKContentRuleList *)l { if (l) [_rules addObject:l]; }
- (void)removeContentRuleList:(WKContentRuleList *)l { [_rules removeObject:l]; }
- (void)removeAllContentRuleLists { [_rules removeAllObjects]; }
- (void)_bn_add:(id)handler world:(WKContentWorld *)world name:(NSString *)name {
    NSMutableDictionary *taken = [_handlers objectForKey:world];
    if (taken[name])
        [NSException raise:NSInvalidArgumentException
                    format:@"Attempt to add script message handler with name '%@' when one already exists.", name];
    if (!taken) [_handlers setObject:taken = [NSMutableDictionary dictionary] forKey:world];
    taken[name] = handler;
}
- (void)addScriptMessageHandler:(id<WKScriptMessageHandler>)h name:(NSString *)name { [self _bn_add:h world:WKContentWorld.pageWorld name:name]; }
- (void)addScriptMessageHandler:(id<WKScriptMessageHandler>)h contentWorld:(WKContentWorld *)world name:(NSString *)name {
    [self _bn_add:h world:world name:name];
}
- (void)addScriptMessageHandlerWithReply:(id<WKScriptMessageHandlerWithReply>)h contentWorld:(WKContentWorld *)world name:(NSString *)name {
    [self _bn_add:h world:world name:name];
}
- (void)removeScriptMessageHandlerForName:(NSString *)name { [self removeScriptMessageHandlerForName:name contentWorld:WKContentWorld.pageWorld]; }
- (void)removeScriptMessageHandlerForName:(NSString *)name contentWorld:(WKContentWorld *)world {
    [[_handlers objectForKey:world] removeObjectForKey:name];
}
- (void)removeAllScriptMessageHandlersFromContentWorld:(WKContentWorld *)world { [_handlers removeObjectForKey:world]; }
- (void)removeAllScriptMessageHandlers { [_handlers removeAllObjects]; }
@end

/* ---- what web sites keep ---- */

#define DATA_TYPES(X) X(Cookies) X(FetchCache) X(DiskCache) X(MemoryCache) X(OfflineWebApplicationCache) X(SessionStorage) X(LocalStorage) \
    X(WebSQLDatabases) X(IndexedDBDatabases) X(ServiceWorkerRegistrations) X(FileSystem) X(SearchFieldRecentSearches) X(MediaKeys) X(HashSalt)
#define DEFINE(name) NSString *const WKWebsiteDataType##name = @"WKWebsiteDataType" #name;
DATA_TYPES(DEFINE)

@implementation WKWebsiteDataRecord
- (instancetype)initWithBNName:(NSString *)name {
    if ((self = [super init])) {
        _displayName = [name copy];
        _dataTypes = [NSSet setWithObject:WKWebsiteDataTypeCookies];
    }
    return self;
}
@end

@implementation WKHTTPCookieStore {
    NSMutableDictionary<NSArray *, NSHTTPCookie *> *_cookies;
    NSHashTable<id<WKHTTPCookieStoreObserver>> *_observers;
    WKCookiePolicy _policy;
}
- (instancetype)init {
    if ((self = [super init])) {
        _cookies = [NSMutableDictionary dictionary];
        _observers = [NSHashTable weakObjectsHashTable];
    }
    return self;
}
static NSArray *place(NSHTTPCookie *cookie) { return @[cookie.domain ?: @"", cookie.path ?: @"/", cookie.name ?: @""]; }
- (NSArray<NSHTTPCookie *> *)_bn_cookies {
    for (NSArray *key in _cookies.allKeys)
        if (_cookies[key].expiresDate && _cookies[key].expiresDate.timeIntervalSinceNow <= 0) [_cookies removeObjectForKey:key];
    return _cookies.allValues;
}
- (void)_bn_changed:(void (^)(void))done {
    later(^{
        for (id<WKHTTPCookieStoreObserver> observer in self->_observers.allObjects)
            if ([observer respondsToSelector:@selector(cookiesDidChangeInCookieStore:)]) [observer cookiesDidChangeInCookieStore:self];
        if (done) done();
    });
}
- (void)_bn_removeWhere:(BOOL (^)(NSHTTPCookie *))matches completionHandler:(void (^)(void))done {
    NSUInteger before = _cookies.count;
    for (NSArray *key in _cookies.allKeys) if (matches(_cookies[key])) [_cookies removeObjectForKey:key];
    if (_cookies.count != before) [self _bn_changed:done];
    else later(done);
}
- (void)getAllCookies:(void (^)(NSArray<NSHTTPCookie *> *))handler {
    NSArray *all = [self _bn_cookies];
    later(^{ handler(all); });
}
- (void)setCookie:(NSHTTPCookie *)cookie completionHandler:(void (^)(void))handler {
    if (cookie && _policy == WKCookiePolicyAllow) {
        _cookies[place(cookie)] = cookie;
        [self _bn_changed:handler];
    } else later(handler);
}
- (void)deleteCookie:(NSHTTPCookie *)cookie completionHandler:(void (^)(void))handler {
    NSArray *key = place(cookie);
    [self _bn_removeWhere:^BOOL(NSHTTPCookie *c) { return [place(c) isEqual:key]; } completionHandler:handler];
}
- (void)addObserver:(id<WKHTTPCookieStoreObserver>)observer { [_observers addObject:observer]; }
- (void)removeObserver:(id<WKHTTPCookieStoreObserver>)observer { [_observers removeObject:observer]; }
- (void)setCookiePolicy:(WKCookiePolicy)policy completionHandler:(void (^)(void))handler {
    _policy = policy;
    later(handler);
}
- (void)getCookiePolicy:(void (^)(WKCookiePolicy))handler {
    WKCookiePolicy policy = _policy;
    later(^{ handler(policy); });
}
@end

@implementation WKWebsiteDataStore
- (instancetype)init {
    if ((self = [super init])) _httpCookieStore = [WKHTTPCookieStore new];
    return self;
}
- (instancetype)initWithBNIdentifier:(NSUUID *)identifier {
    if ((self = [self init])) {
        _persistent = YES;
        _identifier = identifier;
    }
    return self;
}
+ (WKWebsiteDataStore *)defaultDataStore {
    static WKWebsiteDataStore *store;
    static dispatch_once_t once;
    dispatch_once(&once, ^{ store = [[WKWebsiteDataStore alloc] initWithBNIdentifier:nil]; });
    return store;
}
+ (WKWebsiteDataStore *)nonPersistentDataStore { return [WKWebsiteDataStore new]; }
static NSMutableDictionary<NSUUID *, WKWebsiteDataStore *> *named_stores(void) {
    static NSMutableDictionary *stores;
    static dispatch_once_t once;
    dispatch_once(&once, ^{ stores = [NSMutableDictionary dictionary]; });
    return stores;
}
+ (WKWebsiteDataStore *)dataStoreForIdentifier:(NSUUID *)identifier {
    if (!identifier) [NSException raise:NSInvalidArgumentException format:@"Identifier is nil"];
    WKWebsiteDataStore *store = named_stores()[identifier];
    if (!store) named_stores()[identifier] = store = [[WKWebsiteDataStore alloc] initWithBNIdentifier:identifier];
    return store;
}
+ (void)removeDataStoreForIdentifier:(NSUUID *)identifier completionHandler:(void (^)(NSError *))handler {
    [named_stores() removeObjectForKey:identifier];
    later(^{ handler(nil); });
}
+ (void)fetchAllDataStoreIdentifiers:(void (^)(NSArray<NSUUID *> *))handler {
    NSArray *all = named_stores().allKeys;
    later(^{ handler(all); });
}
+ (NSSet *)allWebsiteDataTypes {
#define LISTED(name) WKWebsiteDataType##name,
    return [NSSet setWithObjects:DATA_TYPES(LISTED) nil];
}
static NSString *site(NSHTTPCookie *cookie) { return [cookie.domain hasPrefix:@"."] ? [cookie.domain substringFromIndex:1] : cookie.domain; }
- (void)fetchDataRecordsOfTypes:(NSSet *)types completionHandler:(void (^)(NSArray *))handler {
    NSMutableDictionary<NSString *, WKWebsiteDataRecord *> *records = [NSMutableDictionary dictionary];
    if ([types containsObject:WKWebsiteDataTypeCookies])
        for (NSHTTPCookie *cookie in [_httpCookieStore _bn_cookies])
            if (!records[site(cookie)]) records[site(cookie)] = [[WKWebsiteDataRecord alloc] initWithBNName:site(cookie)];
    later(^{ handler(records.allValues); });
}
- (void)removeDataOfTypes:(NSSet *)types forDataRecords:(NSArray<WKWebsiteDataRecord *> *)records completionHandler:(void (^)(void))handler {
    NSSet *sites = [NSSet setWithArray:[records valueForKey:@"displayName"] ?: @[]];
    const BOOL cookies = [types containsObject:WKWebsiteDataTypeCookies];
    [_httpCookieStore _bn_removeWhere:^BOOL(NSHTTPCookie *c) { return cookies && [sites containsObject:site(c)]; } completionHandler:handler];
}
/* When a cookie was set is not kept, so any date takes them all but one still to come. */
- (void)removeDataOfTypes:(NSSet *)types modifiedSince:(NSDate *)date completionHandler:(void (^)(void))handler {
    const BOOL cookies = [types containsObject:WKWebsiteDataTypeCookies] && date.timeIntervalSinceNow <= 0;
    [_httpCookieStore _bn_removeWhere:^BOOL(NSHTTPCookie *c) { return cookies; } completionHandler:handler];
}
@end
