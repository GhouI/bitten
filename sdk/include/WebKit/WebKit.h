/* WebKit without a browser engine. Web views take HTML and show its text
 * (tags dropped, blocks on their own lines, entities decoded) drawn with
 * CoreText, then tell their delegates the load finished. No script runs:
 * user scripts and content rules are kept, evaluateJavaScript fails.
 * URLs other than file: ones fail to load. WKWebView and the legacy
 * WebView both work this way. */
#ifndef BITTEN_WEBKIT_H
#define BITTEN_WEBKIT_H
#import <AppKit/AppKit.h>

#pragma clang assume_nonnull begin

/* Foundation's URL loading classes, as far as WebKit names them. */
@class NSURLRequest;

extern NSString *const WKErrorDomain;
typedef NS_ENUM(NSInteger, WKErrorCode) { WKErrorUnknown = 1, WKErrorJavaScriptExceptionOccurred = 4 };
typedef NS_ENUM(NSInteger, WKUserScriptInjectionTime) {
    WKUserScriptInjectionTimeAtDocumentStart,
    WKUserScriptInjectionTimeAtDocumentEnd,
};
typedef NS_ENUM(NSInteger, WKNavigationActionPolicy) { WKNavigationActionPolicyCancel, WKNavigationActionPolicyAllow };
typedef NS_ENUM(NSInteger, WKNavigationType) {
    WKNavigationTypeLinkActivated, WKNavigationTypeFormSubmitted, WKNavigationTypeBackForward,
    WKNavigationTypeReload, WKNavigationTypeFormResubmitted, WKNavigationTypeOther = -1,
};

@class WKContentWorld;
@interface WKUserScript : NSObject <NSCopying>
- (instancetype)initWithSource:(NSString *)source injectionTime:(WKUserScriptInjectionTime)injectionTime
              forMainFrameOnly:(BOOL)forMainFrameOnly;
- (instancetype)initWithSource:(NSString *)source injectionTime:(WKUserScriptInjectionTime)injectionTime
              forMainFrameOnly:(BOOL)forMainFrameOnly inContentWorld:(WKContentWorld *)contentWorld;
@property (readonly, copy) NSString *source;
@property (readonly) WKUserScriptInjectionTime injectionTime;
@property (readonly, getter=isForMainFrameOnly) BOOL forMainFrameOnly;
@end

@interface WKContentRuleList : NSObject
@property (readonly, copy) NSString *identifier;
@end

@interface WKContentRuleListStore : NSObject
+ (nullable instancetype)defaultStore;
+ (nullable instancetype)storeWithURL:(NSURL *)url;
- (void)compileContentRuleListForIdentifier:(nullable NSString *)identifier
                     encodedContentRuleList:(nullable NSString *)encodedContentRuleList
                          completionHandler:(void (^)(WKContentRuleList *_Nullable, NSError *_Nullable))completionHandler;
- (void)lookUpContentRuleListForIdentifier:(nullable NSString *)identifier
                         completionHandler:(void (^)(WKContentRuleList *_Nullable, NSError *_Nullable))completionHandler;
- (void)removeContentRuleListForIdentifier:(nullable NSString *)identifier
                         completionHandler:(void (^)(NSError *_Nullable))completionHandler;
@end

@protocol WKScriptMessageHandler, WKScriptMessageHandlerWithReply;
@class WKContentWorld;
@interface WKUserContentController : NSObject
@property (readonly, copy) NSArray<WKUserScript *> *userScripts;
- (void)addUserScript:(WKUserScript *)userScript;
- (void)removeAllUserScripts;
- (void)addContentRuleList:(WKContentRuleList *)contentRuleList;
- (void)removeContentRuleList:(WKContentRuleList *)contentRuleList;
- (void)removeAllContentRuleLists;
- (void)addScriptMessageHandler:(id<WKScriptMessageHandler>)handler name:(NSString *)name;
- (void)removeScriptMessageHandlerForName:(NSString *)name;
/* A name is taken once in each world; the page's own when none is named. */
- (void)addScriptMessageHandler:(id<WKScriptMessageHandler>)handler contentWorld:(WKContentWorld *)world name:(NSString *)name;
- (void)addScriptMessageHandlerWithReply:(id<WKScriptMessageHandlerWithReply>)handler contentWorld:(WKContentWorld *)contentWorld name:(NSString *)name;
- (void)removeScriptMessageHandlerForName:(NSString *)name contentWorld:(WKContentWorld *)contentWorld;
- (void)removeAllScriptMessageHandlersFromContentWorld:(WKContentWorld *)contentWorld;
- (void)removeAllScriptMessageHandlers;
@end

/* What pages may do. No engine runs here to heed them: a program reads back
 * what it set, and macOS's defaults before that. */
typedef NS_ENUM(NSInteger, WKInactiveSchedulingPolicy) {
    WKInactiveSchedulingPolicySuspend, WKInactiveSchedulingPolicyThrottle, WKInactiveSchedulingPolicyNone,
} NS_SWIFT_NAME(WKPreferences.InactiveSchedulingPolicy);
@interface WKPreferences : NSObject <NSSecureCoding>
@property (nonatomic) BOOL javaScriptEnabled, javaScriptCanOpenWindowsAutomatically, plugInsEnabled;
@property (nonatomic) BOOL javaEnabled, tabFocusesLinks, shouldPrintBackgrounds;
@property (nonatomic) CGFloat minimumFontSize;
@property (nonatomic, getter=isFraudulentWebsiteWarningEnabled) BOOL fraudulentWebsiteWarningEnabled;
@property (nonatomic, getter=isTextInteractionEnabled) BOOL textInteractionEnabled;
@property (nonatomic, getter=isSiteSpecificQuirksModeEnabled) BOOL siteSpecificQuirksModeEnabled;
@property (nonatomic, getter=isElementFullscreenEnabled) BOOL elementFullscreenEnabled;
@property (nonatomic) WKInactiveSchedulingPolicy inactiveSchedulingPolicy;
@end

typedef NS_ENUM(NSInteger, WKContentMode) { WKContentModeRecommended, WKContentModeMobile, WKContentModeDesktop };
/* The settings of one page load. */
@interface WKWebpagePreferences : NSObject
@property (nonatomic) WKContentMode preferredContentMode;
@property (nonatomic) BOOL allowsContentJavaScript;
@property (nonatomic, getter=isLockdownModeEnabled) BOOL lockdownModeEnabled;
@end

@interface WKProcessPool : NSObject <NSSecureCoding>
@end

@class WKWebView;
/* The frame a page's request or message comes from; no page here has any. */
@interface WKFrameInfo : NSObject <NSCopying>
@property (readonly, getter=isMainFrame) BOOL mainFrame;
@property (readonly, copy) NSURLRequest *request;
@property (nullable, readonly, weak) WKWebView *webView;
@end

/* A place for scripts to run apart from the page's own. */
@interface WKContentWorld : NSObject
@property (class, readonly) WKContentWorld *pageWorld, *defaultClientWorld;
+ (WKContentWorld *)worldWithName:(NSString *)name;
@property (nullable, readonly, copy) NSString *name;
@end

extern NSString *const WKWebsiteDataTypeCookies, *const WKWebsiteDataTypeFetchCache, *const WKWebsiteDataTypeDiskCache,
    *const WKWebsiteDataTypeMemoryCache, *const WKWebsiteDataTypeOfflineWebApplicationCache, *const WKWebsiteDataTypeSessionStorage,
    *const WKWebsiteDataTypeLocalStorage, *const WKWebsiteDataTypeWebSQLDatabases, *const WKWebsiteDataTypeIndexedDBDatabases,
    *const WKWebsiteDataTypeServiceWorkerRegistrations, *const WKWebsiteDataTypeFileSystem, *const WKWebsiteDataTypeSearchFieldRecentSearches,
    *const WKWebsiteDataTypeMediaKeys, *const WKWebsiteDataTypeHashSalt;
@interface WKWebsiteDataRecord : NSObject
@property (nonatomic, readonly, copy) NSString *displayName;
@property (nonatomic, readonly, copy) NSSet<NSString *> *dataTypes;
@end

typedef NS_ENUM(NSInteger, WKCookiePolicy) { WKCookiePolicyAllow, WKCookiePolicyDisallow } NS_SWIFT_NAME(WKHTTPCookieStore.CookiePolicy);
@class WKHTTPCookieStore;
@protocol WKHTTPCookieStoreObserver <NSObject>
@optional
- (void)cookiesDidChangeInCookieStore:(WKHTTPCookieStore *)cookieStore;
@end
/* A data store's cookies, kept while the program runs. */
@interface WKHTTPCookieStore : NSObject
- (void)getAllCookies:(void (^)(NSArray<NSHTTPCookie *> *))completionHandler;
- (void)setCookie:(NSHTTPCookie *)cookie completionHandler:(nullable void (^)(void))completionHandler;
- (void)deleteCookie:(NSHTTPCookie *)cookie completionHandler:(nullable void (^)(void))completionHandler;
- (void)addObserver:(id<WKHTTPCookieStoreObserver>)observer; /* not retained */
- (void)removeObserver:(id<WKHTTPCookieStoreObserver>)observer;
- (void)setCookiePolicy:(WKCookiePolicy)policy completionHandler:(nullable void (^)(void))completionHandler;
- (void)getCookiePolicy:(void (^)(WKCookiePolicy))completionHandler;
@end
/* What web sites keep; without an engine only the cookies a program puts there. */
@interface WKWebsiteDataStore : NSObject
+ (WKWebsiteDataStore *)defaultDataStore;
+ (WKWebsiteDataStore *)nonPersistentDataStore;
@property (class, readonly) NSSet<NSString *> *allWebsiteDataTypes;
@property (readonly, getter=isPersistent) BOOL persistent;
+ (WKWebsiteDataStore *)dataStoreForIdentifier:(NSUUID *)identifier; /* the same one each time */
+ (void)removeDataStoreForIdentifier:(NSUUID *)identifier completionHandler:(void (^)(NSError *_Nullable))completionHandler;
+ (void)fetchAllDataStoreIdentifiers:(void (^)(NSArray<NSUUID *> *))completionHandler;
@property (nullable, readonly) NSUUID *identifier;
@property (readonly) WKHTTPCookieStore *httpCookieStore;
@property (nullable, copy) NSArray *proxyConfigurations;
- (void)fetchDataRecordsOfTypes:(NSSet<NSString *> *)dataTypes completionHandler:(void (^)(NSArray *records))completionHandler;
- (void)removeDataOfTypes:(NSSet<NSString *> *)dataTypes forDataRecords:(NSArray *)dataRecords completionHandler:(void (^)(void))completionHandler;
- (void)removeDataOfTypes:(NSSet<NSString *> *)dataTypes modifiedSince:(NSDate *)date completionHandler:(void (^)(void))completionHandler;
@end

typedef NS_ENUM(NSInteger, WKUserInterfaceDirectionPolicy) { WKUserInterfaceDirectionPolicyContent, WKUserInterfaceDirectionPolicySystem };
typedef NS_OPTIONS(NSUInteger, WKAudiovisualMediaTypes) {
    WKAudiovisualMediaTypeNone = 0, WKAudiovisualMediaTypeAudio = 1 << 0, WKAudiovisualMediaTypeVideo = 1 << 1,
    WKAudiovisualMediaTypeAll = NSUIntegerMax,
};
@class WKWebView;
/* A page's request in a scheme of the program's own. */
@protocol WKURLSchemeTask <NSObject>
@property (nonatomic, readonly, copy) NSURLRequest *request;
- (void)didReceiveResponse:(NSURLResponse *)response;
- (void)didReceiveData:(NSData *)data;
- (void)didFinish;
- (void)didFailWithError:(NSError *)error;
@end
@protocol WKURLSchemeHandler <NSObject>
- (void)webView:(WKWebView *)webView startURLSchemeTask:(id<WKURLSchemeTask>)urlSchemeTask;
- (void)webView:(WKWebView *)webView stopURLSchemeTask:(id<WKURLSchemeTask>)urlSchemeTask;
@end
@interface WKWebViewConfiguration : NSObject <NSCopying>
@property (strong) WKProcessPool *processPool;
@property (null_resettable, copy) WKWebpagePreferences *defaultWebpagePreferences;
@property BOOL suppressesIncrementalRendering, allowsAirPlayForMediaPlayback, upgradeKnownHostsToHTTPS, limitsNavigationsToAppBoundDomains,
    allowsInlinePredictions, supportsAdaptiveImageGlyph;
@property WKAudiovisualMediaTypes mediaTypesRequiringUserActionForPlayback;
@property WKUserInterfaceDirectionPolicy userInterfaceDirectionPolicy;
@property NSWritingToolsBehavior writingToolsBehavior;
@property (null_resettable, strong) WKWebsiteDataStore *websiteDataStore;
@property (strong) WKUserContentController *userContentController;
@property (strong) WKPreferences *preferences;
@property (nullable, copy) NSString *applicationNameForUserAgent;
/* For schemes web views do not know themselves; each has one handler. */
- (void)setURLSchemeHandler:(nullable id<WKURLSchemeHandler>)urlSchemeHandler forURLScheme:(NSString *)urlScheme;
- (nullable id<WKURLSchemeHandler>)urlSchemeHandlerForURLScheme:(NSString *)urlScheme;
@end

@interface WKNavigation : NSObject
@end
@interface WKNavigationAction : NSObject
@property (readonly, copy) NSURLRequest *request;
@property (readonly) WKNavigationType navigationType;
@end

@class WKWebView, WKScriptMessage;
@protocol WKScriptMessageHandler <NSObject>
- (void)userContentController:(WKUserContentController *)userContentController
      didReceiveScriptMessage:(WKScriptMessage *)message;
@end
@protocol WKScriptMessageHandlerWithReply <NSObject>
- (void)userContentController:(WKUserContentController *)userContentController didReceiveScriptMessage:(WKScriptMessage *)message
                 replyHandler:(void (^)(id _Nullable reply, NSString *_Nullable errorMessage))replyHandler;
@end
@protocol WKNavigationDelegate <NSObject>
@optional
- (void)webView:(WKWebView *)webView decidePolicyForNavigationAction:(WKNavigationAction *)navigationAction
    decisionHandler:(void (^)(WKNavigationActionPolicy))decisionHandler;
- (void)webView:(WKWebView *)webView didStartProvisionalNavigation:(null_unspecified WKNavigation *)navigation;
- (void)webView:(WKWebView *)webView didCommitNavigation:(null_unspecified WKNavigation *)navigation;
- (void)webView:(WKWebView *)webView didFinishNavigation:(null_unspecified WKNavigation *)navigation;
- (void)webView:(WKWebView *)webView didFailNavigation:(null_unspecified WKNavigation *)navigation withError:(NSError *)error;
- (void)webView:(WKWebView *)webView didFailProvisionalNavigation:(null_unspecified WKNavigation *)navigation
      withError:(NSError *)error;
@end
@protocol WKUIDelegate <NSObject>
@end

/* The page a view shows, and those before and after it: a view here keeps the
 * one it shows. */
@interface WKBackForwardListItem : NSObject
@property (readonly, copy) NSURL *URL, *initialURL;
@property (nullable, readonly, copy) NSString *title;
@end
@interface WKBackForwardList : NSObject
@property (nullable, readonly, strong) WKBackForwardListItem *currentItem, *backItem, *forwardItem;
@property (readonly, copy) NSArray<WKBackForwardListItem *> *backList, *forwardList;
- (nullable WKBackForwardListItem *)itemAtIndex:(NSInteger)index;
@end

@interface WKSnapshotConfiguration : NSObject <NSCopying>
@property (nonatomic) CGRect rect; /* null: all that is seen */
@property (nullable, nonatomic, copy) NSNumber *snapshotWidth;
@property (nonatomic) BOOL afterScreenUpdates;
@end
@interface WKFindConfiguration : NSObject <NSCopying>
@property (nonatomic) BOOL backwards, caseSensitive, wraps;
@end
@interface WKFindResult : NSObject <NSCopying>
@property (nonatomic, readonly) BOOL matchFound;
@end
typedef NS_ENUM(NSInteger, WKFullscreenState) {
    WKFullscreenStateNotInFullscreen, WKFullscreenStateEnteringFullscreen, WKFullscreenStateInFullscreen, WKFullscreenStateExitingFullscreen,
} NS_SWIFT_NAME(WKWebView.FullscreenState);

@interface WKWebView : NSView
+ (BOOL)handlesURLScheme:(NSString *)urlScheme;
@property (readonly, strong) WKBackForwardList *backForwardList;
@property (nonatomic) CGFloat magnification, pageZoom;
- (void)setMagnification:(CGFloat)magnification centeredAtPoint:(CGPoint)point;
@property (nonatomic) BOOL allowsLinkPreview;
@property (nonatomic, getter=isInspectable) BOOL inspectable;
@property (nullable, nonatomic, copy) NSString *mediaType;
@property (null_resettable, nonatomic, copy) NSColor *underPageBackgroundColor;
@property (nonatomic, readonly) BOOL hasOnlySecureContent;
@property (nonatomic, readonly) WKFullscreenState fullscreenState;
- (IBAction)reload:(nullable id)sender;
- (IBAction)reloadFromOrigin:(nullable id)sender;
- (IBAction)stopLoading:(nullable id)sender;
- (IBAction)goBack:(nullable id)sender;
- (IBAction)goForward:(nullable id)sender;
- (WKNavigation *)loadFileRequest:(NSURLRequest *)request allowingReadAccessToURL:(NSURL *)readAccessURL;
- (WKNavigation *)loadSimulatedRequest:(NSURLRequest *)request responseHTMLString:(NSString *)string;
- (WKNavigation *)loadSimulatedRequest:(NSURLRequest *)request response:(NSURLResponse *)response responseData:(NSData *)data;
- (void)takeSnapshotWithConfiguration:(nullable WKSnapshotConfiguration *)configuration
                    completionHandler:(void (^)(NSImage *_Nullable image, NSError *_Nullable error))completionHandler;
- (void)findString:(NSString *)string withConfiguration:(nullable WKFindConfiguration *)configuration
 completionHandler:(void (^)(WKFindResult *result))completionHandler;
- (instancetype)initWithFrame:(NSRect)frame configuration:(WKWebViewConfiguration *)configuration;
@property (readonly, copy) WKWebViewConfiguration *configuration;
@property (nullable, weak) id<WKNavigationDelegate> navigationDelegate;
@property (nullable, weak) id<WKUIDelegate> UIDelegate;
@property (nullable, readonly, copy) NSString *title;
@property (nullable, readonly, copy) NSURL *URL;
@property (readonly, getter=isLoading) BOOL loading;
@property (readonly) double estimatedProgress;
@property (nullable, copy) NSString *customUserAgent;
@property BOOL allowsBackForwardNavigationGestures, allowsMagnification;
- (nullable WKNavigation *)loadHTMLString:(NSString *)string baseURL:(nullable NSURL *)baseURL;
- (nullable WKNavigation *)loadRequest:(NSURLRequest *)request;
- (nullable WKNavigation *)loadFileURL:(NSURL *)URL allowingReadAccessToURL:(NSURL *)readAccessURL;
- (nullable WKNavigation *)loadData:(NSData *)data MIMEType:(NSString *)MIMEType
              characterEncodingName:(NSString *)characterEncodingName baseURL:(NSURL *)baseURL;
- (void)stopLoading;
- (nullable WKNavigation *)reload;
- (void)evaluateJavaScript:(NSString *)javaScriptString
         completionHandler:(void (^_Nullable)(_Nullable id, NSError *_Nullable error))completionHandler;
- (void)evaluateJavaScript:(NSString *)javaScriptString inFrame:(nullable WKFrameInfo *)frame inContentWorld:(WKContentWorld *)contentWorld
         completionHandler:(void (^_Nullable)(_Nullable id, NSError *_Nullable error))completionHandler NS_REFINED_FOR_SWIFT;
- (void)callAsyncJavaScript:(NSString *)functionBody arguments:(nullable NSDictionary<NSString *, id> *)arguments
                    inFrame:(nullable WKFrameInfo *)frame inContentWorld:(WKContentWorld *)contentWorld
          completionHandler:(void (^_Nullable)(_Nullable id, NSError *_Nullable error))completionHandler NS_REFINED_FOR_SWIFT;
/* The text the view shows, for tests and accessibility. */
@property (readonly, copy) NSString *_bn_text;
@end

/* ---- the legacy WebView ---- */

@interface WebPreferences : NSObject
+ (WebPreferences *)standardPreferences; /* the ones whose identifier is nil */
/* The preferences in use under this identifier, or new ones. */
- (instancetype)initWithIdentifier:(nullable NSString *)identifier;
@property (nullable, readonly, copy) NSString *identifier;
/* The font of text that names none: Times at 16 at first. */
@property (copy) NSString *standardFontFamily;
@property int defaultFontSize;
@property (getter=isJavaEnabled) BOOL javaEnabled; /* does nothing and stays NO, as in WebKit */
@property (getter=isJavaScriptEnabled) BOOL javaScriptEnabled;
@property BOOL javaScriptCanOpenWindowsAutomatically;
@property (getter=arePlugInsEnabled) BOOL plugInsEnabled;
/* These are kept but change nothing: pages show no images and no styles,
 * and preferences are not saved. */
@property BOOL autosaves; /* YES for the standard ones only */
@property BOOL loadsImagesAutomatically, allowsAnimatedImages, allowsAnimatedImageLooping;
@property BOOL userStyleSheetEnabled;
@property (nullable, strong) NSURL *userStyleSheetLocation;
@end

extern NSString *const WebActionNavigationTypeKey;
/* A JavaScript object. No script runs, so no program is handed one. */
@interface WebScriptObject : NSObject
+ (BOOL)throwException:(NSString *)exceptionMessage;
- (nullable id)callWebScriptMethod:(NSString *)name withArguments:(nullable NSArray *)arguments;
- (nullable id)evaluateWebScript:(NSString *)script;
- (void)removeWebScriptKey:(NSString *)name;
- (NSString *)stringRepresentation;
- (nullable id)webScriptValueAtIndex:(unsigned)index;
- (void)setWebScriptValueAtIndex:(unsigned)index value:(nullable id)value;
- (void)setException:(NSString *)description;
@end

@class WebView;
@interface WebFrame : NSObject
@property (readonly, weak) WebView *webView;
@property (nullable, readonly, strong) WebFrame *parentFrame; /* nil: a view has its main frame only */
- (void)loadHTMLString:(NSString *)string baseURL:(nullable NSURL *)URL;
- (void)loadData:(NSData *)data MIMEType:(nullable NSString *)MIMEType textEncodingName:(nullable NSString *)encodingName
         baseURL:(nullable NSURL *)URL;
- (void)loadRequest:(NSURLRequest *)request;
- (void)stopLoading;
- (void)reload;
@end

@interface WebView : NSView
/* The MIME types web views take for HTML, for the whole program. A program
 * adds its own by setting the built-in ones and more. A type ending in "/"
 * stands for all that begin with it. */
@property (class, copy) NSArray<NSString *> *MIMETypesShownAsHTML;
+ (BOOL)canShowMIMETypeAsHTML:(nullable NSString *)MIMEType;
- (instancetype)initWithFrame:(NSRect)frame frameName:(nullable NSString *)frameName groupName:(nullable NSString *)groupName;
@property (readonly, strong) WebFrame *mainFrame;
@property (nullable, weak) id frameLoadDelegate, policyDelegate, UIDelegate, resourceLoadDelegate;
@property (null_resettable, strong) WebPreferences *preferences;
@property (nullable, copy) NSString *preferencesIdentifier; /* setting it takes the preferences of that name */
@property BOOL drawsBackground;
- (void)stopLoading:(nullable id)sender;
@property (readonly, copy) NSString *_bn_text;
@end

#pragma clang assume_nonnull end
#endif
