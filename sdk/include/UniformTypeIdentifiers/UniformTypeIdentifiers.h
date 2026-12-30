/* UniformTypeIdentifiers: the type class. Swift has a UTType of its own and
 * calls this one UTTypeReference. */
#pragma once
#import <Foundation/Foundation.h>

#pragma clang assume_nonnull begin

extern NSString *const UTTagClassFilenameExtension, *const UTTagClassMIMEType;

__attribute__((swift_name("UTTypeReference")))
@interface UTType : NSObject <NSCopying, NSSecureCoding>
+ (nullable instancetype)typeWithIdentifier:(NSString *)identifier NS_SWIFT_NAME(init(_:));
+ (nullable instancetype)typeWithFilenameExtension:(NSString *)extension NS_SWIFT_NAME(init(filenameExtension:));
+ (nullable instancetype)typeWithFilenameExtension:(NSString *)extension conformingToType:(UTType *)supertype NS_SWIFT_NAME(init(filenameExtension:conformingTo:));
+ (nullable instancetype)typeWithMIMEType:(NSString *)type NS_SWIFT_NAME(init(mimeType:));
+ (nullable instancetype)typeWithMIMEType:(NSString *)type conformingToType:(UTType *)supertype NS_SWIFT_NAME(init(mimeType:conformingTo:));
+ (nullable instancetype)typeWithTag:(NSString *)tag tagClass:(NSString *)tagClass conformingToType:(nullable UTType *)supertype
    NS_SWIFT_NAME(init(tag:tagClass:conformingTo:));
+ (NSArray<UTType *> *)typesWithTag:(NSString *)tag tagClass:(NSString *)tagClass conformingToType:(nullable UTType *)supertype;
+ (UTType *)exportedTypeWithIdentifier:(NSString *)identifier;
+ (UTType *)exportedTypeWithIdentifier:(NSString *)identifier conformingToType:(nullable UTType *)parent;
+ (UTType *)importedTypeWithIdentifier:(NSString *)identifier;
+ (UTType *)importedTypeWithIdentifier:(NSString *)identifier conformingToType:(nullable UTType *)parent;
@property (readonly, copy) NSString *identifier;
@property (readonly, nullable) NSString *preferredFilenameExtension, *preferredMIMEType, *localizedDescription;
@property (readonly, nullable) NSNumber *version;
@property (readonly, nullable) NSURL *referenceURL;
@property (readonly, getter=isDynamic) BOOL dynamic;
@property (readonly, getter=isDeclared) BOOL declared;
@property (readonly, getter=isPublicType) BOOL publicType;
@property (readonly) NSDictionary<NSString *, NSArray<NSString *> *> *tags;
@property (readonly) NSSet<UTType *> *supertypes;
- (BOOL)conformsToType:(UTType *)type NS_SWIFT_NAME(conforms(to:));
- (BOOL)isSubtypeOfType:(UTType *)type;
- (BOOL)isSupertypeOfType:(UTType *)type;
@end

@interface NSString (UTAdditions)
- (NSString *)stringByAppendingPathComponent:(NSString *)partialName conformingToType:(UTType *)contentType;
- (NSString *)stringByAppendingPathExtensionForType:(UTType *)contentType;
@end

#pragma clang assume_nonnull end
