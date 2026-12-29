/* Metadata items. An identifier is a key space's short name and a key in it,
 * with what is not plain ASCII as percent escapes of its Mac Roman bytes:
 * "itsk/%A9nam". The keys themselves are those of the file formats: iTunes's
 * atoms, ID3v2's frames, QuickTime's user data and metadata keys, and 3GPP's
 * user data (TS 26.244). */
#import <AVFoundation/AVFoundation.h>
#include <stdlib.h>

#define NAME(name, value) NSString *const name = value;
NAME(AVMetadataKeySpaceCommon, @"comn")
NAME(AVMetadataKeySpaceiTunes, @"itsk")
NAME(AVMetadataKeySpaceID3, @"org.id3")
NAME(AVMetadataKeySpaceQuickTimeMetadata, @"mdta")
NAME(AVMetadataKeySpaceQuickTimeUserData, @"udta")
NAME(AVMetadataKeySpaceISOUserData, @"uiso")

#define COMMON(name, key) NAME(AVMetadataCommonKey##name, @key) NAME(AVMetadataCommonIdentifier##name, @"common/" key)
COMMON(Title, "title") COMMON(Creator, "creator") COMMON(Subject, "subject") COMMON(Description, "description")
COMMON(Publisher, "publisher") COMMON(Contributor, "contributor") COMMON(CreationDate, "creationDate")
COMMON(LastModifiedDate, "lastModifiedDate") COMMON(Type, "type") COMMON(Format, "format") COMMON(Source, "source")
COMMON(Language, "language") COMMON(Relation, "relation") COMMON(Location, "location") COMMON(Copyrights, "copyrights")
COMMON(AlbumName, "albumName") COMMON(Author, "author") COMMON(Artist, "artist") COMMON(Artwork, "artwork")
COMMON(Make, "make") COMMON(Model, "model") COMMON(Software, "software")

#define ITUNES(name, key, escaped) NAME(AVMetadataiTunesMetadataKey##name, @key) NAME(AVMetadataIdentifieriTunesMetadata##name, @"itsk/" escaped)
ITUNES(Album, "©alb", "%A9alb") ITUNES(Artist, "©ART", "%A9ART") ITUNES(UserComment, "©cmt", "%A9cmt") ITUNES(CoverArt, "covr", "covr")
ITUNES(Copyright, "cprt", "cprt") ITUNES(ReleaseDate, "©day", "%A9day") ITUNES(EncodedBy, "©enc", "%A9enc") ITUNES(PredefinedGenre, "gnre", "gnre")
ITUNES(UserGenre, "©gen", "%A9gen") ITUNES(SongName, "©nam", "%A9nam") ITUNES(EncodingTool, "©too", "%A9too") ITUNES(Composer, "©wrt", "%A9wrt")
ITUNES(AlbumArtist, "aART", "aART") ITUNES(TrackNumber, "trkn", "trkn") ITUNES(DiscNumber, "disk", "disk") ITUNES(Lyrics, "©lyr", "%A9lyr")
ITUNES(Performer, "©prf", "%A9prf") ITUNES(Publisher, "©pub", "%A9pub") ITUNES(Author, "©aut", "%A9aut") ITUNES(Description, "©des", "%A9des")

#define ID3(name, key) NAME(AVMetadataID3MetadataKey##name, @key) NAME(AVMetadataIdentifierID3Metadata##name, @"id3/" key)
ID3(AlbumTitle, "TALB") ID3(AttachedPicture, "APIC") ID3(Comments, "COMM") ID3(Composer, "TCOM") ID3(ContentType, "TCON")
ID3(Copyright, "TCOP") ID3(Date, "TDAT") ID3(FileType, "TFLT") ID3(Language, "TLAN") ID3(LeadPerformer, "TPE1") ID3(Length, "TLEN")
ID3(OfficialAudioSourceWebpage, "WOAS") ID3(Publisher, "TPUB") ID3(TitleDescription, "TIT2") ID3(TrackNumber, "TRCK")
ID3(RecordingTime, "TDRC") ID3(Year, "TYER") ID3(Band, "TPE2")

#define QUICKTIME(name, key) \
    NAME(AVMetadataQuickTimeMetadataKey##name, @"com.apple.quicktime." key) \
    NAME(AVMetadataIdentifierQuickTimeMetadata##name, @"mdta/com.apple.quicktime." key)
QUICKTIME(Album, "album") QUICKTIME(Artist, "artist") QUICKTIME(Artwork, "artwork") QUICKTIME(Author, "author") QUICKTIME(Comment, "comment")
QUICKTIME(Composer, "composer") QUICKTIME(Copyright, "copyright") QUICKTIME(CreationDate, "creationdate") QUICKTIME(Description, "description")
QUICKTIME(Genre, "genre") QUICKTIME(Performer, "performer") QUICKTIME(Publisher, "publisher") QUICKTIME(Title, "title")
QUICKTIME(Make, "make") QUICKTIME(Model, "model") QUICKTIME(Software, "software")
NAME(AVMetadataIdentifierQuickTimeMetadataCameraFrameReadoutTime, @"mdta/com.apple.quicktime.camera.framereadouttimeinmicroseconds")
NAME(AVMetadataIdentifierQuickTimeMetadataVideoOrientation, @"mdta/com.apple.quicktime.video-orientation")

#define USER_DATA(name, key) NAME(AVMetadataQuickTimeUserDataKey##name, @"©" key) NAME(AVMetadataIdentifierQuickTimeUserData##name, @"udta/%A9" key)
USER_DATA(Album, "alb") USER_DATA(Artist, "ART") USER_DATA(Author, "aut") USER_DATA(Comment, "cmt") USER_DATA(Copyright, "cpy")
USER_DATA(CreationDate, "day") USER_DATA(Description, "des") USER_DATA(Genre, "gen")
NAME(AVMetadataISOUserDataKeyCopyright, @"cprt")
NAME(AVMetadataISOUserDataKeyDate, @"date")
#define THREE_GPP(name, key) NAME(AVMetadata3GPUserDataKey##name, @key) NAME(AVMetadataIdentifier3GPUserData##name, @"uiso/" key)
THREE_GPP(Copyright, "cprt") THREE_GPP(Author, "auth") THREE_GPP(Performer, "perf") THREE_GPP(Genre, "gnre") THREE_GPP(RecordingYear, "yrrc")
THREE_GPP(Location, "loci") THREE_GPP(Title, "titl") THREE_GPP(Description, "dscp") THREE_GPP(AlbumAndTrack, "albm")

static NSString *prefix_of(NSString *space) {
    return [space isEqualToString:AVMetadataKeySpaceID3] ? @"id3" : [space isEqualToString:AVMetadataKeySpaceCommon] ? @"common" : space;
}
static NSString *space_of(NSString *prefix) {
    return [prefix isEqualToString:@"id3"] ? AVMetadataKeySpaceID3 : [prefix isEqualToString:@"common"] ? AVMetadataKeySpaceCommon : prefix;
}
static NSString *escaped(NSString *key) {
    NSData *bytes = [key dataUsingEncoding:NSMacOSRomanStringEncoding] ?: [key dataUsingEncoding:NSUTF8StringEncoding];
    NSMutableString *out = [NSMutableString string];
    for (NSUInteger i = 0; i < bytes.length; i++) {
        uint8_t c = ((const uint8_t *)bytes.bytes)[i];
        BOOL plain = (c >= '0' && c <= '9') || (c >= 'A' && c <= 'Z') || (c >= 'a' && c <= 'z') || c == '-' || c == '.' || c == '_' || c == '~';
        if (plain) [out appendFormat:@"%c", c];
        else [out appendFormat:@"%%%02X", c];
    }
    return out;
}
static NSString *unescaped(NSString *text) {
    NSMutableData *bytes = [NSMutableData data];
    const char *s = text.UTF8String;
    while (*s) {
        unsigned value = (uint8_t)*s;
        char digits[3] = {0};
        if (*s == '%' && s[1] && s[2]) {
            digits[0] = s[1];
            digits[1] = s[2];
            value = (unsigned)strtoul(digits, NULL, 16);
            s += 2;
        }
        s++;
        [bytes appendBytes:&(uint8_t){(uint8_t)value} length:1];
    }
    return [[NSString alloc] initWithData:bytes encoding:NSMacOSRomanStringEncoding];
}
/* What each format's keys are among the common ones. */
static NSString *common_key(NSString *identifier) {
    static NSDictionary *common;
    static dispatch_once_t once;
    dispatch_once(&once, ^{
        common = @{
            @"itsk/%A9nam" : @"title", @"itsk/%A9ART" : @"artist", @"itsk/%A9alb" : @"albumName", @"itsk/covr" : @"artwork",
            @"itsk/%A9day" : @"creationDate", @"itsk/%A9wrt" : @"creator", @"itsk/%A9gen" : @"type", @"itsk/cprt" : @"copyrights",
            @"itsk/%A9too" : @"software", @"id3/TIT2" : @"title", @"id3/TPE1" : @"artist", @"id3/TALB" : @"albumName",
            @"id3/APIC" : @"artwork", @"id3/TCOM" : @"creator", @"id3/TCON" : @"type", @"id3/TCOP" : @"copyrights",
            @"id3/TPUB" : @"publisher", @"id3/TLAN" : @"language",
        };
    });
    if ([identifier hasPrefix:@"common/"]) return [identifier substringFromIndex:7];
    if (common[identifier]) return common[identifier];
    NSString *quicktime = @"mdta/com.apple.quicktime.";
    if (![identifier hasPrefix:quicktime]) return nil;
    NSString *key = [identifier substringFromIndex:quicktime.length];
    NSDictionary *renamed = @{@"creationdate" : @"creationDate", @"album" : @"albumName", @"copyright" : @"copyrights"};
    NSArray *same = @[ @"title", @"artist", @"artwork", @"author", @"description", @"publisher", @"make", @"model", @"software" ];
    return renamed[key] ?: [same containsObject:key] ? key : nil;
}

@implementation AVMetadataItem {
  @public
    NSString *_identifier, *_keySpace, *_extendedLanguageTag, *_dataType;
    id _key, _value;
    NSLocale *_locale;
    NSDictionary *_extraAttributes;
    CMTime _time, _duration;
}
- (instancetype)init {
    if ((self = [super init])) _time = _duration = kCMTimeInvalid;
    return self;
}
+ (NSString *)identifierForKey:(id)key keySpace:(NSString *)space {
    if (!key || !space) return nil;
    if ([key isKindOfClass:NSNumber.class]) { /* four characters as a number */
        uint32_t code = __builtin_bswap32([key unsignedIntValue]);
        key = [[NSString alloc] initWithBytes:&code length:4 encoding:NSMacOSRomanStringEncoding];
    }
    return [key isKindOfClass:NSString.class] ? [NSString stringWithFormat:@"%@/%@", prefix_of(space), escaped(key)] : nil;
}
+ (NSString *)keySpaceForIdentifier:(NSString *)identifier {
    NSRange slash = [identifier rangeOfString:@"/"];
    return slash.length ? space_of([identifier substringToIndex:slash.location]) : nil;
}
+ (id)keyForIdentifier:(NSString *)identifier {
    NSRange slash = [identifier rangeOfString:@"/"];
    return slash.length ? unescaped([identifier substringFromIndex:NSMaxRange(slash)]) : nil;
}
- (NSString *)identifier { return _identifier; }
- (NSString *)keySpace { return _keySpace; }
- (id)key { return _key; }
- (id)value { return _value; }
- (NSString *)extendedLanguageTag { return _extendedLanguageTag; }
- (NSString *)dataType { return _dataType; }
- (NSLocale *)locale { return _locale ?: _extendedLanguageTag ? [NSLocale localeWithLocaleIdentifier:_extendedLanguageTag] : nil; }
- (NSDictionary *)extraAttributes { return _extraAttributes; }
- (CMTime)time { return _time; }
- (CMTime)duration { return _duration; }
- (NSString *)commonKey { return common_key(_identifier); }
- (NSString *)stringValue {
    if ([_value isKindOfClass:NSString.class]) return _value;
    return [_value isKindOfClass:NSNumber.class] ? [_value stringValue] : nil;
}
- (NSNumber *)numberValue {
    if ([_value isKindOfClass:NSNumber.class]) return _value;
    if (![_value isKindOfClass:NSString.class]) return nil;
    NSScanner *scanner = [NSScanner scannerWithString:_value];
    double number;
    return [scanner scanDouble:&number] && scanner.isAtEnd ? @(number) : nil;
}
- (NSDate *)dateValue {
    if ([_value isKindOfClass:NSDate.class]) return _value;
    return [_value isKindOfClass:NSString.class] ? [[NSISO8601DateFormatter new] dateFromString:_value] : nil;
}
- (NSData *)dataValue { return [_value isKindOfClass:NSData.class] ? _value : nil; }
- (id)_copyAs:(Class)class {
    AVMetadataItem *item = [class new];
    item->_identifier = _identifier;
    item->_keySpace = _keySpace;
    item->_extendedLanguageTag = _extendedLanguageTag;
    item->_dataType = _dataType;
    item->_key = _key;
    item->_value = _value;
    item->_locale = _locale;
    item->_extraAttributes = _extraAttributes;
    item->_time = _time;
    item->_duration = _duration;
    return item;
}
- (id)copyWithZone:(NSZone *)zone { return [self _copyAs:AVMetadataItem.class]; }
- (id)mutableCopyWithZone:(NSZone *)zone { return [self _copyAs:AVMutableMetadataItem.class]; }
static NSArray *filter(NSArray *items, BOOL (^keep)(AVMetadataItem *)) {
    return [items filteredArrayUsingPredicate:[NSPredicate predicateWithBlock:^BOOL(id item, NSDictionary *bindings) { return keep(item); }]];
}
+ (NSArray *)metadataItemsFromArray:(NSArray *)items filteredByIdentifier:(NSString *)identifier {
    /* A common identifier finds the items that mean the same. */
    NSString *common = [identifier hasPrefix:@"common/"] ? common_key(identifier) : nil;
    return filter(items, ^BOOL(AVMetadataItem *item) {
        return [item.identifier isEqualToString:identifier] || (common && [item.commonKey isEqualToString:common]);
    });
}
+ (NSArray *)metadataItemsFromArray:(NSArray *)items withKey:(id)key keySpace:(NSString *)space {
    return filter(items, ^BOOL(AVMetadataItem *item) {
        if ([space isEqualToString:AVMetadataKeySpaceCommon]) return key ? [item.commonKey isEqual:key] : item.commonKey != nil;
        return (!key || [item.key isEqual:key]) && (!space || [item.keySpace isEqualToString:space]);
    });
}
+ (NSArray *)metadataItemsFromArray:(NSArray *)items withLocale:(NSLocale *)locale {
    return filter(items, ^BOOL(AVMetadataItem *item) { return [item.locale.localeIdentifier isEqualToString:locale.localeIdentifier]; });
}
- (NSString *)description {
    return [NSString stringWithFormat:@"<%@: %p, identifier=%@, keySpace=%@, key=%@, commonKey=%@, value=%@>", self.class, self,
            _identifier, _keySpace, _key, self.commonKey, _value];
}
@end

/* The identifier, and the key with its space, are two ways to say one thing. */
@implementation AVMutableMetadataItem
@dynamic identifier, key, keySpace, extendedLanguageTag, dataType, locale, value, extraAttributes, time, duration;
+ (AVMutableMetadataItem *)metadataItem { return [self new]; }
- (void)setIdentifier:(NSString *)identifier {
    _identifier = [identifier copy];
    _keySpace = [AVMetadataItem keySpaceForIdentifier:identifier];
    _key = [AVMetadataItem keyForIdentifier:identifier];
}
- (void)setKey:(id)key {
    _key = [key copyWithZone:NULL];
    _identifier = [AVMetadataItem identifierForKey:_key keySpace:_keySpace];
}
- (void)setKeySpace:(NSString *)space {
    _keySpace = [space copy];
    _identifier = [AVMetadataItem identifierForKey:_key keySpace:_keySpace];
}
- (void)setExtendedLanguageTag:(NSString *)tag { _extendedLanguageTag = [tag copy]; }
- (void)setDataType:(NSString *)type { _dataType = [type copy]; }
- (void)setLocale:(NSLocale *)locale { _locale = [locale copy]; }
- (void)setValue:(id)value { _value = [value copyWithZone:NULL]; }
- (void)setExtraAttributes:(NSDictionary *)attributes { _extraAttributes = [attributes copy]; }
- (void)setTime:(CMTime)time { _time = time; }
- (void)setDuration:(CMTime)duration { _duration = duration; }
@end
