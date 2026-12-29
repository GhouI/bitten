/* bitten SDK: a URL taken apart. Included from Foundation.h. */
#ifndef BITTEN_FOUNDATION_NSURLCOMPONENTS_H
#define BITTEN_FOUNDATION_NSURLCOMPONENTS_H

#pragma clang assume_nonnull begin

@interface NSURLQueryItem : NSObject <NSCopying>
- (instancetype)initWithName:(NSString *)name value:(nullable NSString *)value;
+ (instancetype)queryItemWithName:(NSString *)name value:(nullable NSString *)value;
@property (readonly) NSString *name;
@property (nullable, readonly) NSString *value;
@end

@interface NSURLComponents : NSObject <NSCopying>
- (nullable instancetype)initWithURL:(NSURL *)url resolvingAgainstBaseURL:(BOOL)resolve;
+ (nullable instancetype)componentsWithURL:(NSURL *)url resolvingAgainstBaseURL:(BOOL)resolve;
- (nullable instancetype)initWithString:(NSString *)string;
- (nullable instancetype)initWithString:(NSString *)string encodingInvalidCharacters:(BOOL)encode;
+ (nullable instancetype)componentsWithString:(NSString *)string;
+ (nullable instancetype)componentsWithString:(NSString *)string encodingInvalidCharacters:(BOOL)encode;
@property (nullable, readonly, copy) NSURL *URL;
- (nullable NSURL *)URLRelativeToURL:(nullable NSURL *)base;
@property (nullable, readonly, copy) NSString *string;
@property (nullable, copy) NSString *scheme;
@property (nullable, copy) NSString *user, *password, *host, *path, *query, *fragment;
@property (nullable, copy) NSNumber *port;
@property (nullable, copy) NSString *percentEncodedUser, *percentEncodedPassword, *percentEncodedHost, *encodedHost;
@property (nullable, copy) NSString *percentEncodedPath, *percentEncodedQuery, *percentEncodedFragment;
@property (nullable, copy) NSArray<NSURLQueryItem *> *queryItems, *percentEncodedQueryItems;
@end

#pragma clang assume_nonnull end
#endif
