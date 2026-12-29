/* What configures web views and scripts, in a WebKit that runs none. */
#import <WebKit/WebKit.h>
#include <dispatch/dispatch.h>

NSString *const WKWebsiteDataTypeCookies = @"WKWebsiteDataTypeCookies";
NSString *const WebActionNavigationTypeKey = @"WebActionNavigationTypeKey";

@implementation WKFrameInfo
- (id)copyWithZone:(NSZone *)zone { return self; }
@end

@implementation WKContentWorld
static WKContentWorld *named(NSString *key, NSString *name) {
    static NSMutableDictionary<NSString *, WKContentWorld *> *worlds;
    @synchronized([WKContentWorld class]) {
        if (!worlds) worlds = [NSMutableDictionary dictionary];
        WKContentWorld *world = worlds[key];
        if (!world) {
            worlds[key] = world = [WKContentWorld new];
            world->_name = [name copy];
        }
        return world;
    }
}
+ (WKContentWorld *)pageWorld { return named(@"page", nil); }
+ (WKContentWorld *)defaultClientWorld { return named(@"client", nil); }
/* the same one each time */
+ (WKContentWorld *)worldWithName:(NSString *)name { return named([@"named " stringByAppendingString:name], name); }
@end

@implementation WKWebsiteDataStore
+ (WKWebsiteDataStore *)defaultDataStore {
    static WKWebsiteDataStore *store;
    static dispatch_once_t once;
    dispatch_once(&once, ^{
        store = [WKWebsiteDataStore new];
        store->_persistent = YES;
    });
    return store;
}
+ (WKWebsiteDataStore *)nonPersistentDataStore { return [WKWebsiteDataStore new]; }
+ (NSSet *)allWebsiteDataTypes { return [NSSet setWithObject:WKWebsiteDataTypeCookies]; }
- (void)fetchDataRecordsOfTypes:(NSSet *)types completionHandler:(void (^)(NSArray *))handler {
    dispatch_async(dispatch_get_main_queue(), ^{ handler(@[]); });
}
- (void)removeDataOfTypes:(NSSet *)types forDataRecords:(NSArray *)records completionHandler:(void (^)(void))handler {
    dispatch_async(dispatch_get_main_queue(), handler);
}
- (void)removeDataOfTypes:(NSSet *)types modifiedSince:(NSDate *)date completionHandler:(void (^)(void))handler {
    dispatch_async(dispatch_get_main_queue(), handler);
}
@end

@implementation WebScriptObject
+ (BOOL)throwException:(NSString *)message { return NO; } /* no script to throw it in */
- (id)callWebScriptMethod:(NSString *)name withArguments:(NSArray *)arguments { return nil; }
- (id)evaluateWebScript:(NSString *)script { return nil; }
- (void)removeWebScriptKey:(NSString *)name {}
- (NSString *)stringRepresentation { return @"undefined"; }
- (id)webScriptValueAtIndex:(unsigned)index { return nil; }
- (void)setWebScriptValueAtIndex:(unsigned)index value:(id)value {}
- (void)setException:(NSString *)description {}
@end
