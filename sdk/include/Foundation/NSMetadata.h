/* A file's metadata, as Spotlight tells it. */
#ifndef BITTEN_NSMETADATA_H
#define BITTEN_NSMETADATA_H
#import <Foundation/Foundation.h>
#pragma clang assume_nonnull begin
@interface NSMetadataItem : NSObject
- (nullable instancetype)initWithURL:(NSURL *)url;
- (nullable id)valueForAttribute:(NSString *)key;
- (nullable NSDictionary<NSString *, id> *)valuesForAttributes:(NSArray<NSString *> *)keys;
@property (readonly, copy) NSArray<NSString *> *attributes;
@end
#pragma clang assume_nonnull end
#endif
