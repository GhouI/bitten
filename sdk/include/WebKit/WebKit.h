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

@interface WKUserScript : NSObject <NSCopying>
- (instancetype)initWithSource:(NSString *)source injectionTime:(WKUserScriptInjectionTime)injectionTime
              forMainFrameOnly:(BOOL)forMainFrameOnly;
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

@protocol WKScriptMessageHandler;
@interface WKUserContentController : NSObject
@property (readonly, copy) NSArray<WKUserScript *> *userScripts;
- (void)addUserScript:(WKUserScript *)userScript;
- (void)removeAllUserScripts;
- (void)addContentRuleList:(WKContentRuleList *)contentRuleList;
- (void)removeContentRuleList:(WKContentRuleList *)contentRuleList;
- (void)removeAllContentRuleLists;
- (void)addScriptMessageHandler:(id<WKScriptMessageHandler>)handler name:(NSString *)name;
- (void)removeScriptMessageHandlerForName:(NSString *)name;
@end

@interface WKPreferences : NSObject
@property BOOL javaScriptEnabled, javaScriptCanOpenWindowsAutomatically, plugInsEnabled;
@property CGFloat minimumFontSize;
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

extern NSString *const WKWebsiteDataTypeCookies;
/* What web sites keep; without an engine they keep nothing. */
@interface WKWebsiteDataStore : NSObject
+ (WKWebsiteDataStore *)defaultDataStore;
+ (WKWebsiteDataStore *)nonPersistentDataStore;
@property (class, readonly) NSSet<NSString *> *allWebsiteDataTypes;
@property (readonly, getter=isPersistent) BOOL persistent;
- (void)fetchDataRecordsOfTypes:(NSSet<NSString *> *)dataTypes completionHandler:(void (^)(NSArray *records))completionHandler;
- (void)removeDataOfTypes:(NSSet<NSString *> *)dataTypes forDataRecords:(NSArray *)dataRecords completionHandler:(void (^)(void))completionHandler;
- (void)removeDataOfTypes:(NSSet<NSString *> *)dataTypes modifiedSince:(NSDate *)date completionHandler:(void (^)(void))completionHandler;
@end

@interface WKWebViewConfiguration : NSObject <NSCopying>
@property (null_resettable, strong) WKWebsiteDataStore *websiteDataStore;
@property (strong) WKUserContentController *userContentController;
@property (strong) WKPreferences *preferences;
@property (nullable, copy) NSString *applicationNameForUserAgent;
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

@interface WKWebView : NSView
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
