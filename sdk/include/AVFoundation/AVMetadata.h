/* AVFoundation's metadata: items, and the names of keys and identifiers. */
#import <CoreMedia/CoreMedia.h>
#import <Foundation/Foundation.h>

#pragma clang assume_nonnull begin

typedef NSString *AVMetadataIdentifier NS_TYPED_ENUM;
typedef NSString *AVMetadataKeySpace NS_TYPED_ENUM;
typedef NSString *AVMetadataKey NS_TYPED_ENUM;
extern AVMetadataKeySpace const AVMetadataKeySpaceCommon, AVMetadataKeySpaceiTunes, AVMetadataKeySpaceID3,
    AVMetadataKeySpaceQuickTimeMetadata, AVMetadataKeySpaceQuickTimeUserData, AVMetadataKeySpaceISOUserData;
extern AVMetadataKey const AVMetadataCommonKeyTitle, AVMetadataCommonKeyArtist, AVMetadataCommonKeyAlbumName,
    AVMetadataCommonKeyArtwork, AVMetadataCommonKeyCreationDate;
extern AVMetadataIdentifier const AVMetadataCommonIdentifierTitle, AVMetadataIdentifieriTunesMetadataSongName,
    AVMetadataIdentifieriTunesMetadataTrackNumber, AVMetadataIdentifierID3MetadataTitleDescription,
    AVMetadataIdentifierQuickTimeMetadataTitle;

@interface AVMetadataItem : NSObject <NSCopying, NSMutableCopying>
@property (nullable, readonly, copy) AVMetadataIdentifier identifier;
@property (nullable, readonly, copy) id<NSObject, NSCopying> key;
@property (nullable, readonly, copy) AVMetadataKey commonKey;
@property (nullable, readonly, copy) AVMetadataKeySpace keySpace;
@property (nullable, readonly, copy) NSString *extendedLanguageTag, *dataType;
@property (nullable, readonly, copy) NSLocale *locale;
@property (nullable, readonly, copy) id<NSObject, NSCopying> value;
@property (nullable, readonly, copy) NSDictionary<NSString *, id> *extraAttributes;
@property (nullable, readonly) NSString *stringValue;
@property (nullable, readonly) NSNumber *numberValue;
@property (nullable, readonly) NSDate *dateValue;
@property (nullable, readonly) NSData *dataValue;
@property (readonly) CMTime time, duration;
+ (nullable AVMetadataIdentifier)identifierForKey:(id)key keySpace:(AVMetadataKeySpace)keySpace;
+ (nullable AVMetadataKeySpace)keySpaceForIdentifier:(AVMetadataIdentifier)identifier;
+ (nullable id)keyForIdentifier:(AVMetadataIdentifier)identifier;
+ (NSArray<AVMetadataItem *> *)metadataItemsFromArray:(NSArray<AVMetadataItem *> *)items
                                 filteredByIdentifier:(AVMetadataIdentifier)identifier;
+ (NSArray<AVMetadataItem *> *)metadataItemsFromArray:(NSArray<AVMetadataItem *> *)items
                                              withKey:(nullable id)key keySpace:(nullable AVMetadataKeySpace)keySpace;
+ (NSArray<AVMetadataItem *> *)metadataItemsFromArray:(NSArray<AVMetadataItem *> *)items withLocale:(NSLocale *)locale;
@end
@interface AVMutableMetadataItem : AVMetadataItem
+ (AVMutableMetadataItem *)metadataItem;
@property (nullable, readwrite, copy) AVMetadataIdentifier identifier;
@property (nullable, readwrite, copy) id<NSObject, NSCopying> key;
@property (nullable, readwrite, copy) AVMetadataKeySpace keySpace;
@property (nullable, readwrite, copy) NSString *extendedLanguageTag, *dataType;
@property (nullable, readwrite, copy) NSLocale *locale;
@property (nullable, readwrite, copy) id<NSObject, NSCopying> value;
@property (nullable, readwrite, copy) NSDictionary<NSString *, id> *extraAttributes;
@property (readwrite) CMTime time, duration;
@end

#pragma clang assume_nonnull end
