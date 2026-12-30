/* bitten SDK: the parts of a person's name. The formatter is a Swift class
 * (NSPersonNameComponentsFormatter to Objective-C). */
#ifndef BITTEN_FOUNDATION_NSPERSONNAMECOMPONENTS_H
#define BITTEN_FOUNDATION_NSPERSONNAMECOMPONENTS_H
#import <Foundation/Foundation.h>

#pragma clang assume_nonnull begin

@interface NSPersonNameComponents : NSObject <NSCopying, NSSecureCoding>
@property (nullable, copy) NSString *namePrefix;
@property (nullable, copy) NSString *givenName;
@property (nullable, copy) NSString *middleName;
@property (nullable, copy) NSString *familyName;
@property (nullable, copy) NSString *nameSuffix;
@property (nullable, copy) NSString *nickname;
@property (nullable, copy) NSPersonNameComponents *phoneticRepresentation;
@end

/* The attribute an annotated name has, and its values. */
extern NSString *const NSPersonNameComponentKey;
extern NSString *const NSPersonNameComponentGivenName, *const NSPersonNameComponentFamilyName, *const NSPersonNameComponentMiddleName,
    *const NSPersonNameComponentPrefix, *const NSPersonNameComponentSuffix, *const NSPersonNameComponentNickname,
    *const NSPersonNameComponentDelimiter;

#pragma clang assume_nonnull end
#endif
