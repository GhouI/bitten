/* CryptoTokenKit on a Mac without smart cards: no token is ever inserted. */
#import <CryptoTokenKit/CryptoTokenKit.h>

@implementation TKTokenWatcher {
    void (^_inserted)(NSString *);
}
- (instancetype)initWithInsertionHandler:(void (^)(NSString *))handler {
    if ((self = [super init])) _inserted = [handler copy];
    return self;
}
- (NSArray<NSString *> *)tokenIDs { return @[]; }
- (void)setInsertionHandler:(void (^)(NSString *))handler { _inserted = [handler copy]; }
/* A token that is not there is told of as removed at once. */
- (void)addRemovalHandler:(void (^)(NSString *))handler forTokenID:(NSString *)token {
    dispatch_async(dispatch_get_global_queue(0, 0), ^{ handler(token); });
}
@end
