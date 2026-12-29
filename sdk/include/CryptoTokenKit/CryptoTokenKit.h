/* bitten SDK: CryptoTokenKit: watching for smart cards. */
#ifndef BITTEN_CRYPTOTOKENKIT_H
#define BITTEN_CRYPTOTOKENKIT_H
#import <Foundation/Foundation.h>

#pragma clang assume_nonnull begin

@interface TKTokenWatcher : NSObject
- (instancetype)init;
- (instancetype)initWithInsertionHandler:(void (^)(NSString *tokenID))insertionHandler;
@property (readonly) NSArray<NSString *> *tokenIDs;
- (void)setInsertionHandler:(void (^)(NSString *tokenID))insertionHandler;
- (void)addRemovalHandler:(void (^)(NSString *tokenID))removalHandler forTokenID:(NSString *)tokenID;
@end

#pragma clang assume_nonnull end
#endif
