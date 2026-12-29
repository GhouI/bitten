/* bitten SDK: the UTType class, for the Swift library's bridging. */
#ifndef BITTEN_UTTYPEOBJC_H
#define BITTEN_UTTYPEOBJC_H
#import <Foundation/Foundation.h>

__attribute__((swift_name("UTType")))
@interface UTType : NSObject <NSCopying>
+ (nullable instancetype)typeWithIdentifier:(nonnull NSString *)identifier __attribute__((swift_name("init(_:)")));
@property (nonnull, readonly, copy) NSString *identifier;
@end
#endif
