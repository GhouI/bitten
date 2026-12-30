/* What configures web views and scripts, in a WebKit that runs none. */
#import <WebKit/WebKit.h>
#include <dispatch/dispatch.h>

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
