/* NSString's encodings beyond the few in Foundation.h, how text in an unknown
 * one is recognized, transforms, and paths completed or given a type. */
#ifndef BITTEN_NSSTRINGENCODINGS_H
#define BITTEN_NSSTRINGENCODINGS_H
#import <Foundation/Foundation.h>

#pragma clang assume_nonnull begin

enum {
    NSNEXTSTEPStringEncoding = 2, NSJapaneseEUCStringEncoding = 3, NSSymbolStringEncoding = 6, NSNonLossyASCIIStringEncoding = 7,
    NSShiftJISStringEncoding = 8, NSISOLatin2StringEncoding = 9, NSUnicodeStringEncoding = 10, NSWindowsCP1251StringEncoding = 11,
    NSWindowsCP1252StringEncoding = 12, NSWindowsCP1253StringEncoding = 13, NSWindowsCP1254StringEncoding = 14,
    NSWindowsCP1250StringEncoding = 15, NSISO2022JPStringEncoding = 21, NSUTF32StringEncoding = 0x8c000100,
    NSUTF32BigEndianStringEncoding = 0x98000100, NSUTF32LittleEndianStringEncoding = 0x9c000100
};
enum { NSFileReadUnknownStringEncodingError = 264, NSFileWriteInapplicableStringEncodingError = 517, NSFormattingError = 2048 };

typedef NS_OPTIONS(NSUInteger, NSStringEncodingConversionOptions) {
    NSStringEncodingConversionAllowLossy NS_SWIFT_NAME(allowLossy) = 1,
    NSStringEncodingConversionExternalRepresentation NS_SWIFT_NAME(externalRepresentation) = 2
} NS_SWIFT_NAME(NSString.EncodingConversionOptions);

typedef NSString *NSStringTransform NS_TYPED_EXTENSIBLE_ENUM NS_SWIFT_NAME(StringTransform);
extern NSStringTransform const NSStringTransformLatinToKatakana, NSStringTransformLatinToHiragana,
    NSStringTransformLatinToHangul, NSStringTransformLatinToArabic,
    NSStringTransformLatinToHebrew, NSStringTransformLatinToThai,
    NSStringTransformLatinToCyrillic, NSStringTransformLatinToGreek,
    NSStringTransformToLatin, NSStringTransformMandarinToLatin,
    NSStringTransformHiraganaToKatakana, NSStringTransformFullwidthToHalfwidth,
    NSStringTransformToXMLHex, NSStringTransformToUnicodeName,
    NSStringTransformStripCombiningMarks, NSStringTransformStripDiacritics;

extern NSString *const NSStringEncodingDetectionSuggestedEncodingsKey, *const NSStringEncodingDetectionDisallowedEncodingsKey,
    *const NSStringEncodingDetectionUseOnlySuggestedEncodingsKey, *const NSStringEncodingDetectionAllowLossyKey,
    *const NSStringEncodingDetectionFromWindowsKey, *const NSStringEncodingDetectionLossySubstitutionKey,
    *const NSStringEncodingDetectionLikelyLanguageKey;
extern NSString *const NSCharacterConversionException, *const NSParseErrorException;

@interface NSString (NSStringEncodings)
@property (class, readonly) const NSStringEncoding *availableStringEncodings;
+ (NSString *)localizedNameOfStringEncoding:(NSStringEncoding)encoding NS_SWIFT_NAME(localizedName(of:));
@property (class, readonly) NSStringEncoding defaultCStringEncoding;
@property (readonly) NSStringEncoding fastestEncoding, smallestEncoding;
- (NSUInteger)maximumLengthOfBytesUsingEncoding:(NSStringEncoding)enc;
- (BOOL)getBytes:(nullable void *)buffer maxLength:(NSUInteger)maxBufferCount usedLength:(nullable NSUInteger *)usedBufferCount
        encoding:(NSStringEncoding)encoding options:(NSStringEncodingConversionOptions)options range:(NSRange)range
  remainingRange:(nullable NSRange *)leftover;
- (instancetype)initWithCharactersNoCopy:(unichar *)characters length:(NSUInteger)length freeWhenDone:(BOOL)freeBuffer;
- (instancetype)initWithCharactersNoCopy:(unichar *)chars length:(NSUInteger)len
                             deallocator:(nullable void (^)(unichar *, NSUInteger))deallocator;
- (nullable instancetype)initWithBytesNoCopy:(void *)bytes length:(NSUInteger)len encoding:(NSStringEncoding)encoding
                                freeWhenDone:(BOOL)freeBuffer;
- (nullable instancetype)initWithBytesNoCopy:(void *)bytes length:(NSUInteger)len encoding:(NSStringEncoding)encoding
                                 deallocator:(nullable void (^)(void *, NSUInteger))deallocator;
+ (nullable instancetype)stringWithContentsOfFile:(NSString *)path usedEncoding:(nullable NSStringEncoding *)enc error:(NSError **)error;
- (nullable instancetype)initWithContentsOfFile:(NSString *)path usedEncoding:(nullable NSStringEncoding *)enc error:(NSError **)error;
+ (nullable instancetype)stringWithContentsOfURL:(NSURL *)url usedEncoding:(nullable NSStringEncoding *)enc error:(NSError **)error;
- (nullable instancetype)initWithContentsOfURL:(NSURL *)url usedEncoding:(nullable NSStringEncoding *)enc error:(NSError **)error;
+ (NSStringEncoding)stringEncodingForData:(NSData *)data encodingOptions:(nullable NSDictionary<NSString *, id> *)opts
                          convertedString:(NSString *_Nullable *_Nullable)string usedLossyConversion:(nullable BOOL *)usedLossyConversion;
- (nullable NSString *)stringByAddingPercentEscapesUsingEncoding:(NSStringEncoding)enc;
- (nullable NSString *)stringByReplacingPercentEscapesUsingEncoding:(NSStringEncoding)enc;
- (NSString *)stringByFoldingWithOptions:(NSStringCompareOptions)options locale:(nullable NSLocale *)locale;
- (NSString *)commonPrefixWithString:(NSString *)str options:(NSStringCompareOptions)mask;
- (NSRange)rangeOfString:(NSString *)searchString options:(NSStringCompareOptions)mask range:(NSRange)range locale:(nullable NSLocale *)locale;
- (NSComparisonResult)compare:(NSString *)string options:(NSStringCompareOptions)mask range:(NSRange)range;
- (NSComparisonResult)compare:(NSString *)string options:(NSStringCompareOptions)mask range:(NSRange)range locale:(nullable id)locale;
- (BOOL)localizedStandardContainsString:(NSString *)str;
- (NSRange)localizedStandardRangeOfString:(NSString *)str;
- (NSString *)lowercaseStringWithLocale:(nullable NSLocale *)locale;
- (NSString *)uppercaseStringWithLocale:(nullable NSLocale *)locale;
- (NSString *)capitalizedStringWithLocale:(nullable NSLocale *)locale;
- (nullable NSString *)stringByApplyingTransform:(NSStringTransform)transform reverse:(BOOL)reverse NS_SWIFT_NAME(applyingTransform(_:reverse:));
- (NSUInteger)completePathIntoString:(NSString *_Nullable *_Nullable)outputName caseSensitive:(BOOL)flag
                    matchesIntoArray:(NSArray<NSString *> *_Nullable *_Nullable)outputArray filterTypes:(nullable NSArray<NSString *> *)filterTypes;
- (NSArray<NSString *> *)stringsByAppendingPaths:(NSArray<NSString *> *)paths;
- (nullable id)propertyList;
- (nullable NSDictionary *)propertyListFromStringsFileFormat;
- (NSString *)variantFittingPresentationWidth:(NSInteger)width;
+ (nullable instancetype)stringWithValidatedFormat:(NSString *)format validFormatSpecifiers:(NSString *)validFormatSpecifiers
                                             error:(NSError **)error, ... NS_FORMAT_FUNCTION(1, 4);
+ (nullable instancetype)localizedStringWithValidatedFormat:(NSString *)format validFormatSpecifiers:(NSString *)validFormatSpecifiers
                                                      error:(NSError **)error, ... NS_FORMAT_FUNCTION(1, 4);
- (nullable instancetype)initWithValidatedFormat:(NSString *)format validFormatSpecifiers:(NSString *)validFormatSpecifiers
                                           error:(NSError **)error, ... NS_FORMAT_FUNCTION(1, 4);
- (nullable instancetype)initWithValidatedFormat:(NSString *)format validFormatSpecifiers:(NSString *)validFormatSpecifiers
                                          locale:(nullable id)locale error:(NSError **)error, ... NS_FORMAT_FUNCTION(1, 5);
- (nullable instancetype)initWithValidatedFormat:(NSString *)format validFormatSpecifiers:(NSString *)validFormatSpecifiers
                                       arguments:(va_list)argList error:(NSError **)error NS_FORMAT_FUNCTION(1, 0);
- (nullable instancetype)initWithValidatedFormat:(NSString *)format validFormatSpecifiers:(NSString *)validFormatSpecifiers
                                          locale:(nullable id)locale arguments:(va_list)argList error:(NSError **)error NS_FORMAT_FUNCTION(1, 0);
@end
@interface NSMutableString (NSStringTransforms)
- (BOOL)applyTransform:(NSStringTransform)transform reverse:(BOOL)reverse range:(NSRange)range updatedRange:(nullable NSRange *)resultingRange;
@end

#pragma clang assume_nonnull end
#endif
