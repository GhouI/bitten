/* Archives without keys: values are read back in the order they were written. */
#ifndef BITTEN_NSARCHIVER_H
#define BITTEN_NSARCHIVER_H
#import <Foundation/Foundation.h>
#pragma clang assume_nonnull begin

@interface NSCoder (NSExtendedCoder)
@property (readonly) unsigned int systemVersion;
- (void)encodeValueOfObjCType:(const char *)type at:(const void *)address;
- (void)decodeValueOfObjCType:(const char *)type at:(void *)data;
- (void)decodeValueOfObjCType:(const char *)type at:(void *)data size:(NSUInteger)size;
- (void)encodeValuesOfObjCTypes:(const char *)types, ...;
- (void)decodeValuesOfObjCTypes:(const char *)types, ...;
- (void)encodeArrayOfObjCType:(const char *)type count:(NSUInteger)count at:(const void *)array;
- (void)decodeArrayOfObjCType:(const char *)type count:(NSUInteger)count at:(void *)array;
- (void)encodeRootObject:(id)rootObject;
- (void)encodeConditionalObject:(nullable id)object;
- (void)encodeBycopyObject:(nullable id)object;
- (void)encodeByrefObject:(nullable id)object;
- (void)encodeDataObject:(NSData *)data;
- (nullable NSData *)decodeDataObject;
- (void)encodeBytes:(nullable const void *)bytes length:(NSUInteger)length;
- (nullable void *)decodeBytesWithReturnedLength:(NSUInteger *)length;
- (void)encodePoint:(NSPoint)point;
- (NSPoint)decodePoint;
- (void)encodeSize:(NSSize)size;
- (NSSize)decodeSize;
- (void)encodeRect:(NSRect)rect;
- (NSRect)decodeRect;
- (void)encodePoint:(NSPoint)point forKey:(NSString *)key NS_SWIFT_NAME(encode(_:forKey:));
- (void)encodeSize:(NSSize)size forKey:(NSString *)key NS_SWIFT_NAME(encode(_:forKey:));
- (void)encodeRect:(NSRect)rect forKey:(NSString *)key NS_SWIFT_NAME(encode(_:forKey:));
- (NSPoint)decodePointForKey:(NSString *)key;
- (NSSize)decodeSizeForKey:(NSString *)key;
- (NSRect)decodeRectForKey:(NSString *)key;
- (NSInteger)versionForClassName:(NSString *)className;
@end

extern NSExceptionName const NSInconsistentArchiveException;

@interface NSArchiver : NSCoder
- (instancetype)initForWritingWithMutableData:(NSMutableData *)data;
@property (readonly, strong) NSMutableData *archiverData;
+ (NSData *)archivedDataWithRootObject:(id)rootObject;
+ (BOOL)archiveRootObject:(id)rootObject toFile:(NSString *)path;
- (void)encodeClassName:(NSString *)trueName intoClassName:(NSString *)inArchiveName;
- (nullable NSString *)classNameEncodedForTrueClassName:(NSString *)trueName;
- (void)replaceObject:(id)object withObject:(id)newObject;
@end

@interface NSUnarchiver : NSCoder
- (nullable instancetype)initForReadingWithData:(NSData *)data;
@property (getter=isAtEnd, readonly) BOOL atEnd;
+ (nullable id)unarchiveObjectWithData:(NSData *)data;
+ (nullable id)unarchiveObjectWithFile:(NSString *)path;
+ (void)decodeClassName:(NSString *)inArchiveName asClassName:(NSString *)trueName;
- (void)decodeClassName:(NSString *)inArchiveName asClassName:(NSString *)trueName;
+ (NSString *)classNameDecodedForArchiveClassName:(NSString *)inArchiveName;
- (NSString *)classNameDecodedForArchiveClassName:(NSString *)inArchiveName;
- (void)replaceObject:(id)object withObject:(id)newObject;
@end

@interface NSObject (NSArchiverCallback)
+ (NSInteger)version;
+ (void)setVersion:(NSInteger)version;
@property (nullable, readonly) Class classForArchiver;
- (nullable id)replacementObjectForArchiver:(NSArchiver *)archiver;
@end

#pragma clang assume_nonnull end
#endif
