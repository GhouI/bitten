/* bitten SDK: the CoreFoundation interface bitten implements. */
#ifndef BITTEN_COREFOUNDATION_H
#define BITTEN_COREFOUNDATION_H
#include <stddef.h>
#include <stdint.h>

#if __OBJC__
#define CF_BRIDGED(T) __attribute__((objc_bridge(T)))
#define CF_BRIDGED_MUTABLE(T) __attribute__((objc_bridge_mutable(T)))
#else
#define CF_BRIDGED(T)
#define CF_BRIDGED_MUTABLE(T)
#endif
#define CF_RETURNS_RETAINED __attribute__((cf_returns_retained))
#define CF_RETURNS_NOT_RETAINED __attribute__((cf_returns_not_retained))

typedef unsigned char Boolean;
typedef long CFIndex;
typedef unsigned long CFTypeID;
typedef unsigned long CFHashCode;
typedef unsigned long CFOptionFlags;
typedef uint32_t CFStringEncoding;
typedef uint16_t UniChar;
typedef double CFAbsoluteTime;
typedef double CFTimeInterval;
typedef CFIndex CFComparisonResult;
typedef struct {
    CFIndex location, length;
} CFRange;
static inline CFRange CFRangeMake(CFIndex loc, CFIndex len) {
    CFRange r = {loc, len};
    return r;
}

typedef const void *CFTypeRef;
#ifndef CFSTR
#define CFSTR(text) ((CFStringRef)__builtin___CFStringMakeConstantString("" text ""))
#endif
typedef const struct CF_BRIDGED(id) __CFAllocator *CFAllocatorRef;
typedef const struct CF_BRIDGED(NSString) __CFString *CFStringRef;
typedef struct CF_BRIDGED_MUTABLE(NSMutableString) __CFString *CFMutableStringRef;
typedef const struct CF_BRIDGED(NSArray) __CFArray *CFArrayRef;
typedef struct CF_BRIDGED_MUTABLE(NSMutableArray) __CFArray *CFMutableArrayRef;
typedef const struct CF_BRIDGED(NSDictionary) __CFDictionary *CFDictionaryRef;
typedef struct CF_BRIDGED_MUTABLE(NSMutableDictionary) __CFDictionary *CFMutableDictionaryRef;
typedef const struct CF_BRIDGED(NSSet) __CFSet *CFSetRef;
typedef struct CF_BRIDGED_MUTABLE(NSMutableSet) __CFSet *CFMutableSetRef;
typedef const struct CF_BRIDGED(NSData) __CFData *CFDataRef;
typedef struct CF_BRIDGED_MUTABLE(NSMutableData) __CFData *CFMutableDataRef;
typedef const struct CF_BRIDGED(NSNumber) __CFNumber *CFNumberRef;
typedef const struct CF_BRIDGED(NSNumber) __CFBoolean *CFBooleanRef;
typedef const struct CF_BRIDGED(NSDate) __CFDate *CFDateRef;
typedef struct CF_BRIDGED(NSError) __CFError *CFErrorRef;
typedef const struct CF_BRIDGED(NSNull) __CFNull *CFNullRef;
typedef const struct CF_BRIDGED(NSLocale) __CFLocale *CFLocaleRef;
typedef const struct CF_BRIDGED(NSURL) __CFURL *CFURLRef;
typedef struct __CFReadStream *CFReadStreamRef;
typedef struct __CFWriteStream *CFWriteStreamRef;
typedef const struct CF_BRIDGED(id) __CFCharacterSet *CFCharacterSetRef;
typedef struct __CFURLEnumerator *CFURLEnumeratorRef;
typedef struct __CFBundle *CFBundleRef;

typedef CFIndex CFStreamStatus;
enum {
    kCFStreamStatusNotOpen = 0,
    kCFStreamStatusOpening = 1,
    kCFStreamStatusOpen = 2,
    kCFStreamStatusReading = 3,
    kCFStreamStatusWriting = 4,
    kCFStreamStatusAtEnd = 5,
    kCFStreamStatusClosed = 6,
    kCFStreamStatusError = 7
};
typedef struct {
    CFIndex domain;
    int32_t error;
} CFStreamError;
enum {
    kCFStreamErrorDomainCustom = -1,
    kCFStreamErrorDomainPOSIX = 1,
    kCFStreamErrorDomainMacOSStatus = 2
};
typedef CFStringRef CFStreamPropertyKey;
extern const CFStreamPropertyKey kCFStreamPropertyFileCurrentOffset;

typedef CFIndex CFLocaleLanguageDirection;
enum {
    kCFLocaleLanguageDirectionUnknown = 0,
    kCFLocaleLanguageDirectionLeftToRight = 1,
    kCFLocaleLanguageDirectionRightToLeft = 2,
    kCFLocaleLanguageDirectionTopToBottom = 3,
    kCFLocaleLanguageDirectionBottomToTop = 4
};

typedef CFIndex CFURLEnumeratorResult;
enum {
    kCFURLEnumeratorSuccess = 1,
    kCFURLEnumeratorEnd = 2,
    kCFURLEnumeratorError = 3,
    kCFURLEnumeratorDirectoryPostOrderSuccess = 4
};
typedef CFOptionFlags CFURLEnumeratorOptions;
enum {
    kCFURLEnumeratorDefaultBehavior = 0,
    kCFURLEnumeratorDescendRecursively = 1UL << 0,
    kCFURLEnumeratorSkipInvisibles = 1UL << 1,
    kCFURLEnumeratorGenerateFileReferenceURLs = 1UL << 2,
    kCFURLEnumeratorSkipPackageContents = 1UL << 3,
    kCFURLEnumeratorIncludeDirectoriesPreOrder = 1UL << 4,
    kCFURLEnumeratorIncludeDirectoriesPostOrder = 1UL << 5,
    kCFURLEnumeratorGenerateRelativePathURLs = 1UL << 6
};

enum {
    kCFStringEncodingMacRoman = 0,
    kCFStringEncodingISOLatin1 = 0x0201,
    kCFStringEncodingASCII = 0x0600,
    kCFStringEncodingUTF8 = 0x08000100,
    kCFStringEncodingUTF16 = 0x0100,
    kCFStringEncodingUTF16BE = 0x10000100,
    kCFStringEncodingUTF16LE = 0x14000100
};
enum {
    kCFCompareCaseInsensitive = 1, kCFCompareBackwards = 4, kCFCompareAnchored = 8, kCFCompareNonliteral = 16,
    kCFCompareLocalized = 32, kCFCompareNumerically = 64, kCFCompareDiacriticInsensitive = 128,
    kCFCompareWidthInsensitive = 256, kCFCompareForcedOrdering = 512
};
typedef CFIndex CFStringNormalizationForm;
enum {
    kCFStringNormalizationFormD = 0, kCFStringNormalizationFormKD = 1, kCFStringNormalizationFormC = 2,
    kCFStringNormalizationFormKC = 3
};
typedef enum {
    kCFNumberSInt8Type = 1, kCFNumberSInt16Type = 2, kCFNumberSInt32Type = 3, kCFNumberSInt64Type = 4,
    kCFNumberFloat32Type = 5, kCFNumberFloat64Type = 6, kCFNumberCharType = 7, kCFNumberShortType = 8,
    kCFNumberIntType = 9, kCFNumberLongType = 10, kCFNumberLongLongType = 11, kCFNumberFloatType = 12,
    kCFNumberDoubleType = 13, kCFNumberCFIndexType = 14, kCFNumberNSIntegerType = 15,
    kCFNumberCGFloatType = 16
} CFNumberType;

extern const CFAllocatorRef kCFAllocatorDefault;
extern const CFAllocatorRef kCFAllocatorSystemDefault;
extern const CFAllocatorRef kCFAllocatorMalloc;
extern const CFAllocatorRef kCFAllocatorNull;
extern const CFBooleanRef kCFBooleanTrue, kCFBooleanFalse;
extern const CFNullRef kCFNull;
typedef struct {
    CFIndex version;
    void *retain, *release, *copyDescription, *equal;
} CFArrayCallBacks;
typedef struct {
    CFIndex version;
    void *retain, *release, *copyDescription, *equal, *hash;
} CFDictionaryKeyCallBacks, CFSetCallBacks;
typedef CFArrayCallBacks CFDictionaryValueCallBacks;
extern const CFArrayCallBacks kCFTypeArrayCallBacks;
extern const CFDictionaryKeyCallBacks kCFTypeDictionaryKeyCallBacks, kCFCopyStringDictionaryKeyCallBacks;
extern const CFDictionaryValueCallBacks kCFTypeDictionaryValueCallBacks;
extern const CFSetCallBacks kCFTypeSetCallBacks;

CFTypeRef CFRetain(CFTypeRef cf);
CFTypeRef CFAutorelease(CFTypeRef cf);
CFIndex CFGetRetainCount(CFTypeRef cf);
void CFRelease(CFTypeRef cf);
CFTypeID CFGetTypeID(CFTypeRef cf);
Boolean CFEqual(CFTypeRef a, CFTypeRef b);
CFHashCode CFHash(CFTypeRef cf);
CFStringRef CFCopyDescription(CFTypeRef cf) CF_RETURNS_RETAINED;

CFTypeID CFStringGetTypeID(void);
CFStringEncoding CFStringGetSystemEncoding(void);
CFStringRef CFStringCreateWithCString(CFAllocatorRef, const char *, CFStringEncoding) CF_RETURNS_RETAINED;
CFStringRef CFStringCreateWithBytes(CFAllocatorRef, const uint8_t *, CFIndex, CFStringEncoding, Boolean) CF_RETURNS_RETAINED;
CFStringRef CFStringCreateWithBytesNoCopy(CFAllocatorRef, const uint8_t *, CFIndex, CFStringEncoding, Boolean, CFAllocatorRef) CF_RETURNS_RETAINED;
CFStringRef CFStringCreateWithCharacters(CFAllocatorRef, const UniChar *, CFIndex) CF_RETURNS_RETAINED;
CFStringRef CFStringCreateWithCharactersNoCopy(CFAllocatorRef, const UniChar *, CFIndex, CFAllocatorRef) CF_RETURNS_RETAINED;
CFStringRef CFStringCreateCopy(CFAllocatorRef, CFStringRef) CF_RETURNS_RETAINED;
CFMutableStringRef CFStringCreateMutable(CFAllocatorRef, CFIndex) CF_RETURNS_RETAINED;
CFMutableStringRef CFStringCreateMutableCopy(CFAllocatorRef, CFIndex, CFStringRef) CF_RETURNS_RETAINED;
CFIndex CFStringGetLength(CFStringRef);
UniChar CFStringGetCharacterAtIndex(CFStringRef, CFIndex);
void CFStringGetCharacters(CFStringRef, CFRange, UniChar *);
const UniChar *CFStringGetCharactersPtr(CFStringRef);
CFIndex CFStringGetBytes(CFStringRef, CFRange, CFStringEncoding, uint8_t, Boolean,
                         uint8_t *, CFIndex, CFIndex *);
Boolean CFStringGetCString(CFStringRef, char *, CFIndex, CFStringEncoding);
const char *CFStringGetCStringPtr(CFStringRef, CFStringEncoding);
CFIndex CFStringGetMaximumSizeForEncoding(CFIndex, CFStringEncoding);
CFDataRef CFStringCreateExternalRepresentation(CFAllocatorRef, CFStringRef, CFStringEncoding, uint8_t) CF_RETURNS_RETAINED;
CFComparisonResult CFStringCompare(CFStringRef, CFStringRef, CFOptionFlags);
Boolean CFStringHasPrefix(CFStringRef, CFStringRef);
Boolean CFStringHasSuffix(CFStringRef, CFStringRef);
void CFStringAppend(CFMutableStringRef, CFStringRef);
void CFStringAppendCString(CFMutableStringRef, const char *, CFStringEncoding);
void CFStringReplace(CFMutableStringRef, CFRange, CFStringRef);
void CFStringDelete(CFMutableStringRef, CFRange);
void CFStringSetString(CFMutableStringRef, CFStringRef);
CFStringRef CFStringCreateWithFormat(CFAllocatorRef, CFDictionaryRef options, CFStringRef format, ...) CF_RETURNS_RETAINED;
CFStringRef CFStringCreateWithFormatAndArguments(CFAllocatorRef, CFDictionaryRef options, CFStringRef format, __builtin_va_list) CF_RETURNS_RETAINED;
void CFStringAppendFormat(CFMutableStringRef, CFDictionaryRef options, CFStringRef format, ...);
void CFStringAppendFormatAndArguments(CFMutableStringRef, CFDictionaryRef options, CFStringRef format, __builtin_va_list);
CFStringRef CFStringCreateWithSubstring(CFAllocatorRef, CFStringRef, CFRange) CF_RETURNS_RETAINED;
enum { kCFNotFound = -1 };
typedef CFOptionFlags CFStringCompareFlags;
CFArrayRef CFStringCreateArrayWithFindResults(CFAllocatorRef, CFStringRef, CFStringRef, CFRange, CFStringCompareFlags) CF_RETURNS_RETAINED;
Boolean CFStringFindCharacterFromSet(CFStringRef, CFCharacterSetRef, CFRange, CFStringCompareFlags, CFRange *);
typedef CFIndex CFStringCharacterClusterType;
enum {
    kCFStringGraphemeCluster = 1, kCFStringComposedCharacterCluster = 2, kCFStringCursorMovementCluster = 3, kCFStringBackwardDeletionCluster = 4,
};
CFRange CFStringGetRangeOfCharacterClusterAtIndex(CFStringRef, CFIndex, CFStringCharacterClusterType);
CFStringRef CFXMLCreateStringByEscapingEntities(CFAllocatorRef, CFStringRef, CFDictionaryRef) CF_RETURNS_RETAINED;
CFStringRef CFXMLCreateStringByUnescapingEntities(CFAllocatorRef, CFStringRef, CFDictionaryRef) CF_RETURNS_RETAINED;
CFRange CFStringFind(CFStringRef, CFStringRef, CFOptionFlags);
Boolean CFStringFindWithOptions(CFStringRef, CFStringRef, CFRange, CFOptionFlags, CFRange *);
Boolean CFStringFindWithOptionsAndLocale(CFStringRef, CFStringRef, CFRange, CFOptionFlags, CFLocaleRef, CFRange *);
CFComparisonResult CFStringCompareWithOptionsAndLocale(CFStringRef, CFStringRef, CFRange, CFOptionFlags, CFLocaleRef);
void CFStringFold(CFMutableStringRef, CFOptionFlags, CFLocaleRef);
CFStringEncoding CFStringGetSmallestEncoding(CFStringRef);
CFStringRef CFStringGetNameOfEncoding(CFStringEncoding);
const CFStringEncoding *CFStringGetListOfAvailableEncodings(void);
unsigned long CFStringConvertEncodingToNSStringEncoding(CFStringEncoding);
CFStringEncoding CFStringConvertNSStringEncodingToEncoding(unsigned long);
CFStringEncoding CFStringConvertIANACharSetNameToEncoding(CFStringRef);
CFStringRef CFStringConvertEncodingToIANACharSetName(CFStringEncoding);
enum { kCFStringEncodingInvalidId = 0xffffffffU };
CFStringRef CFURLCreateStringByAddingPercentEscapes(CFAllocatorRef, CFStringRef, CFStringRef leaveUnescaped, CFStringRef escapeToo, CFStringEncoding) CF_RETURNS_RETAINED;
CFStringRef CFURLCreateStringByReplacingPercentEscapesUsingEncoding(CFAllocatorRef, CFStringRef, CFStringRef leaveEscaped, CFStringEncoding) CF_RETURNS_RETAINED;
Boolean CFStringTransform(CFMutableStringRef, CFRange *, CFStringRef, Boolean);
extern const CFStringRef kCFStringTransformStripCombiningMarks, kCFStringTransformToLatin, kCFStringTransformFullwidthHalfwidth,
    kCFStringTransformLatinKatakana, kCFStringTransformLatinHiragana, kCFStringTransformHiraganaKatakana,
    kCFStringTransformMandarinLatin, kCFStringTransformLatinHangul, kCFStringTransformLatinArabic, kCFStringTransformLatinHebrew,
    kCFStringTransformLatinThai, kCFStringTransformLatinCyrillic, kCFStringTransformLatinGreek, kCFStringTransformToXMLHex,
    kCFStringTransformToUnicodeName, kCFStringTransformStripDiacritics;
CFIndex CFStringFindAndReplace(CFMutableStringRef, CFStringRef, CFStringRef, CFRange, CFOptionFlags);
void CFStringInsert(CFMutableStringRef, CFIndex, CFStringRef);
void CFStringTrimWhitespace(CFMutableStringRef);
void CFStringLowercase(CFMutableStringRef, CFLocaleRef);
void CFStringUppercase(CFMutableStringRef, CFLocaleRef);
void CFStringCapitalize(CFMutableStringRef, CFLocaleRef);
void CFStringNormalize(CFMutableStringRef, CFStringNormalizationForm);
CFArrayRef CFStringCreateArrayBySeparatingStrings(CFAllocatorRef, CFStringRef, CFStringRef) CF_RETURNS_RETAINED;

CFTypeID CFArrayGetTypeID(void);
CFArrayRef CFArrayCreate(CFAllocatorRef, const void **, CFIndex, const CFArrayCallBacks *) CF_RETURNS_RETAINED;
CFArrayRef CFArrayCreateCopy(CFAllocatorRef, CFArrayRef) CF_RETURNS_RETAINED;
CFMutableArrayRef CFArrayCreateMutable(CFAllocatorRef, CFIndex, const CFArrayCallBacks *) CF_RETURNS_RETAINED;
CFMutableArrayRef CFArrayCreateMutableCopy(CFAllocatorRef, CFIndex, CFArrayRef) CF_RETURNS_RETAINED;
CFIndex CFArrayGetCount(CFArrayRef);
const void *CFArrayGetValueAtIndex(CFArrayRef, CFIndex);
CFIndex CFArrayGetFirstIndexOfValue(CFArrayRef array, CFRange range, const void *value);
void CFArrayGetValues(CFArrayRef, CFRange, const void **);
void CFArrayAppendValue(CFMutableArrayRef, const void *);
void CFArrayAppendArray(CFMutableArrayRef, CFArrayRef, CFRange);
void CFArrayInsertValueAtIndex(CFMutableArrayRef, CFIndex, const void *);
void CFArraySetValueAtIndex(CFMutableArrayRef, CFIndex, const void *);
void CFArrayRemoveValueAtIndex(CFMutableArrayRef, CFIndex);
void CFArrayRemoveAllValues(CFMutableArrayRef);

CFTypeID CFDictionaryGetTypeID(void);
CFDictionaryRef CFDictionaryCreate(CFAllocatorRef, const void **, const void **, CFIndex, const CFDictionaryKeyCallBacks *, const CFDictionaryValueCallBacks *) CF_RETURNS_RETAINED;
CFDictionaryRef CFDictionaryCreateCopy(CFAllocatorRef, CFDictionaryRef) CF_RETURNS_RETAINED;
CFMutableDictionaryRef CFDictionaryCreateMutable(CFAllocatorRef, CFIndex, const CFDictionaryKeyCallBacks *, const CFDictionaryValueCallBacks *) CF_RETURNS_RETAINED;
CFMutableDictionaryRef CFDictionaryCreateMutableCopy(CFAllocatorRef, CFIndex, CFDictionaryRef) CF_RETURNS_RETAINED;
CFIndex CFDictionaryGetCount(CFDictionaryRef);
const void *CFDictionaryGetValue(CFDictionaryRef, const void *);
Boolean CFDictionaryContainsKey(CFDictionaryRef, const void *);
void CFDictionaryGetKeysAndValues(CFDictionaryRef, const void **, const void **);
void CFDictionarySetValue(CFMutableDictionaryRef, const void *, const void *);
void CFDictionaryRemoveValue(CFMutableDictionaryRef, const void *);
void CFDictionaryRemoveAllValues(CFMutableDictionaryRef);

CFTypeID CFSetGetTypeID(void);
CFMutableSetRef CFSetCreateMutable(CFAllocatorRef, CFIndex, const CFSetCallBacks *) CF_RETURNS_RETAINED;
CFIndex CFSetGetCount(CFSetRef);
Boolean CFSetContainsValue(CFSetRef, const void *);
const void *CFSetGetValue(CFSetRef, const void *);
void CFSetGetValues(CFSetRef, const void **);
void CFSetAddValue(CFMutableSetRef, const void *);
void CFSetRemoveValue(CFMutableSetRef, const void *);
void CFSetRemoveAllValues(CFMutableSetRef);
CFSetRef CFSetCreateCopy(CFAllocatorRef, CFSetRef) CF_RETURNS_RETAINED;

CFTypeID CFDataGetTypeID(void);
CFDataRef CFDataCreate(CFAllocatorRef, const uint8_t *, CFIndex) CF_RETURNS_RETAINED;
CFDataRef CFDataCreateWithBytesNoCopy(CFAllocatorRef, const uint8_t *, CFIndex, CFAllocatorRef) CF_RETURNS_RETAINED;
CFMutableDataRef CFDataCreateMutable(CFAllocatorRef, CFIndex) CF_RETURNS_RETAINED;
CFMutableDataRef CFDataCreateMutableCopy(CFAllocatorRef, CFIndex, CFDataRef) CF_RETURNS_RETAINED;
CFIndex CFDataGetLength(CFDataRef);
const uint8_t *CFDataGetBytePtr(CFDataRef);
uint8_t *CFDataGetMutableBytePtr(CFMutableDataRef);
void CFDataAppendBytes(CFMutableDataRef, const uint8_t *, CFIndex);
void CFDataSetLength(CFMutableDataRef, CFIndex);
void CFDataIncreaseLength(CFMutableDataRef, CFIndex);
void CFDataReplaceBytes(CFMutableDataRef, CFRange, const uint8_t *, CFIndex);
CFDataRef CFDataCreateCopy(CFAllocatorRef, CFDataRef) CF_RETURNS_RETAINED;

CFTypeID CFNumberGetTypeID(void);
CFTypeID CFBooleanGetTypeID(void);
CFNumberRef CFNumberCreate(CFAllocatorRef, CFNumberType, const void *) CF_RETURNS_RETAINED;
Boolean CFNumberGetValue(CFNumberRef, CFNumberType, void *);
CFNumberType CFNumberGetType(CFNumberRef);
Boolean CFNumberIsFloatType(CFNumberRef);
CFComparisonResult CFNumberCompare(CFNumberRef, CFNumberRef, void *);
Boolean CFBooleanGetValue(CFBooleanRef);

CFDateRef CFDateCreate(CFAllocatorRef, CFAbsoluteTime) CF_RETURNS_RETAINED;
CFAbsoluteTime CFDateGetAbsoluteTime(CFDateRef);
CFAbsoluteTime CFAbsoluteTimeGetCurrent(void);
#define kCFAbsoluteTimeIntervalSince1970 978307200.0

CFErrorRef CFErrorCreate(CFAllocatorRef, CFStringRef domain, CFIndex code, CFDictionaryRef userInfo) CF_RETURNS_RETAINED;
CFStringRef CFErrorGetDomain(CFErrorRef);
CFIndex CFErrorGetCode(CFErrorRef);
CFDictionaryRef CFErrorCopyUserInfo(CFErrorRef) CF_RETURNS_RETAINED;
CFStringRef CFErrorCopyDescription(CFErrorRef) CF_RETURNS_RETAINED;

CFTypeID CFLocaleGetTypeID(void);
CFLocaleRef CFLocaleGetSystem(void);
CFLocaleRef CFLocaleCopyCurrent(void) CF_RETURNS_RETAINED;
CFLocaleRef CFLocaleCreate(CFAllocatorRef, CFStringRef localeIdentifier) CF_RETURNS_RETAINED;
CFLocaleRef CFLocaleCreateCopy(CFAllocatorRef, CFLocaleRef) CF_RETURNS_RETAINED;
CFDictionaryRef CFLocaleCreateComponentsFromLocaleIdentifier(CFAllocatorRef, CFStringRef localeIdentifier) CF_RETURNS_RETAINED;
CFStringRef CFLocaleCreateLocaleIdentifierFromComponents(CFAllocatorRef, CFDictionaryRef) CF_RETURNS_RETAINED;
CFStringRef CFLocaleCreateCanonicalLocaleIdentifierFromString(CFAllocatorRef, CFStringRef localeIdentifier) CF_RETURNS_RETAINED;
CFStringRef CFLocaleCreateLocaleIdentifierFromWindowsLocaleCode(CFAllocatorRef, uint32_t lcid) CF_RETURNS_RETAINED;
uint32_t CFLocaleGetWindowsLocaleCodeFromLocaleIdentifier(CFStringRef localeIdentifier);
CFStringRef CFLocaleGetIdentifier(CFLocaleRef);
CFTypeRef CFLocaleGetValue(CFLocaleRef, CFStringRef key);
CFArrayRef CFLocaleCopyAvailableLocaleIdentifiers(void) CF_RETURNS_RETAINED;
CFArrayRef CFLocaleCopyISOLanguageCodes(void) CF_RETURNS_RETAINED;
CFArrayRef CFLocaleCopyISOCountryCodes(void) CF_RETURNS_RETAINED;
CFArrayRef CFLocaleCopyISOCurrencyCodes(void) CF_RETURNS_RETAINED;
CFArrayRef CFLocaleCopyCommonISOCurrencyCodes(void) CF_RETURNS_RETAINED;
CFArrayRef CFLocaleCopyPreferredLanguages(void) CF_RETURNS_RETAINED;
CFLocaleLanguageDirection CFLocaleGetLanguageCharacterDirection(CFStringRef isoLangCode);
CFLocaleLanguageDirection CFLocaleGetLanguageLineDirection(CFStringRef isoLangCode);
extern const CFStringRef kCFLocaleIdentifier, kCFLocaleLanguageCode, kCFLocaleCountryCode, kCFLocaleScriptCode,
    kCFLocaleDecimalSeparator, kCFLocaleGroupingSeparator;

CFTypeID CFReadStreamGetTypeID(void);
CFReadStreamRef CFReadStreamCreateWithFile(CFAllocatorRef, CFURLRef) CF_RETURNS_RETAINED;
Boolean CFReadStreamOpen(CFReadStreamRef);
void CFReadStreamClose(CFReadStreamRef);
CFIndex CFReadStreamRead(CFReadStreamRef, uint8_t *buffer, CFIndex length);
CFStreamStatus CFReadStreamGetStatus(CFReadStreamRef);
Boolean CFReadStreamHasBytesAvailable(CFReadStreamRef);
CFErrorRef CFReadStreamCopyError(CFReadStreamRef) CF_RETURNS_RETAINED;
CFStreamError CFReadStreamGetError(CFReadStreamRef);
CFTypeRef CFReadStreamCopyProperty(CFReadStreamRef, CFStreamPropertyKey) CF_RETURNS_RETAINED;
Boolean CFReadStreamSetProperty(CFReadStreamRef, CFStreamPropertyKey, CFTypeRef);

CFURLRef CFURLCreateWithString(CFAllocatorRef, CFStringRef, CFURLRef base) CF_RETURNS_RETAINED;
CFURLRef CFURLCreateWithFileSystemPath(CFAllocatorRef, CFStringRef, CFIndex pathStyle, Boolean isDirectory) CF_RETURNS_RETAINED;
CFURLRef CFURLCreateFromFileSystemRepresentation(CFAllocatorRef, const uint8_t *, CFIndex, Boolean) CF_RETURNS_RETAINED;
CFStringRef CFURLGetString(CFURLRef);
CFURLRef CFURLGetBaseURL(CFURLRef);
CFURLRef CFURLCopyAbsoluteURL(CFURLRef) CF_RETURNS_RETAINED;
Boolean CFURLHasDirectoryPath(CFURLRef);
CFStringRef CFURLCopyFileSystemPath(CFURLRef, CFIndex pathStyle) CF_RETURNS_RETAINED;
Boolean CFURLGetFileSystemRepresentation(CFURLRef, Boolean resolveAgainstBase, uint8_t *buffer, CFIndex maxBufLen);
Boolean CFURLCopyResourcePropertyForKey(CFURLRef, CFStringRef key, void *propertyValueTypeRefPtr, CFErrorRef *error);
CFDictionaryRef CFURLCopyResourcePropertiesForKeys(CFURLRef, CFArrayRef keys, CFErrorRef *error) CF_RETURNS_RETAINED;
Boolean CFURLSetResourcePropertyForKey(CFURLRef, CFStringRef key, CFTypeRef propertyValue, CFErrorRef *error);
extern const CFStringRef kCFURLNameKey, kCFURLLocalizedNameKey, kCFURLIsDirectoryKey,
    kCFURLIsRegularFileKey, kCFURLIsSymbolicLinkKey, kCFURLIsVolumeKey, kCFURLIsPackageKey,
    kCFURLIsAliasFileKey, kCFURLIsHiddenKey, kCFURLVolumeLocalizedNameKey, kCFURLVolumeNameKey,
    kCFURLVolumeIsLocalKey, kCFURLVolumeIsEjectableKey, kCFURLVolumeIsReadOnlyKey, kCFURLVolumeURLKey,
    kCFURLVolumeTotalCapacityKey, kCFURLVolumeAvailableCapacityKey, kCFURLVolumeSupportsCaseSensitiveNamesKey,
    kCFURLQuarantinePropertiesKey;
extern const CFStringRef kCFURLApplicationIsScriptableKey, kCFURLCanonicalPathKey, kCFURLCustomIconKey, kCFURLDirectoryEntryCountKey,
    kCFURLDocumentIdentifierKey, kCFURLEffectiveIconKey, kCFURLFileContentIdentifierKey, kCFURLFileIdentifierKey,
    kCFURLFileResourceIdentifierKey, kCFURLGenerationIdentifierKey, kCFURLIsMountTriggerKey, kCFURLIsPurgeableKey,
    kCFURLIsSparseKey, kCFURLIsSystemImmutableKey, kCFURLIsUserImmutableKey, kCFURLKeysOfUnsetValuesKey, kCFURLLabelColorKey,
    kCFURLLabelNumberKey, kCFURLLocalizedLabelKey, kCFURLLocalizedTypeDescriptionKey, kCFURLMayHaveExtendedAttributesKey,
    kCFURLMayShareFileContentKey, kCFURLPreferredIOBlockSizeKey, kCFURLVolumeAvailableCapacityForOpportunisticUsageKey,
    kCFURLVolumeCreationDateKey, kCFURLVolumeIsAutomountedKey, kCFURLVolumeIsBrowsableKey, kCFURLVolumeIsEncryptedKey,
    kCFURLVolumeIsInternalKey, kCFURLVolumeIsJournalingKey, kCFURLVolumeIsRootFileSystemKey,
    kCFURLVolumeLocalizedFormatDescriptionKey, kCFURLVolumeMaximumFileSizeKey, kCFURLVolumeMountFromLocationKey,
    kCFURLVolumeResourceCountKey, kCFURLVolumeSubtypeKey, kCFURLVolumeSupportsAccessPermissionsKey,
    kCFURLVolumeSupportsAdvisoryFileLockingKey, kCFURLVolumeSupportsCasePreservedNamesKey, kCFURLVolumeSupportsCompressionKey,
    kCFURLVolumeSupportsExclusiveRenamingKey, kCFURLVolumeSupportsExtendedSecurityKey, kCFURLVolumeSupportsFileCloningKey,
    kCFURLVolumeSupportsFileProtectionKey, kCFURLVolumeSupportsHardLinksKey, kCFURLVolumeSupportsImmutableFilesKey,
    kCFURLVolumeSupportsJournalingKey, kCFURLVolumeSupportsPersistentIDsKey, kCFURLVolumeSupportsRenamingKey,
    kCFURLVolumeSupportsRootDirectoryDatesKey, kCFURLVolumeSupportsSparseFilesKey, kCFURLVolumeSupportsSwapRenamingKey,
    kCFURLVolumeSupportsSymbolicLinksKey, kCFURLVolumeSupportsVolumeSizesKey, kCFURLVolumeSupportsZeroRunsKey,
    kCFURLVolumeTypeNameKey, kCFURLVolumeURLForRemountingKey, kCFURLVolumeUUIDStringKey, kCFURLUbiquitousItemDownloadingErrorKey,
    kCFURLUbiquitousItemDownloadingStatusKey, kCFURLUbiquitousItemHasUnresolvedConflictsKey,
    kCFURLUbiquitousItemIsDownloadingKey, kCFURLUbiquitousItemIsExcludedFromSyncKey, kCFURLUbiquitousItemIsUploadedKey,
    kCFURLUbiquitousItemIsUploadingKey, kCFURLUbiquitousItemUploadingErrorKey, kCFURLUbiquitousItemContainerDisplayNameKey,
    kCFURLUbiquitousItemDownloadRequestedKey, kCFURLUbiquitousItemIsSharedKey,
    kCFURLUbiquitousSharedItemCurrentUserPermissionsKey, kCFURLUbiquitousSharedItemCurrentUserRoleKey,
    kCFURLUbiquitousSharedItemMostRecentEditorNameComponentsKey, kCFURLUbiquitousSharedItemOwnerNameComponentsKey;

CFTypeID CFURLEnumeratorGetTypeID(void);
CFURLEnumeratorRef CFURLEnumeratorCreateForMountedVolumes(CFAllocatorRef, CFURLEnumeratorOptions, CFArrayRef) CF_RETURNS_RETAINED;
CFURLEnumeratorRef CFURLEnumeratorCreateForDirectoryURL(CFAllocatorRef, CFURLRef directory, CFURLEnumeratorOptions, CFArrayRef) CF_RETURNS_RETAINED;
void CFURLEnumeratorSkipDescendents(CFURLEnumeratorRef);
CFIndex CFURLEnumeratorGetDescendentLevel(CFURLEnumeratorRef);
Boolean CFURLEnumeratorGetSourceDidChange(CFURLEnumeratorRef);
CFURLEnumeratorResult CFURLEnumeratorGetNextURL(CFURLEnumeratorRef, CFURLRef *url, CFErrorRef *error);

typedef const struct __CFUUID *CFUUIDRef;
typedef struct {
    uint8_t byte0, byte1, byte2, byte3, byte4, byte5, byte6, byte7;
    uint8_t byte8, byte9, byte10, byte11, byte12, byte13, byte14, byte15;
} CFUUIDBytes;
CFTypeID CFUUIDGetTypeID(void);
CFUUIDRef CFUUIDCreate(CFAllocatorRef) CF_RETURNS_RETAINED;
CFUUIDRef CFUUIDCreateWithBytes(CFAllocatorRef,
    uint8_t, uint8_t, uint8_t, uint8_t, uint8_t, uint8_t, uint8_t, uint8_t,
    uint8_t, uint8_t, uint8_t, uint8_t, uint8_t, uint8_t, uint8_t, uint8_t) CF_RETURNS_RETAINED;
CFUUIDRef CFUUIDCreateFromUUIDBytes(CFAllocatorRef, CFUUIDBytes) CF_RETURNS_RETAINED;
CFUUIDRef CFUUIDGetConstantUUIDWithBytes(CFAllocatorRef,
    uint8_t, uint8_t, uint8_t, uint8_t, uint8_t, uint8_t, uint8_t, uint8_t,
    uint8_t, uint8_t, uint8_t, uint8_t, uint8_t, uint8_t, uint8_t, uint8_t);
CFUUIDBytes CFUUIDGetUUIDBytes(CFUUIDRef);
CFStringRef CFUUIDCreateString(CFAllocatorRef, CFUUIDRef) CF_RETURNS_RETAINED;
CFUUIDRef CFUUIDCreateFromString(CFAllocatorRef, CFStringRef) CF_RETURNS_RETAINED;

CFArrayRef CFBundleCopyPreferredLocalizationsFromArray(CFArrayRef locArray) CF_RETURNS_RETAINED;
CFArrayRef CFBundleCopyLocalizationsForPreferences(CFArrayRef locArray, CFArrayRef prefArray) CF_RETURNS_RETAINED;

/* CFAttributedString (src/frameworks/corefoundation/attributed.c). */
typedef const struct CF_BRIDGED(id) __CFAttributedString *CFAttributedStringRef;
typedef struct CF_BRIDGED_MUTABLE(id) __CFAttributedString *CFMutableAttributedStringRef;
CFTypeID CFAttributedStringGetTypeID(void);
CFAttributedStringRef CFAttributedStringCreate(CFAllocatorRef, CFStringRef, CFDictionaryRef attributes) CF_RETURNS_RETAINED;
CFAttributedStringRef CFAttributedStringCreateCopy(CFAllocatorRef, CFAttributedStringRef) CF_RETURNS_RETAINED;
CFMutableAttributedStringRef CFAttributedStringCreateMutable(CFAllocatorRef, CFIndex maxLength) CF_RETURNS_RETAINED;
CFMutableAttributedStringRef CFAttributedStringCreateMutableCopy(CFAllocatorRef, CFIndex maxLength, CFAttributedStringRef) CF_RETURNS_RETAINED;
CFStringRef CFAttributedStringGetString(CFAttributedStringRef);
CFIndex CFAttributedStringGetLength(CFAttributedStringRef);
CFDictionaryRef CFAttributedStringGetAttributes(CFAttributedStringRef, CFIndex loc, CFRange *effectiveRange);
CFTypeRef CFAttributedStringGetAttribute(CFAttributedStringRef, CFIndex loc, CFStringRef attrName, CFRange *effectiveRange);
void CFAttributedStringReplaceString(CFMutableAttributedStringRef, CFRange, CFStringRef);
void CFAttributedStringSetAttributes(CFMutableAttributedStringRef, CFRange, CFDictionaryRef, Boolean clearOtherAttributes);
void CFAttributedStringSetAttribute(CFMutableAttributedStringRef, CFRange, CFStringRef attrName, CFTypeRef value);
void CFAttributedStringRemoveAttribute(CFMutableAttributedStringRef, CFRange, CFStringRef attrName);
void CFAttributedStringReplaceAttributedString(CFMutableAttributedStringRef, CFRange, CFAttributedStringRef);
void CFAttributedStringBeginEditing(CFMutableAttributedStringRef);
void CFAttributedStringEndEditing(CFMutableAttributedStringRef);

/* ---- run loops (in Foundation, over the main dispatch queue) ---- */
#ifndef CF_ENUM
#if defined(__OBJC__) || defined(__cplusplus)
#define CF_ENUM(_type, _name) enum __attribute__((enum_extensibility(open))) _name : _type _name; \
    enum __attribute__((enum_extensibility(open))) _name : _type
#define CF_OPTIONS(_type, _name) enum __attribute__((flag_enum, enum_extensibility(open))) _name : _type _name; \
    enum __attribute__((flag_enum, enum_extensibility(open))) _name : _type
#else
#define CF_ENUM(_type, _name) _type _name; enum
#define CF_OPTIONS(_type, _name) _type _name; enum
#endif
#endif
typedef struct CF_BRIDGED(id) __CFRunLoop *CFRunLoopRef;
typedef struct CF_BRIDGED(id) __CFRunLoopObserver *CFRunLoopObserverRef;
typedef struct CF_BRIDGED(id) __CFRunLoopTimer *CFRunLoopTimerRef;
typedef struct CF_BRIDGED(id) __CFRunLoopSource *CFRunLoopSourceRef;
typedef CFStringRef CFRunLoopMode;
typedef struct {
    CFIndex version;
    void *info;
    const void *(*retain)(const void *info);
    void (*release)(const void *info);
    CFStringRef (*copyDescription)(const void *info);
} CFRunLoopObserverContext;
typedef struct {
    CFIndex version;
    void *info;
    const void *(*retain)(const void *info);
    void (*release)(const void *info);
    CFStringRef (*copyDescription)(const void *info);
} CFRunLoopTimerContext;
typedef struct {
    CFIndex version;
    void *info;
    const void *(*retain)(const void *info);
    void (*release)(const void *info);
    CFStringRef (*copyDescription)(const void *info);
    Boolean (*equal)(const void *info1, const void *info2);
    CFHashCode (*hash)(const void *info);
    void (*schedule)(void *info, CFRunLoopRef rl, CFRunLoopMode mode);
    void (*cancel)(void *info, CFRunLoopRef rl, CFRunLoopMode mode);
    void (*perform)(void *info);
} CFRunLoopSourceContext;
typedef void (*CFRunLoopObserverCallBack)(CFRunLoopObserverRef observer, CFOptionFlags activity, void *info);
typedef void (*CFRunLoopTimerCallBack)(CFRunLoopTimerRef timer, void *info);
typedef CF_OPTIONS(CFOptionFlags, CFRunLoopActivity) {
    kCFRunLoopEntry = 1UL << 0, kCFRunLoopBeforeTimers = 1UL << 1, kCFRunLoopBeforeSources = 1UL << 2,
    kCFRunLoopBeforeWaiting = 1UL << 5, kCFRunLoopAfterWaiting = 1UL << 6, kCFRunLoopExit = 1UL << 7,
    kCFRunLoopAllActivities = 0x0FFFFFFFU
};
typedef CF_ENUM(int32_t, CFRunLoopRunResult) {
    kCFRunLoopRunFinished = 1, kCFRunLoopRunStopped = 2, kCFRunLoopRunTimedOut = 3, kCFRunLoopRunHandledSource = 4
};
extern const CFRunLoopMode kCFRunLoopDefaultMode;
extern const CFRunLoopMode kCFRunLoopCommonModes;
CFRunLoopRef CFRunLoopGetMain(void);
CFRunLoopRef CFRunLoopGetCurrent(void);
void CFRunLoopAddCommonMode(CFRunLoopRef rl, CFRunLoopMode mode);
void CFRunLoopRun(void);
CFRunLoopRunResult CFRunLoopRunInMode(CFRunLoopMode mode, CFTimeInterval seconds, Boolean returnAfterSourceHandled);
void CFRunLoopStop(CFRunLoopRef rl);
void CFRunLoopWakeUp(CFRunLoopRef rl);
Boolean CFRunLoopIsWaiting(CFRunLoopRef rl);
void CFRunLoopPerformBlock(CFRunLoopRef rl, CFTypeRef mode, void (^block)(void));
CFRunLoopObserverRef CFRunLoopObserverCreate(CFAllocatorRef allocator, CFOptionFlags activities,
    Boolean repeats, CFIndex order, CFRunLoopObserverCallBack callout, CFRunLoopObserverContext *context)
    CF_RETURNS_RETAINED;
CFRunLoopObserverRef CFRunLoopObserverCreateWithHandler(CFAllocatorRef allocator, CFOptionFlags activities,
    Boolean repeats, CFIndex order, void (^block)(CFRunLoopObserverRef observer, CFRunLoopActivity activity))
    CF_RETURNS_RETAINED;
void CFRunLoopAddObserver(CFRunLoopRef rl, CFRunLoopObserverRef observer, CFRunLoopMode mode);
void CFRunLoopRemoveObserver(CFRunLoopRef rl, CFRunLoopObserverRef observer, CFRunLoopMode mode);
Boolean CFRunLoopContainsObserver(CFRunLoopRef rl, CFRunLoopObserverRef observer, CFRunLoopMode mode);
void CFRunLoopObserverInvalidate(CFRunLoopObserverRef observer);
Boolean CFRunLoopObserverIsValid(CFRunLoopObserverRef observer);
CFRunLoopTimerRef CFRunLoopTimerCreate(CFAllocatorRef allocator, CFAbsoluteTime fireDate, CFTimeInterval interval,
    CFOptionFlags flags, CFIndex order, CFRunLoopTimerCallBack callout, CFRunLoopTimerContext *context)
    CF_RETURNS_RETAINED;
#ifdef __BLOCKS__
CFRunLoopTimerRef CFRunLoopTimerCreateWithHandler(CFAllocatorRef allocator, CFAbsoluteTime fireDate, CFTimeInterval interval,
    CFOptionFlags flags, CFIndex order, void (^block)(CFRunLoopTimerRef timer)) CF_RETURNS_RETAINED;
#endif
CFAbsoluteTime CFRunLoopTimerGetNextFireDate(CFRunLoopTimerRef timer);
void CFRunLoopTimerSetNextFireDate(CFRunLoopTimerRef timer, CFAbsoluteTime fireDate);
CFTimeInterval CFRunLoopTimerGetInterval(CFRunLoopTimerRef timer);
void CFRunLoopTimerInvalidate(CFRunLoopTimerRef timer);
Boolean CFRunLoopTimerIsValid(CFRunLoopTimerRef timer);
void CFRunLoopAddTimer(CFRunLoopRef rl, CFRunLoopTimerRef timer, CFRunLoopMode mode);
void CFRunLoopRemoveTimer(CFRunLoopRef rl, CFRunLoopTimerRef timer, CFRunLoopMode mode);
Boolean CFRunLoopContainsTimer(CFRunLoopRef rl, CFRunLoopTimerRef timer, CFRunLoopMode mode);
CFRunLoopSourceRef CFRunLoopSourceCreate(CFAllocatorRef allocator, CFIndex order, CFRunLoopSourceContext *context)
    CF_RETURNS_RETAINED;
void CFRunLoopSourceSignal(CFRunLoopSourceRef source);
void CFRunLoopSourceInvalidate(CFRunLoopSourceRef source);
Boolean CFRunLoopSourceIsValid(CFRunLoopSourceRef source);
void CFRunLoopAddSource(CFRunLoopRef rl, CFRunLoopSourceRef source, CFRunLoopMode mode);
void CFRunLoopRemoveSource(CFRunLoopRef rl, CFRunLoopSourceRef source, CFRunLoopMode mode);
Boolean CFRunLoopContainsSource(CFRunLoopRef rl, CFRunLoopSourceRef source, CFRunLoopMode mode);

/* ---- bundles ---- */
extern const CFStringRef kCFBundleInfoDictionaryVersionKey, kCFBundleExecutableKey, kCFBundleIdentifierKey,
    kCFBundleVersionKey, kCFBundleDevelopmentRegionKey, kCFBundleNameKey, kCFBundleLocalizationsKey;
CFBundleRef CFBundleGetMainBundle(void);
CFBundleRef CFBundleCreate(CFAllocatorRef, CFURLRef) CF_RETURNS_RETAINED;
CFURLRef CFBundleCopyBundleURL(CFBundleRef) CF_RETURNS_RETAINED;
CFURLRef CFBundleCopyResourcesDirectoryURL(CFBundleRef) CF_RETURNS_RETAINED;
CFURLRef CFBundleCopyResourceURL(CFBundleRef, CFStringRef resourceName, CFStringRef resourceType, CFStringRef subDirName) CF_RETURNS_RETAINED;
CFURLRef CFBundleCopyResourceURLForLocalization(CFBundleRef, CFStringRef resourceName, CFStringRef resourceType, CFStringRef subDirName, CFStringRef localizationName) CF_RETURNS_RETAINED;
CFArrayRef CFBundleCopyResourceURLsOfType(CFBundleRef, CFStringRef resourceType, CFStringRef subDirName) CF_RETURNS_RETAINED;
CFArrayRef CFBundleCopyResourceURLsOfTypeForLocalization(CFBundleRef, CFStringRef resourceType, CFStringRef subDirName, CFStringRef localizationName) CF_RETURNS_RETAINED;
CFURLRef CFBundleCopyBuiltInPlugInsURL(CFBundleRef) CF_RETURNS_RETAINED;
CFURLRef CFBundleCopyPrivateFrameworksURL(CFBundleRef) CF_RETURNS_RETAINED;
CFURLRef CFBundleCopyExecutableURL(CFBundleRef) CF_RETURNS_RETAINED;
CFURLRef CFBundleCopyAuxiliaryExecutableURL(CFBundleRef, CFStringRef executableName) CF_RETURNS_RETAINED;
CFStringRef CFBundleGetIdentifier(CFBundleRef);
CFDictionaryRef CFBundleGetInfoDictionary(CFBundleRef);
CFTypeRef CFBundleGetValueForInfoDictionaryKey(CFBundleRef, CFStringRef key);
CFBundleRef CFBundleGetBundleWithIdentifier(CFStringRef bundleID);
void *CFBundleGetFunctionPointerForName(CFBundleRef, CFStringRef functionName);
void *CFBundleGetDataPointerForName(CFBundleRef, CFStringRef symbolName);
Boolean CFBundleLoadExecutable(CFBundleRef);

/* Plug-ins: bundles whose Info.plist lists CFPlugInFactories and CFPlugInTypes. */
typedef struct __CFBundle *CFPlugInRef;
typedef void *(*CFPlugInFactoryFunction)(CFAllocatorRef allocator, CFUUIDRef typeUUID);
CFTypeID CFPlugInGetTypeID(void);
CFPlugInRef CFPlugInCreate(CFAllocatorRef, CFURLRef plugInURL) CF_RETURNS_RETAINED;
CFBundleRef CFPlugInGetBundle(CFPlugInRef);
CFPlugInRef CFBundleGetPlugIn(CFBundleRef);
CFArrayRef CFPlugInFindFactoriesForPlugInType(CFUUIDRef typeUUID) CF_RETURNS_RETAINED;
CFArrayRef CFPlugInFindFactoriesForPlugInTypeInPlugIn(CFUUIDRef typeUUID, CFPlugInRef) CF_RETURNS_RETAINED;
void *CFPlugInInstanceCreate(CFAllocatorRef, CFUUIDRef factoryUUID, CFUUIDRef typeUUID);
Boolean CFPlugInRegisterFactoryFunction(CFUUIDRef factoryUUID, CFPlugInFactoryFunction);
Boolean CFPlugInRegisterFactoryFunctionByName(CFUUIDRef factoryUUID, CFPlugInRef, CFStringRef functionName);
Boolean CFPlugInUnregisterFactory(CFUUIDRef factoryUUID);
Boolean CFPlugInRegisterPlugInType(CFUUIDRef factoryUUID, CFUUIDRef typeUUID);
Boolean CFPlugInUnregisterPlugInType(CFUUIDRef factoryUUID, CFUUIDRef typeUUID);
void CFPlugInAddInstanceForFactory(CFUUIDRef factoryUUID);
void CFPlugInRemoveInstanceForFactory(CFUUIDRef factoryUUID);
CFDictionaryRef CFBundleCopyInfoDictionaryInDirectory(CFURLRef bundleURL) CF_RETURNS_RETAINED;
CFDictionaryRef CFBundleCopyInfoDictionaryForURL(CFURLRef url) CF_RETURNS_RETAINED;
CFArrayRef CFBundleCopyExecutableArchitecturesForURL(CFURLRef url) CF_RETURNS_RETAINED;

void CFLog(CFOptionFlags level, CFStringRef format, ...);
CFURLRef CFCopyHomeDirectoryURL(void) CF_RETURNS_RETAINED;
CFIndex CFPropertyListWrite(CFTypeRef propertyList, CFWriteStreamRef stream, CFIndex format, CFOptionFlags options, CFErrorRef *error);
CFTypeID CFSocketGetTypeID(void);
CFTypeID CFFileDescriptorGetTypeID(void);

typedef CF_ENUM(CFIndex, CFURLComponentType) {
    kCFURLComponentScheme = 1, kCFURLComponentNetLocation, kCFURLComponentPath, kCFURLComponentResourceSpecifier, kCFURLComponentUser,
    kCFURLComponentPassword, kCFURLComponentUserInfo, kCFURLComponentHost, kCFURLComponentPort, kCFURLComponentParameterString,
    kCFURLComponentQuery, kCFURLComponentFragment,
};
CFIndex CFURLGetBytes(CFURLRef url, uint8_t *buffer, CFIndex length);
CFRange CFURLGetByteRangeForComponent(CFURLRef url, CFURLComponentType component, CFRange *rangeIncludingSeparators);
void CFURLClearResourcePropertyCache(CFURLRef url);
void CFURLClearResourcePropertyCacheForKey(CFURLRef url, CFStringRef key);
void CFURLSetTemporaryResourcePropertyForKey(CFURLRef url, CFStringRef key, CFTypeRef value);

CFDictionaryRef CFAttributedStringGetAttributesAndLongestEffectiveRange(CFAttributedStringRef, CFIndex, CFRange inRange, CFRange *);
CFTypeRef CFAttributedStringGetAttributeAndLongestEffectiveRange(CFAttributedStringRef, CFIndex, CFStringRef name, CFRange inRange, CFRange *);

/* ---- CFUserNotification ---- */
typedef struct CF_BRIDGED(id) __CFUserNotification *CFUserNotificationRef;
typedef void (*CFUserNotificationCallBack)(CFUserNotificationRef notification, CFOptionFlags responseFlags);
enum {
    kCFUserNotificationStopAlertLevel = 0, kCFUserNotificationNoteAlertLevel = 1, kCFUserNotificationCautionAlertLevel = 2,
    kCFUserNotificationPlainAlertLevel = 3,
    kCFUserNotificationDefaultResponse = 0, kCFUserNotificationAlternateResponse = 1, kCFUserNotificationOtherResponse = 2,
    kCFUserNotificationCancelResponse = 3,
    kCFUserNotificationNoDefaultButtonFlag = 1 << 5, kCFUserNotificationUseRadioButtonsFlag = 1 << 6,
};
static inline CFOptionFlags CFUserNotificationCheckBoxChecked(CFIndex i) { return (CFOptionFlags)1 << (8 + i); }
static inline CFOptionFlags CFUserNotificationSecureTextField(CFIndex i) { return (CFOptionFlags)1 << (16 + i); }
static inline CFOptionFlags CFUserNotificationPopUpSelection(CFIndex n) { return (CFOptionFlags)n << 24; }
extern const CFStringRef kCFUserNotificationAlertAccessibilityIdentifierKey,
    kCFUserNotificationAlertHeaderKey,
    kCFUserNotificationAlertMessageKey,
    kCFUserNotificationAlertTopMostKey,
    kCFUserNotificationAlternateButtonAccessibilityIdentifierKey,
    kCFUserNotificationAlternateButtonTitleKey,
    kCFUserNotificationCheckBoxTitlesKey,
    kCFUserNotificationDefaultButtonAccessibilityIdentifierKey,
    kCFUserNotificationDefaultButtonTitleKey,
    kCFUserNotificationIconURLKey,
    kCFUserNotificationKeyboardTypesKey,
    kCFUserNotificationLocalizationURLKey,
    kCFUserNotificationOtherButtonAccessibilityIdentifierKey,
    kCFUserNotificationOtherButtonTitleKey,
    kCFUserNotificationPopUpSelectionKey,
    kCFUserNotificationPopUpTitlesKey,
    kCFUserNotificationProgressIndicatorValueKey,
    kCFUserNotificationSoundURLKey,
    kCFUserNotificationTextFieldTitlesKey,
    kCFUserNotificationTextFieldValuesKey;
CFTypeID CFUserNotificationGetTypeID(void);
CFUserNotificationRef CFUserNotificationCreate(CFAllocatorRef, CFTimeInterval timeout, CFOptionFlags flags, int32_t *error,
    CFDictionaryRef dictionary) CF_RETURNS_RETAINED;
int32_t CFUserNotificationReceiveResponse(CFUserNotificationRef, CFTimeInterval timeout, CFOptionFlags *responseFlags);
CFStringRef CFUserNotificationGetResponseValue(CFUserNotificationRef, CFStringRef key, CFIndex index);
CFDictionaryRef CFUserNotificationGetResponseDictionary(CFUserNotificationRef);
int32_t CFUserNotificationUpdate(CFUserNotificationRef, CFTimeInterval timeout, CFOptionFlags flags, CFDictionaryRef dictionary);
int32_t CFUserNotificationCancel(CFUserNotificationRef);
CFRunLoopSourceRef CFUserNotificationCreateRunLoopSource(CFAllocatorRef, CFUserNotificationRef, CFUserNotificationCallBack callout,
    CFIndex order) CF_RETURNS_RETAINED;
int32_t CFUserNotificationDisplayNotice(CFTimeInterval timeout, CFOptionFlags flags, CFURLRef iconURL, CFURLRef soundURL,
    CFURLRef localizationURL, CFStringRef header, CFStringRef message, CFStringRef defaultButtonTitle);
int32_t CFUserNotificationDisplayAlert(CFTimeInterval timeout, CFOptionFlags flags, CFURLRef iconURL, CFURLRef soundURL,
    CFURLRef localizationURL, CFStringRef header, CFStringRef message, CFStringRef defaultButtonTitle, CFStringRef alternateButtonTitle,
    CFStringRef otherButtonTitle, CFOptionFlags *responseFlags);
#endif
