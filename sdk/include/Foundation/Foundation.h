/* bitten SDK: the part of Foundation that bitten implements so far.
 * Written from the public API documentation; grows with the framework. */
#ifndef BITTEN_FOUNDATION_H
#define BITTEN_FOUNDATION_H
#include <stdarg.h>
#include <stddef.h>
#include <stdint.h>
#include <objc/runtime.h>
#include <objc/NSObject.h>
#include <CoreFoundation/CoreFoundation.h>

#include <CoreGraphics/CGGeometry.h>
#include <dispatch/dispatch.h>
typedef CGPoint NSPoint;
typedef CGSize NSSize;
typedef CGRect NSRect;
typedef struct NSEdgeInsets { CGFloat top, left, bottom, right; } NSEdgeInsets;
static inline NSRect NSMakeRect(CGFloat x, CGFloat y, CGFloat w, CGFloat h) { return CGRectMake(x, y, w, h); }
static inline NSPoint NSMakePoint(CGFloat x, CGFloat y) { return CGPointMake(x, y); }
static inline NSSize NSMakeSize(CGFloat w, CGFloat h) { return CGSizeMake(w, h); }
extern const NSPoint NSZeroPoint;
extern const NSSize NSZeroSize;
extern const NSRect NSZeroRect;
extern const NSEdgeInsets NSEdgeInsetsZero;
typedef NS_ENUM(NSUInteger, NSRectEdge) {
    NSRectEdgeMinX = 0, NSRectEdgeMinY = 1, NSRectEdgeMaxX = 2, NSRectEdgeMaxY = 3,
    NSMinXEdge = NSRectEdgeMinX, NSMinYEdge = NSRectEdgeMinY, NSMaxXEdge = NSRectEdgeMaxX, NSMaxYEdge = NSRectEdgeMaxY
};
static inline NSEdgeInsets NSEdgeInsetsMake(CGFloat top, CGFloat left, CGFloat bottom, CGFloat right) {
    NSEdgeInsets e = {top, left, bottom, right};
    return e;
}
BOOL NSEdgeInsetsEqual(NSEdgeInsets a, NSEdgeInsets b);
static inline CGFloat NSMinX(NSRect r) { return r.origin.x; }
static inline CGFloat NSMinY(NSRect r) { return r.origin.y; }
static inline CGFloat NSMaxX(NSRect r) { return r.origin.x + r.size.width; }
static inline CGFloat NSMaxY(NSRect r) { return r.origin.y + r.size.height; }
static inline CGFloat NSMidX(NSRect r) { return r.origin.x + r.size.width / 2; }
static inline CGFloat NSMidY(NSRect r) { return r.origin.y + r.size.height / 2; }
static inline CGFloat NSWidth(NSRect r) { return r.size.width; }
static inline CGFloat NSHeight(NSRect r) { return r.size.height; }
BOOL NSPointInRect(NSPoint p, NSRect r);
static inline BOOL NSEqualRects(NSRect a, NSRect b) {
    return a.origin.x == b.origin.x && a.origin.y == b.origin.y && a.size.width == b.size.width &&
           a.size.height == b.size.height;
}
static inline BOOL NSEqualSizes(NSSize a, NSSize b) { return a.width == b.width && a.height == b.height; }
static inline BOOL NSEqualPoints(NSPoint a, NSPoint b) { return a.x == b.x && a.y == b.y; }
static inline BOOL NSIsEmptyRect(NSRect r) { return !(r.size.width > 0 && r.size.height > 0); }
NSRect NSOffsetRect(NSRect r, CGFloat dx, CGFloat dy);
NSRect NSInsetRect(NSRect r, CGFloat dx, CGFloat dy);
NSRect NSIntegralRect(NSRect r);
NSRect NSIntegralRectWithOptions(NSRect r, unsigned long long options);
NSRect NSUnionRect(NSRect a, NSRect b);
NSRect NSIntersectionRect(NSRect a, NSRect b);
BOOL NSIntersectsRect(NSRect a, NSRect b);
BOOL NSContainsRect(NSRect a, NSRect b);
BOOL NSMouseInRect(NSPoint p, NSRect r, BOOL flipped);
void NSDivideRect(NSRect r, NSRect *slice, NSRect *rem, CGFloat amount, NSRectEdge edge);
NSString *NSStringFromRect(NSRect r);
NSString *NSStringFromPoint(NSPoint p);
NSString *NSStringFromSize(NSSize s);
NSRect NSRectFromString(NSString *s);
NSPoint NSPointFromString(NSString *s);
NSSize NSSizeFromString(NSString *s);
typedef double NSTimeInterval NS_SWIFT_NAME(TimeInterval);
typedef unsigned short unichar;
typedef struct _NSZone NSZone;
enum { NSNotFound = NSIntegerMax };
typedef struct _NSRange {
    NSUInteger location, length;
} NSRange;
typedef NSRange *NSRangePointer;
static inline NSRange NSMakeRange(NSUInteger loc, NSUInteger len) {
    NSRange r = {loc, len};
    return r;
}
static inline NSUInteger NSMaxRange(NSRange r) { return r.location + r.length; }
static inline BOOL NSLocationInRange(NSUInteger loc, NSRange r) { return loc - r.location < r.length; }
static inline BOOL NSEqualRanges(NSRange a, NSRange b) { return a.location == b.location && a.length == b.length; }
NSRange NSUnionRange(NSRange a, NSRange b);
NSRange NSIntersectionRange(NSRange a, NSRange b);
@class NSString;
NSString *NSStringFromRange(NSRange r);
NSRange NSRangeFromString(NSString *s);
/* NSDecimal: (-1)^isNegative * mantissa * 10^exponent, the mantissa a
 * 128-bit integer in 16-bit words, least significant first. Swift calls it
 * Decimal. */
#define NSDecimalMaxSize 8
#define NSDecimalNoScale 32767
typedef struct {
    signed int _exponent : 8;
    unsigned int _length : 4;
    unsigned int _isNegative : 1;
    unsigned int _isCompact : 1;
    unsigned int _reserved : 18;
    unsigned short _mantissa[NSDecimalMaxSize];
} NSDecimal;
typedef NS_CLOSED_ENUM(NSUInteger, NSRoundingMode) {
    NSRoundPlain NS_SWIFT_NAME(plain), NSRoundDown NS_SWIFT_NAME(down), NSRoundUp NS_SWIFT_NAME(up),
    NSRoundBankers NS_SWIFT_NAME(bankers)
};
typedef NS_CLOSED_ENUM(NSUInteger, NSCalculationError) {
    NSCalculationNoError = 0, NSCalculationLossOfPrecision, NSCalculationUnderflow, NSCalculationOverflow,
    NSCalculationDivideByZero
};
void NSDecimalRound(NSDecimal *result, const NSDecimal *number, NSInteger scale, NSRoundingMode roundingMode);
NSCalculationError NSDecimalAdd(NSDecimal *result, const NSDecimal *leftOperand, const NSDecimal *rightOperand, NSRoundingMode roundingMode);
NSCalculationError NSDecimalSubtract(NSDecimal *result, const NSDecimal *leftOperand, const NSDecimal *rightOperand, NSRoundingMode roundingMode);
NSCalculationError NSDecimalMultiply(NSDecimal *result, const NSDecimal *leftOperand, const NSDecimal *rightOperand, NSRoundingMode roundingMode);
NSCalculationError NSDecimalDivide(NSDecimal *result, const NSDecimal *leftOperand, const NSDecimal *rightOperand, NSRoundingMode roundingMode);
NSCalculationError NSDecimalPower(NSDecimal *result, const NSDecimal *number, NSUInteger power, NSRoundingMode roundingMode);
NSCalculationError NSDecimalMultiplyByPowerOf10(NSDecimal *result, const NSDecimal *number, short power, NSRoundingMode roundingMode);
void NSDecimalCopy(NSDecimal *destination, const NSDecimal *source);
void NSDecimalCompact(NSDecimal *number);
BOOL NSDecimalIsNotANumber(const NSDecimal *dcm);
typedef NS_CLOSED_ENUM(NSInteger, NSComparisonResult) {
    NSOrderedAscending = -1, NSOrderedSame = 0, NSOrderedDescending = 1
} NS_SWIFT_NAME(ComparisonResult);
typedef NSComparisonResult (^NSComparator)(id a, id b);
typedef NS_OPTIONS(NSUInteger, NSSortOptions) { NSSortConcurrent = 1UL << 0, NSSortStable = 1UL << 4 };
NSComparisonResult NSDecimalCompare(const NSDecimal *leftOperand, const NSDecimal *rightOperand);
typedef NSUInteger NSStringEncoding;
enum {
    NSASCIIStringEncoding = 1,
    NSUTF8StringEncoding = 4,
    NSISOLatin1StringEncoding = 5,
    NSMacOSRomanStringEncoding = 30,
    NSUTF16StringEncoding = 10,
    NSUTF16LittleEndianStringEncoding = 0x94000100,
    NSUTF16BigEndianStringEncoding = 0x90000100
};
typedef NS_OPTIONS(NSUInteger, NSStringCompareOptions) {
    NSCaseInsensitiveSearch NS_SWIFT_NAME(caseInsensitive) = 1,
    NSLiteralSearch NS_SWIFT_NAME(literal) = 2,
    NSBackwardsSearch NS_SWIFT_NAME(backwards) = 4,
    NSAnchoredSearch NS_SWIFT_NAME(anchored) = 8,
    NSNumericSearch NS_SWIFT_NAME(numeric) = 64,
    NSDiacriticInsensitiveSearch NS_SWIFT_NAME(diacriticInsensitive) = 128,
    NSWidthInsensitiveSearch NS_SWIFT_NAME(widthInsensitive) = 256,
    NSForcedOrderingSearch NS_SWIFT_NAME(forcedOrdering) = 512,
    NSRegularExpressionSearch NS_SWIFT_NAME(regularExpression) = 1024
} NS_SWIFT_NAME(NSString.CompareOptions);
typedef NS_OPTIONS(NSUInteger, NSStringEnumerationOptions) {
    NSStringEnumerationByLines NS_SWIFT_NAME(byLines) = 0,
    NSStringEnumerationByParagraphs NS_SWIFT_NAME(byParagraphs) = 1,
    NSStringEnumerationByComposedCharacterSequences NS_SWIFT_NAME(byComposedCharacterSequences) = 2,
    NSStringEnumerationByWords NS_SWIFT_NAME(byWords) = 3,
    NSStringEnumerationBySentences NS_SWIFT_NAME(bySentences) = 4,
    NSStringEnumerationByCaretPositions NS_SWIFT_NAME(byCaretPositions) = 5,
    NSStringEnumerationByDeletionClusters NS_SWIFT_NAME(byDeletionClusters) = 6,
    NSStringEnumerationReverse NS_SWIFT_NAME(reverse) = 1UL << 8,
    NSStringEnumerationSubstringNotRequired NS_SWIFT_NAME(substringNotRequired) = 1UL << 9,
    NSStringEnumerationLocalized NS_SWIFT_NAME(localized) = 1UL << 10
} NS_SWIFT_NAME(NSString.EnumerationOptions);

#define NS_FORMAT_FUNCTION(F, A) __attribute__((format(__NSString__, F, A)))
/* The object lives on while the pointer into it is used. */
#define NS_RETURNS_INNER_POINTER __attribute__((objc_returns_inner_pointer))
#define NS_REQUIRES_NIL_TERMINATION __attribute__((sentinel))

#pragma clang assume_nonnull begin

@class NSString, NSMutableString, NSArray<ObjectType>, NSMutableArray<ObjectType>,
    NSDictionary<KeyType, ObjectType>, NSMutableDictionary<KeyType, ObjectType>, NSData, NSNumber, NSError,
    NSEnumerator<ObjectType>, NSCharacterSet, NSDate, NSURL, NSSet<ObjectType>, NSNotification,
    NSIndexPath, NSIndexSet, NSMutableIndexSet, NSDateComponents, NSCalendar;

@protocol NSCopying
- (id)copyWithZone:(nullable NSZone *)zone;
@end
@protocol NSMutableCopying
- (id)mutableCopyWithZone:(nullable NSZone *)zone;
@end

typedef struct {
    unsigned long state;
    id __unsafe_unretained _Nullable *_Nullable itemsPtr;
    unsigned long *_Nullable mutationsPtr;
    unsigned long extra[5];
} NSFastEnumerationState;
@protocol NSFastEnumeration
- (NSUInteger)countByEnumeratingWithState:(NSFastEnumerationState *)state
                                  objects:(id __unsafe_unretained _Nullable [_Nonnull])buffer
                                    count:(NSUInteger)len;
@end


__attribute__((swift_bridge("Swift.String")))
@interface NSString : NSObject <NSCopying, NSMutableCopying>
+ (instancetype)string;
+ (nullable instancetype)stringWithUTF8String:(const char *)cString;
+ (nullable instancetype)stringWithCString:(const char *)cString encoding:(NSStringEncoding)encoding;
+ (instancetype)stringWithString:(NSString *)string;
+ (instancetype)stringWithFormat:(NSString *)format, ... NS_FORMAT_FUNCTION(1, 2);
- (nullable instancetype)initWithUTF8String:(const char *)cString;
- (nullable instancetype)initWithCString:(const char *)cString encoding:(NSStringEncoding)encoding;
- (nullable instancetype)initWithBytes:(const void *)bytes length:(NSUInteger)length encoding:(NSStringEncoding)encoding;
- (nullable instancetype)initWithData:(NSData *)data encoding:(NSStringEncoding)encoding;
- (instancetype)initWithString:(NSString *)string;
- (instancetype)initWithFormat:(NSString *)format, ... NS_FORMAT_FUNCTION(1, 2);
- (instancetype)initWithFormat:(NSString *)format arguments:(va_list)args NS_FORMAT_FUNCTION(1, 0);
- (instancetype)initWithFormat:(NSString *)format locale:(nullable id)locale, ... NS_FORMAT_FUNCTION(1, 3);
- (instancetype)initWithFormat:(NSString *)format locale:(nullable id)locale arguments:(va_list)args NS_FORMAT_FUNCTION(1, 0);
+ (instancetype)localizedStringWithFormat:(NSString *)format, ... NS_FORMAT_FUNCTION(1, 2);
+ (instancetype)stringWithCharacters:(const unichar *)characters length:(NSUInteger)length;
- (instancetype)initWithCharacters:(const unichar *)characters length:(NSUInteger)length;
@property (readonly) NSUInteger length;
- (unichar)characterAtIndex:(NSUInteger)index;
- (void)getCharacters:(unichar *)buffer;
- (void)getCharacters:(unichar *)buffer range:(NSRange)range;
@property (readonly, nullable) const char *UTF8String;
- (nullable const char *)cStringUsingEncoding:(NSStringEncoding)encoding;
- (BOOL)getCString:(char *)buffer maxLength:(NSUInteger)maxBufferCount encoding:(NSStringEncoding)encoding;
- (NSUInteger)lengthOfBytesUsingEncoding:(NSStringEncoding)encoding;
- (nullable NSData *)dataUsingEncoding:(NSStringEncoding)encoding;
- (nullable NSData *)dataUsingEncoding:(NSStringEncoding)encoding allowLossyConversion:(BOOL)lossy;
- (BOOL)canBeConvertedToEncoding:(NSStringEncoding)encoding;
- (BOOL)isEqualToString:(NSString *)string;
- (NSComparisonResult)compare:(NSString *)string;
- (NSComparisonResult)compare:(NSString *)string options:(NSStringCompareOptions)mask;
- (NSComparisonResult)caseInsensitiveCompare:(NSString *)string;
- (BOOL)hasPrefix:(NSString *)prefix;
- (BOOL)hasSuffix:(NSString *)suffix;
- (BOOL)containsString:(NSString *)string;
- (NSRange)rangeOfString:(NSString *)string;
- (NSRange)rangeOfString:(NSString *)string options:(NSStringCompareOptions)mask;
- (NSRange)rangeOfString:(NSString *)string options:(NSStringCompareOptions)mask range:(NSRange)range;
- (NSRange)rangeOfComposedCharacterSequenceAtIndex:(NSUInteger)index;
- (NSRange)rangeOfComposedCharacterSequencesForRange:(NSRange)range;
- (void)getLineStart:(nullable NSUInteger *)startPtr end:(nullable NSUInteger *)lineEndPtr
         contentsEnd:(nullable NSUInteger *)contentsEndPtr forRange:(NSRange)range;
- (void)enumerateSubstringsInRange:(NSRange)range options:(NSStringEnumerationOptions)opts
                        usingBlock:(void (^)(NSString *_Nullable substring, NSRange substringRange, NSRange enclosingRange, BOOL *stop))block;
- (void)enumerateLinesUsingBlock:(void (^)(NSString *line, BOOL *stop))block;
@property (nullable, readonly, copy) NSString *stringByRemovingPercentEncoding;
- (void)getParagraphStart:(nullable NSUInteger *)startPtr end:(nullable NSUInteger *)parEndPtr
              contentsEnd:(nullable NSUInteger *)contentsEndPtr forRange:(NSRange)range;
- (NSRange)lineRangeForRange:(NSRange)range;
- (NSRange)paragraphRangeForRange:(NSRange)range;
- (NSComparisonResult)localizedCompare:(NSString *)string;
- (NSComparisonResult)localizedCaseInsensitiveCompare:(NSString *)string;
- (NSComparisonResult)localizedStandardCompare:(NSString *)string;
- (BOOL)localizedCaseInsensitiveContainsString:(NSString *)str;
- (NSString *)stringByAbbreviatingWithTildeInPath;
- (NSString *)substringFromIndex:(NSUInteger)from;
- (NSString *)substringToIndex:(NSUInteger)to;
- (NSString *)substringWithRange:(NSRange)range;
- (NSString *)stringByAppendingString:(NSString *)string;
- (NSString *)stringByAppendingFormat:(NSString *)format, ... NS_FORMAT_FUNCTION(1, 2);
- (NSString *)stringByReplacingCharactersInRange:(NSRange)range withString:(NSString *)replacement;
- (NSString *)stringByReplacingOccurrencesOfString:(NSString *)target withString:(NSString *)replacement;
- (NSArray *)componentsSeparatedByString:(NSString *)separator;
@property (readonly, copy) NSString *lowercaseString;
@property (readonly, copy) NSString *uppercaseString;
@property (readonly, copy) NSString *decomposedStringWithCanonicalMapping;
@property (readonly, copy) NSString *precomposedStringWithCanonicalMapping;
@property (readonly, copy) NSString *decomposedStringWithCompatibilityMapping;
@property (readonly, copy) NSString *precomposedStringWithCompatibilityMapping;
@property (readonly) int intValue;
@property (readonly) NSInteger integerValue;
@property (readonly) long long longLongValue;
@property (readonly) double doubleValue;
@property (readonly) float floatValue;
@property (readonly) BOOL boolValue;
@property (readonly, copy) NSString *lastPathComponent;
@property (readonly, copy) NSString *pathExtension;
@property (readonly, copy) NSString *stringByDeletingLastPathComponent;
@property (readonly, copy) NSString *stringByDeletingPathExtension;
- (NSString *)stringByAppendingPathComponent:(NSString *)component;
- (NSString *)stringByAppendingPathExtension:(NSString *)extension;
@property (readonly, copy) NSArray<NSString *> *pathComponents;
+ (NSString *)pathWithComponents:(NSArray<NSString *> *)components;
@property (readonly, getter=isAbsolutePath) BOOL absolutePath;
@property (readonly, copy) NSString *stringByExpandingTildeInPath;
@property (readonly, copy) NSString *stringByStandardizingPath;
@property (readonly, copy) NSString *stringByResolvingSymlinksInPath;
@property (readonly) const char *fileSystemRepresentation;
- (BOOL)getFileSystemRepresentation:(char *)cname maxLength:(NSUInteger)max;
@property (readonly, copy) NSString *capitalizedString;
@property (readonly, copy) NSString *localizedLowercaseString, *localizedUppercaseString, *localizedCapitalizedString;
- (NSString *)stringByTrimmingCharactersInSet:(NSCharacterSet *)set;
- (NSArray<NSString *> *)componentsSeparatedByCharactersInSet:(NSCharacterSet *)set;
- (NSRange)rangeOfCharacterFromSet:(NSCharacterSet *)set;
- (NSRange)rangeOfCharacterFromSet:(NSCharacterSet *)searchSet options:(NSStringCompareOptions)mask;
- (NSRange)rangeOfCharacterFromSet:(NSCharacterSet *)searchSet options:(NSStringCompareOptions)mask range:(NSRange)rangeOfReceiverToSearch;
- (nullable NSString *)stringByAddingPercentEncodingWithAllowedCharacters:(NSCharacterSet *)allowedCharacters;
- (NSString *)stringByPaddingToLength:(NSUInteger)length withString:(NSString *)pad startingAtIndex:(NSUInteger)index;
+ (nullable instancetype)stringWithContentsOfFile:(NSString *)path encoding:(NSStringEncoding)enc error:(NSError **)error;
- (nullable instancetype)initWithContentsOfFile:(NSString *)path encoding:(NSStringEncoding)enc error:(NSError **)error;
- (BOOL)writeToFile:(NSString *)path atomically:(BOOL)atomically encoding:(NSStringEncoding)enc error:(NSError **)error;
+ (nullable instancetype)stringWithContentsOfURL:(NSURL *)url encoding:(NSStringEncoding)enc error:(NSError **)error;
- (nullable instancetype)initWithContentsOfURL:(NSURL *)url encoding:(NSStringEncoding)enc error:(NSError **)error;
- (BOOL)writeToURL:(NSURL *)url atomically:(BOOL)atomically encoding:(NSStringEncoding)enc error:(NSError **)error;
@end

@interface NSMutableString : NSString
+ (instancetype)stringWithCapacity:(NSUInteger)capacity;
- (instancetype)initWithCapacity:(NSUInteger)capacity;
- (void)appendString:(NSString *)string;
- (void)appendFormat:(NSString *)format, ... NS_FORMAT_FUNCTION(1, 2);
- (void)setString:(NSString *)string;
- (void)insertString:(NSString *)string atIndex:(NSUInteger)index;
- (void)deleteCharactersInRange:(NSRange)range;
- (void)replaceCharactersInRange:(NSRange)range withString:(NSString *)string;
- (NSUInteger)replaceOccurrencesOfString:(NSString *)target withString:(NSString *)replacement
                                 options:(NSStringCompareOptions)options range:(NSRange)searchRange;
@end

@interface NSValue : NSObject <NSCopying>
@end

@interface NSNumber : NSValue
+ (NSNumber *)numberWithChar:(char)value;
+ (NSNumber *)numberWithUnsignedChar:(unsigned char)value;
+ (NSNumber *)numberWithShort:(short)value;
+ (NSNumber *)numberWithUnsignedShort:(unsigned short)value;
+ (NSNumber *)numberWithInt:(int)value;
+ (NSNumber *)numberWithUnsignedInt:(unsigned int)value;
+ (NSNumber *)numberWithLong:(long)value;
+ (NSNumber *)numberWithUnsignedLong:(unsigned long)value;
+ (NSNumber *)numberWithLongLong:(long long)value;
+ (NSNumber *)numberWithUnsignedLongLong:(unsigned long long)value;
+ (NSNumber *)numberWithFloat:(float)value;
+ (NSNumber *)numberWithDouble:(double)value;
+ (NSNumber *)numberWithBool:(BOOL)value;
+ (NSNumber *)numberWithInteger:(NSInteger)value;
+ (NSNumber *)numberWithUnsignedInteger:(NSUInteger)value;
- (NSNumber *)initWithChar:(char)value NS_SWIFT_NAME(init(value:));
- (NSNumber *)initWithUnsignedChar:(unsigned char)value NS_SWIFT_NAME(init(value:));
- (NSNumber *)initWithShort:(short)value NS_SWIFT_NAME(init(value:));
- (NSNumber *)initWithUnsignedShort:(unsigned short)value NS_SWIFT_NAME(init(value:));
- (NSNumber *)initWithInt:(int)value NS_SWIFT_NAME(init(value:));
- (NSNumber *)initWithUnsignedInt:(unsigned int)value NS_SWIFT_NAME(init(value:));
- (NSNumber *)initWithLongLong:(long long)value NS_SWIFT_NAME(init(value:));
- (NSNumber *)initWithUnsignedLongLong:(unsigned long long)value NS_SWIFT_NAME(init(value:));
- (NSNumber *)initWithFloat:(float)value NS_SWIFT_NAME(init(value:));
- (NSNumber *)initWithDouble:(double)value NS_SWIFT_NAME(init(value:));
- (NSNumber *)initWithBool:(BOOL)value NS_SWIFT_NAME(init(value:));
- (NSNumber *)initWithInteger:(NSInteger)value NS_SWIFT_NAME(init(value:));
- (NSNumber *)initWithUnsignedInteger:(NSUInteger)value NS_SWIFT_NAME(init(value:));
- (NSNumber *)initWithLong:(long)value __attribute__((availability(swift, unavailable)));
- (NSNumber *)initWithUnsignedLong:(unsigned long)value __attribute__((availability(swift, unavailable)));
/* Swift names as Apple's SDK gives them: sized integers, and intValue an Int */
@property (readonly) char charValue NS_SWIFT_NAME(int8Value);
@property (readonly) unsigned char unsignedCharValue NS_SWIFT_NAME(uint8Value);
@property (readonly) int intValue NS_SWIFT_NAME(int32Value);
@property (readonly) unsigned int unsignedIntValue NS_SWIFT_NAME(uint32Value);
@property (readonly) short shortValue NS_SWIFT_NAME(int16Value);
@property (readonly) unsigned short unsignedShortValue NS_SWIFT_NAME(uint16Value);
@property (readonly) long longValue NS_SWIFT_NAME(intValue);
@property (readonly) unsigned long unsignedLongValue NS_SWIFT_NAME(uintValue);
@property (readonly) long long longLongValue NS_SWIFT_NAME(int64Value);
@property (readonly) unsigned long long unsignedLongLongValue NS_SWIFT_NAME(uint64Value);
@property (readonly) float floatValue;
@property (readonly) double doubleValue;
@property (readonly) BOOL boolValue;
@property (readonly) NSInteger integerValue;
@property (readonly) NSUInteger unsignedIntegerValue;
@property (readonly, copy) NSString *stringValue;
@property (readonly) const char *objCType NS_RETURNS_INNER_POINTER;
- (NSComparisonResult)compare:(NSNumber *)other;
- (BOOL)isEqualToNumber:(NSNumber *)number;
@end

__attribute__((swift_bridge("Swift.Array")))
@interface NSArray<__covariant ObjectType> : NSObject <NSCopying, NSMutableCopying, NSFastEnumeration>
+ (instancetype)array;
+ (instancetype)arrayWithObject:(ObjectType)object;
+ (instancetype)arrayWithObjects:(const ObjectType _Nonnull [_Nullable])objects count:(NSUInteger)count;
+ (instancetype)arrayWithObjects:(nullable ObjectType)first, ... NS_REQUIRES_NIL_TERMINATION;
+ (instancetype)arrayWithArray:(NSArray<ObjectType> *)array;
- (instancetype)initWithObjects:(const ObjectType _Nonnull [_Nullable])objects count:(NSUInteger)count;
- (instancetype)initWithObjects:(nullable ObjectType)first, ... NS_REQUIRES_NIL_TERMINATION;
- (instancetype)initWithArray:(NSArray<ObjectType> *)array;
- (instancetype)initWithArray:(NSArray<ObjectType> *)array copyItems:(BOOL)flag;
@property (readonly) NSUInteger count;
- (ObjectType)objectAtIndex:(NSUInteger)index;
- (ObjectType)objectAtIndexedSubscript:(NSUInteger)index;
@property (readonly) ObjectType firstObject;
@property (readonly) ObjectType lastObject;
- (BOOL)containsObject:(ObjectType)object;
- (NSUInteger)indexOfObject:(ObjectType)object;
- (NSUInteger)indexOfObjectIdenticalTo:(ObjectType)anObject;
- (NSArray<ObjectType> *)arrayByAddingObject:(ObjectType)object;
- (NSArray<ObjectType> *)arrayByAddingObjectsFromArray:(NSArray<ObjectType> *)otherArray;
- (NSArray<ObjectType> *)subarrayWithRange:(NSRange)range;
- (NSString *)componentsJoinedByString:(NSString *)separator;
- (BOOL)isEqualToArray:(NSArray<ObjectType> *)other;
- (void)makeObjectsPerformSelector:(SEL)aSelector;
- (void)makeObjectsPerformSelector:(SEL)aSelector withObject:(nullable id)argument;
- (void)enumerateObjectsUsingBlock:(void (^)(ObjectType obj, NSUInteger idx, BOOL *stop))block;
- (NSArray<ObjectType> *)sortedArrayUsingComparator:(NSComparator)comparator;
- (NSArray<ObjectType> *)sortedArrayWithOptions:(NSSortOptions)opts usingComparator:(NSComparator)comparator;
- (NSArray<ObjectType> *)sortedArrayUsingSelector:(SEL)comparator;
- (NSEnumerator<ObjectType> *)objectEnumerator;
- (NSEnumerator<ObjectType> *)reverseObjectEnumerator;
- (NSUInteger)indexOfObjectPassingTest:(BOOL (^)(ObjectType obj, NSUInteger idx, BOOL *stop))predicate;
@end

@interface NSMutableArray<ObjectType> : NSArray<ObjectType>
+ (instancetype)arrayWithCapacity:(NSUInteger)capacity;
- (instancetype)initWithCapacity:(NSUInteger)capacity;
- (void)addObject:(ObjectType)object;
- (void)addObjectsFromArray:(NSArray<ObjectType> *)array;
- (void)insertObject:(ObjectType)object atIndex:(NSUInteger)index;
- (void)insertObjects:(NSArray<ObjectType> *)objects atIndexes:(NSIndexSet *)indexes;
- (void)removeObjectAtIndex:(NSUInteger)index;
- (void)removeObjectsAtIndexes:(NSIndexSet *)indexes;
- (void)removeLastObject;
- (void)removeObjectsInRange:(NSRange)range;
- (void)removeObject:(ObjectType)object;
- (void)removeObject:(ObjectType)object inRange:(NSRange)range;
- (void)removeObjectIdenticalTo:(ObjectType)anObject;
- (void)removeObjectIdenticalTo:(ObjectType)anObject inRange:(NSRange)range;
- (void)removeObjectsInArray:(NSArray<ObjectType> *)otherArray;
- (void)removeAllObjects;
- (void)replaceObjectAtIndex:(NSUInteger)index withObject:(ObjectType)object;
- (void)replaceObjectsAtIndexes:(NSIndexSet *)indexes withObjects:(NSArray<ObjectType> *)objects;
- (void)setObject:(ObjectType)object atIndexedSubscript:(NSUInteger)index;
- (void)setArray:(NSArray<ObjectType> *)otherArray;
- (void)sortUsingComparator:(NSComparator)comparator;
- (void)sortWithOptions:(NSSortOptions)opts usingComparator:(NSComparator)comparator;
- (void)exchangeObjectAtIndex:(NSUInteger)a withObjectAtIndex:(NSUInteger)b;
- (void)sortUsingSelector:(SEL)comparator;
- (void)sortUsingFunction:(NSInteger (*)(ObjectType, ObjectType, void *_Nullable))compare context:(nullable void *)context;
@end

__attribute__((swift_bridge("Swift.Dictionary")))
@interface NSDictionary<__covariant KeyType, __covariant ObjectType> : NSObject <NSCopying, NSMutableCopying, NSFastEnumeration>
+ (instancetype)dictionary;
+ (instancetype)dictionaryWithObject:(ObjectType)object forKey:(KeyType<NSCopying>)key;
+ (instancetype)dictionaryWithObjects:(const ObjectType _Nonnull [_Nullable])objects forKeys:(const KeyType<NSCopying> _Nonnull [_Nullable])keys count:(NSUInteger)count;
+ (instancetype)dictionaryWithObjects:(NSArray<ObjectType> *)objects forKeys:(NSArray<KeyType<NSCopying>> *)keys;
- (instancetype)initWithObjects:(NSArray<ObjectType> *)objects forKeys:(NSArray<KeyType<NSCopying>> *)keys;
+ (instancetype)dictionaryWithDictionary:(NSDictionary<KeyType, ObjectType> *)dictionary;
- (instancetype)initWithObjects:(const ObjectType _Nonnull [_Nullable])objects forKeys:(const KeyType<NSCopying> _Nonnull [_Nullable])keys count:(NSUInteger)count;
- (instancetype)initWithDictionary:(NSDictionary<KeyType, ObjectType> *)dictionary;
@property (readonly) NSUInteger count;
- (nullable ObjectType)objectForKey:(KeyType)key;
- (nullable ObjectType)objectForKeyedSubscript:(KeyType)key;
@property (readonly, copy) NSArray<KeyType> *allKeys;
@property (readonly, copy) NSArray<ObjectType> *allValues;
- (BOOL)isEqualToDictionary:(NSDictionary<KeyType, ObjectType> *)other;
- (BOOL)writeToFile:(NSString *)path atomically:(BOOL)useAuxiliaryFile;
- (BOOL)writeToURL:(NSURL *)url atomically:(BOOL)atomically;
- (void)enumerateKeysAndObjectsUsingBlock:(void (^)(KeyType key, ObjectType obj, BOOL *stop))block;
- (NSEnumerator<KeyType> *)keyEnumerator;
- (NSEnumerator<ObjectType> *)objectEnumerator;
- (NSArray<KeyType> *)allKeysForObject:(ObjectType)object;
- (NSArray<KeyType> *)keysSortedByValueUsingSelector:(SEL)comparator;
- (NSArray<KeyType> *)keysSortedByValueUsingComparator:(NSComparator NS_NOESCAPE)cmptr;
- (NSArray<KeyType> *)keysSortedByValueWithOptions:(NSSortOptions)opts usingComparator:(NSComparator NS_NOESCAPE)cmptr;
+ (nullable instancetype)dictionaryWithContentsOfFile:(NSString *)path;
+ (nullable instancetype)dictionaryWithContentsOfURL:(NSURL *)url;
+ (nullable instancetype)dictionaryWithContentsOfURL:(NSURL *)url error:(NSError **)error;
- (nullable instancetype)initWithContentsOfFile:(NSString *)path;
- (nullable instancetype)initWithContentsOfURL:(NSURL *)url;
- (nullable instancetype)initWithContentsOfURL:(NSURL *)url error:(NSError **)error;
@end

@interface NSMutableDictionary<KeyType, ObjectType> : NSDictionary<KeyType, ObjectType>
+ (instancetype)dictionaryWithCapacity:(NSUInteger)capacity;
- (instancetype)initWithCapacity:(NSUInteger)capacity;
- (void)setObject:(ObjectType)object forKey:(KeyType<NSCopying>)key;
- (void)setObject:(ObjectType)object forKeyedSubscript:(KeyType<NSCopying>)key;
- (void)removeObjectForKey:(KeyType)key;
- (void)removeObjectsForKeys:(NSArray<KeyType> *)keyArray;
- (void)removeAllObjects;
- (void)addEntriesFromDictionary:(NSDictionary<KeyType, ObjectType> *)other;
@end

@interface NSNull : NSObject <NSCopying>
+ (NSNull *)null;
@end

@interface NSAutoreleasePool : NSObject
- (void)drain;
@end


@interface NSEnumerator<ObjectType> : NSObject <NSFastEnumeration>
- (ObjectType)nextObject;
@property (readonly, copy) NSArray<ObjectType> *allObjects;
@end

@interface NSValue (Creation)
- (instancetype)initWithBytes:(const void *)value objCType:(const char *)type;
+ (NSValue *)valueWithBytes:(const void *)value objCType:(const char *)type;
+ (NSValue *)valueWithPointer:(const void *)pointer;
+ (NSValue *)valueWithNonretainedObject:(id)object;
+ (NSValue *)valueWithRange:(NSRange)range;
- (void)getValue:(void *)value;
- (void)getValue:(void *)value size:(NSUInteger)size;
@property (readonly) const char *objCType NS_RETURNS_INNER_POINTER;
@property (readonly) void *pointerValue;
@property (readonly) id nonretainedObjectValue;
@property (readonly) NSRange rangeValue;
- (BOOL)isEqualToValue:(NSValue *)value;
@end

@interface NSValue (NSValueGeometryExtensions)
+ (NSValue *)valueWithPoint:(NSPoint)point;
+ (NSValue *)valueWithSize:(NSSize)size;
+ (NSValue *)valueWithRect:(NSRect)rect;
+ (NSValue *)valueWithEdgeInsets:(NSEdgeInsets)insets;
@property (readonly) NSPoint pointValue;
@property (readonly) NSSize sizeValue;
@property (readonly) NSRect rectValue;
@property (readonly) NSEdgeInsets edgeInsetsValue;
@end

typedef NS_OPTIONS(NSUInteger, NSDataBase64EncodingOptions) {
    NSDataBase64Encoding64CharacterLineLength NS_SWIFT_NAME(lineLength64Characters) = 1,
    NSDataBase64Encoding76CharacterLineLength NS_SWIFT_NAME(lineLength76Characters) = 2,
    NSDataBase64EncodingEndLineWithCarriageReturn NS_SWIFT_NAME(endLineWithCarriageReturn) = 16,
    NSDataBase64EncodingEndLineWithLineFeed NS_SWIFT_NAME(endLineWithLineFeed) = 32
} NS_SWIFT_NAME(NSData.Base64EncodingOptions);
typedef NS_OPTIONS(NSUInteger, NSDataBase64DecodingOptions) {
    NSDataBase64DecodingIgnoreUnknownCharacters NS_SWIFT_NAME(ignoreUnknownCharacters) = 1
} NS_SWIFT_NAME(NSData.Base64DecodingOptions);
typedef NS_OPTIONS(NSUInteger, NSDataReadingOptions) {
    NSDataReadingMappedIfSafe NS_SWIFT_NAME(mappedIfSafe) = 1,
    NSDataReadingUncached NS_SWIFT_NAME(uncached) = 2,
    NSDataReadingMappedAlways NS_SWIFT_NAME(alwaysMapped) = 8
} NS_SWIFT_NAME(NSData.ReadingOptions);
typedef NS_OPTIONS(NSUInteger, NSDataWritingOptions) {
    NSDataWritingAtomic NS_SWIFT_NAME(atomic) = 1,
    NSDataWritingWithoutOverwriting NS_SWIFT_NAME(withoutOverwriting) = 2,
    NSDataWritingFileProtectionNone NS_SWIFT_NAME(noFileProtection) = 0x10000000,
    NSDataWritingFileProtectionComplete NS_SWIFT_NAME(completeFileProtection) = 0x20000000,
    NSDataWritingFileProtectionMask NS_SWIFT_NAME(fileProtectionMask) = 0xf0000000
} NS_SWIFT_NAME(NSData.WritingOptions);
typedef NS_OPTIONS(NSUInteger, NSDataSearchOptions) {
    NSDataSearchBackwards NS_SWIFT_NAME(backwards) = 1,
    NSDataSearchAnchored NS_SWIFT_NAME(anchored) = 2
} NS_SWIFT_NAME(NSData.SearchOptions);
__attribute__((swift_bridge("Foundation.Data")))
@interface NSData : NSObject <NSCopying, NSMutableCopying>
+ (instancetype)data;
+ (instancetype)dataWithBytes:(const void *)bytes length:(NSUInteger)length;
+ (instancetype)dataWithData:(NSData *)data;
+ (instancetype)dataWithContentsOfFile:(NSString *)path;
+ (instancetype)dataWithBytesNoCopy:(void *)bytes length:(NSUInteger)length;
+ (instancetype)dataWithBytesNoCopy:(void *)bytes length:(NSUInteger)length freeWhenDone:(BOOL)b;
- (instancetype)initWithBytes:(const void *)bytes length:(NSUInteger)length;
- (instancetype)initWithBytesNoCopy:(void *)bytes length:(NSUInteger)length;
- (instancetype)initWithBytesNoCopy:(void *)bytes length:(NSUInteger)length freeWhenDone:(BOOL)b;
- (instancetype)initWithBytesNoCopy:(void *)bytes length:(NSUInteger)length deallocator:(nullable void (^)(void *bytes, NSUInteger length))deallocator;
- (instancetype)initWithData:(NSData *)data;
- (instancetype)initWithContentsOfFile:(NSString *)path;
+ (nullable instancetype)dataWithContentsOfFile:(NSString *)path options:(NSDataReadingOptions)readOptionsMask error:(NSError **)errorPtr;
+ (nullable instancetype)dataWithContentsOfURL:(NSURL *)url;
+ (nullable instancetype)dataWithContentsOfURL:(NSURL *)url options:(NSDataReadingOptions)readOptionsMask error:(NSError **)errorPtr;
- (nullable instancetype)initWithContentsOfFile:(NSString *)path options:(NSDataReadingOptions)readOptionsMask error:(NSError **)errorPtr;
- (nullable instancetype)initWithContentsOfURL:(NSURL *)url;
- (nullable instancetype)initWithContentsOfURL:(NSURL *)url options:(NSDataReadingOptions)readOptionsMask error:(NSError **)errorPtr;
- (instancetype)initWithBase64EncodedString:(NSString *)string options:(NSDataBase64DecodingOptions)options;
@property (readonly) NSUInteger length;
@property (readonly) const void *bytes;
- (void)getBytes:(void *)buffer length:(NSUInteger)length;
- (void)getBytes:(void *)buffer range:(NSRange)range;
- (void)getBytes:(void *)buffer __attribute__((swift_private));
- (void)enumerateByteRangesUsingBlock:(void (NS_NOESCAPE ^)(const void *bytes, NSRange byteRange, BOOL *stop))block;
- (NSData *)subdataWithRange:(NSRange)range;
- (BOOL)isEqualToData:(NSData *)other;
- (NSRange)rangeOfData:(NSData *)dataToFind options:(NSDataSearchOptions)mask range:(NSRange)searchRange;
- (BOOL)writeToFile:(NSString *)path atomically:(BOOL)atomically;
- (BOOL)writeToURL:(NSURL *)url atomically:(BOOL)atomically;
- (BOOL)writeToFile:(NSString *)path options:(NSDataWritingOptions)writeOptionsMask error:(NSError **)errorPtr;
- (BOOL)writeToURL:(NSURL *)url options:(NSDataWritingOptions)writeOptionsMask error:(NSError **)errorPtr;
- (NSString *)base64EncodedStringWithOptions:(NSDataBase64EncodingOptions)options;
- (NSData *)base64EncodedDataWithOptions:(NSDataBase64EncodingOptions)options;
/* Deprecated since 10.9, but still there for programs that use them. */
- (nullable id)initWithBase64Encoding:(NSString *)base64String;
- (nullable instancetype)initWithBase64EncodedData:(NSData *)base64Data options:(NSDataBase64DecodingOptions)options;
+ (nullable id)dataWithContentsOfMappedFile:(NSString *)path __attribute__((swift_private));
- (nullable id)initWithContentsOfMappedFile:(NSString *)path __attribute__((swift_private));
- (NSString *)base64Encoding;
@end
@interface NSMutableData : NSData
+ (instancetype)dataWithCapacity:(NSUInteger)capacity;
+ (instancetype)dataWithLength:(NSUInteger)length;
- (instancetype)initWithCapacity:(NSUInteger)capacity;
- (instancetype)initWithLength:(NSUInteger)length;
@property (readonly) void *mutableBytes;
@property NSUInteger length;
- (void)appendBytes:(const void *)bytes length:(NSUInteger)length;
- (void)appendData:(NSData *)other;
- (void)increaseLengthBy:(NSUInteger)extra;
- (void)replaceBytesInRange:(NSRange)range withBytes:(const void *)bytes;
- (void)replaceBytesInRange:(NSRange)range withBytes:(nullable const void *)replacementBytes length:(NSUInteger)replacementLength;
- (void)resetBytesInRange:(NSRange)range;
- (void)setData:(NSData *)data;
@end

@class NSTimeZone;
__attribute__((swift_bridge("Foundation.Date")))
@interface NSDate : NSObject <NSCopying>
+ (instancetype)date;
+ (instancetype)dateWithTimeIntervalSinceNow:(NSTimeInterval)seconds;
+ (instancetype)dateWithTimeIntervalSince1970:(NSTimeInterval)seconds;
+ (instancetype)dateWithTimeIntervalSinceReferenceDate:(NSTimeInterval)seconds;
+ (NSDate *)distantFuture;
+ (NSDate *)distantPast;
+ (NSTimeInterval)timeIntervalSinceReferenceDate;
- (instancetype)initWithTimeIntervalSinceReferenceDate:(NSTimeInterval)seconds;
- (instancetype)initWithTimeIntervalSince1970:(NSTimeInterval)seconds;
- (instancetype)initWithTimeIntervalSinceNow:(NSTimeInterval)seconds;
@property (readonly) NSTimeInterval timeIntervalSinceReferenceDate;
@property (readonly) NSTimeInterval timeIntervalSince1970;
@property (readonly) NSTimeInterval timeIntervalSinceNow;
- (NSTimeInterval)timeIntervalSinceDate:(NSDate *)other;
- (instancetype)dateByAddingTimeInterval:(NSTimeInterval)seconds;
- (NSComparisonResult)compare:(NSDate *)other;
- (NSDate *)earlierDate:(NSDate *)other;
- (NSDate *)laterDate:(NSDate *)other;
- (BOOL)isEqualToDate:(NSDate *)other;
@property (class, readonly, copy) NSDate *now;
+ (instancetype)dateWithTimeInterval:(NSTimeInterval)secsToBeAdded sinceDate:(NSDate *)date;
- (instancetype)initWithTimeInterval:(NSTimeInterval)secsToBeAdded sinceDate:(NSDate *)date;
- (NSString *)descriptionWithLocale:(nullable id)locale;
+ (nullable id)dateWithString:(NSString *)aString __attribute__((swift_private));
- (nullable instancetype)initWithString:(NSString *)description __attribute__((swift_private));
+ (nullable id)dateWithNaturalLanguageString:(NSString *)string __attribute__((swift_private));
+ (nullable id)dateWithNaturalLanguageString:(NSString *)string locale:(nullable id)locale __attribute__((swift_private));
- (nullable NSString *)descriptionWithCalendarFormat:(nullable NSString *)format timeZone:(nullable NSTimeZone *)aTimeZone
                                              locale:(nullable id)locale __attribute__((swift_private));
@end
#define NSTimeIntervalSince1970 978307200.0

typedef NSString *NSErrorDomain;
extern NSString *const NSCocoaErrorDomain, *const NSPOSIXErrorDomain, *const NSOSStatusErrorDomain;
extern NSErrorDomain const NSURLErrorDomain;
extern NSString *const NSURLErrorFailingURLErrorKey, *const NSURLErrorFailingURLStringErrorKey, *const NSURLErrorFailingURLPeerTrustErrorKey;
extern NSString *const NSLocalizedDescriptionKey, *const NSLocalizedFailureReasonErrorKey,
    *const NSUnderlyingErrorKey, *const NSFilePathErrorKey;
extern NSString *const NSDebugDescriptionErrorKey;
extern NSString *const NSURLErrorKey, *const NSLocalizedRecoverySuggestionErrorKey,
    *const NSLocalizedRecoveryOptionsErrorKey, *const NSRecoveryAttempterErrorKey, *const NSHelpAnchorErrorKey,
    *const NSMultipleUnderlyingErrorsKey, *const NSDetailedErrorsKey, *const NSMachErrorDomain, *const NSStringEncodingErrorKey, *const NSLocalizedFailureErrorKey;
enum {
    NSFileNoSuchFileError = 4, NSFileReadCorruptFileError = 259, NSFileReadNoSuchFileError = 260, NSFileReadUnsupportedSchemeError = 262, NSFileReadNoPermissionError = 257,
    NSFileReadUnknownError = 256, NSFileReadInapplicableStringEncodingError = 261,
    NSFileWriteUnknownError = 512, NSFileWriteNoPermissionError = 513, NSFileWriteFileExistsError = 516,
    NSFileWriteUnsupportedSchemeError = 518,
    NSFileManagerUnmountUnknownError = 768,
    NSFileManagerUnmountBusyError = 769,
    NSUbiquitousFileUnavailableError = 4353,
    NSUbiquitousFileNotUploadedDueToQuotaError = 4354,
    NSUbiquitousFileUbiquityServerNotAvailable = 4355,
    NSExecutableNotLoadableError = 3584, NSExecutableArchitectureMismatchError = 3585, NSExecutableRuntimeMismatchError = 3586,
    NSExecutableLoadError = 3587, NSExecutableLinkError = 3588,
    NSPropertyListReadCorruptError = 3840, NSPropertyListReadUnknownVersionError = 3841, NSPropertyListReadStreamError = 3842,
    NSPropertyListWriteStreamError = 3851, NSPropertyListWriteInvalidError = 3852, NSFeatureUnsupportedError = 3328,
    NSCoderReadCorruptError = 4864, NSCoderValueNotFoundError = 4865, NSCoderInvalidValueError = 4866
};
typedef NSString *NSErrorUserInfoKey;
__attribute__((swift_bridge("Swift.Error")))
@interface NSError : NSObject <NSCopying>
+ (instancetype)errorWithDomain:(NSErrorDomain)domain code:(NSInteger)code
                         userInfo:(nullable NSDictionary<NSErrorUserInfoKey, id> *)userInfo;
- (instancetype)initWithDomain:(NSErrorDomain)domain code:(NSInteger)code
                         userInfo:(nullable NSDictionary<NSErrorUserInfoKey, id> *)userInfo;
@property (readonly, copy) NSErrorDomain domain;
@property (readonly) NSInteger code;
@property (readonly, copy) NSDictionary<NSErrorUserInfoKey, id> *userInfo;
@property (readonly, copy) NSString *localizedDescription;
@property (readonly, copy) NSString *localizedFailureReason;
@property (nullable, readonly, copy) NSString *localizedRecoverySuggestion;
@property (nullable, readonly, copy) NSArray<NSString *> *localizedRecoveryOptions;
@property (nullable, readonly, strong) id recoveryAttempter;
@property (nullable, readonly, copy) NSString *helpAnchor;
@property (readonly, copy) NSArray<NSError *> *underlyingErrors;
+ (void)setUserInfoValueProviderForDomain:(NSErrorDomain)errorDomain
                                 provider:(id _Nullable (^_Nullable)(NSError *error, NSString *userInfoKey))provider;
+ (id _Nullable (^_Nullable)(NSError *error, NSString *userInfoKey))userInfoValueProviderForDomain:(NSErrorDomain)errorDomain;
@end
@interface NSError (BittenSwift)
+ (NSError *)_bn_errorWithDomain:(NSString *)domain code:(NSInteger)code
                        filePath:(nullable NSString *)path underlyingPOSIX:(int)posix;
@end

__attribute__((swift_bridge("Swift.Set")))
@interface NSSet<__covariant ObjectType> : NSObject <NSCopying, NSMutableCopying, NSFastEnumeration>
+ (instancetype)set;
+ (instancetype)setWithObject:(ObjectType)object;
+ (instancetype)setWithObjects:(const ObjectType _Nonnull [_Nullable])objects count:(NSUInteger)count;
+ (instancetype)setWithObjects:(ObjectType)first, ... NS_REQUIRES_NIL_TERMINATION;
+ (instancetype)setWithArray:(NSArray<ObjectType> *)array;
- (instancetype)initWithObjects:(const ObjectType _Nonnull [_Nullable])objects count:(NSUInteger)count;
- (instancetype)initWithArray:(NSArray<ObjectType> *)array;
- (instancetype)initWithSet:(NSSet<ObjectType> *)set;
@property (readonly) NSUInteger count;
- (BOOL)containsObject:(ObjectType)object;
- (ObjectType)member:(ObjectType)object;
@property (readonly, copy) NSArray<ObjectType> *allObjects;
- (ObjectType)anyObject;
- (BOOL)isEqualToSet:(NSSet<ObjectType> *)other;
- (BOOL)isSubsetOfSet:(NSSet<ObjectType> *)other;
- (BOOL)intersectsSet:(NSSet<ObjectType> *)other;
- (void)enumerateObjectsUsingBlock:(void (^)(ObjectType obj, BOOL *stop))block;
- (NSSet<ObjectType> *)setByAddingObject:(ObjectType)object;
- (NSSet<ObjectType> *)setByAddingObjectsFromSet:(NSSet<ObjectType> *)other;
- (NSSet<ObjectType> *)setByAddingObjectsFromArray:(NSArray<ObjectType> *)other;
@end
@interface NSMutableSet<ObjectType> : NSSet<ObjectType>
+ (instancetype)setWithCapacity:(NSUInteger)capacity;
- (instancetype)initWithCapacity:(NSUInteger)capacity;
- (void)addObject:(ObjectType)object;
- (void)removeObject:(ObjectType)object;
- (void)removeAllObjects;
- (void)addObjectsFromArray:(NSArray<ObjectType> *)array;
- (void)unionSet:(NSSet<ObjectType> *)other;
- (void)minusSet:(NSSet<ObjectType> *)other;
- (void)intersectSet:(NSSet<ObjectType> *)other;
@end

@class NSPredicate, NSIndexSet, NSSortDescriptor, NSCoder;
@interface NSOrderedSet<__covariant ObjectType> : NSObject <NSCopying, NSMutableCopying, NSFastEnumeration>
+ (instancetype)orderedSet;
+ (instancetype)orderedSetWithObject:(ObjectType)object;
+ (instancetype)orderedSetWithObjects:(const ObjectType _Nonnull [_Nullable])objects count:(NSUInteger)count;
+ (instancetype)orderedSetWithObjects:(ObjectType)first, ... NS_REQUIRES_NIL_TERMINATION;
+ (instancetype)orderedSetWithArray:(NSArray<ObjectType> *)array;
+ (instancetype)orderedSetWithSet:(NSSet<ObjectType> *)set;
+ (instancetype)orderedSetWithOrderedSet:(NSOrderedSet<ObjectType> *)set;
- (instancetype)initWithObjects:(const ObjectType _Nonnull [_Nullable])objects count:(NSUInteger)count;
- (instancetype)initWithArray:(NSArray<ObjectType> *)array;
- (instancetype)initWithArray:(NSArray<ObjectType> *)array copyItems:(BOOL)copy;
- (instancetype)initWithSet:(NSSet<ObjectType> *)set;
- (instancetype)initWithOrderedSet:(NSOrderedSet<ObjectType> *)set;
@property (readonly) NSUInteger count;
- (ObjectType)objectAtIndex:(NSUInteger)index;
- (ObjectType)objectAtIndexedSubscript:(NSUInteger)index;
- (NSUInteger)indexOfObject:(ObjectType)object;
- (BOOL)containsObject:(ObjectType)object;
@property (nullable, readonly, nonatomic) ObjectType firstObject, lastObject;
@property (readonly, copy) NSArray<ObjectType> *array;
@property (readonly, copy) NSSet<ObjectType> *set;
@property (readonly, copy) NSOrderedSet<ObjectType> *reversedOrderedSet;
- (BOOL)isEqualToOrderedSet:(NSOrderedSet<ObjectType> *)other;
- (BOOL)isSubsetOfOrderedSet:(NSOrderedSet<ObjectType> *)other;
- (BOOL)isSubsetOfSet:(NSSet<ObjectType> *)set;
- (BOOL)intersectsOrderedSet:(NSOrderedSet<ObjectType> *)other;
- (BOOL)intersectsSet:(NSSet<ObjectType> *)set;
- (void)enumerateObjectsUsingBlock:(void (^)(ObjectType obj, NSUInteger idx, BOOL *stop))block;
@end
@interface NSMutableOrderedSet<ObjectType> : NSOrderedSet<ObjectType>
+ (instancetype)orderedSetWithCapacity:(NSUInteger)capacity;
- (instancetype)initWithCapacity:(NSUInteger)capacity;
- (void)insertObject:(ObjectType)object atIndex:(NSUInteger)index;
- (void)addObject:(ObjectType)object;
- (void)addObjectsFromArray:(NSArray<ObjectType> *)array;
- (void)replaceObjectAtIndex:(NSUInteger)index withObject:(ObjectType)object;
- (void)removeObjectAtIndex:(NSUInteger)index;
- (void)removeObject:(ObjectType)object;
- (void)removeAllObjects;
- (void)removeObjectsInArray:(NSArray<ObjectType> *)array;
- (void)removeObjectsAtIndexes:(NSIndexSet *)indexes;
- (void)moveObjectsAtIndexes:(NSIndexSet *)indexes toIndex:(NSUInteger)index;
- (void)exchangeObjectAtIndex:(NSUInteger)a withObjectAtIndex:(NSUInteger)b;
- (void)setObject:(ObjectType)object atIndexedSubscript:(NSUInteger)index;
- (void)intersectSet:(NSSet<ObjectType> *)set;
- (void)minusSet:(NSSet<ObjectType> *)set;
- (void)unionSet:(NSSet<ObjectType> *)set;
- (void)intersectOrderedSet:(NSOrderedSet<ObjectType> *)other;
- (void)minusOrderedSet:(NSOrderedSet<ObjectType> *)other;
- (void)unionOrderedSet:(NSOrderedSet<ObjectType> *)other;
- (void)sortUsingComparator:(NSComparisonResult (^)(ObjectType a, ObjectType b))compare;
@end

@interface NSCharacterSet : NSObject <NSCopying, NSMutableCopying>
+ (NSCharacterSet *)characterSetWithBitmapRepresentation:(NSData *)data;
+ (nullable NSCharacterSet *)characterSetWithContentsOfFile:(NSString *)fName;
@property (readonly, copy) NSData *bitmapRepresentation;
- (BOOL)hasMemberInPlane:(uint8_t)thePlane;
- (BOOL)isSupersetOfSet:(NSCharacterSet *)theOtherSet;
@property (class, readonly, copy) NSCharacterSet *whitespaceCharacterSet NS_SWIFT_NAME(whitespaces);
@property (class, readonly, copy) NSCharacterSet *whitespaceAndNewlineCharacterSet NS_SWIFT_NAME(whitespacesAndNewlines);
@property (class, readonly, copy) NSCharacterSet *newlineCharacterSet NS_SWIFT_NAME(newlines);
@property (class, readonly, copy) NSCharacterSet *decimalDigitCharacterSet NS_SWIFT_NAME(decimalDigits);
@property (class, readonly, copy) NSCharacterSet *letterCharacterSet NS_SWIFT_NAME(letters);
@property (class, readonly, copy) NSCharacterSet *alphanumericCharacterSet NS_SWIFT_NAME(alphanumerics);
@property (class, readonly, copy) NSCharacterSet *uppercaseLetterCharacterSet NS_SWIFT_NAME(uppercaseLetters);
@property (class, readonly, copy) NSCharacterSet *lowercaseLetterCharacterSet NS_SWIFT_NAME(lowercaseLetters);
@property (class, readonly, copy) NSCharacterSet *punctuationCharacterSet NS_SWIFT_NAME(punctuationCharacters);
@property (class, readonly, copy) NSCharacterSet *controlCharacterSet NS_SWIFT_NAME(controlCharacters);
@property (class, readonly, copy) NSCharacterSet *nonBaseCharacterSet NS_SWIFT_NAME(nonBaseCharacters);
@property (class, readonly, copy) NSCharacterSet *decomposableCharacterSet NS_SWIFT_NAME(decomposables);
@property (class, readonly, copy) NSCharacterSet *illegalCharacterSet NS_SWIFT_NAME(illegalCharacters);
@property (class, readonly, copy) NSCharacterSet *capitalizedLetterCharacterSet NS_SWIFT_NAME(capitalizedLetters);
@property (class, readonly, copy) NSCharacterSet *symbolCharacterSet NS_SWIFT_NAME(symbols);
@property (class, readonly, copy) NSCharacterSet *URLUserAllowedCharacterSet NS_SWIFT_NAME(urlUserAllowed);
@property (class, readonly, copy) NSCharacterSet *URLPasswordAllowedCharacterSet NS_SWIFT_NAME(urlPasswordAllowed);
@property (class, readonly, copy) NSCharacterSet *URLHostAllowedCharacterSet NS_SWIFT_NAME(urlHostAllowed);
@property (class, readonly, copy) NSCharacterSet *URLPathAllowedCharacterSet NS_SWIFT_NAME(urlPathAllowed);
@property (class, readonly, copy) NSCharacterSet *URLQueryAllowedCharacterSet NS_SWIFT_NAME(urlQueryAllowed);
@property (class, readonly, copy) NSCharacterSet *URLFragmentAllowedCharacterSet NS_SWIFT_NAME(urlFragmentAllowed);
+ (instancetype)characterSetWithCharactersInString:(NSString *)string;
+ (instancetype)characterSetWithRange:(NSRange)range;
- (BOOL)characterIsMember:(unichar)character;
- (BOOL)longCharacterIsMember:(uint32_t)character;
@property (readonly, copy) NSCharacterSet *invertedSet;
@end
@interface NSMutableCharacterSet : NSCharacterSet
- (void)addCharactersInString:(NSString *)string;
- (void)addCharactersInRange:(NSRange)range;
- (void)removeCharactersInString:(NSString *)string;
- (void)removeCharactersInRange:(NSRange)range;
- (void)formUnionWithCharacterSet:(NSCharacterSet *)other;
- (void)formIntersectionWithCharacterSet:(NSCharacterSet *)other;
- (void)invert;
@end

typedef NSString *NSExceptionName;
extern NSExceptionName const NSUndefinedKeyException;
extern NSExceptionName const NSGenericException, NSRangeException, NSInvalidArgumentException,
    NSInternalInconsistencyException, NSMallocException;
__attribute__((__objc_exception__))
@interface NSException : NSObject <NSCopying>
+ (NSException *)exceptionWithName:(NSExceptionName)name reason:(nullable NSString *)reason userInfo:(nullable NSDictionary *)userInfo;
+ (void)raise:(NSExceptionName)name format:(NSString *)format, ... NS_FORMAT_FUNCTION(2, 3) __attribute__((noreturn));
- (instancetype)initWithName:(NSExceptionName)name reason:(nullable NSString *)reason userInfo:(nullable NSDictionary *)userInfo;
@property (readonly, copy) NSExceptionName name;
@property (readonly, copy) NSString *reason;
@property (nullable, readonly, copy) NSDictionary *userInfo;
- (void)raise __attribute__((noreturn));
@property (readonly, copy) NSArray<NSNumber *> *callStackReturnAddresses;
@property (readonly, copy) NSArray<NSString *> *callStackSymbols;
@end

typedef struct {
    NSInteger majorVersion, minorVersion, patchVersion;
} NSOperatingSystemVersion NS_SWIFT_NAME(OperatingSystemVersion);
typedef NS_ENUM(NSInteger, NSProcessInfoThermalState) {
    NSProcessInfoThermalStateNominal, NSProcessInfoThermalStateFair, NSProcessInfoThermalStateSerious,
    NSProcessInfoThermalStateCritical
} NS_SWIFT_NAME(ProcessInfo.ThermalState);
typedef NS_OPTIONS(uint64_t, NSActivityOptions) {
    NSActivityIdleDisplaySleepDisabled = (1ULL << 40),
    NSActivityIdleSystemSleepDisabled = (1ULL << 20),
    NSActivitySuddenTerminationDisabled = (1ULL << 14),
    NSActivityAutomaticTerminationDisabled = (1ULL << 15),
    NSActivityAnimationTrackingEnabled = (1ULL << 45),
    NSActivityTrackingEnabled = (1ULL << 46),
    NSActivityUserInitiated = (0x00FFFFFFULL | NSActivityIdleSystemSleepDisabled),
    NSActivityUserInitiatedAllowingIdleSystemSleep = (NSActivityUserInitiated & ~NSActivityIdleSystemSleepDisabled),
    NSActivityBackground = 0x000000FFULL,
    NSActivityLatencyCritical = 0xFF00000000ULL,
    NSActivityUserInteractive = (NSActivityUserInitiated | NSActivityLatencyCritical),
} NS_SWIFT_NAME(ProcessInfo.ActivityOptions);
NS_SWIFT_NAME(ProcessInfo)
@interface NSProcessInfo : NSObject
@property (class, readonly, strong) NSProcessInfo *processInfo;
@property (readonly, copy) NSArray<NSString *> *arguments;
@property (readonly, copy) NSDictionary<NSString *, NSString *> *environment;
@property (copy) NSString *processName;
@property (readonly) int processIdentifier;
@property (readonly, copy) NSString *hostName;
@property (readonly, copy) NSString *operatingSystemVersionString;
@property (readonly) NSOperatingSystemVersion operatingSystemVersion;
- (BOOL)isOperatingSystemAtLeastVersion:(NSOperatingSystemVersion)version NS_SWIFT_NAME(isOperatingSystemAtLeast(_:));
@property (readonly) NSUInteger processorCount;
@property (readonly) NSUInteger activeProcessorCount;
@property (readonly) unsigned long long physicalMemory;
@property (readonly) NSTimeInterval systemUptime;
@property (readonly, copy) NSString *globallyUniqueString;
@property (readonly, copy) NSString *userName;
@property BOOL automaticTerminationSupportEnabled;
- (BOOL)isOperatingSystemAtLeastVersion:(NSOperatingSystemVersion)version;
@property (readonly, getter=isMacCatalystApp) BOOL macCatalystApp;
@property (readonly, getter=isiOSAppOnMac) BOOL iOSAppOnMac;
- (void)disableAutomaticTermination:(NSString *)reason;
- (void)enableAutomaticTermination:(NSString *)reason;
- (void)disableSuddenTermination;
- (void)enableSuddenTermination;
@property (readonly, getter=isLowPowerModeEnabled) BOOL lowPowerModeEnabled;
@property (readonly) NSProcessInfoThermalState thermalState;
- (id<NSObject>)beginActivityWithOptions:(NSActivityOptions)options reason:(NSString *)reason;
- (void)endActivity:(id<NSObject>)activity;
- (void)performActivityWithOptions:(NSActivityOptions)options reason:(NSString *)reason usingBlock:(void (^)(void))block;
- (void)performExpiringActivityWithReason:(NSString *)reason usingBlock:(void (^)(BOOL expired))block;
@end

typedef NSString *NSFileAttributeKey NS_TYPED_EXTENSIBLE_ENUM NS_SWIFT_NAME(FileAttributeKey);
extern NSFileAttributeKey const NSFileSize, NSFileType, NSFileModificationDate, NSFileCreationDate,
    NSFilePosixPermissions, NSFileOwnerAccountID, NSFileGroupOwnerAccountID, NSFileOwnerAccountName,
    NSFileGroupOwnerAccountName, NSFileImmutable, NSFileAppendOnly, NSFileReferenceCount, NSFileProtectionKey,
    NSFileHFSTypeCode, NSFileHFSCreatorCode, NSFileExtensionHidden, NSFileBusy;
/* attributesOfFileSystemForPath: */
extern NSFileAttributeKey const NSFileSystemSize, NSFileSystemFreeSize, NSFileSystemNodes, NSFileSystemFreeNodes,
    NSFileSystemNumber, NSFileSystemFileNumber;
@interface NSDictionary (NSFileAttributes)
@property (readonly) unsigned long long fileSize;
@property (readonly) NSUInteger filePosixPermissions, fileSystemFileNumber;
@property (readonly) NSInteger fileSystemNumber;
@property (readonly) unsigned fileHFSCreatorCode, fileHFSTypeCode;
@property (readonly) BOOL fileExtensionHidden, fileIsImmutable, fileIsAppendOnly;
- (nullable NSString *)fileType;
- (nullable NSString *)fileOwnerAccountName;
- (nullable NSString *)fileGroupOwnerAccountName;
- (nullable NSNumber *)fileOwnerAccountID;
- (nullable NSNumber *)fileGroupOwnerAccountID;
- (nullable NSDate *)fileModificationDate;
- (nullable NSDate *)fileCreationDate;
@end
typedef NSString *NSFileAttributeType NS_TYPED_ENUM NS_SWIFT_NAME(FileAttributeType);
extern NSFileAttributeType const NSFileTypeRegular, NSFileTypeDirectory, NSFileTypeSymbolicLink,
    NSFileTypeUnknown, NSFileTypeSocket, NSFileTypeCharacterSpecial, NSFileTypeBlockSpecial;
typedef NS_ENUM(NSUInteger, NSSearchPathDirectory) {
    NSApplicationDirectory = 1, NSDemoApplicationDirectory, NSDeveloperApplicationDirectory, NSAdminApplicationDirectory,
    NSLibraryDirectory, NSDeveloperDirectory, NSUserDirectory, NSDocumentationDirectory, NSDocumentDirectory,
    NSCoreServiceDirectory, NSAutosavedInformationDirectory = 11, NSDesktopDirectory = 12, NSCachesDirectory = 13,
    NSApplicationSupportDirectory = 14, NSDownloadsDirectory = 15, NSInputMethodsDirectory = 16, NSMoviesDirectory = 17,
    NSMusicDirectory = 18, NSPicturesDirectory = 19, NSPrinterDescriptionDirectory = 20, NSSharedPublicDirectory = 21,
    NSPreferencePanesDirectory = 22, NSApplicationScriptsDirectory = 23, NSItemReplacementDirectory = 99,
    NSAllApplicationsDirectory = 100, NSAllLibrariesDirectory = 101, NSTrashDirectory = 102
};
typedef NS_OPTIONS(NSUInteger, NSSearchPathDomainMask) {
    NSUserDomainMask = 1, NSLocalDomainMask = 2, NSNetworkDomainMask = 4, NSSystemDomainMask = 8, NSAllDomainsMask = 0x0ffff
};
NSArray<NSString *> *NSSearchPathForDirectoriesInDomains(NSSearchPathDirectory directory, NSSearchPathDomainMask domainMask, BOOL expandTilde);
typedef NS_OPTIONS(NSUInteger, NSDirectoryEnumerationOptions) {
    NSDirectoryEnumerationSkipsSubdirectoryDescendants = 1, NSDirectoryEnumerationSkipsPackageDescendants = 2,
    NSDirectoryEnumerationSkipsHiddenFiles = 4
} NS_SWIFT_NAME(FileManager.DirectoryEnumerationOptions);
typedef NS_OPTIONS(NSUInteger, NSFileManagerItemReplacementOptions) {
    NSFileManagerItemReplacementUsingNewMetadataOnly = 1UL << 0,
    NSFileManagerItemReplacementWithoutDeletingBackupItem = 1UL << 1
} NS_SWIFT_NAME(FileManager.ItemReplacementOptions);
typedef NS_OPTIONS(NSUInteger, NSVolumeEnumerationOptions) {
    NSVolumeEnumerationSkipHiddenVolumes = 1UL << 1,
    NSVolumeEnumerationProduceFileReferenceURLs = 1UL << 2
} NS_SWIFT_NAME(FileManager.VolumeEnumerationOptions);
NS_SWIFT_NAME(FileManager.DirectoryEnumerator)
@interface NSDirectoryEnumerator<ObjectType> : NSEnumerator<ObjectType>
@property (nullable, readonly, copy) NSDictionary<NSFileAttributeKey, id> *fileAttributes;
@property (nullable, readonly, copy) NSDictionary<NSFileAttributeKey, id> *directoryAttributes;
@property (readonly) NSUInteger level;
@property (readonly) BOOL isEnumeratingDirectoryPostOrder;
- (void)skipDescendants;
- (void)skipDescendents;
@end
/* A file's owner, group and mode: CFFileSecurity. */
@interface NSFileSecurity : NSObject <NSCopying>
@end

typedef NSString *NSURLResourceKey NS_TYPED_EXTENSIBLE_ENUM NS_SWIFT_NAME(URLResourceKey);
typedef NS_ENUM(NSInteger, NSURLRelationship) { NSURLRelationshipContains, NSURLRelationshipSame, NSURLRelationshipOther } NS_SWIFT_NAME(FileManager.URLRelationship);
typedef NS_OPTIONS(NSUInteger, NSFileManagerUnmountOptions) {
    NSFileManagerUnmountAllPartitionsAndEjectDisk = 1UL << 0,
    NSFileManagerUnmountWithoutUI = 1UL << 1
} NS_SWIFT_NAME(FileManager.UnmountOptions);
@class NSFileManager;
NS_SWIFT_NAME(FileManagerDelegate)
@protocol NSFileManagerDelegate <NSObject>
@optional
- (BOOL)fileManager:(NSFileManager *)fileManager shouldCopyItemAtPath:(NSString *)srcPath toPath:(NSString *)dstPath;
- (BOOL)fileManager:(NSFileManager *)fileManager shouldCopyItemAtURL:(NSURL *)srcURL toURL:(NSURL *)dstURL;
- (BOOL)fileManager:(NSFileManager *)fileManager shouldProceedAfterError:(NSError *)error copyingItemAtPath:(NSString *)srcPath toPath:(NSString *)dstPath;
- (BOOL)fileManager:(NSFileManager *)fileManager shouldProceedAfterError:(NSError *)error copyingItemAtURL:(NSURL *)srcURL toURL:(NSURL *)dstURL;
- (BOOL)fileManager:(NSFileManager *)fileManager shouldMoveItemAtPath:(NSString *)srcPath toPath:(NSString *)dstPath;
- (BOOL)fileManager:(NSFileManager *)fileManager shouldMoveItemAtURL:(NSURL *)srcURL toURL:(NSURL *)dstURL;
- (BOOL)fileManager:(NSFileManager *)fileManager shouldProceedAfterError:(NSError *)error movingItemAtPath:(NSString *)srcPath toPath:(NSString *)dstPath;
- (BOOL)fileManager:(NSFileManager *)fileManager shouldProceedAfterError:(NSError *)error movingItemAtURL:(NSURL *)srcURL toURL:(NSURL *)dstURL;
- (BOOL)fileManager:(NSFileManager *)fileManager shouldLinkItemAtPath:(NSString *)srcPath toPath:(NSString *)dstPath;
- (BOOL)fileManager:(NSFileManager *)fileManager shouldLinkItemAtURL:(NSURL *)srcURL toURL:(NSURL *)dstURL;
- (BOOL)fileManager:(NSFileManager *)fileManager shouldProceedAfterError:(NSError *)error linkingItemAtPath:(NSString *)srcPath toPath:(NSString *)dstPath;
- (BOOL)fileManager:(NSFileManager *)fileManager shouldProceedAfterError:(NSError *)error linkingItemAtURL:(NSURL *)srcURL toURL:(NSURL *)dstURL;
- (BOOL)fileManager:(NSFileManager *)fileManager shouldRemoveItemAtPath:(NSString *)path;
- (BOOL)fileManager:(NSFileManager *)fileManager shouldRemoveItemAtURL:(NSURL *)URL;
- (BOOL)fileManager:(NSFileManager *)fileManager shouldProceedAfterError:(NSError *)error removingItemAtPath:(NSString *)path;
- (BOOL)fileManager:(NSFileManager *)fileManager shouldProceedAfterError:(NSError *)error removingItemAtURL:(NSURL *)URL;
@end
NS_SWIFT_NAME(FileManager)
@interface NSFileManager : NSObject
@property (nullable, assign) id<NSFileManagerDelegate> delegate;
- (nullable NSURL *)containerURLForSecurityApplicationGroupIdentifier:(NSString *)groupIdentifier;
- (nullable NSURL *)homeDirectoryForUser:(NSString *)userName;
- (BOOL)getRelationship:(NSURLRelationship *)outRelationship ofDirectoryAtURL:(NSURL *)directoryURL toItemAtURL:(NSURL *)otherURL error:(NSError **)error;
- (BOOL)getRelationship:(NSURLRelationship *)outRelationship ofDirectory:(NSSearchPathDirectory)directory inDomain:(NSSearchPathDomainMask)domainMask
            toItemAtURL:(NSURL *)url error:(NSError **)error;
- (void)unmountVolumeAtURL:(NSURL *)url options:(NSFileManagerUnmountOptions)mask completionHandler:(void (^)(NSError *_Nullable errorOrNil))completionHandler;
@property (nullable, readonly, copy) id<NSObject, NSCopying> ubiquityIdentityToken;
- (nullable NSURL *)URLForUbiquityContainerIdentifier:(nullable NSString *)containerIdentifier;
- (BOOL)isUbiquitousItemAtURL:(NSURL *)url;
- (BOOL)setUbiquitous:(BOOL)flag itemAtURL:(NSURL *)url destinationURL:(NSURL *)destinationURL error:(NSError **)error;
- (BOOL)startDownloadingUbiquitousItemAtURL:(NSURL *)url error:(NSError **)error;
- (BOOL)evictUbiquitousItemAtURL:(NSURL *)url error:(NSError **)error;
- (nullable NSURL *)URLForPublishingUbiquitousItemAtURL:(NSURL *)url expirationDate:(NSDate *_Nullable *_Nullable)outDate error:(NSError **)error;
- (void)getFileProviderServicesForItemAtURL:(NSURL *)url completionHandler:(void (^)(NSDictionary<NSString *, id> *_Nullable services, NSError *_Nullable error))completionHandler;
- (nullable NSDirectoryEnumerator<NSString *> *)enumeratorAtPath:(NSString *)path;
- (nullable NSDirectoryEnumerator<NSURL *> *)enumeratorAtURL:(NSURL *)url
                                  includingPropertiesForKeys:(nullable NSArray<NSURLResourceKey> *)keys
                                                     options:(NSDirectoryEnumerationOptions)mask
                                                errorHandler:(nullable BOOL (^)(NSURL *url, NSError *error))handler
    NS_SWIFT_NAME(__enumerator(at:includingPropertiesForKeys:options:errorHandler:));
- (NSArray<NSURL *> *)URLsForDirectory:(NSSearchPathDirectory)directory inDomains:(NSSearchPathDomainMask)domainMask;
- (nullable NSURL *)URLForDirectory:(NSSearchPathDirectory)directory inDomain:(NSSearchPathDomainMask)domain
                  appropriateForURL:(nullable NSURL *)url create:(BOOL)shouldCreate error:(NSError **)error;
@property (readonly, copy) NSURL *homeDirectoryForCurrentUser;
- (BOOL)createDirectoryAtURL:(NSURL *)url withIntermediateDirectories:(BOOL)createIntermediates
                  attributes:(nullable NSDictionary *)attributes error:(NSError **)error;
- (BOOL)removeItemAtURL:(NSURL *)URL error:(NSError **)error;
- (BOOL)copyItemAtURL:(NSURL *)srcURL toURL:(NSURL *)dstURL error:(NSError **)error;
- (BOOL)moveItemAtURL:(NSURL *)srcURL toURL:(NSURL *)dstURL error:(NSError **)error;
- (nullable NSArray<NSURL *> *)contentsOfDirectoryAtURL:(NSURL *)url includingPropertiesForKeys:(nullable NSArray<NSURLResourceKey> *)keys
                                                options:(NSDirectoryEnumerationOptions)mask error:(NSError **)error;
- (nullable NSArray<NSURL *> *)mountedVolumeURLsIncludingResourceValuesForKeys:(nullable NSArray<NSURLResourceKey> *)propertyKeys
                                                                      options:(NSVolumeEnumerationOptions)options;
@property (class, readonly, strong) NSFileManager *defaultManager;
@property (readonly, copy) NSString *currentDirectoryPath;
- (const char *)fileSystemRepresentationWithPath:(NSString *)path;
- (NSString *)stringWithFileSystemRepresentation:(const char *)str length:(NSUInteger)len;
- (BOOL)changeCurrentDirectoryPath:(NSString *)path;
- (BOOL)fileExistsAtPath:(NSString *)path;
- (BOOL)fileExistsAtPath:(NSString *)path isDirectory:(BOOL *)isDirectory;
- (BOOL)isReadableFileAtPath:(NSString *)path;
- (BOOL)isWritableFileAtPath:(NSString *)path;
- (BOOL)isExecutableFileAtPath:(NSString *)path;
- (nullable NSArray<NSString *> *)contentsOfDirectoryAtPath:(NSString *)path error:(NSError **)error;
- (nullable NSArray<NSString *> *)subpathsOfDirectoryAtPath:(NSString *)path error:(NSError **)error;
- (BOOL)createDirectoryAtPath:(NSString *)path withIntermediateDirectories:(BOOL)intermediates attributes:(nullable NSDictionary *)attributes error:(NSError **)error;
- (BOOL)createFileAtPath:(NSString *)path contents:(NSData *)data attributes:(NSDictionary *)attributes;
- (NSData *)contentsAtPath:(NSString *)path;
- (BOOL)setAttributes:(NSDictionary<NSFileAttributeKey, id> *)attributes ofItemAtPath:(NSString *)path error:(NSError **)error;
- (NSString *)displayNameAtPath:(NSString *)path;
- (BOOL)contentsEqualAtPath:(NSString *)path1 andPath:(NSString *)path2;
- (BOOL)removeItemAtPath:(NSString *)path error:(NSError **)error;
- (BOOL)copyItemAtPath:(NSString *)source toPath:(NSString *)destination error:(NSError **)error;
- (BOOL)moveItemAtPath:(NSString *)source toPath:(NSString *)destination error:(NSError **)error;
- (BOOL)createSymbolicLinkAtPath:(NSString *)path withDestinationPath:(NSString *)destination error:(NSError **)error;
- (nullable NSString *)destinationOfSymbolicLinkAtPath:(NSString *)path error:(NSError **)error;
- (BOOL)replaceItemAtURL:(NSURL *)originalItemURL withItemAtURL:(NSURL *)newItemURL backupItemName:(nullable NSString *)backupItemName
                 options:(NSUInteger)options resultingItemURL:(NSURL *_Nullable *_Nullable)resultingURL error:(NSError **)error;
- (nullable NSDictionary<NSFileAttributeKey, id> *)attributesOfItemAtPath:(NSString *)path error:(NSError **)error;
@property (readonly, copy) NSURL *temporaryDirectory;
- (nullable NSArray<NSString *> *)subpathsAtPath:(NSString *)path;
- (BOOL)linkItemAtPath:(NSString *)srcPath toPath:(NSString *)dstPath error:(NSError **)error;
- (BOOL)linkItemAtURL:(NSURL *)srcURL toURL:(NSURL *)dstURL error:(NSError **)error;
- (BOOL)createSymbolicLinkAtURL:(NSURL *)url withDestinationURL:(NSURL *)destURL error:(NSError **)error;
- (BOOL)trashItemAtURL:(NSURL *)url resultingItemURL:(NSURL *_Nullable *_Nullable)outResultingURL error:(NSError **)error;
- (BOOL)isDeletableFileAtPath:(NSString *)path;
- (nullable NSArray<NSString *> *)componentsToDisplayForPath:(NSString *)path;
- (nullable NSDictionary<NSFileAttributeKey, id> *)attributesOfFileSystemForPath:(NSString *)path error:(NSError **)error;
@end
NSString *NSTemporaryDirectory(void);
NSString *NSHomeDirectory(void);
NSString *NSUserName(void);
NSString *NSFullUserName(void);
NSString *_Nullable NSHomeDirectoryForUser(NSString *_Nullable userName);

/* keys for displayNameForKey:value: (NSLocale.Key in Swift) */
typedef NSString *NSLocaleKey NS_TYPED_ENUM NS_SWIFT_NAME(NSLocale.Key);
typedef NS_ENUM(NSUInteger, NSLocaleLanguageDirection) {
    NSLocaleLanguageDirectionUnknown = 0,
    NSLocaleLanguageDirectionLeftToRight = 1,
    NSLocaleLanguageDirectionRightToLeft = 2,
    NSLocaleLanguageDirectionTopToBottom = 3,
    NSLocaleLanguageDirectionBottomToTop = 4
} NS_SWIFT_NAME(NSLocale.LanguageDirection);
/* Toll-free bridged to CFLocale; here a locale is its identifier. */
__attribute__((swift_bridge("Foundation.Locale")))
@interface NSLocale : NSObject <NSCopying>
+ (NSLocaleLanguageDirection)characterDirectionForLanguage:(NSString *)isoLangCode;
+ (NSLocaleLanguageDirection)lineDirectionForLanguage:(NSString *)isoLangCode;
+ (NSString *)canonicalLanguageIdentifierFromString:(NSString *)string;
+ (NSString *)canonicalLocaleIdentifierFromString:(NSString *)string;
+ (NSDictionary<NSString *, NSString *> *)componentsFromLocaleIdentifier:(NSString *)string;
+ (NSString *)localeIdentifierFromComponents:(NSDictionary<NSString *, NSString *> *)dict;
+ (nullable NSString *)localeIdentifierFromWindowsLocaleCode:(uint32_t)lcid;
+ (uint32_t)windowsLocaleCodeFromLocaleIdentifier:(NSString *)localeIdentifier;
+ (instancetype)localeWithLocaleIdentifier:(NSString *)ident;
- (instancetype)initWithLocaleIdentifier:(NSString *)string;
@property (readonly, copy) NSString *localeIdentifier;
@property (class, readonly, copy) NSLocale *currentLocale;
@property (class, readonly, copy) NSLocale *autoupdatingCurrentLocale;
@property (class, readonly, copy) NSLocale *systemLocale;
@property (class, readonly, copy) NSArray<NSString *> *availableLocaleIdentifiers;
@property (class, readonly, copy) NSArray<NSString *> *ISOLanguageCodes;
@property (class, readonly, copy) NSArray<NSString *> *ISOCountryCodes;
@property (class, readonly, copy) NSArray<NSString *> *ISOCurrencyCodes;
@property (class, readonly, copy) NSArray<NSString *> *commonISOCurrencyCodes;
@property (class, readonly, copy) NSArray<NSString *> *preferredLanguages;
@property (nullable, readonly, copy) NSString *languageCode;
@property (nullable, readonly, copy) NSString *countryCode;
@property (nullable, readonly, copy) NSString *scriptCode;
@property (nullable, readonly, copy) NSString *variantCode;
@property (nullable, readonly, copy) NSString *regionCode;
@property (readonly, copy) NSString *languageIdentifier;
@property (readonly, copy) NSCharacterSet *exemplarCharacterSet;
@property (readonly, copy) NSString *calendarIdentifier;
@property (nullable, readonly, copy) NSString *collationIdentifier;
@property (readonly, copy) NSString *collatorIdentifier;
@property (readonly) BOOL usesMetricSystem;
@property (readonly, copy) NSString *decimalSeparator;
@property (readonly, copy) NSString *groupingSeparator;
@property (nullable, readonly, copy) NSString *currencyCode;
@property (readonly, copy) NSString *currencySymbol;
@property (readonly, copy) NSString *quotationBeginDelimiter;
@property (readonly, copy) NSString *quotationEndDelimiter;
@property (readonly, copy) NSString *alternateQuotationBeginDelimiter;
@property (readonly, copy) NSString *alternateQuotationEndDelimiter;
- (nullable NSString *)localizedStringForLocaleIdentifier:(NSString *)localeIdentifier;
- (nullable NSString *)localizedStringForLanguageCode:(NSString *)languageCode;
- (nullable NSString *)localizedStringForCountryCode:(NSString *)countryCode;
- (nullable NSString *)localizedStringForScriptCode:(NSString *)scriptCode;
- (nullable NSString *)localizedStringForVariantCode:(NSString *)variantCode;
- (nullable NSString *)localizedStringForCalendarIdentifier:(NSString *)calendarIdentifier;
- (nullable NSString *)localizedStringForCollationIdentifier:(NSString *)collationIdentifier;
- (nullable NSString *)localizedStringForCollatorIdentifier:(NSString *)collatorIdentifier;
- (nullable NSString *)localizedStringForCurrencyCode:(NSString *)currencyCode;
- (nullable id)objectForKey:(NSLocaleKey)key;
- (nullable NSString *)displayNameForKey:(NSLocaleKey)key value:(id)value;
@end
extern NSLocaleKey const NSLocaleIdentifier;
extern NSLocaleKey const NSLocaleLanguageCode;
extern NSLocaleKey const NSLocaleCountryCode;
extern NSLocaleKey const NSLocaleScriptCode;
extern NSLocaleKey const NSLocaleVariantCode;
extern NSLocaleKey const NSLocaleCalendar;
extern NSLocaleKey const NSLocaleCollationIdentifier;
extern NSLocaleKey const NSLocaleCollatorIdentifier;
extern NSLocaleKey const NSLocaleCurrencyCode;
extern NSLocaleKey const NSLocaleCurrencySymbol;
extern NSLocaleKey const NSLocaleDecimalSeparator;
extern NSLocaleKey const NSLocaleGroupingSeparator;
extern NSLocaleKey const NSLocaleUsesMetricSystem;
extern NSLocaleKey const NSLocaleMeasurementSystem;
extern NSLocaleKey const NSLocaleExemplarCharacterSet;
extern NSLocaleKey const NSLocaleQuotationBeginDelimiterKey;
extern NSLocaleKey const NSLocaleQuotationEndDelimiterKey;
extern NSLocaleKey const NSLocaleAlternateQuotationBeginDelimiterKey;
extern NSLocaleKey const NSLocaleAlternateQuotationEndDelimiterKey;

extern NSString *const NSURLFileScheme;
extern NSString *const NSFileProtectionNone, *const NSFileProtectionComplete, *const NSFileProtectionCompleteUnlessOpen,
    *const NSFileProtectionCompleteUntilFirstUserAuthentication, *const NSFileProtectionCompleteWhenUserInactive;
@class NSURL;
typedef NS_OPTIONS(NSUInteger, NSURLBookmarkCreationOptions) {
    NSURLBookmarkCreationMinimalBookmark = 1UL << 9,
    NSURLBookmarkCreationSuitableForBookmarkFile = 1UL << 10,
    NSURLBookmarkCreationWithSecurityScope = 1UL << 11,
    NSURLBookmarkCreationSecurityScopeAllowOnlyReadAccess = 1UL << 12,
    NSURLBookmarkCreationWithoutImplicitSecurityScope = 1UL << 29,
} NS_SWIFT_NAME(NSURL.BookmarkCreationOptions);
typedef NS_OPTIONS(NSUInteger, NSURLBookmarkResolutionOptions) {
    NSURLBookmarkResolutionWithoutUI = 1UL << 8,
    NSURLBookmarkResolutionWithoutMounting = 1UL << 9,
    NSURLBookmarkResolutionWithSecurityScope = 1UL << 10,
    NSURLBookmarkResolutionWithoutImplicitStartAccessing = 1UL << 15,
} NS_SWIFT_NAME(NSURL.BookmarkResolutionOptions);
__attribute__((swift_bridge("Foundation.URL")))
@interface NSURL : NSObject <NSCopying>
- (BOOL)checkResourceIsReachableAndReturnError:(NSError **)error NS_SWIFT_NOTHROW;
- (BOOL)checkPromisedItemIsReachableAndReturnError:(NSError **)error NS_SWIFT_NOTHROW;
+ (nullable instancetype)URLWithString:(NSString *)string;
+ (instancetype)fileURLWithPath:(NSString *)path;
+ (instancetype)fileURLWithPath:(NSString *)path isDirectory:(BOOL)isDirectory;
- (nullable instancetype)initWithString:(NSString *)string;
- (nullable instancetype)initWithString:(NSString *)string encodingInvalidCharacters:(BOOL)encodingInvalidCharacters;
- (instancetype)initFileURLWithPath:(NSString *)path;
- (nullable instancetype)initWithScheme:(NSString *)scheme host:(nullable NSString *)host path:(NSString *)path __attribute__((swift_private));
+ (NSURL *)fileURLWithPath:(NSString *)path relativeToURL:(nullable NSURL *)baseURL;
+ (NSURL *)fileURLWithPath:(NSString *)path isDirectory:(BOOL)isDir relativeToURL:(nullable NSURL *)baseURL;
- (instancetype)initFileURLWithPath:(NSString *)path isDirectory:(BOOL)isDir;
- (instancetype)initFileURLWithPath:(NSString *)path relativeToURL:(nullable NSURL *)baseURL;
- (instancetype)initFileURLWithPath:(NSString *)path isDirectory:(BOOL)isDir relativeToURL:(nullable NSURL *)baseURL;
+ (NSURL *)URLWithDataRepresentation:(NSData *)data relativeToURL:(nullable NSURL *)baseURL;
+ (NSURL *)absoluteURLWithDataRepresentation:(NSData *)data relativeToURL:(nullable NSURL *)baseURL;
- (instancetype)initWithDataRepresentation:(NSData *)data relativeToURL:(nullable NSURL *)baseURL;
- (instancetype)initAbsoluteURLWithDataRepresentation:(NSData *)data relativeToURL:(nullable NSURL *)baseURL;
@property (readonly, copy) NSData *dataRepresentation;
@property (nullable, readonly, copy) NSURL *baseURL NS_SWIFT_NAME(baseURL);
@property (nullable, readonly, copy) NSURL *absoluteURL NS_SWIFT_NAME(absoluteURL);
@property (nullable, readonly, copy) NSURL *standardizedURL;
@property (nullable, readonly, copy) NSString *relativePath;
@property (nullable, readonly, copy) NSString *resourceSpecifier;
@property (nullable, readonly, copy) NSString *parameterString;
@property (readonly) BOOL hasDirectoryPath;
@property (readonly, copy) NSString *relativeString;
@property (nullable, readonly, copy) NSString *absoluteString;
@property (nullable, readonly, copy) NSString *scheme;
@property (nullable, readonly, copy) NSString *host;
@property (nullable, readonly, copy) NSNumber *port;
@property (nullable, readonly, copy) NSString *user;
@property (nullable, readonly, copy) NSString *password;
@property (nullable, readonly, copy) NSString *path;
@property (nullable, readonly, copy) NSString *query;
@property (nullable, readonly, copy) NSString *fragment;
@property (readonly, copy) NSString *lastPathComponent;
@property (readonly, copy) NSString *pathExtension;
@property (readonly, getter=isFileURL) BOOL fileURL;
- (NSURL *)URLByAppendingPathComponent:(NSString *)component;
@property (nullable, readonly, copy) NSURL *URLByDeletingLastPathComponent;
+ (nullable instancetype)URLWithString:(NSString *)URLString relativeToURL:(nullable NSURL *)baseURL;
- (nullable instancetype)initWithString:(NSString *)URLString relativeToURL:(nullable NSURL *)baseURL;
+ (NSURL *)fileURLWithFileSystemRepresentation:(const char *)path isDirectory:(BOOL)isDir relativeToURL:(nullable NSURL *)baseURL;
- (instancetype)initFileURLWithFileSystemRepresentation:(const char *)path isDirectory:(BOOL)isDir relativeToURL:(nullable NSURL *)baseURL;
@property (readonly) const char *fileSystemRepresentation;
- (BOOL)getFileSystemRepresentation:(char *)buffer maxLength:(NSUInteger)maxBufferLength;
- (NSURL *)URLByAppendingPathComponent:(NSString *)pathComponent isDirectory:(BOOL)isDirectory;
- (NSURL *)URLByAppendingPathExtension:(NSString *)pathExtension;
@property (nullable, readonly, copy) NSURL *URLByDeletingPathExtension;
@property (nullable, readonly, copy) NSURL *URLByStandardizingPath;
@property (nullable, readonly, copy) NSURL *URLByResolvingSymlinksInPath;
- (BOOL)getResourceValue:(out id _Nullable *_Nonnull)value forKey:(NSString *)key error:(NSError **)error;
- (nullable NSDictionary<NSString *, id> *)resourceValuesForKeys:(NSArray<NSString *> *)keys error:(NSError **)error;
- (nullable NSData *)bookmarkDataWithOptions:(NSURLBookmarkCreationOptions)options includingResourceValuesForKeys:(nullable NSArray<NSString *> *)keys
                               relativeToURL:(nullable NSURL *)relativeURL error:(NSError **)error;
- (nullable instancetype)initByResolvingBookmarkData:(NSData *)bookmarkData options:(NSURLBookmarkResolutionOptions)options
                                       relativeToURL:(nullable NSURL *)relativeURL
                                 bookmarkDataIsStale:(nullable BOOL *)isStale error:(NSError **)error;
+ (nullable instancetype)URLByResolvingAliasFileAtURL:(NSURL *)url options:(NSURLBookmarkResolutionOptions)options error:(NSError **)error NS_SWIFT_NAME(init(resolvingAliasFileAt:options:));
+ (nullable instancetype)URLByResolvingBookmarkData:(NSData *)bookmarkData options:(NSURLBookmarkResolutionOptions)options
                                      relativeToURL:(nullable NSURL *)relativeURL
                                bookmarkDataIsStale:(nullable BOOL *)isStale error:(NSError **)error;
+ (nullable NSData *)bookmarkDataWithContentsOfURL:(NSURL *)bookmarkFileURL error:(NSError **)error;
+ (nullable NSDictionary<NSString *, id> *)resourceValuesForKeys:(NSArray<NSString *> *)keys fromBookmarkData:(NSData *)bookmarkData;
+ (BOOL)writeBookmarkData:(NSData *)bookmarkData toURL:(NSURL *)bookmarkFileURL options:(NSUInteger)options error:(NSError **)error;
- (BOOL)setResourceValue:(nullable id)value forKey:(NSString *)key error:(NSError **)error;
- (BOOL)setResourceValues:(NSDictionary<NSString *, id> *)keyedValues error:(NSError **)error;
- (void)removeCachedResourceValueForKey:(NSString *)key;
- (void)removeAllCachedResourceValues;
- (void)setTemporaryResourceValue:(nullable id)value forKey:(NSString *)key;
- (BOOL)getPromisedItemResourceValue:(out id _Nullable *_Nonnull)value forKey:(NSString *)key error:(NSError **)error;
- (nullable NSDictionary<NSString *, id> *)promisedItemResourceValuesForKeys:(NSArray<NSString *> *)keys error:(NSError **)error;
- (BOOL)startAccessingSecurityScopedResource;
- (void)stopAccessingSecurityScopedResource;
@end

typedef NS_OPTIONS(NSUInteger, NSJSONReadingOptions) {
    NSJSONReadingMutableContainers NS_SWIFT_NAME(mutableContainers) = 1,
    NSJSONReadingMutableLeaves NS_SWIFT_NAME(mutableLeaves) = 2,
    NSJSONReadingFragmentsAllowed NS_SWIFT_NAME(fragmentsAllowed) = 4,
    NSJSONReadingJSON5Allowed NS_SWIFT_NAME(json5Allowed) = 8,
    NSJSONReadingTopLevelDictionaryAssumed NS_SWIFT_NAME(topLevelDictionaryAssumed) = 16
} NS_SWIFT_NAME(JSONSerialization.ReadingOptions);
typedef NS_OPTIONS(NSUInteger, NSJSONWritingOptions) {
    NSJSONWritingPrettyPrinted NS_SWIFT_NAME(prettyPrinted) = 1,
    NSJSONWritingSortedKeys NS_SWIFT_NAME(sortedKeys) = 2,
    NSJSONWritingFragmentsAllowed NS_SWIFT_NAME(fragmentsAllowed) = 4,
    NSJSONWritingWithoutEscapingSlashes NS_SWIFT_NAME(withoutEscapingSlashes) = 8
} NS_SWIFT_NAME(JSONSerialization.WritingOptions);
NS_SWIFT_NAME(JSONSerialization)
@interface NSJSONSerialization : NSObject
+ (BOOL)isValidJSONObject:(id)object;
+ (nullable NSData *)dataWithJSONObject:(id)object options:(NSJSONWritingOptions)options error:(NSError **)error
    NS_SWIFT_NAME(data(withJSONObject:options:));
+ (nullable id)JSONObjectWithData:(NSData *)data options:(NSJSONReadingOptions)options error:(NSError **)error
    NS_SWIFT_NAME(jsonObject(with:options:));
@end

typedef NS_OPTIONS(NSUInteger, NSPropertyListMutabilityOptions) {
    NSPropertyListImmutable NS_SWIFT_NAME(immutable) = 0,
    NSPropertyListMutableContainers NS_SWIFT_NAME(mutableContainers) = 1,
    NSPropertyListMutableContainersAndLeaves NS_SWIFT_NAME(mutableContainersAndLeaves) = 2
} NS_SWIFT_NAME(PropertyListSerialization.MutabilityOptions);
@class NSInputStream, NSOutputStream;
typedef NSPropertyListMutabilityOptions NSPropertyListReadOptions NS_SWIFT_NAME(PropertyListSerialization.ReadOptions);
typedef NSUInteger NSPropertyListWriteOptions NS_SWIFT_NAME(PropertyListSerialization.WriteOptions);
typedef NS_ENUM(NSUInteger, NSPropertyListFormat) {
    NSPropertyListOpenStepFormat NS_SWIFT_NAME(openStep) = 1,
    NSPropertyListXMLFormat_v1_0 NS_SWIFT_NAME(xml) = 100,
    NSPropertyListBinaryFormat_v1_0 NS_SWIFT_NAME(binary) = 200
} NS_SWIFT_NAME(PropertyListSerialization.PropertyListFormat);
NS_SWIFT_NAME(PropertyListSerialization)
@interface NSPropertyListSerialization : NSObject
+ (BOOL)propertyList:(id)plist isValidForFormat:(NSPropertyListFormat)format;
+ (nullable NSData *)dataWithPropertyList:(id)plist format:(NSPropertyListFormat)format
                                  options:(NSPropertyListWriteOptions)opt error:(NSError **)error
    NS_SWIFT_NAME(data(fromPropertyList:format:options:));
+ (nullable id)propertyListWithData:(NSData *)data options:(NSPropertyListReadOptions)opt
                             format:(nullable NSPropertyListFormat *)format error:(NSError **)error
    NS_SWIFT_NAME(propertyList(from:options:format:));
+ (NSInteger)writePropertyList:(id)plist toStream:(NSOutputStream *)stream format:(NSPropertyListFormat)format
                      options:(NSPropertyListWriteOptions)opt error:(NSError **)error;
+ (nullable id)propertyListWithStream:(NSInputStream *)stream options:(NSPropertyListReadOptions)opt
                               format:(nullable NSPropertyListFormat *)format error:(NSError **)error;
@end

extern NSString *const NSBundleDidLoadNotification, *const NSLoadedClasses;
enum { NSBundleExecutableArchitectureX86_64 = 0x01000007, NSBundleExecutableArchitectureARM64 = 0x0100000c };
NS_SWIFT_NAME(Bundle)
@interface NSBundle : NSObject
@property (class, readonly, strong) NSBundle *mainBundle;
+ (nullable instancetype)bundleWithPath:(NSString *)path;
+ (nullable instancetype)bundleWithURL:(NSURL *)url;
+ (NSBundle *)bundleForClass:(Class)aClass;
+ (nullable NSBundle *)bundleWithIdentifier:(NSString *)identifier;
@property (class, readonly, copy) NSArray<NSBundle *> *allBundles;
@property (class, readonly, copy) NSArray<NSBundle *> *allFrameworks;
- (nullable instancetype)initWithPath:(NSString *)path;
- (nullable instancetype)initWithURL:(NSURL *)url;
@property (readonly, copy) NSString *bundlePath;
@property (readonly, copy) NSURL *bundleURL;
@property (nullable, readonly, copy) NSString *resourcePath;
@property (nullable, readonly, copy) NSURL *resourceURL;
@property (nullable, readonly, copy) NSString *executablePath;
@property (nullable, readonly, copy) NSURL *executableURL;
@property (nullable, readonly, copy) NSString *privateFrameworksPath;
@property (nullable, readonly, copy) NSURL *privateFrameworksURL;
@property (nullable, readonly, copy) NSString *sharedFrameworksPath;
@property (nullable, readonly, copy) NSURL *sharedFrameworksURL;
@property (nullable, readonly, copy) NSString *sharedSupportPath;
@property (nullable, readonly, copy) NSURL *sharedSupportURL;
@property (nullable, readonly, copy) NSString *builtInPlugInsPath;
@property (nullable, readonly, copy) NSURL *builtInPlugInsURL;
@property (nullable, readonly, copy) NSURL *appStoreReceiptURL;
@property (nullable, readonly, copy) NSString *bundleIdentifier;
@property (nullable, readonly, copy) NSDictionary<NSString *, id> *infoDictionary;
@property (nullable, readonly, copy) NSDictionary<NSString *, id> *localizedInfoDictionary;
- (nullable id)objectForInfoDictionaryKey:(NSString *)key;
@property (nullable, readonly) Class principalClass;
@property (readonly, copy) NSArray<NSString *> *localizations;
@property (readonly, copy) NSArray<NSString *> *preferredLocalizations;
+ (NSArray<NSString *> *)preferredLocalizationsFromArray:(NSArray<NSString *> *)localizationsArray;
+ (NSArray<NSString *> *)preferredLocalizationsFromArray:(NSArray<NSString *> *)localizationsArray
                                         forPreferences:(nullable NSArray<NSString *> *)preferencesArray;
- (nullable NSString *)pathForAuxiliaryExecutable:(NSString *)executableName;
- (nullable NSURL *)URLForAuxiliaryExecutable:(NSString *)executableName;
@property (nullable, readonly, copy) NSString *developmentLocalization;
- (BOOL)load;
@property (readonly, getter=isLoaded) BOOL loaded;
- (BOOL)unload;
- (BOOL)loadAndReturnError:(NSError **)error;
- (BOOL)preflightAndReturnError:(NSError **)error;
@property (nullable, readonly, copy) NSArray<NSNumber *> *executableArchitectures;
- (nullable Class)classNamed:(NSString *)className;
- (nullable NSString *)pathForResource:(nullable NSString *)name ofType:(nullable NSString *)ext;
- (nullable NSString *)pathForResource:(nullable NSString *)name ofType:(nullable NSString *)ext inDirectory:(nullable NSString *)subpath;
- (nullable NSString *)pathForResource:(nullable NSString *)name ofType:(nullable NSString *)ext inDirectory:(nullable NSString *)subpath forLocalization:(nullable NSString *)localizationName;
- (NSArray<NSString *> *)pathsForResourcesOfType:(nullable NSString *)ext inDirectory:(nullable NSString *)subpath;
- (nullable NSURL *)URLForResource:(nullable NSString *)name withExtension:(nullable NSString *)ext;
- (nullable NSURL *)URLForResource:(nullable NSString *)name withExtension:(nullable NSString *)ext subdirectory:(nullable NSString *)subpath;
- (nullable NSURL *)URLForResource:(nullable NSString *)name withExtension:(nullable NSString *)ext subdirectory:(nullable NSString *)subpath localization:(nullable NSString *)localizationName;
- (nullable NSArray<NSURL *> *)URLsForResourcesWithExtension:(nullable NSString *)ext subdirectory:(nullable NSString *)subpath
    NS_SWIFT_NAME(urls(forResourcesWithExtension:subdirectory:));
- (nullable NSArray<NSURL *> *)URLsForResourcesWithExtension:(nullable NSString *)ext subdirectory:(nullable NSString *)subpath localization:(nullable NSString *)localizationName
    NS_SWIFT_NAME(urls(forResourcesWithExtension:subdirectory:localization:));
- (NSString *)localizedStringForKey:(NSString *)key value:(nullable NSString *)value table:(nullable NSString *)tableName;
- (NSString *)localizedStringForKey:(NSString *)key value:(nullable NSString *)value table:(nullable NSString *)tableName localizations:(NSArray<NSString *> *)localizations NS_REFINED_FOR_SWIFT;
+ (nullable NSString *)pathForResource:(nullable NSString *)name ofType:(nullable NSString *)ext inDirectory:(NSString *)bundlePath;
+ (NSArray<NSString *> *)pathsForResourcesOfType:(nullable NSString *)ext inDirectory:(NSString *)bundlePath;
+ (nullable NSURL *)URLForResource:(nullable NSString *)name withExtension:(nullable NSString *)ext subdirectory:(nullable NSString *)subpath inBundleWithURL:(NSURL *)bundleURL;
+ (nullable NSArray<NSURL *> *)URLsForResourcesWithExtension:(nullable NSString *)ext subdirectory:(nullable NSString *)subpath inBundleWithURL:(NSURL *)bundleURL;
@end
#define NSLocalizedString(key, comment) [NSBundle.mainBundle localizedStringForKey:(key) value:@"" table:nil]

extern NSString *const NSGlobalDomain, *const NSArgumentDomain, *const NSRegistrationDomain;
extern NSString *const NSUserDefaultsDidChangeNotification;
NS_SWIFT_NAME(UserDefaults)
@interface NSUserDefaults : NSObject
@property (class, readonly, strong) NSUserDefaults *standardUserDefaults;
+ (void)resetStandardUserDefaults;
- (instancetype)init;
- (nullable instancetype)initWithSuiteName:(nullable NSString *)suitename;
- (nullable id)objectForKey:(NSString *)defaultName;
- (void)setObject:(nullable id)value forKey:(NSString *)defaultName NS_SWIFT_NAME(set(_:forKey:));
- (void)removeObjectForKey:(NSString *)defaultName;
- (nullable NSString *)stringForKey:(NSString *)defaultName;
- (nullable NSArray *)arrayForKey:(NSString *)defaultName;
- (nullable NSDictionary<NSString *, id> *)dictionaryForKey:(NSString *)defaultName;
- (nullable NSData *)dataForKey:(NSString *)defaultName;
- (nullable NSArray<NSString *> *)stringArrayForKey:(NSString *)defaultName;
- (NSInteger)integerForKey:(NSString *)defaultName;
- (float)floatForKey:(NSString *)defaultName;
- (double)doubleForKey:(NSString *)defaultName;
- (BOOL)boolForKey:(NSString *)defaultName;
- (nullable NSURL *)URLForKey:(NSString *)defaultName NS_SWIFT_NAME(url(forKey:));
- (void)setInteger:(NSInteger)value forKey:(NSString *)defaultName NS_SWIFT_NAME(set(_:forKey:));
- (void)setFloat:(float)value forKey:(NSString *)defaultName NS_SWIFT_NAME(set(_:forKey:));
- (void)setDouble:(double)value forKey:(NSString *)defaultName NS_SWIFT_NAME(set(_:forKey:));
- (void)setBool:(BOOL)value forKey:(NSString *)defaultName NS_SWIFT_NAME(set(_:forKey:));
- (void)setURL:(nullable NSURL *)url forKey:(NSString *)defaultName NS_SWIFT_NAME(set(_:forKey:));
- (void)registerDefaults:(NSDictionary<NSString *, id> *)registrationDictionary NS_SWIFT_NAME(register(defaults:));
- (void)addSuiteNamed:(NSString *)suiteName;
- (void)removeSuiteNamed:(NSString *)suiteName;
- (NSDictionary<NSString *, id> *)dictionaryRepresentation;
@property (readonly, copy) NSArray<NSString *> *volatileDomainNames;
- (NSDictionary<NSString *, id> *)volatileDomainForName:(NSString *)domainName;
- (void)setVolatileDomain:(NSDictionary<NSString *, id> *)domain forName:(NSString *)domainName;
- (void)removeVolatileDomainForName:(NSString *)domainName;
- (nullable NSDictionary<NSString *, id> *)persistentDomainForName:(NSString *)domainName;
- (void)setPersistentDomain:(NSDictionary<NSString *, id> *)domain forName:(NSString *)domainName;
- (void)removePersistentDomainForName:(NSString *)domainName;
- (BOOL)synchronize;
- (BOOL)objectIsForcedForKey:(NSString *)key;
- (BOOL)objectIsForcedForKey:(NSString *)key inDomain:(NSString *)domain;
@end
/* iCloud's key-value store, kept here on this machine only (there is no
 * iCloud): values persist in the user's defaults. */
@interface NSUbiquitousKeyValueStore : NSObject
@property (class, readonly, strong) NSUbiquitousKeyValueStore *defaultStore;
- (nullable id)objectForKey:(NSString *)aKey;
- (void)setObject:(nullable id)anObject forKey:(NSString *)aKey;
- (void)removeObjectForKey:(NSString *)aKey;
- (nullable NSString *)stringForKey:(NSString *)aKey;
- (nullable NSArray *)arrayForKey:(NSString *)aKey;
- (nullable NSDictionary<NSString *, id> *)dictionaryForKey:(NSString *)aKey;
- (nullable NSData *)dataForKey:(NSString *)aKey;
- (long long)longLongForKey:(NSString *)aKey;
- (double)doubleForKey:(NSString *)aKey;
- (BOOL)boolForKey:(NSString *)aKey;
- (void)setString:(nullable NSString *)aString forKey:(NSString *)aKey;
- (void)setData:(nullable NSData *)aData forKey:(NSString *)aKey;
- (void)setArray:(nullable NSArray *)anArray forKey:(NSString *)aKey;
- (void)setDictionary:(nullable NSDictionary<NSString *, id> *)aDictionary forKey:(NSString *)aKey;
- (void)setLongLong:(long long)value forKey:(NSString *)aKey;
- (void)setDouble:(double)value forKey:(NSString *)aKey;
- (void)setBool:(BOOL)value forKey:(NSString *)aKey;
@property (readonly, copy) NSDictionary<NSString *, id> *dictionaryRepresentation;
- (BOOL)synchronize;
@end
extern NSString *const NSUbiquitousKeyValueStoreChangeReasonKey;
extern NSString *const NSUbiquitousKeyValueStoreChangedKeysKey;
enum {
    NSUbiquitousKeyValueStoreServerChange, NSUbiquitousKeyValueStoreInitialSyncChange,
    NSUbiquitousKeyValueStoreQuotaViolationChange, NSUbiquitousKeyValueStoreAccountChange
};

typedef NSString *NSNotificationName NS_TYPED_EXTENSIBLE_ENUM NS_SWIFT_NAME(NSNotification.Name);
extern NSNotificationName const NSUbiquitousKeyValueStoreDidChangeExternallyNotification
    NS_SWIFT_NAME(NSUbiquitousKeyValueStore.didChangeExternallyNotification);
extern NSNotificationName const NSProcessInfoThermalStateDidChangeNotification NS_SWIFT_NAME(ProcessInfo.thermalStateDidChangeNotification);
extern NSNotificationName const NSProcessInfoPowerStateDidChangeNotification NS_SWIFT_NAME(NSNotification.Name.NSProcessInfoPowerStateDidChange);
__attribute__((swift_bridge("Foundation.Notification")))
@interface NSNotification : NSObject <NSCopying>
+ (instancetype)notificationWithName:(NSNotificationName)name object:(nullable id)object;
+ (instancetype)notificationWithName:(NSNotificationName)name object:(nullable id)object
                            userInfo:(nullable NSDictionary *)userInfo;
- (instancetype)initWithName:(NSNotificationName)name object:(nullable id)object
                    userInfo:(nullable NSDictionary *)userInfo;
@property (readonly, copy) NSNotificationName name;
@property (nullable, readonly, strong) id object;
@property (nullable, readonly, copy) NSDictionary *userInfo;
@end
@class NSOperationQueue;
NS_SWIFT_NAME(NotificationCenter)
@interface NSNotificationCenter : NSObject
@property (class, readonly, strong) NSNotificationCenter *defaultCenter;
- (void)addObserver:(id)observer selector:(SEL)selector name:(nullable NSNotificationName)name object:(nullable id)object;
- (id<NSObject>)addObserverForName:(nullable NSNotificationName)name object:(nullable id)object
                             queue:(nullable NSOperationQueue *)queue usingBlock:(void (^)(NSNotification *note))block
    NS_SWIFT_NAME(addObserver(forName:object:queue:using:));
- (void)removeObserver:(id)observer;
- (void)removeObserver:(id)observer name:(nullable NSNotificationName)name object:(nullable id)object;
- (void)postNotification:(NSNotification *)notification;
- (void)postNotificationName:(NSNotificationName)name object:(nullable id)object NS_SWIFT_NAME(post(name:object:));
- (void)postNotificationName:(NSNotificationName)name object:(nullable id)object userInfo:(nullable NSDictionary *)userInfo
    NS_SWIFT_NAME(post(name:object:userInfo:));
@end
typedef NSString *NSDistributedNotificationCenterType;
typedef NS_ENUM(NSUInteger, NSNotificationSuspensionBehavior) {
    NSNotificationSuspensionBehaviorDrop = 1, NSNotificationSuspensionBehaviorCoalesce = 2,
    NSNotificationSuspensionBehaviorHold = 3, NSNotificationSuspensionBehaviorDeliverImmediately = 4
};
typedef NS_OPTIONS(NSUInteger, NSDistributedNotificationOptions) {
    NSDistributedNotificationDeliverImmediately = 1, NSDistributedNotificationPostToAllSessions = 2
};
NS_SWIFT_NAME(DistributedNotificationCenter)
@interface NSDistributedNotificationCenter : NSNotificationCenter
+ (NSDistributedNotificationCenter *)notificationCenterForType:(NSDistributedNotificationCenterType)type;
+ (NSDistributedNotificationCenter *)defaultCenter;
- (void)addObserver:(id)observer selector:(SEL)selector name:(nullable NSNotificationName)name
             object:(nullable NSString *)object suspensionBehavior:(NSNotificationSuspensionBehavior)behavior;
- (void)postNotificationName:(NSNotificationName)name object:(nullable NSString *)object
                    userInfo:(nullable NSDictionary *)userInfo deliverImmediately:(BOOL)deliverImmediately;
- (void)postNotificationName:(NSNotificationName)name object:(nullable NSString *)object
                    userInfo:(nullable NSDictionary *)userInfo options:(NSDistributedNotificationOptions)options;
@property BOOL suspended;
@end

typedef NS_ENUM(NSInteger, NSQualityOfService) {
    NSQualityOfServiceUserInteractive = 0x21,
    NSQualityOfServiceUserInitiated = 0x19,
    NSQualityOfServiceUtility = 0x11,
    NSQualityOfServiceBackground = 0x09,
    NSQualityOfServiceDefault = -1
};
typedef NS_ENUM(NSInteger, NSOperationQueuePriority) {
    NSOperationQueuePriorityVeryLow = -8, NSOperationQueuePriorityLow = -4, NSOperationQueuePriorityNormal = 0,
    NSOperationQueuePriorityHigh = 4, NSOperationQueuePriorityVeryHigh = 8
};
NS_SWIFT_NAME(Operation)
@interface NSOperation : NSObject
- (void)start;
- (void)main;
@property (readonly, getter=isCancelled) BOOL cancelled;
- (void)cancel;
@property (readonly, getter=isExecuting) BOOL executing;
@property (readonly, getter=isFinished) BOOL finished;
@property (readonly, getter=isConcurrent) BOOL concurrent;
@property (readonly, getter=isAsynchronous) BOOL asynchronous;
@property (readonly, getter=isReady) BOOL ready;
- (void)addDependency:(NSOperation *)op;
- (void)removeDependency:(NSOperation *)op;
@property (readonly, copy) NSArray<NSOperation *> *dependencies;
@property NSOperationQueuePriority queuePriority;
@property (nullable, copy) void (^completionBlock)(void);
- (void)waitUntilFinished;
@property double threadPriority;
@property NSQualityOfService qualityOfService;
@property (nullable, copy) NSString *name;
@end
NS_SWIFT_NAME(BlockOperation)
@interface NSBlockOperation : NSOperation
+ (instancetype)blockOperationWithBlock:(void (^)(void))block;
- (void)addExecutionBlock:(void (^)(void))block;
@property (readonly, copy) NSArray<void (^)(void)> *executionBlocks;
@end
@class NSInvocation;
__attribute__((availability(swift, unavailable)))
@interface NSInvocationOperation : NSOperation
- (nullable instancetype)initWithTarget:(id)target selector:(SEL)sel object:(nullable id)arg;
- (instancetype)initWithInvocation:(NSInvocation *)inv;
@property (readonly, retain) NSInvocation *invocation;
@property (nullable, readonly, retain) id result;
@end
extern NSExceptionName const NSInvocationOperationVoidResultException, NSInvocationOperationCancelledException;
#define NSOperationQueueDefaultMaxConcurrentOperationCount (-1)
@class NSProgress;
NS_SWIFT_NAME(OperationQueue)
@interface NSOperationQueue : NSObject
- (void)addOperation:(NSOperation *)op;
- (void)addOperations:(NSArray<NSOperation *> *)ops waitUntilFinished:(BOOL)wait;
- (void)addOperationWithBlock:(void (^)(void))block;
- (void)addBarrierBlock:(void (^)(void))barrier;
@property (readonly, strong) NSProgress *progress;
@property NSInteger maxConcurrentOperationCount;
@property (getter=isSuspended) BOOL suspended;
@property (nullable, copy) NSString *name;
@property NSQualityOfService qualityOfService;
@property (nullable, assign) dispatch_queue_t underlyingQueue;
- (void)cancelAllOperations;
- (void)waitUntilAllOperationsAreFinished;
@property (class, readonly, strong, nullable) NSOperationQueue *currentQueue;
@property (class, readonly, strong) NSOperationQueue *mainQueue;
@property (readonly, copy) NSArray<__kindof NSOperation *> *operations;
@property (readonly) NSUInteger operationCount;
@end

typedef NS_OPTIONS(NSUInteger, NSPointerFunctionsOptions) {
    NSPointerFunctionsStrongMemory = 0, NSPointerFunctionsOpaqueMemory = 2, NSPointerFunctionsMallocMemory = 3,
    NSPointerFunctionsMachVirtualMemory = 4, NSPointerFunctionsWeakMemory = 5,
    NSPointerFunctionsObjectPersonality = 0, NSPointerFunctionsOpaquePersonality = 1 << 8,
    NSPointerFunctionsObjectPointerPersonality = 2 << 8, NSPointerFunctionsCStringPersonality = 3 << 8,
    NSPointerFunctionsStructPersonality = 4 << 8, NSPointerFunctionsIntegerPersonality = 5 << 8,
    NSPointerFunctionsCopyIn = 1 << 16
};
typedef NSPointerFunctionsOptions NSHashTableOptions;
typedef NSPointerFunctionsOptions NSMapTableOptions;
/* How a table or pointer array keeps, compares and describes its pointers.
 * A function that is NULL does what the options say. */
@interface NSPointerFunctions : NSObject <NSCopying>
+ (NSPointerFunctions *)pointerFunctionsWithOptions:(NSPointerFunctionsOptions)options;
- (instancetype)initWithOptions:(NSPointerFunctionsOptions)options;
@property (readonly) BOOL usesWeakReadAndWriteBarriers;
@property (nullable) NSUInteger (*hashFunction)(const void *item, NSUInteger (*_Nullable size)(const void *item));
@property (nullable) BOOL (*isEqualFunction)(const void *item1, const void *item2, NSUInteger (*_Nullable size)(const void *item));
@property (nullable) NSUInteger (*sizeFunction)(const void *item);
@property (nullable) NSString *_Nullable (*descriptionFunction)(const void *item);
@property (nullable) void (*relinquishFunction)(const void *item, NSUInteger (*_Nullable size)(const void *item));
@property (nullable) void *_Nonnull (*acquireFunction)(const void *src, NSUInteger (*_Nullable size)(const void *item), BOOL shouldCopy);
@end
@interface NSHashTable<ObjectType> : NSObject <NSCopying, NSFastEnumeration>
- (instancetype)initWithOptions:(NSPointerFunctionsOptions)options capacity:(NSUInteger)initialCapacity;
+ (NSHashTable<ObjectType> *)hashTableWithOptions:(NSPointerFunctionsOptions)options;
+ (NSHashTable<ObjectType> *)weakObjectsHashTable;
@property (readonly, copy) NSPointerFunctions *pointerFunctions;
@property (readonly) NSUInteger count;
- (nullable ObjectType)member:(nullable ObjectType)object;
- (NSEnumerator<ObjectType> *)objectEnumerator;
- (void)addObject:(nullable ObjectType)object;
- (void)removeObject:(nullable ObjectType)object;
- (void)removeAllObjects;
@property (readonly, copy) NSArray<ObjectType> *allObjects;
@property (nullable, nonatomic, readonly) ObjectType anyObject;
- (BOOL)containsObject:(nullable ObjectType)anObject;
- (BOOL)intersectsHashTable:(NSHashTable<ObjectType> *)other;
- (BOOL)isEqualToHashTable:(NSHashTable<ObjectType> *)other;
- (BOOL)isSubsetOfHashTable:(NSHashTable<ObjectType> *)other;
- (void)intersectHashTable:(NSHashTable<ObjectType> *)other;
- (void)unionHashTable:(NSHashTable<ObjectType> *)other;
- (void)minusHashTable:(NSHashTable<ObjectType> *)other;
@property (readonly, copy) NSSet<ObjectType> *setRepresentation;
@end
@interface NSMapTable<KeyType, ObjectType> : NSObject <NSCopying, NSFastEnumeration>
- (instancetype)initWithKeyOptions:(NSPointerFunctionsOptions)keyOptions
                      valueOptions:(NSPointerFunctionsOptions)valueOptions capacity:(NSUInteger)initialCapacity;
+ (NSMapTable<KeyType, ObjectType> *)mapTableWithKeyOptions:(NSPointerFunctionsOptions)keyOptions
                                               valueOptions:(NSPointerFunctionsOptions)valueOptions;
+ (NSMapTable<KeyType, ObjectType> *)strongToStrongObjectsMapTable;
+ (NSMapTable<KeyType, ObjectType> *)weakToStrongObjectsMapTable;
+ (NSMapTable<KeyType, ObjectType> *)strongToWeakObjectsMapTable;
+ (NSMapTable<KeyType, ObjectType> *)weakToWeakObjectsMapTable;
- (nullable ObjectType)objectForKey:(nullable KeyType)aKey;
- (void)removeObjectForKey:(nullable KeyType)aKey;
- (void)setObject:(nullable ObjectType)anObject forKey:(nullable KeyType)aKey;
@property (readonly) NSUInteger count;
- (NSEnumerator<KeyType> *)keyEnumerator;
- (nullable NSEnumerator<ObjectType> *)objectEnumerator;
- (void)removeAllObjects;
- (NSDictionary<KeyType, ObjectType> *)dictionaryRepresentation;
@end

typedef NSString *NSRunLoopMode NS_TYPED_EXTENSIBLE_ENUM NS_SWIFT_NAME(RunLoop.Mode);
extern NSRunLoopMode const NSDefaultRunLoopMode NS_SWIFT_NAME(RunLoop.Mode.default);
extern NSRunLoopMode const NSRunLoopCommonModes NS_SWIFT_NAME(RunLoop.Mode.common);
extern NSRunLoopMode const NSModalPanelRunLoopMode NS_SWIFT_NAME(RunLoop.Mode.modalPanel);
extern NSRunLoopMode const NSEventTrackingRunLoopMode NS_SWIFT_NAME(RunLoop.Mode.eventTracking);
@class NSTimer;
NS_SWIFT_NAME(RunLoop)
@interface NSRunLoop : NSObject
@property (class, readonly, strong) NSRunLoop *currentRunLoop;
@property (class, readonly, strong) NSRunLoop *mainRunLoop;
@property (nullable, readonly, copy) NSRunLoopMode currentMode;
- (void)addTimer:(NSTimer *)timer forMode:(NSRunLoopMode)mode;
- (nullable NSDate *)limitDateForMode:(NSRunLoopMode)mode;
- (void)acceptInputForMode:(NSRunLoopMode)mode beforeDate:(NSDate *)limitDate;
- (void)run;
- (void)runUntilDate:(NSDate *)limitDate NS_SWIFT_NAME(run(until:));
- (BOOL)runMode:(NSRunLoopMode)mode beforeDate:(NSDate *)limitDate NS_SWIFT_NAME(run(mode:before:));
- (void)performInModes:(NSArray<NSRunLoopMode> *)modes block:(void (^)(void))block;
- (void)performBlock:(void (^)(void))block;
- (void)performSelector:(SEL)aSelector target:(id)target argument:(nullable id)arg order:(NSUInteger)order
                  modes:(NSArray<NSRunLoopMode> *)modes;
@end
NS_SWIFT_NAME(Timer)
@interface NSTimer : NSObject
+ (NSTimer *)timerWithTimeInterval:(NSTimeInterval)ti target:(id)aTarget selector:(SEL)aSelector
                          userInfo:(nullable id)userInfo repeats:(BOOL)yesOrNo;
+ (NSTimer *)scheduledTimerWithTimeInterval:(NSTimeInterval)ti target:(id)aTarget selector:(SEL)aSelector
                                   userInfo:(nullable id)userInfo repeats:(BOOL)yesOrNo;
+ (NSTimer *)timerWithTimeInterval:(NSTimeInterval)ti invocation:(NSInvocation *)invocation repeats:(BOOL)yesOrNo;
+ (NSTimer *)scheduledTimerWithTimeInterval:(NSTimeInterval)ti invocation:(NSInvocation *)invocation repeats:(BOOL)yesOrNo;
+ (NSTimer *)timerWithTimeInterval:(NSTimeInterval)interval repeats:(BOOL)repeats block:(void (^)(NSTimer *timer))block;
+ (NSTimer *)scheduledTimerWithTimeInterval:(NSTimeInterval)interval repeats:(BOOL)repeats
                                      block:(void (^)(NSTimer *timer))block;
- (instancetype)initWithFireDate:(NSDate *)date interval:(NSTimeInterval)interval repeats:(BOOL)repeats
                           block:(void (^)(NSTimer *timer))block;
- (instancetype)initWithFireDate:(NSDate *)date interval:(NSTimeInterval)ti target:(id)t selector:(SEL)s
                        userInfo:(nullable id)ui repeats:(BOOL)rep;
- (void)fire;
@property (copy) NSDate *fireDate;
@property (readonly) NSTimeInterval timeInterval;
@property NSTimeInterval tolerance;
- (void)invalidate;
@property (readonly, getter=isValid) BOOL valid;
@property (nullable, readonly, retain) id userInfo;
@end
typedef NS_OPTIONS(NSUInteger, NSKeyValueObservingOptions) {
    NSKeyValueObservingOptionNew NS_SWIFT_NAME(new) = 0x01,
    NSKeyValueObservingOptionOld NS_SWIFT_NAME(old) = 0x02,
    NSKeyValueObservingOptionInitial NS_SWIFT_NAME(initial) = 0x04,
    NSKeyValueObservingOptionPrior NS_SWIFT_NAME(prior) = 0x08
};

@interface NSObject (NSComparisonMethods)
- (BOOL)isEqualTo:(nullable id)object;
- (BOOL)isLessThanOrEqualTo:(nullable id)object;
- (BOOL)isLessThan:(nullable id)object;
- (BOOL)isGreaterThanOrEqualTo:(nullable id)object;
- (BOOL)isGreaterThan:(nullable id)object;
- (BOOL)isNotEqualTo:(nullable id)object;
- (BOOL)doesContain:(id)object;
- (BOOL)isLike:(NSString *)object;
- (BOOL)isCaseInsensitiveLike:(NSString *)object;
@end

typedef NSString *NSKeyValueChangeKey NS_TYPED_ENUM;
extern NSKeyValueChangeKey const NSKeyValueChangeKindKey NS_SWIFT_NAME(NSKeyValueChangeKey.kindKey);
extern NSKeyValueChangeKey const NSKeyValueChangeNewKey NS_SWIFT_NAME(NSKeyValueChangeKey.newKey);
extern NSKeyValueChangeKey const NSKeyValueChangeOldKey NS_SWIFT_NAME(NSKeyValueChangeKey.oldKey);
extern NSKeyValueChangeKey const NSKeyValueChangeIndexesKey NS_SWIFT_NAME(NSKeyValueChangeKey.indexesKey);
extern NSKeyValueChangeKey const NSKeyValueChangeNotificationIsPriorKey NS_SWIFT_NAME(NSKeyValueChangeKey.notificationIsPriorKey);
typedef NS_ENUM(NSUInteger, NSKeyValueChange) {
    NSKeyValueChangeSetting = 1, NSKeyValueChangeInsertion = 2, NSKeyValueChangeRemoval = 3,
    NSKeyValueChangeReplacement = 4
};

extern NSNotificationName const NSUndoManagerCheckpointNotification, NSUndoManagerWillUndoChangeNotification,
    NSUndoManagerWillRedoChangeNotification, NSUndoManagerDidUndoChangeNotification,
    NSUndoManagerDidRedoChangeNotification, NSUndoManagerDidOpenUndoGroupNotification,
    NSUndoManagerWillCloseUndoGroupNotification, NSUndoManagerDidCloseUndoGroupNotification;
typedef NSString *NSUndoManagerUserInfoKey NS_TYPED_EXTENSIBLE_ENUM NS_SWIFT_NAME(UndoManager.UserInfoKey);
NS_SWIFT_NAME(UndoManager)
@interface NSUndoManager : NSObject
- (void)beginUndoGrouping;
- (void)endUndoGrouping;
@property (readonly) NSInteger groupingLevel;
- (void)disableUndoRegistration;
- (void)enableUndoRegistration;
@property (readonly, getter=isUndoRegistrationEnabled) BOOL undoRegistrationEnabled;
@property BOOL groupsByEvent;
@property NSUInteger levelsOfUndo;
@property (copy) NSArray<NSRunLoopMode> *runLoopModes;
- (void)undo;
- (void)redo;
- (void)undoNestedGroup;
@property (readonly) BOOL canUndo;
@property (readonly) BOOL canRedo;
@property (readonly, getter=isUndoing) BOOL undoing;
@property (readonly, getter=isRedoing) BOOL redoing;
- (void)removeAllActions;
- (void)removeAllActionsWithTarget:(id)target;
- (id)prepareWithInvocationTarget:(id)target;
- (void)registerUndoWithTarget:(id)target selector:(SEL)selector object:(nullable id)anObject;
- (void)registerUndoWithTarget:(id)target handler:(void (^)(id target))undoHandler NS_REFINED_FOR_SWIFT;
- (void)setActionName:(NSString *)actionName;
@property (readonly, copy) NSString *undoActionName;
@property (readonly, copy) NSString *redoActionName;
@property (readonly, copy) NSString *undoMenuItemTitle;
@property (readonly, copy) NSString *redoMenuItemTitle;
- (NSString *)undoMenuTitleForUndoActionName:(NSString *)actionName;
- (NSString *)redoMenuTitleForUndoActionName:(NSString *)actionName;
- (void)setActionIsDiscardable:(BOOL)discardable;
@property (readonly) BOOL undoActionIsDiscardable;
@property (readonly) BOOL redoActionIsDiscardable;
- (void)setActionUserInfoValue:(nullable id)info forKey:(NSUndoManagerUserInfoKey)key;
- (nullable id)undoActionUserInfoValueForKey:(NSUndoManagerUserInfoKey)key;
- (nullable id)redoActionUserInfoValueForKey:(NSUndoManagerUserInfoKey)key;
@property (readonly) NSUInteger undoCount;
@property (readonly) NSUInteger redoCount;
@end


typedef NS_ENUM(NSInteger, NSItemProviderRepresentationVisibility) {
    NSItemProviderRepresentationVisibilityAll = 0, NSItemProviderRepresentationVisibilityTeam = 1,
    NSItemProviderRepresentationVisibilityGroup = 2, NSItemProviderRepresentationVisibilityOwnProcess = 3
};
typedef NS_OPTIONS(NSInteger, NSItemProviderFileOptions) { NSItemProviderFileOptionOpenInPlace = 1 };
typedef NSString *NSAttributedStringKey NS_TYPED_EXTENSIBLE_ENUM NS_SWIFT_NAME(NSAttributedString.Key);
typedef NS_OPTIONS(NSUInteger, NSAttributedStringEnumerationOptions) {
    NSAttributedStringEnumerationReverse = 1UL << 1,
    NSAttributedStringEnumerationLongestEffectiveRangeNotRequired = 1UL << 20
};
@interface NSAttributedString : NSObject <NSCopying, NSMutableCopying>
@property (readonly, copy) NSString *string;
@property (readonly) NSUInteger length;
- (instancetype)initWithString:(NSString *)str;
- (instancetype)initWithString:(NSString *)str attributes:(nullable NSDictionary<NSAttributedStringKey, id> *)attrs;
- (instancetype)initWithAttributedString:(NSAttributedString *)attrStr;
- (NSDictionary<NSAttributedStringKey, id> *)attributesAtIndex:(NSUInteger)location
                                                effectiveRange:(nullable NSRangePointer)range;
- (nullable id)attribute:(NSAttributedStringKey)attrName atIndex:(NSUInteger)location
          effectiveRange:(nullable NSRangePointer)range;
- (NSDictionary<NSAttributedStringKey, id> *)attributesAtIndex:(NSUInteger)location
                                         longestEffectiveRange:(nullable NSRangePointer)range
                                                       inRange:(NSRange)rangeLimit;
- (nullable id)attribute:(NSAttributedStringKey)attrName atIndex:(NSUInteger)location
   longestEffectiveRange:(nullable NSRangePointer)range inRange:(NSRange)rangeLimit;
- (NSAttributedString *)attributedSubstringFromRange:(NSRange)range;
- (BOOL)isEqualToAttributedString:(NSAttributedString *)other;
- (void)enumerateAttributesInRange:(NSRange)enumerationRange options:(NSAttributedStringEnumerationOptions)opts
                        usingBlock:(void (NS_NOESCAPE ^)(NSDictionary<NSAttributedStringKey, id> *attrs, NSRange range,
                                                         BOOL *stop))block;
- (void)enumerateAttribute:(NSAttributedStringKey)attrName inRange:(NSRange)enumerationRange
                   options:(NSAttributedStringEnumerationOptions)opts
                usingBlock:(void (NS_NOESCAPE ^)(id _Nullable value, NSRange range, BOOL *stop))block;
@end

@interface NSMutableAttributedString : NSAttributedString
@property (readonly, retain) NSMutableString *mutableString;
- (void)replaceCharactersInRange:(NSRange)range withString:(NSString *)str;
- (void)replaceCharactersInRange:(NSRange)range withAttributedString:(NSAttributedString *)attrString;
- (void)setAttributes:(nullable NSDictionary<NSAttributedStringKey, id> *)attrs range:(NSRange)range;
- (void)addAttribute:(NSAttributedStringKey)name value:(id)value range:(NSRange)range;
- (void)addAttributes:(NSDictionary<NSAttributedStringKey, id> *)attrs range:(NSRange)range;
- (void)removeAttribute:(NSAttributedStringKey)name range:(NSRange)range;
- (void)insertAttributedString:(NSAttributedString *)attrString atIndex:(NSUInteger)loc;
- (void)appendAttributedString:(NSAttributedString *)attrString;
- (void)deleteCharactersInRange:(NSRange)range;
- (void)setAttributedString:(NSAttributedString *)attrString;
- (void)beginEditing;
- (void)endEditing;
@end

@class NSCache;
@protocol NSCacheDelegate <NSObject>
@optional
- (void)cache:(NSCache *)cache willEvictObject:(id)obj;
@end
@interface NSCache<KeyType, ObjectType> : NSObject
@property (copy) NSString *name;
@property (nullable, weak) id<NSCacheDelegate> delegate;
- (nullable ObjectType)objectForKey:(KeyType)key;
- (void)setObject:(ObjectType)obj forKey:(KeyType)key;
- (void)setObject:(ObjectType)obj forKey:(KeyType)key cost:(NSUInteger)g;
- (void)removeObjectForKey:(KeyType)key;
- (void)removeAllObjects;
@property NSUInteger totalCostLimit;
@property NSUInteger countLimit;
@property BOOL evictsObjectsWithDiscardedContent;
@end

@interface NSAssertionHandler : NSObject
@property (class, readonly, strong) NSAssertionHandler *currentHandler;
- (void)handleFailureInMethod:(SEL)selector object:(id)object file:(NSString *)fileName
                   lineNumber:(NSInteger)line description:(nullable NSString *)format, ...;
- (void)handleFailureInFunction:(NSString *)functionName file:(NSString *)fileName
                     lineNumber:(NSInteger)line description:(nullable NSString *)format, ...;
@end

typedef NSString *NSValueTransformerName NS_TYPED_EXTENSIBLE_ENUM;
extern NSValueTransformerName const NSNegateBooleanTransformerName, NSIsNilTransformerName,
    NSIsNotNilTransformerName, NSUnarchiveFromDataTransformerName, NSKeyedUnarchiveFromDataTransformerName,
    NSSecureUnarchiveFromDataTransformerName;

@class NSUserActivity, NSInputStream, NSOutputStream;
@protocol NSUserActivityDelegate <NSObject>
@optional
- (void)userActivityWillSave:(NSUserActivity *)userActivity;
- (void)userActivityWasContinued:(NSUserActivity *)userActivity;
- (void)userActivity:(NSUserActivity *)userActivity didReceiveInputStream:(NSInputStream *)inputStream outputStream:(NSOutputStream *)outputStream;
@end
enum {
    NSUserActivityHandoffFailedError = 4608, NSUserActivityConnectionUnavailableError = 4609,
    NSUserActivityRemoteApplicationTimedOutError = 4610, NSUserActivityHandoffUserInfoTooLargeError = 4611,
};
@interface NSUserActivity : NSObject
- (instancetype)initWithActivityType:(NSString *)activityType;
@property (readonly, copy) NSString *activityType;
@property (nullable, copy) NSString *title;
@property (nullable, copy) NSDictionary *userInfo;
- (void)addUserInfoEntriesFromDictionary:(NSDictionary *)otherDictionary;
@property (nullable, copy) NSSet<NSString *> *requiredUserInfoKeys;
@property (copy) NSSet<NSString *> *keywords;
@property (nullable, copy) NSURL *webpageURL;
@property (nullable, copy) NSString *persistentIdentifier;
@property (getter=isEligibleForHandoff) BOOL eligibleForHandoff;
@property (getter=isEligibleForSearch) BOOL eligibleForSearch;
@property (getter=isEligibleForPublicIndexing) BOOL eligibleForPublicIndexing;
@property BOOL needsSave;
@property (nullable, weak) id<NSUserActivityDelegate> delegate;
@property (getter=isEligibleForPrediction) BOOL eligibleForPrediction;
@property (nullable, copy) NSDate *expirationDate;
@property (nullable, copy) NSURL *referrerURL;
@property (nullable, copy) NSString *targetContentIdentifier;
@property BOOL supportsContinuationStreams;
- (void)becomeCurrent;
- (void)resignCurrent;
- (void)invalidate;
- (void)getContinuationStreamsWithCompletionHandler:(void (^)(NSInputStream *_Nullable inputStream, NSOutputStream *_Nullable outputStream,
                                                              NSError *_Nullable error))completionHandler;
+ (void)deleteAllSavedUserActivitiesWithCompletionHandler:(void (^)(void))handler;
+ (void)deleteSavedUserActivitiesWithPersistentIdentifiers:(NSArray<NSString *> *)persistentIdentifiers
                                          completionHandler:(void (^)(void))handler;
@end

typedef struct {
    CGFloat m11, m12, m21, m22;
    CGFloat tX, tY;
} NSAffineTransformStruct;
@interface NSAffineTransform : NSObject <NSCopying>
+ (NSAffineTransform *)transform;
- (instancetype)initWithTransform:(NSAffineTransform *)transform;
@property NSAffineTransformStruct transformStruct;
- (void)translateXBy:(CGFloat)deltaX yBy:(CGFloat)deltaY;
- (void)rotateByDegrees:(CGFloat)angle;
- (void)rotateByRadians:(CGFloat)angle;
- (void)scaleBy:(CGFloat)scale;
- (void)scaleXBy:(CGFloat)scaleX yBy:(CGFloat)scaleY;
- (void)invert;
- (void)appendTransform:(NSAffineTransform *)transform;
- (void)prependTransform:(NSAffineTransform *)transform;
- (NSPoint)transformPoint:(NSPoint)aPoint;
- (NSSize)transformSize:(NSSize)aSize;
@end

/* Exact decimal numbers of up to 38 digits, and how their operations round
 * and what they do when they cannot give a result. */
extern NSString *const NSDecimalNumberExactnessException, *const NSDecimalNumberOverflowException,
    *const NSDecimalNumberUnderflowException, *const NSDecimalNumberDivideByZeroException;
NSString *NSDecimalString(const NSDecimal *dcm, id _Nullable locale) __attribute__((swift_private));
@class NSDecimalNumber;
@protocol NSDecimalNumberBehaviors
- (NSRoundingMode)roundingMode;
- (short)scale;
- (nullable NSDecimalNumber *)exceptionDuringOperation:(SEL)operation error:(NSCalculationError)error leftOperand:(NSDecimalNumber *)leftOperand
                                          rightOperand:(nullable NSDecimalNumber *)rightOperand;
@end
@interface NSDecimalNumber : NSNumber
+ (NSDecimalNumber *)decimalNumberWithString:(nullable NSString *)numberValue;
+ (NSDecimalNumber *)decimalNumberWithMantissa:(unsigned long long)mantissa exponent:(short)exponent isNegative:(BOOL)flag;
@property (class, readonly, copy) NSDecimalNumber *zero;
@property (class, readonly, copy) NSDecimalNumber *one;
@property (class, readonly, copy) NSDecimalNumber *notANumber;
- (instancetype)initWithDouble:(double)value;
- (instancetype)initWithString:(nullable NSString *)numberValue;
- (instancetype)initWithMantissa:(unsigned long long)mantissa exponent:(short)exponent isNegative:(BOOL)flag;
- (instancetype)initWithDecimal:(NSDecimal)dcm;
+ (NSDecimalNumber *)decimalNumberWithDecimal:(NSDecimal)dcm;
@property (readonly) NSDecimal decimalValue;
- (NSDecimalNumber *)decimalNumberByAdding:(NSDecimalNumber *)decimalNumber;
- (NSDecimalNumber *)decimalNumberBySubtracting:(NSDecimalNumber *)decimalNumber;
- (NSDecimalNumber *)decimalNumberByMultiplyingBy:(NSDecimalNumber *)decimalNumber;
- (NSDecimalNumber *)decimalNumberByDividingBy:(NSDecimalNumber *)decimalNumber;
- (NSDecimalNumber *)decimalNumberByRaisingToPower:(NSUInteger)power;
- (NSDecimalNumber *)decimalNumberByMultiplyingByPowerOf10:(short)power;
- (NSDecimalNumber *)decimalNumberByAdding:(NSDecimalNumber *)decimalNumber withBehavior:(nullable id<NSDecimalNumberBehaviors>)behavior;
- (NSDecimalNumber *)decimalNumberBySubtracting:(NSDecimalNumber *)decimalNumber withBehavior:(nullable id<NSDecimalNumberBehaviors>)behavior;
- (NSDecimalNumber *)decimalNumberByMultiplyingBy:(NSDecimalNumber *)decimalNumber withBehavior:(nullable id<NSDecimalNumberBehaviors>)behavior;
- (NSDecimalNumber *)decimalNumberByDividingBy:(NSDecimalNumber *)decimalNumber withBehavior:(nullable id<NSDecimalNumberBehaviors>)behavior;
- (NSDecimalNumber *)decimalNumberByRaisingToPower:(NSUInteger)power withBehavior:(nullable id<NSDecimalNumberBehaviors>)behavior;
- (NSDecimalNumber *)decimalNumberByMultiplyingByPowerOf10:(short)power withBehavior:(nullable id<NSDecimalNumberBehaviors>)behavior;
- (NSDecimalNumber *)decimalNumberByRoundingAccordingToBehavior:(nullable id<NSDecimalNumberBehaviors>)behavior;
+ (NSDecimalNumber *)decimalNumberWithString:(nullable NSString *)numberValue locale:(nullable id)locale;
- (instancetype)initWithString:(nullable NSString *)numberValue locale:(nullable id)locale;
@property (class, readonly, copy) NSDecimalNumber *maximumDecimalNumber, *minimumDecimalNumber;
@property (class, strong) id<NSDecimalNumberBehaviors> defaultBehavior;
@end

@class NSCoder;
@protocol NSCoding
- (void)encodeWithCoder:(NSCoder *)coder;
- (nullable instancetype)initWithCoder:(NSCoder *)coder;
@end
@protocol NSSecureCoding <NSCoding>
@property (class, readonly) BOOL supportsSecureCoding;
@end
@interface NSDecimalNumberHandler : NSObject <NSDecimalNumberBehaviors, NSSecureCoding>
@property (class, readonly, strong) NSDecimalNumberHandler *defaultDecimalNumberHandler;
+ (instancetype)decimalNumberHandlerWithRoundingMode:(NSRoundingMode)roundingMode scale:(short)scale raiseOnExactness:(BOOL)exact
                                     raiseOnOverflow:(BOOL)overflow raiseOnUnderflow:(BOOL)underflow raiseOnDivideByZero:(BOOL)divideByZero;
- (instancetype)initWithRoundingMode:(NSRoundingMode)roundingMode scale:(short)scale raiseOnExactness:(BOOL)exact raiseOnOverflow:(BOOL)overflow
                    raiseOnUnderflow:(BOOL)underflow raiseOnDivideByZero:(BOOL)divideByZero;
@end
@interface NSNumber (NSDecimalNumber)
@property (readonly) NSDecimal decimalValue;
- (NSString *)descriptionWithLocale:(nullable id)locale;
@end

@interface NSCharacterSet (Coding) <NSSecureCoding>
@end
@interface NSString (NSSecureCoding) <NSSecureCoding>
@end
@interface NSData (NSSecureCoding) <NSSecureCoding>
@end
@interface NSDate (NSSecureCoding) <NSSecureCoding>
@end
@interface NSURL (NSSecureCoding) <NSSecureCoding>
@end
@interface NSValue (NSSecureCoding) <NSSecureCoding>
@end
@interface NSArray (NSSecureCoding) <NSSecureCoding>
@end
@interface NSSet (NSSecureCoding) <NSSecureCoding>
@end
@interface NSDictionary (NSSecureCoding) <NSSecureCoding>
@end
@interface NSOrderedSet (NSSecureCoding) <NSSecureCoding>
@end
@interface NSNull (NSSecureCoding) <NSSecureCoding>
@end
@interface NSException (NSSecureCoding) <NSSecureCoding>
@end
@interface NSAttributedString (Coding) <NSSecureCoding>
@end

@interface NSIndexPath : NSObject <NSCopying, NSSecureCoding>
+ (instancetype)indexPathWithIndex:(NSUInteger)index;
+ (instancetype)indexPathWithIndexes:(const NSUInteger *_Nullable)indexes length:(NSUInteger)length;
- (instancetype)init;
- (instancetype)initWithIndex:(NSUInteger)index;
- (instancetype)initWithIndexes:(const NSUInteger *_Nullable)indexes length:(NSUInteger)length;
@property (readonly) NSUInteger length;
- (NSUInteger)indexAtPosition:(NSUInteger)position;
- (void)getIndexes:(NSUInteger *)indexes;
- (void)getIndexes:(NSUInteger *)indexes range:(NSRange)positionRange;
- (NSIndexPath *)indexPathByAddingIndex:(NSUInteger)index;
- (NSIndexPath *)indexPathByRemovingLastIndex;
- (NSComparisonResult)compare:(NSIndexPath *)otherObject;
@end

typedef NS_OPTIONS(NSUInteger, NSEnumerationOptions) { NSEnumerationConcurrent = 1, NSEnumerationReverse = 2 };
@interface NSIndexSet : NSObject <NSCopying, NSMutableCopying, NSSecureCoding>
+ (instancetype)indexSet;
+ (instancetype)indexSetWithIndex:(NSUInteger)value;
+ (instancetype)indexSetWithIndexesInRange:(NSRange)range;
- (instancetype)initWithIndex:(NSUInteger)value;
- (instancetype)initWithIndexesInRange:(NSRange)range;
- (instancetype)initWithIndexSet:(NSIndexSet *)indexSet;
- (BOOL)isEqualToIndexSet:(NSIndexSet *)indexSet;
@property (readonly) NSUInteger count;
@property (readonly) NSUInteger firstIndex;
@property (readonly) NSUInteger lastIndex;
- (NSUInteger)indexGreaterThanIndex:(NSUInteger)value;
- (NSUInteger)indexLessThanIndex:(NSUInteger)value;
- (NSUInteger)indexGreaterThanOrEqualToIndex:(NSUInteger)value;
- (NSUInteger)indexLessThanOrEqualToIndex:(NSUInteger)value;
- (NSUInteger)getIndexes:(NSUInteger *)indexBuffer maxCount:(NSUInteger)bufferSize inIndexRange:(nullable NSRange *)range;
- (NSUInteger)countOfIndexesInRange:(NSRange)range;
- (BOOL)containsIndex:(NSUInteger)value;
- (BOOL)containsIndexesInRange:(NSRange)range;
- (BOOL)containsIndexes:(NSIndexSet *)indexSet;
- (BOOL)intersectsIndexesInRange:(NSRange)range;
- (void)enumerateIndexesUsingBlock:(void (^)(NSUInteger idx, BOOL *stop))block;
- (void)enumerateIndexesWithOptions:(NSEnumerationOptions)opts usingBlock:(void (^)(NSUInteger idx, BOOL *stop))block;
- (void)enumerateIndexesInRange:(NSRange)range options:(NSEnumerationOptions)opts usingBlock:(void (^)(NSUInteger idx, BOOL *stop))block;
- (NSUInteger)indexPassingTest:(BOOL (^)(NSUInteger idx, BOOL *stop))predicate;
- (NSIndexSet *)indexesPassingTest:(BOOL (^)(NSUInteger idx, BOOL *stop))predicate;
- (void)enumerateRangesUsingBlock:(void (^)(NSRange range, BOOL *stop))block;
- (void)enumerateRangesWithOptions:(NSEnumerationOptions)opts usingBlock:(void (^)(NSRange range, BOOL *stop))block;
- (void)enumerateRangesInRange:(NSRange)range options:(NSEnumerationOptions)opts usingBlock:(void (^)(NSRange range, BOOL *stop))block;
@end

@interface NSMutableIndexSet : NSIndexSet
- (void)addIndex:(NSUInteger)value;
- (void)removeIndex:(NSUInteger)value;
- (void)addIndexesInRange:(NSRange)range;
- (void)removeIndexesInRange:(NSRange)range;
- (void)addIndexes:(NSIndexSet *)indexSet;
- (void)removeIndexes:(NSIndexSet *)indexSet;
- (void)removeAllIndexes;
- (void)shiftIndexesStartingAtIndex:(NSUInteger)index by:(NSInteger)delta;
@end
typedef NS_ENUM(NSInteger, NSDecodingFailurePolicy) {
    NSDecodingFailurePolicyRaiseException, NSDecodingFailurePolicySetErrorAndReturn
};
@interface NSCoder : NSObject
@property (readonly) BOOL allowsKeyedCoding;
@property (readonly) BOOL requiresSecureCoding;
- (void)encodeObject:(nullable id)object;
- (nullable id)decodeObject;
- (void)encodeObject:(nullable id)object forKey:(NSString *)key;
- (void)encodeConditionalObject:(nullable id)object forKey:(NSString *)key;
- (void)encodeBool:(BOOL)value forKey:(NSString *)key;
- (void)encodeInt:(int)value forKey:(NSString *)key;
- (void)encodeInt32:(int32_t)value forKey:(NSString *)key;
- (void)encodeInt64:(int64_t)value forKey:(NSString *)key;
- (void)encodeInteger:(NSInteger)value forKey:(NSString *)key;
- (void)encodeFloat:(float)value forKey:(NSString *)key;
- (void)encodeDouble:(double)value forKey:(NSString *)key;
- (void)encodeBytes:(nullable const uint8_t *)bytes length:(NSUInteger)length forKey:(NSString *)key;
- (BOOL)containsValueForKey:(NSString *)key;
- (nullable id)decodeObjectForKey:(NSString *)key;
- (nullable id)decodeObjectOfClass:(Class)aClass forKey:(NSString *)key;
- (nullable id)decodeObjectOfClasses:(nullable NSSet<Class> *)classes forKey:(NSString *)key;
- (nullable NSArray *)decodeArrayOfObjectsOfClass:(Class)cls forKey:(NSString *)key;
- (nullable NSDictionary *)decodeDictionaryWithKeysOfClass:(Class)keyCls objectsOfClass:(Class)objectCls forKey:(NSString *)key;
- (BOOL)decodeBoolForKey:(NSString *)key;
- (int)decodeIntForKey:(NSString *)key;
- (int32_t)decodeInt32ForKey:(NSString *)key;
- (int64_t)decodeInt64ForKey:(NSString *)key;
- (NSInteger)decodeIntegerForKey:(NSString *)key;
- (float)decodeFloatForKey:(NSString *)key;
- (double)decodeDoubleForKey:(NSString *)key;
- (nullable const uint8_t *)decodeBytesForKey:(NSString *)key returnedLength:(nullable NSUInteger *)lengthp;
- (void)failWithError:(NSError *)error;
@property (nullable, readonly, copy) NSError *error;
@property (nullable, readonly, copy) NSSet<Class> *allowedClasses;
- (nullable NSArray *)decodeArrayOfObjectsOfClasses:(NSSet<Class> *)classes forKey:(NSString *)key;
- (nullable NSDictionary *)decodeDictionaryWithKeysOfClasses:(NSSet<Class> *)keyClasses objectsOfClasses:(NSSet<Class> *)objectClasses
                                                      forKey:(NSString *)key;
- (nullable const uint8_t *)decodeBytesForKey:(NSString *)key minimumLength:(NSUInteger)length;
- (nullable void *)decodeBytesWithMinimumLength:(NSUInteger)length;
- (void)encodePropertyList:(id)propertyList;
- (nullable id)decodePropertyList;
- (nullable id)decodePropertyListForKey:(NSString *)key;
- (nullable id)decodeTopLevelObjectAndReturnError:(NSError **)error;
- (nullable id)decodeTopLevelObjectForKey:(NSString *)key error:(NSError **)error;
- (nullable id)decodeTopLevelObjectOfClass:(Class)cls forKey:(NSString *)key error:(NSError **)error;
- (nullable id)decodeTopLevelObjectOfClasses:(nullable NSSet<Class> *)classes forKey:(NSString *)key error:(NSError **)error;
@property (readonly) NSDecodingFailurePolicy decodingFailurePolicy;
@end
@interface NSObject (NSCoderMethods)
@property (readonly) Class classForCoder;
- (nullable id)awakeAfterUsingCoder:(NSCoder *)coder;
@end
@class NSKeyedArchiver;
@interface NSObject (NSKeyedArchiverObjectSubstitution)
@property (nullable, readonly) Class classForKeyedArchiver;
- (nullable id)replacementObjectForKeyedArchiver:(NSKeyedArchiver *)archiver;
+ (NSArray<NSString *> *)classFallbacksForKeyedArchiver;
@end
@interface NSObject (NSKeyedUnarchiverObjectSubstitution)
+ (Class)classForKeyedUnarchiver;
@end

extern NSString *const NSKeyedArchiveRootObjectKey;
extern NSExceptionName const NSInvalidArchiveOperationException, NSInvalidUnarchiveOperationException;
@class NSKeyedArchiver, NSKeyedUnarchiver;
@protocol NSKeyedArchiverDelegate <NSObject>
@optional
- (nullable id)archiver:(NSKeyedArchiver *)archiver willEncodeObject:(id)object;
- (void)archiver:(NSKeyedArchiver *)archiver didEncodeObject:(nullable id)object;
- (void)archiver:(NSKeyedArchiver *)archiver willReplaceObject:(nullable id)object withObject:(nullable id)newObject;
- (void)archiverWillFinish:(NSKeyedArchiver *)archiver;
- (void)archiverDidFinish:(NSKeyedArchiver *)archiver;
@end
@protocol NSKeyedUnarchiverDelegate <NSObject>
@optional
- (nullable Class)unarchiver:(NSKeyedUnarchiver *)unarchiver cannotDecodeObjectOfClassName:(NSString *)name
             originalClasses:(NSArray<NSString *> *)classNames;
- (nullable id)unarchiver:(NSKeyedUnarchiver *)unarchiver didDecodeObject:(nullable id)object;
@end
@interface NSKeyedArchiver : NSCoder
+ (nullable NSData *)archivedDataWithRootObject:(id)object requiringSecureCoding:(BOOL)requiresSecureCoding
                                         error:(NSError **)error;
+ (NSData *)archivedDataWithRootObject:(id)rootObject;
+ (BOOL)archiveRootObject:(id)rootObject toFile:(NSString *)path;
- (instancetype)initRequiringSecureCoding:(BOOL)requiresSecureCoding;
- (instancetype)initForWritingWithMutableData:(NSMutableData *)data;
+ (void)setClassName:(nullable NSString *)codedName forClass:(Class)cls;
- (void)setClassName:(nullable NSString *)codedName forClass:(Class)cls;
+ (nullable NSString *)classNameForClass:(Class)cls;
- (nullable NSString *)classNameForClass:(Class)cls;
@property (nullable, weak) id<NSKeyedArchiverDelegate> delegate;
@property NSPropertyListFormat outputFormat;
@property (readwrite) BOOL requiresSecureCoding;
@property (readonly, strong) NSData *encodedData;
- (void)finishEncoding;
@end
@interface NSKeyedUnarchiver : NSCoder
+ (nullable id)unarchivedObjectOfClass:(Class)cls fromData:(NSData *)data error:(NSError **)error;
+ (nullable id)unarchivedObjectOfClasses:(nullable NSSet<Class> *)classes fromData:(NSData *)data error:(NSError **)error;
+ (nullable id)unarchivedArrayOfObjectsOfClass:(Class)cls fromData:(NSData *)data error:(NSError **)error;
+ (nullable NSArray *)unarchivedArrayOfObjectsOfClasses:(NSSet<Class> *)classes fromData:(NSData *)data error:(NSError **)error;
+ (nullable NSDictionary *)unarchivedDictionaryWithKeysOfClass:(Class)keyCls objectsOfClass:(Class)valueCls fromData:(NSData *)data
                                                         error:(NSError **)error;
+ (nullable NSDictionary *)unarchivedDictionaryWithKeysOfClasses:(NSSet<Class> *)keyClasses objectsOfClasses:(NSSet<Class> *)valueClasses
                                                        fromData:(NSData *)data error:(NSError **)error;
+ (nullable id)unarchiveObjectWithData:(NSData *)data;
+ (nullable id)unarchiveTopLevelObjectWithData:(NSData *)data error:(NSError **)error NS_REFINED_FOR_SWIFT;
+ (nullable id)unarchiveObjectWithFile:(NSString *)path;
- (nullable instancetype)initForReadingFromData:(NSData *)data error:(NSError **)error;
- (instancetype)initForReadingWithData:(NSData *)data;
@property (nullable, weak) id<NSKeyedUnarchiverDelegate> delegate;
+ (void)setClass:(nullable Class)cls forClassName:(NSString *)codedName;
- (void)setClass:(nullable Class)cls forClassName:(NSString *)codedName;
+ (nullable Class)classForClassName:(NSString *)codedName;
- (nullable Class)classForClassName:(NSString *)codedName;
@property (readwrite) BOOL requiresSecureCoding;
@property (readwrite) NSDecodingFailurePolicy decodingFailurePolicy;
- (void)finishDecoding;
@end

typedef NSString *NSStreamPropertyKey NS_TYPED_EXTENSIBLE_ENUM NS_SWIFT_NAME(Stream.PropertyKey);
typedef NS_ENUM(NSUInteger, NSStreamStatus) {
    NSStreamStatusNotOpen = 0, NSStreamStatusOpening, NSStreamStatusOpen, NSStreamStatusReading,
    NSStreamStatusWriting, NSStreamStatusAtEnd, NSStreamStatusClosed, NSStreamStatusError
} NS_SWIFT_NAME(Stream.Status);
typedef NS_OPTIONS(NSUInteger, NSStreamEvent) {
    NSStreamEventNone = 0, NSStreamEventOpenCompleted = 1UL << 0, NSStreamEventHasBytesAvailable = 1UL << 1,
    NSStreamEventHasSpaceAvailable = 1UL << 2, NSStreamEventErrorOccurred = 1UL << 3, NSStreamEventEndEncountered = 1UL << 4
} NS_SWIFT_NAME(Stream.Event);
extern NSStreamPropertyKey const NSStreamDataWrittenToMemoryStreamKey, NSStreamFileCurrentOffsetKey;
@class NSStream, NSRunLoop;
NS_SWIFT_NAME(StreamDelegate)
@protocol NSStreamDelegate <NSObject>
@optional
- (void)stream:(NSStream *)aStream handleEvent:(NSStreamEvent)eventCode;
@end
NS_SWIFT_NAME(Stream)
@interface NSStream : NSObject
- (void)open;
- (void)close;
@property (nullable, weak) id<NSStreamDelegate> delegate;
- (nullable id)propertyForKey:(NSStreamPropertyKey)key;
- (BOOL)setProperty:(nullable id)property forKey:(NSStreamPropertyKey)key;
- (void)scheduleInRunLoop:(NSRunLoop *)aRunLoop forMode:(NSString *)mode;
- (void)removeFromRunLoop:(NSRunLoop *)aRunLoop forMode:(NSString *)mode;
@property (readonly) NSStreamStatus streamStatus;
@property (nullable, readonly, copy) NSError *streamError;
@end
NS_SWIFT_NAME(InputStream)
@interface NSInputStream : NSStream
+ (nullable instancetype)inputStreamWithData:(NSData *)data;
+ (nullable instancetype)inputStreamWithFileAtPath:(NSString *)path;
+ (nullable instancetype)inputStreamWithURL:(NSURL *)url;
- (instancetype)initWithData:(NSData *)data;
- (nullable instancetype)initWithFileAtPath:(NSString *)path;
- (nullable instancetype)initWithURL:(NSURL *)url;
- (NSInteger)read:(uint8_t *)buffer maxLength:(NSUInteger)len;
- (BOOL)getBuffer:(uint8_t *_Nullable *_Nonnull)buffer length:(NSUInteger *)len;
@property (readonly) BOOL hasBytesAvailable;
@end
NS_SWIFT_NAME(OutputStream)
@interface NSOutputStream : NSStream
+ (instancetype)outputStreamToMemory;
+ (instancetype)outputStreamToBuffer:(uint8_t *)buffer capacity:(NSUInteger)capacity;
+ (nullable instancetype)outputStreamToFileAtPath:(NSString *)path append:(BOOL)shouldAppend;
+ (nullable instancetype)outputStreamWithURL:(NSURL *)url append:(BOOL)shouldAppend;
- (instancetype)initToMemory;
- (instancetype)initToBuffer:(uint8_t *)buffer capacity:(NSUInteger)capacity;
- (nullable instancetype)initToFileAtPath:(NSString *)path append:(BOOL)shouldAppend;
- (nullable instancetype)initWithURL:(NSURL *)url append:(BOOL)shouldAppend;
- (NSInteger)write:(const uint8_t *)buffer maxLength:(NSUInteger)len;
@property (readonly) BOOL hasSpaceAvailable;
@end

@interface NSMethodSignature : NSObject
+ (nullable NSMethodSignature *)signatureWithObjCTypes:(const char *)types;
@property (readonly) NSUInteger numberOfArguments;
- (const char *)getArgumentTypeAtIndex:(NSUInteger)idx NS_RETURNS_INNER_POINTER;
@property (readonly) NSUInteger frameLength;
- (BOOL)isOneway;
@property (readonly) const char *methodReturnType NS_RETURNS_INNER_POINTER;
@property (readonly) NSUInteger methodReturnLength;
@end
@class NSInvocation;
@interface NSObject (BittenMethodSignature)
- (nullable NSMethodSignature *)methodSignatureForSelector:(SEL)aSelector;
+ (nullable NSMethodSignature *)instanceMethodSignatureForSelector:(SEL)aSelector;
- (void)forwardInvocation:(NSInvocation *)anInvocation;
@end
OBJC_ROOT_CLASS
@interface NSProxy <NSObject> {
    Class isa;
}
+ (id)alloc OBJC_SWIFT_UNAVAILABLE("use object initializers instead");
+ (id)allocWithZone:(nullable NSZone *)zone OBJC_SWIFT_UNAVAILABLE("use object initializers instead");
+ (Class)class OBJC_SWIFT_UNAVAILABLE("use 'aClass.self' instead");
+ (nullable Class)superclass;
- (void)dealloc OBJC_SWIFT_UNAVAILABLE("use 'deinit' to define a de-initializer");
- (void)finalize;
- (nullable NSMethodSignature *)methodSignatureForSelector:(SEL)sel;
- (void)forwardInvocation:(NSInvocation *)invocation;
- (void)doesNotRecognizeSelector:(SEL)aSelector;
- (nullable id)forwardingTargetForSelector:(SEL)aSelector;
@property (readonly, copy) NSString *description;
@property (readonly, copy) NSString *debugDescription;
+ (BOOL)respondsToSelector:(SEL)aSelector;
+ (BOOL)instancesRespondToSelector:(SEL)aSelector;
+ (BOOL)conformsToProtocol:(Protocol *)protocol;
+ (BOOL)isSubclassOfClass:(Class)aClass;
+ (NSString *)description;
+ (NSString *)debugDescription;
@end
@interface NSInvocation : NSObject
+ (NSInvocation *)invocationWithMethodSignature:(NSMethodSignature *)sig;
@property (readonly, retain) NSMethodSignature *methodSignature;
- (void)retainArguments;
@property (readonly) BOOL argumentsRetained;
@property (nullable, assign) id target;
@property SEL selector;
- (void)getReturnValue:(void *)retLoc;
- (void)setReturnValue:(void *)retLoc;
- (void)getArgument:(void *)argumentLocation atIndex:(NSInteger)idx;
- (void)setArgument:(void *)argumentLocation atIndex:(NSInteger)idx;
- (void)invoke;
- (void)invokeWithTarget:(id)target;
@end

extern NSString *const NSProgressFileOperationKindKey, *const NSProgressFileURLKey, *const NSProgressFileTotalCountKey,
    *const NSProgressFileCompletedCountKey, *const NSProgressThroughputKey, *const NSProgressEstimatedTimeRemainingKey;
extern NSString *const NSProgressFileOperationKindDownloading, *const NSProgressFileOperationKindDecompressingAfterDownloading,
    *const NSProgressFileOperationKindReceiving, *const NSProgressFileOperationKindCopying,
    *const NSProgressFileOperationKindUploading, *const NSProgressFileOperationKindDuplicating;
typedef void (^NSProgressUnpublishingHandler)(void);
@class NSProgress;
typedef NSProgressUnpublishingHandler _Nullable (^NSProgressPublishingHandler)(NSProgress *progress);
NS_SWIFT_NAME(Progress)
@interface NSProgress : NSObject
+ (nullable NSProgress *)currentProgress;
+ (NSProgress *)progressWithTotalUnitCount:(int64_t)unitCount;
+ (NSProgress *)discreteProgressWithTotalUnitCount:(int64_t)unitCount;
+ (NSProgress *)progressWithTotalUnitCount:(int64_t)unitCount parent:(NSProgress *)parent
                          pendingUnitCount:(int64_t)portionOfParentTotalUnitCount;
- (instancetype)initWithParent:(nullable NSProgress *)parentProgressOrNil
                      userInfo:(nullable NSDictionary *)userInfoOrNil;
- (void)addChild:(NSProgress *)child withPendingUnitCount:(int64_t)inUnitCount;
- (void)becomeCurrentWithPendingUnitCount:(int64_t)unitCount;
- (void)resignCurrent;
- (void)performAsCurrentWithPendingUnitCount:(int64_t)unitCount usingBlock:(void (NS_NOESCAPE ^)(void))work;
@property int64_t totalUnitCount;
@property int64_t completedUnitCount;
@property (readonly) double fractionCompleted;
@property (readonly, getter=isFinished) BOOL finished;
@property (readonly, getter=isIndeterminate) BOOL indeterminate;
@property (getter=isCancellable) BOOL cancellable;
@property (getter=isPausable) BOOL pausable;
@property (readonly, getter=isCancelled) BOOL cancelled;
@property (readonly, getter=isPaused) BOOL paused;
@property (nullable, copy) void (^cancellationHandler)(void);
@property (nullable, copy) void (^pausingHandler)(void);
@property (nullable, copy) void (^resumingHandler)(void);
- (void)cancel;
- (void)pause;
- (void)resume;
@property (readonly, copy) NSDictionary *userInfo;
- (void)setUserInfoObject:(nullable id)objectOrNil forKey:(NSString *)key;
@property (nullable, copy) NSString *kind;
@property (null_resettable, copy) NSString *localizedDescription;
@property (null_resettable, copy) NSString *localizedAdditionalDescription;
@property (nullable, copy) NSString *fileOperationKind;
@property (nullable, copy) NSURL *fileURL;
@property (nullable, copy) NSNumber *fileTotalCount NS_REFINED_FOR_SWIFT;
@property (nullable, copy) NSNumber *fileCompletedCount NS_REFINED_FOR_SWIFT;
@property (nullable, copy) NSNumber *throughput NS_REFINED_FOR_SWIFT;
@property (nullable, copy) NSNumber *estimatedTimeRemaining NS_REFINED_FOR_SWIFT;
- (void)publish;
- (void)unpublish;
+ (id)addSubscriberForFileURL:(NSURL *)url withPublishingHandler:(NSProgressPublishingHandler)publishingHandler;
+ (void)removeSubscriber:(id)subscriber;
@property (readonly, getter=isOld) BOOL old;
@end
@protocol NSItemProviderWriting <NSObject>
@property (class, readonly, copy) NSArray<NSString *> *writableTypeIdentifiersForItemProvider;
- (nullable NSProgress *)loadDataWithTypeIdentifier:(NSString *)typeIdentifier
                   forItemProviderCompletionHandler:(void (^)(NSData *_Nullable data, NSError *_Nullable error))completionHandler;
@optional
/* What this object can be written as, when that is not every object's. */
@property (atomic, readonly, copy) NSArray<NSString *> *writableTypeIdentifiersForItemProvider;
@end
@protocol NSItemProviderReading <NSObject>
@property (class, readonly, copy) NSArray<NSString *> *readableTypeIdentifiersForItemProvider;
+ (nullable instancetype)objectWithItemProviderData:(NSData *)data typeIdentifier:(NSString *)typeIdentifier
                                              error:(NSError **)outError;
@end
extern NSString *const NSItemProviderErrorDomain;
typedef NS_ENUM(NSInteger, NSItemProviderErrorCode) {
    NSItemProviderUnknownError = -1, NSItemProviderItemUnavailableError = -1000,
    NSItemProviderUnexpectedValueClassError = -1100, NSItemProviderUnavailableCoercionError = -1200
} NS_SWIFT_NAME(NSItemProvider.ErrorCode);
extern NSString *const NSItemProviderPreferredImageSizeKey;
typedef void (^NSItemProviderCompletionHandler)(id _Nullable item, NSError *_Null_unspecified error);
typedef void (^NSItemProviderLoadHandler)(NSItemProviderCompletionHandler _Null_unspecified completionHandler,
                                          Class _Null_unspecified expectedValueClass, NSDictionary *_Null_unspecified options);
@interface NSItemProvider : NSObject <NSCopying>
- (instancetype)init;
- (instancetype)initWithObject:(id<NSItemProviderWriting>)object;
- (nullable instancetype)initWithContentsOfURL:(NSURL *)fileURL;
- (instancetype)initWithItem:(nullable id)item typeIdentifier:(nullable NSString *)typeIdentifier;
- (void)registerDataRepresentationForTypeIdentifier:(NSString *)typeIdentifier
                                         visibility:(NSItemProviderRepresentationVisibility)visibility
                                        loadHandler:(NSProgress *_Nullable (^)(void (^completionHandler)(NSData *_Nullable data,
                                                                                                    NSError *_Nullable error)))loadHandler;
- (void)registerFileRepresentationForTypeIdentifier:(NSString *)typeIdentifier
                                        fileOptions:(NSItemProviderFileOptions)fileOptions
                                         visibility:(NSItemProviderRepresentationVisibility)visibility
                                        loadHandler:(NSProgress *_Nullable (^)(void (^completionHandler)(NSURL *_Nullable url,
                                                                                                    BOOL coordinated,
                                                                                                    NSError *_Nullable error)))loadHandler;
- (void)registerObject:(id<NSItemProviderWriting>)object visibility:(NSItemProviderRepresentationVisibility)visibility;
@property (readonly, copy) NSArray<NSString *> *registeredTypeIdentifiers;
- (BOOL)hasItemConformingToTypeIdentifier:(NSString *)typeIdentifier NS_SWIFT_NAME(hasItemConformingToTypeIdentifier(_:));
- (BOOL)hasRepresentationConformingToTypeIdentifier:(NSString *)typeIdentifier fileOptions:(NSItemProviderFileOptions)fileOptions;
- (nullable NSProgress *)loadDataRepresentationForTypeIdentifier:(NSString *)typeIdentifier
                                               completionHandler:(void (^)(NSData *_Nullable data, NSError *_Nullable error))completionHandler;
- (nullable NSProgress *)loadFileRepresentationForTypeIdentifier:(NSString *)typeIdentifier
                                               completionHandler:(void (^)(NSURL *_Nullable url, NSError *_Nullable error))completionHandler;
- (nullable NSProgress *)loadInPlaceFileRepresentationForTypeIdentifier:(NSString *)typeIdentifier
                                                     completionHandler:(void (^)(NSURL *_Nullable url, BOOL isInPlace,
                                                                                 NSError *_Nullable error))completionHandler;
- (BOOL)canLoadObjectOfClass:(Class<NSItemProviderReading>)aClass;
- (NSProgress *)loadObjectOfClass:(Class<NSItemProviderReading>)aClass
                completionHandler:(void (^)(id _Nullable object, NSError *_Nullable error))completionHandler;
- (void)loadItemForTypeIdentifier:(NSString *)typeIdentifier options:(nullable NSDictionary *)options
                completionHandler:(void (^_Nullable)(id _Nullable item, NSError *_Null_unspecified error))completionHandler;
@property (nullable, copy) NSString *suggestedName;
- (void)registerItemForTypeIdentifier:(NSString *)typeIdentifier loadHandler:(NSItemProviderLoadHandler)loadHandler;
- (void)registerObjectOfClass:(Class<NSItemProviderWriting>)aClass visibility:(NSItemProviderRepresentationVisibility)visibility
                  loadHandler:(NSProgress *_Nullable (^)(void (^completionHandler)(id<NSItemProviderWriting> _Nullable object,
                                                                                   NSError *_Nullable error)))loadHandler;
- (NSArray<NSString *> *)registeredTypeIdentifiersWithFileOptions:(NSItemProviderFileOptions)fileOptions;
@property (nullable, copy) NSItemProviderLoadHandler previewImageHandler;
- (void)loadPreviewImageWithOptions:(NSDictionary *)options completionHandler:(NSItemProviderCompletionHandler)completionHandler;
@end

@interface NSString (NSItemProvider) <NSItemProviderReading, NSItemProviderWriting>
@end
@interface NSURL (NSItemProvider) <NSItemProviderReading, NSItemProviderWriting>
@end

/* What an app hands an extension, or gets back from it. */
extern NSString *const NSExtensionItemAttributedTitleKey, *const NSExtensionItemAttributedContentTextKey,
    *const NSExtensionItemAttachmentsKey;
@interface NSExtensionItem : NSObject <NSCopying, NSSecureCoding>
@property (nullable, copy) NSAttributedString *attributedTitle;
@property (nullable, copy) NSAttributedString *attributedContentText;
@property (nullable, copy) NSArray<NSItemProvider *> *attachments;
@property (nullable, copy) NSDictionary *userInfo;
@end

@interface NSObject (NSDelayedPerforming)
- (void)performSelector:(SEL)aSelector withObject:(nullable id)anArgument afterDelay:(NSTimeInterval)delay
                inModes:(NSArray<NSRunLoopMode> *)modes;
- (void)performSelector:(SEL)aSelector withObject:(nullable id)anArgument afterDelay:(NSTimeInterval)delay;
+ (void)cancelPreviousPerformRequestsWithTarget:(id)aTarget selector:(SEL)aSelector object:(nullable id)anArgument;
+ (void)cancelPreviousPerformRequestsWithTarget:(id)aTarget;
@end
@class NSThread;
@interface NSObject (NSThreadPerformAdditions)
- (void)performSelectorOnMainThread:(SEL)aSelector withObject:(nullable id)arg waitUntilDone:(BOOL)wait
                              modes:(nullable NSArray<NSString *> *)array;
- (void)performSelectorOnMainThread:(SEL)aSelector withObject:(nullable id)arg waitUntilDone:(BOOL)wait;
- (void)performSelectorInBackground:(SEL)aSelector withObject:(nullable id)arg;
- (void)performSelector:(SEL)aSelector onThread:(NSThread *)thread withObject:(nullable id)arg waitUntilDone:(BOOL)wait
                  modes:(nullable NSArray<NSString *> *)array;
- (void)performSelector:(SEL)aSelector onThread:(NSThread *)thread withObject:(nullable id)arg waitUntilDone:(BOOL)wait;
@end
@interface NSObject (NSKeyValueCoding)
- (nullable id)valueForKey:(NSString *)key;
- (void)setValue:(nullable id)value forKey:(NSString *)key;
- (nullable id)valueForKeyPath:(NSString *)keyPath;
- (void)setValue:(nullable id)value forKeyPath:(NSString *)keyPath;
- (nullable id)valueForUndefinedKey:(NSString *)key;
- (void)setValue:(nullable id)value forUndefinedKey:(NSString *)key;
- (void)setNilValueForKey:(NSString *)key;
- (NSDictionary<NSString *, id> *)dictionaryWithValuesForKeys:(NSArray<NSString *> *)keys;
- (void)setValuesForKeysWithDictionary:(NSDictionary<NSString *, id> *)keyedValues;
- (BOOL)validateValue:(inout id _Nullable *_Nonnull)value forKey:(NSString *)key error:(NSError **)error;
- (BOOL)validateValue:(inout id _Nullable *_Nonnull)value forKeyPath:(NSString *)keyPath error:(NSError **)error;
- (NSMutableArray *)mutableArrayValueForKey:(NSString *)key;
- (NSMutableArray *)mutableArrayValueForKeyPath:(NSString *)keyPath;
- (NSMutableSet *)mutableSetValueForKey:(NSString *)key;
- (NSMutableSet *)mutableSetValueForKeyPath:(NSString *)keyPath;
- (NSMutableOrderedSet *)mutableOrderedSetValueForKey:(NSString *)key;
- (NSMutableOrderedSet *)mutableOrderedSetValueForKeyPath:(NSString *)keyPath;
@end
@interface NSObject (NSScriptKeyValueCoding)
- (nullable id)valueAtIndex:(NSUInteger)index inPropertyWithKey:(NSString *)key;
- (nullable id)valueWithName:(NSString *)name inPropertyWithKey:(NSString *)key;
- (nullable id)valueWithUniqueID:(id)uniqueID inPropertyWithKey:(NSString *)key;
- (void)insertValue:(id)value atIndex:(NSUInteger)index inPropertyWithKey:(NSString *)key;
- (void)removeValueAtIndex:(NSUInteger)index fromPropertyWithKey:(NSString *)key;
- (void)replaceValueAtIndex:(NSUInteger)index inPropertyWithKey:(NSString *)key withValue:(id)value;
- (void)insertValue:(id)value inPropertyWithKey:(NSString *)key;
- (nullable id)coerceValue:(nullable id)value forKey:(NSString *)key;
@end
typedef NS_ENUM(NSUInteger, NSKeyValueSetMutationKind) {
    NSKeyValueUnionSetMutation = 1, NSKeyValueMinusSetMutation, NSKeyValueIntersectSetMutation, NSKeyValueSetSetMutation
};
@interface NSObject (NSKeyValueObserving)
- (void)observeValueForKeyPath:(nullable NSString *)keyPath ofObject:(nullable id)object
                        change:(nullable NSDictionary<NSKeyValueChangeKey, id> *)change context:(nullable void *)context;
@end
@interface NSObject (NSKeyValueObserverRegistration)
- (void)addObserver:(NSObject *)observer forKeyPath:(NSString *)keyPath options:(NSKeyValueObservingOptions)options
            context:(nullable void *)context;
- (void)removeObserver:(NSObject *)observer forKeyPath:(NSString *)keyPath context:(nullable void *)context;
- (void)removeObserver:(NSObject *)observer forKeyPath:(NSString *)keyPath;
@end
@interface NSObject (NSKeyValueObserverNotification)
- (void)willChangeValueForKey:(NSString *)key;
- (void)didChangeValueForKey:(NSString *)key;
+ (BOOL)automaticallyNotifiesObserversForKey:(NSString *)key;
- (void)willChange:(NSKeyValueChange)changeKind valuesAtIndexes:(NSIndexSet *)indexes forKey:(NSString *)key;
- (void)didChange:(NSKeyValueChange)changeKind valuesAtIndexes:(NSIndexSet *)indexes forKey:(NSString *)key;
- (void)willChangeValueForKey:(NSString *)key withSetMutation:(NSKeyValueSetMutationKind)mutationKind usingObjects:(NSSet *)objects;
- (void)didChangeValueForKey:(NSString *)key withSetMutation:(NSKeyValueSetMutationKind)mutationKind usingObjects:(NSSet *)objects;
+ (NSSet<NSString *> *)keyPathsForValuesAffectingValueForKey:(NSString *)key;
+ (void)setKeys:(NSArray<NSString *> *)keys triggerChangeNotificationsForDependentKey:(NSString *)dependentKey;
@property (nullable) void *observationInfo;
@end

typedef NSString *NSURLResourceKey NS_TYPED_EXTENSIBLE_ENUM NS_SWIFT_NAME(URLResourceKey);
extern NSURLResourceKey const NSURLNameKey NS_SWIFT_NAME(URLResourceKey.nameKey);
extern NSURLResourceKey const NSURLLocalizedNameKey NS_SWIFT_NAME(URLResourceKey.localizedNameKey);
extern NSURLResourceKey const NSURLIsRegularFileKey NS_SWIFT_NAME(URLResourceKey.isRegularFileKey);
extern NSURLResourceKey const NSURLIsDirectoryKey NS_SWIFT_NAME(URLResourceKey.isDirectoryKey);
extern NSURLResourceKey const NSURLIsSymbolicLinkKey NS_SWIFT_NAME(URLResourceKey.isSymbolicLinkKey);
extern NSURLResourceKey const NSURLIsVolumeKey NS_SWIFT_NAME(URLResourceKey.isVolumeKey);
extern NSURLResourceKey const NSURLIsPackageKey NS_SWIFT_NAME(URLResourceKey.isPackageKey);
extern NSURLResourceKey const NSURLIsAliasFileKey NS_SWIFT_NAME(URLResourceKey.isAliasFileKey);
extern NSURLResourceKey const NSURLIsApplicationKey NS_SWIFT_NAME(URLResourceKey.isApplicationKey);
extern NSURLResourceKey const NSURLHasHiddenExtensionKey NS_SWIFT_NAME(URLResourceKey.hasHiddenExtensionKey);
extern NSURLResourceKey const NSURLTagNamesKey NS_SWIFT_NAME(URLResourceKey.tagNamesKey);
extern NSURLResourceKey const NSURLVolumeIdentifierKey NS_SWIFT_NAME(URLResourceKey.volumeIdentifierKey);
extern NSURLResourceKey const NSURLVolumeIsRemovableKey NS_SWIFT_NAME(URLResourceKey.volumeIsRemovableKey);
extern NSURLResourceKey const NSURLIsHiddenKey NS_SWIFT_NAME(URLResourceKey.isHiddenKey);
extern NSURLResourceKey const NSURLIsReadableKey NS_SWIFT_NAME(URLResourceKey.isReadableKey);
extern NSURLResourceKey const NSURLIsWritableKey NS_SWIFT_NAME(URLResourceKey.isWritableKey);
extern NSURLResourceKey const NSURLIsExecutableKey NS_SWIFT_NAME(URLResourceKey.isExecutableKey);
extern NSURLResourceKey const NSURLCreationDateKey NS_SWIFT_NAME(URLResourceKey.creationDateKey);
extern NSURLResourceKey const NSURLContentAccessDateKey NS_SWIFT_NAME(URLResourceKey.contentAccessDateKey);
extern NSURLResourceKey const NSURLContentModificationDateKey NS_SWIFT_NAME(URLResourceKey.contentModificationDateKey);
extern NSURLResourceKey const NSURLAttributeModificationDateKey NS_SWIFT_NAME(URLResourceKey.attributeModificationDateKey);
extern NSURLResourceKey const NSURLFileSizeKey NS_SWIFT_NAME(URLResourceKey.fileSizeKey);
extern NSURLResourceKey const NSURLFileAllocatedSizeKey NS_SWIFT_NAME(URLResourceKey.fileAllocatedSizeKey);
extern NSURLResourceKey const NSURLTotalFileSizeKey NS_SWIFT_NAME(URLResourceKey.totalFileSizeKey);
extern NSURLResourceKey const NSURLTotalFileAllocatedSizeKey NS_SWIFT_NAME(URLResourceKey.totalFileAllocatedSizeKey);
extern NSURLResourceKey const NSURLContentTypeKey NS_SWIFT_NAME(URLResourceKey.contentTypeKey);
extern NSURLResourceKey const NSURLIsExcludedFromBackupKey NS_SWIFT_NAME(URLResourceKey.isExcludedFromBackupKey);
extern NSURLResourceKey const NSURLPathKey NS_SWIFT_NAME(URLResourceKey.pathKey);
extern NSURLResourceKey const NSURLParentDirectoryURLKey NS_SWIFT_NAME(URLResourceKey.parentDirectoryURLKey);
extern NSURLResourceKey const NSURLFileResourceTypeKey NS_SWIFT_NAME(URLResourceKey.fileResourceTypeKey);
extern NSURLResourceKey const NSURLTypeIdentifierKey NS_SWIFT_NAME(URLResourceKey.typeIdentifierKey);
extern NSURLResourceKey const NSURLLinkCountKey NS_SWIFT_NAME(URLResourceKey.linkCountKey);
extern NSURLResourceKey const NSURLFileSecurityKey NS_SWIFT_NAME(URLResourceKey.fileSecurityKey);
extern NSURLResourceKey const NSURLQuarantinePropertiesKey NS_SWIFT_NAME(URLResourceKey.quarantinePropertiesKey);
extern NSURLResourceKey const NSURLVolumeLocalizedNameKey NS_SWIFT_NAME(URLResourceKey.volumeLocalizedNameKey);
extern NSURLResourceKey const NSURLVolumeNameKey NS_SWIFT_NAME(URLResourceKey.volumeNameKey);
extern NSURLResourceKey const NSURLVolumeIsLocalKey NS_SWIFT_NAME(URLResourceKey.volumeIsLocalKey);
extern NSURLResourceKey const NSURLVolumeIsEjectableKey NS_SWIFT_NAME(URLResourceKey.volumeIsEjectableKey);
extern NSURLResourceKey const NSURLVolumeIsReadOnlyKey NS_SWIFT_NAME(URLResourceKey.volumeIsReadOnlyKey);
extern NSURLResourceKey const NSURLVolumeAvailableCapacityKey NS_SWIFT_NAME(URLResourceKey.volumeAvailableCapacityKey);
extern NSURLResourceKey const NSURLVolumeAvailableCapacityForImportantUsageKey NS_SWIFT_NAME(URLResourceKey.volumeAvailableCapacityForImportantUsageKey);
extern NSURLResourceKey const NSURLVolumeTotalCapacityKey NS_SWIFT_NAME(URLResourceKey.volumeTotalCapacityKey);
extern NSURLResourceKey const NSURLVolumeURLKey NS_SWIFT_NAME(URLResourceKey.volumeURLKey);
extern NSURLResourceKey const NSURLVolumeSupportsCaseSensitiveNamesKey NS_SWIFT_NAME(URLResourceKey.volumeSupportsCaseSensitiveNamesKey);
extern NSURLResourceKey const NSURLIsUbiquitousItemKey NS_SWIFT_NAME(URLResourceKey.isUbiquitousItemKey);
extern NSURLResourceKey const NSURLFileProtectionKey NS_SWIFT_NAME(URLResourceKey.fileProtectionKey);
extern NSURLResourceKey const NSURLAddedToDirectoryDateKey NS_SWIFT_NAME(URLResourceKey.addedToDirectoryDateKey);
extern NSURLResourceKey const NSURLApplicationIsScriptableKey NS_SWIFT_NAME(URLResourceKey.applicationIsScriptableKey);
extern NSURLResourceKey const NSURLCanonicalPathKey NS_SWIFT_NAME(URLResourceKey.canonicalPathKey);
extern NSURLResourceKey const NSURLCustomIconKey NS_SWIFT_NAME(URLResourceKey.customIconKey);
extern NSURLResourceKey const NSURLDirectoryEntryCountKey NS_SWIFT_NAME(URLResourceKey.directoryEntryCountKey);
extern NSURLResourceKey const NSURLDocumentIdentifierKey NS_SWIFT_NAME(URLResourceKey.documentIdentifierKey);
extern NSURLResourceKey const NSURLEffectiveIconKey NS_SWIFT_NAME(URLResourceKey.effectiveIconKey);
extern NSURLResourceKey const NSURLFileContentIdentifierKey NS_SWIFT_NAME(URLResourceKey.fileContentIdentifierKey);
extern NSURLResourceKey const NSURLFileIdentifierKey NS_SWIFT_NAME(URLResourceKey.fileIdentifierKey);
extern NSURLResourceKey const NSURLFileResourceIdentifierKey NS_SWIFT_NAME(URLResourceKey.fileResourceIdentifierKey);
extern NSURLResourceKey const NSURLGenerationIdentifierKey NS_SWIFT_NAME(URLResourceKey.generationIdentifierKey);
extern NSURLResourceKey const NSURLIsMountTriggerKey NS_SWIFT_NAME(URLResourceKey.isMountTriggerKey);
extern NSURLResourceKey const NSURLIsPurgeableKey NS_SWIFT_NAME(URLResourceKey.isPurgeableKey);
extern NSURLResourceKey const NSURLIsSparseKey NS_SWIFT_NAME(URLResourceKey.isSparseKey);
extern NSURLResourceKey const NSURLIsSystemImmutableKey NS_SWIFT_NAME(URLResourceKey.isSystemImmutableKey);
extern NSURLResourceKey const NSURLIsUserImmutableKey NS_SWIFT_NAME(URLResourceKey.isUserImmutableKey);
extern NSURLResourceKey const NSURLKeysOfUnsetValuesKey NS_SWIFT_NAME(URLResourceKey.keysOfUnsetValuesKey);
extern NSURLResourceKey const NSURLLabelColorKey NS_SWIFT_NAME(URLResourceKey.labelColorKey);
extern NSURLResourceKey const NSURLLabelNumberKey NS_SWIFT_NAME(URLResourceKey.labelNumberKey);
extern NSURLResourceKey const NSURLLocalizedLabelKey NS_SWIFT_NAME(URLResourceKey.localizedLabelKey);
extern NSURLResourceKey const NSURLLocalizedTypeDescriptionKey NS_SWIFT_NAME(URLResourceKey.localizedTypeDescriptionKey);
extern NSURLResourceKey const NSURLMayHaveExtendedAttributesKey NS_SWIFT_NAME(URLResourceKey.mayHaveExtendedAttributesKey);
extern NSURLResourceKey const NSURLMayShareFileContentKey NS_SWIFT_NAME(URLResourceKey.mayShareFileContentKey);
extern NSURLResourceKey const NSURLPreferredIOBlockSizeKey NS_SWIFT_NAME(URLResourceKey.preferredIOBlockSizeKey);
extern NSURLResourceKey const NSURLVolumeAvailableCapacityForOpportunisticUsageKey NS_SWIFT_NAME(URLResourceKey.volumeAvailableCapacityForOpportunisticUsageKey);
extern NSURLResourceKey const NSURLVolumeCreationDateKey NS_SWIFT_NAME(URLResourceKey.volumeCreationDateKey);
extern NSURLResourceKey const NSURLVolumeIsAutomountedKey NS_SWIFT_NAME(URLResourceKey.volumeIsAutomountedKey);
extern NSURLResourceKey const NSURLVolumeIsBrowsableKey NS_SWIFT_NAME(URLResourceKey.volumeIsBrowsableKey);
extern NSURLResourceKey const NSURLVolumeIsEncryptedKey NS_SWIFT_NAME(URLResourceKey.volumeIsEncryptedKey);
extern NSURLResourceKey const NSURLVolumeIsInternalKey NS_SWIFT_NAME(URLResourceKey.volumeIsInternalKey);
extern NSURLResourceKey const NSURLVolumeIsJournalingKey NS_SWIFT_NAME(URLResourceKey.volumeIsJournalingKey);
extern NSURLResourceKey const NSURLVolumeIsRootFileSystemKey NS_SWIFT_NAME(URLResourceKey.volumeIsRootFileSystemKey);
extern NSURLResourceKey const NSURLVolumeLocalizedFormatDescriptionKey NS_SWIFT_NAME(URLResourceKey.volumeLocalizedFormatDescriptionKey);
extern NSURLResourceKey const NSURLVolumeMaximumFileSizeKey NS_SWIFT_NAME(URLResourceKey.volumeMaximumFileSizeKey);
extern NSURLResourceKey const NSURLVolumeMountFromLocationKey NS_SWIFT_NAME(URLResourceKey.volumeMountFromLocationKey);
extern NSURLResourceKey const NSURLVolumeResourceCountKey NS_SWIFT_NAME(URLResourceKey.volumeResourceCountKey);
extern NSURLResourceKey const NSURLVolumeSubtypeKey NS_SWIFT_NAME(URLResourceKey.volumeSubtypeKey);
extern NSURLResourceKey const NSURLVolumeSupportsAccessPermissionsKey NS_SWIFT_NAME(URLResourceKey.volumeSupportsAccessPermissionsKey);
extern NSURLResourceKey const NSURLVolumeSupportsAdvisoryFileLockingKey NS_SWIFT_NAME(URLResourceKey.volumeSupportsAdvisoryFileLockingKey);
extern NSURLResourceKey const NSURLVolumeSupportsCasePreservedNamesKey NS_SWIFT_NAME(URLResourceKey.volumeSupportsCasePreservedNamesKey);
extern NSURLResourceKey const NSURLVolumeSupportsCompressionKey NS_SWIFT_NAME(URLResourceKey.volumeSupportsCompressionKey);
extern NSURLResourceKey const NSURLVolumeSupportsExclusiveRenamingKey NS_SWIFT_NAME(URLResourceKey.volumeSupportsExclusiveRenamingKey);
extern NSURLResourceKey const NSURLVolumeSupportsExtendedSecurityKey NS_SWIFT_NAME(URLResourceKey.volumeSupportsExtendedSecurityKey);
extern NSURLResourceKey const NSURLVolumeSupportsFileCloningKey NS_SWIFT_NAME(URLResourceKey.volumeSupportsFileCloningKey);
extern NSURLResourceKey const NSURLVolumeSupportsFileProtectionKey NS_SWIFT_NAME(URLResourceKey.volumeSupportsFileProtectionKey);
extern NSURLResourceKey const NSURLVolumeSupportsHardLinksKey NS_SWIFT_NAME(URLResourceKey.volumeSupportsHardLinksKey);
extern NSURLResourceKey const NSURLVolumeSupportsImmutableFilesKey NS_SWIFT_NAME(URLResourceKey.volumeSupportsImmutableFilesKey);
extern NSURLResourceKey const NSURLVolumeSupportsJournalingKey NS_SWIFT_NAME(URLResourceKey.volumeSupportsJournalingKey);
extern NSURLResourceKey const NSURLVolumeSupportsPersistentIDsKey NS_SWIFT_NAME(URLResourceKey.volumeSupportsPersistentIDsKey);
extern NSURLResourceKey const NSURLVolumeSupportsRenamingKey NS_SWIFT_NAME(URLResourceKey.volumeSupportsRenamingKey);
extern NSURLResourceKey const NSURLVolumeSupportsRootDirectoryDatesKey NS_SWIFT_NAME(URLResourceKey.volumeSupportsRootDirectoryDatesKey);
extern NSURLResourceKey const NSURLVolumeSupportsSparseFilesKey NS_SWIFT_NAME(URLResourceKey.volumeSupportsSparseFilesKey);
extern NSURLResourceKey const NSURLVolumeSupportsSwapRenamingKey NS_SWIFT_NAME(URLResourceKey.volumeSupportsSwapRenamingKey);
extern NSURLResourceKey const NSURLVolumeSupportsSymbolicLinksKey NS_SWIFT_NAME(URLResourceKey.volumeSupportsSymbolicLinksKey);
extern NSURLResourceKey const NSURLVolumeSupportsVolumeSizesKey NS_SWIFT_NAME(URLResourceKey.volumeSupportsVolumeSizesKey);
extern NSURLResourceKey const NSURLVolumeSupportsZeroRunsKey NS_SWIFT_NAME(URLResourceKey.volumeSupportsZeroRunsKey);
extern NSURLResourceKey const NSURLVolumeTypeNameKey NS_SWIFT_NAME(URLResourceKey.volumeTypeNameKey);
extern NSURLResourceKey const NSURLVolumeURLForRemountingKey NS_SWIFT_NAME(URLResourceKey.volumeURLForRemountingKey);
extern NSURLResourceKey const NSURLVolumeUUIDStringKey NS_SWIFT_NAME(URLResourceKey.volumeUUIDStringKey);
extern NSURLResourceKey const NSURLUbiquitousItemContainerDisplayNameKey NS_SWIFT_NAME(URLResourceKey.ubiquitousItemContainerDisplayNameKey);
extern NSURLResourceKey const NSURLUbiquitousItemDownloadRequestedKey NS_SWIFT_NAME(URLResourceKey.ubiquitousItemDownloadRequestedKey);
extern NSURLResourceKey const NSURLUbiquitousItemDownloadingErrorKey NS_SWIFT_NAME(URLResourceKey.ubiquitousItemDownloadingErrorKey);
extern NSURLResourceKey const NSURLUbiquitousItemDownloadingStatusKey NS_SWIFT_NAME(URLResourceKey.ubiquitousItemDownloadingStatusKey);
extern NSURLResourceKey const NSURLUbiquitousItemHasUnresolvedConflictsKey NS_SWIFT_NAME(URLResourceKey.ubiquitousItemHasUnresolvedConflictsKey);
extern NSURLResourceKey const NSURLUbiquitousItemIsDownloadingKey NS_SWIFT_NAME(URLResourceKey.ubiquitousItemIsDownloadingKey);
extern NSURLResourceKey const NSURLUbiquitousItemIsExcludedFromSyncKey NS_SWIFT_NAME(URLResourceKey.ubiquitousItemIsExcludedFromSyncKey);
extern NSURLResourceKey const NSURLUbiquitousItemIsSharedKey NS_SWIFT_NAME(URLResourceKey.ubiquitousItemIsSharedKey);
extern NSURLResourceKey const NSURLUbiquitousItemIsUploadedKey NS_SWIFT_NAME(URLResourceKey.ubiquitousItemIsUploadedKey);
extern NSURLResourceKey const NSURLUbiquitousItemIsUploadingKey NS_SWIFT_NAME(URLResourceKey.ubiquitousItemIsUploadingKey);
extern NSURLResourceKey const NSURLUbiquitousItemUploadingErrorKey NS_SWIFT_NAME(URLResourceKey.ubiquitousItemUploadingErrorKey);
extern NSURLResourceKey const NSURLUbiquitousSharedItemCurrentUserPermissionsKey NS_SWIFT_NAME(URLResourceKey.ubiquitousSharedItemCurrentUserPermissionsKey);
extern NSURLResourceKey const NSURLUbiquitousSharedItemCurrentUserRoleKey NS_SWIFT_NAME(URLResourceKey.ubiquitousSharedItemCurrentUserRoleKey);
extern NSURLResourceKey const NSURLUbiquitousSharedItemMostRecentEditorNameComponentsKey NS_SWIFT_NAME(URLResourceKey.ubiquitousSharedItemMostRecentEditorNameComponentsKey);
extern NSURLResourceKey const NSURLUbiquitousSharedItemOwnerNameComponentsKey NS_SWIFT_NAME(URLResourceKey.ubiquitousSharedItemOwnerNameComponentsKey);
typedef NSString *NSURLFileResourceType NS_TYPED_ENUM NS_SWIFT_NAME(URLFileResourceType);
extern NSURLFileResourceType const NSURLFileResourceTypeNamedPipe NS_SWIFT_NAME(namedPipe);
extern NSURLFileResourceType const NSURLFileResourceTypeCharacterSpecial NS_SWIFT_NAME(characterSpecial);
extern NSURLFileResourceType const NSURLFileResourceTypeDirectory NS_SWIFT_NAME(directory);
extern NSURLFileResourceType const NSURLFileResourceTypeBlockSpecial NS_SWIFT_NAME(blockSpecial);
extern NSURLFileResourceType const NSURLFileResourceTypeRegular NS_SWIFT_NAME(regular);
extern NSURLFileResourceType const NSURLFileResourceTypeSymbolicLink NS_SWIFT_NAME(symbolicLink);
extern NSURLFileResourceType const NSURLFileResourceTypeSocket NS_SWIFT_NAME(socket);
extern NSURLFileResourceType const NSURLFileResourceTypeUnknown NS_SWIFT_NAME(unknown);
typedef NSString *NSURLFileProtectionType NS_TYPED_ENUM NS_SWIFT_NAME(URLFileProtection);
extern NSURLFileProtectionType const NSURLFileProtectionNone NS_SWIFT_NAME(none);
extern NSURLFileProtectionType const NSURLFileProtectionComplete NS_SWIFT_NAME(complete);
extern NSURLFileProtectionType const NSURLFileProtectionCompleteUnlessOpen NS_SWIFT_NAME(completeUnlessOpen);
extern NSURLFileProtectionType const NSURLFileProtectionCompleteUntilFirstUserAuthentication NS_SWIFT_NAME(completeUntilFirstUserAuthentication);
typedef NSString *NSURLUbiquitousItemDownloadingStatus NS_TYPED_ENUM NS_SWIFT_NAME(URLUbiquitousItemDownloadingStatus);
extern NSURLUbiquitousItemDownloadingStatus const NSURLUbiquitousItemDownloadingStatusNotDownloaded NS_SWIFT_NAME(notDownloaded);
extern NSURLUbiquitousItemDownloadingStatus const NSURLUbiquitousItemDownloadingStatusDownloaded NS_SWIFT_NAME(downloaded);
extern NSURLUbiquitousItemDownloadingStatus const NSURLUbiquitousItemDownloadingStatusCurrent NS_SWIFT_NAME(current);
typedef NSString *NSURLUbiquitousSharedItemRole NS_TYPED_ENUM NS_SWIFT_NAME(URLUbiquitousSharedItemRole);
extern NSURLUbiquitousSharedItemRole const NSURLUbiquitousSharedItemRoleOwner NS_SWIFT_NAME(owner);
extern NSURLUbiquitousSharedItemRole const NSURLUbiquitousSharedItemRoleParticipant NS_SWIFT_NAME(participant);
typedef NSString *NSURLUbiquitousSharedItemPermissions NS_TYPED_ENUM NS_SWIFT_NAME(URLUbiquitousSharedItemPermissions);
extern NSURLUbiquitousSharedItemPermissions const NSURLUbiquitousSharedItemPermissionsReadOnly NS_SWIFT_NAME(readOnly);
extern NSURLUbiquitousSharedItemPermissions const NSURLUbiquitousSharedItemPermissionsReadWrite NS_SWIFT_NAME(readWrite);

NS_SWIFT_NAME(Host)
@interface NSHost : NSObject
+ (instancetype)currentHost;
+ (nullable instancetype)hostWithName:(nullable NSString *)name;
+ (nullable instancetype)hostWithAddress:(NSString *)address;
- (BOOL)isEqualToHost:(NSHost *)aHost;
@property (nullable, readonly, copy) NSString *name;
@property (readonly, copy) NSArray<NSString *> *names;
@property (nullable, readonly, copy) NSString *address;
@property (readonly, copy) NSArray<NSString *> *addresses;
@property (nullable, readonly, copy) NSString *localizedName;
@end

@protocol NSLocking
- (void)lock;
- (void)unlock;
@end
@interface NSLock : NSObject <NSLocking>
- (BOOL)tryLock;
- (BOOL)lockBeforeDate:(NSDate *)limit;
@property (copy) NSString *name;
@end
@interface NSRecursiveLock : NSObject <NSLocking>
- (BOOL)tryLock;
- (BOOL)lockBeforeDate:(NSDate *)limit;
@property (copy) NSString *name;
@end
@interface NSCondition : NSObject <NSLocking>
- (void)wait;
- (BOOL)waitUntilDate:(NSDate *)limit;
- (void)signal;
- (void)broadcast;
@property (copy) NSString *name;
@end
@interface NSConditionLock : NSObject <NSLocking>
- (instancetype)initWithCondition:(NSInteger)condition;
@property (readonly) NSInteger condition;
- (void)lockWhenCondition:(NSInteger)condition;
- (BOOL)tryLock;
- (BOOL)tryLockWhenCondition:(NSInteger)condition;
- (void)unlockWithCondition:(NSInteger)condition;
- (BOOL)lockBeforeDate:(NSDate *)limit;
- (BOOL)lockWhenCondition:(NSInteger)condition beforeDate:(NSDate *)limit;
@property (nullable, copy) NSString *name;
@end

NS_SWIFT_NAME(Thread)
@interface NSThread : NSObject
@property (class, readonly, strong) NSThread *currentThread;
@property (class, readonly, strong) NSThread *mainThread;
@property (class, readonly) BOOL isMainThread;
+ (void)sleepForTimeInterval:(NSTimeInterval)seconds;
+ (void)sleepUntilDate:(NSDate *)date;
+ (void)detachNewThreadWithBlock:(void (^)(void))block;
+ (void)detachNewThreadSelector:(SEL)selector toTarget:(id)target withObject:(id)argument;
@property (readonly, strong) NSMutableDictionary *threadDictionary;
@property (copy) NSString *name;
@property (readonly) BOOL isMainThread;
+ (BOOL)isMultiThreaded;
+ (void)exit;
+ (double)threadPriority;
+ (BOOL)setThreadPriority:(double)p;
@property (class, readonly, copy) NSArray<NSNumber *> *callStackReturnAddresses;
@property (class, readonly, copy) NSArray<NSString *> *callStackSymbols;
- (instancetype)init;
- (instancetype)initWithBlock:(void (^)(void))block;
- (instancetype)initWithTarget:(id)target selector:(SEL)selector object:(id)argument;
- (void)main;
- (void)start;
- (void)cancel;
@property (readonly, getter=isCancelled) BOOL cancelled;
@property (readonly, getter=isExecuting) BOOL executing;
@property (readonly, getter=isFinished) BOOL finished;
@property NSQualityOfService qualityOfService;
@property double threadPriority;
@property NSUInteger stackSize;
@end
extern NSNotificationName const NSSystemTimeZoneDidChangeNotification;
extern NSNotificationName const NSCalendarDayChangedNotification, NSSystemClockDidChangeNotification;
extern NSNotificationName const NSThreadWillExitNotification;
extern NSNotificationName const NSWillBecomeMultiThreadedNotification;
extern NSNotificationName const NSDidBecomeSingleThreadedNotification;

@interface NSUUID : NSObject <NSCopying>
+ (instancetype)UUID;
- (instancetype)initWithUUIDString:(NSString *)string;
- (instancetype)initWithUUIDBytes:(const unsigned char *)bytes;
- (void)getUUIDBytes:(unsigned char *)bytes;
- (NSComparisonResult)compare:(NSUUID *)otherUUID;
@property (readonly, copy) NSString *UUIDString;
@end

void NSLog(NSString *format, ...) NS_FORMAT_FUNCTION(1, 2);
void NSLogv(NSString *format, va_list args) NS_FORMAT_FUNCTION(1, 0);
NSString *NSStringFromClass(Class cls);
NSString *NSStringFromSelector(SEL sel);
const char *NSGetSizeAndAlignment(const char *typePtr, NSUInteger *_Nullable sizep, NSUInteger *_Nullable alignp);
NSString * _Nullable NSStringFromProtocol(Protocol * _Nullable proto);
Protocol * _Nullable NSProtocolFromString(NSString * _Nullable namestr);
Class NSClassFromString(NSString *name);
SEL NSSelectorFromString(NSString *name);

/* ---- time zones and formatters (NSFormatters.m) ---- */
typedef NS_ENUM(NSInteger, NSTimeZoneNameStyle) {
    NSTimeZoneNameStyleStandard,
    NSTimeZoneNameStyleShortStandard,
    NSTimeZoneNameStyleDaylightSaving,
    NSTimeZoneNameStyleShortDaylightSaving,
    NSTimeZoneNameStyleGeneric,
    NSTimeZoneNameStyleShortGeneric
};
@class NSLocale;
__attribute__((swift_bridge("Foundation.TimeZone")))
@interface NSTimeZone : NSObject <NSCopying>
+ (nullable instancetype)timeZoneWithName:(NSString *)tzName;
+ (nullable instancetype)timeZoneWithAbbreviation:(NSString *)abbreviation;
+ (instancetype)timeZoneForSecondsFromGMT:(NSInteger)seconds;
- (nullable instancetype)initWithName:(NSString *)tzName;
@property (class, readonly, copy) NSTimeZone *systemTimeZone;
@property (class, copy) NSTimeZone *defaultTimeZone;
@property (class, readonly, copy) NSTimeZone *localTimeZone;
@property (readonly, copy) NSString *name;
@property (readonly) NSInteger secondsFromGMT;
@property (nullable, readonly, copy) NSString *abbreviation;
- (NSInteger)secondsFromGMTForDate:(NSDate *)aDate;
- (nullable NSString *)abbreviationForDate:(NSDate *)aDate;
- (BOOL)isDaylightSavingTimeForDate:(NSDate *)aDate;
- (NSTimeInterval)daylightSavingTimeOffsetForDate:(NSDate *)aDate;
- (nullable NSDate *)nextDaylightSavingTimeTransitionAfterDate:(NSDate *)aDate;
- (nullable NSString *)localizedName:(NSTimeZoneNameStyle)style locale:(nullable NSLocale *)locale;
+ (void)resetSystemTimeZone;
@property (class, readonly, copy) NSArray<NSString *> *knownTimeZoneNames;
@property (readonly, getter=isDaylightSavingTime) BOOL daylightSavingTime;
@property (readonly) NSTimeInterval daylightSavingTimeOffset;
@property (nullable, readonly, copy) NSDate *nextDaylightSavingTimeTransition;
+ (nullable instancetype)timeZoneWithName:(NSString *)tzName data:(nullable NSData *)aData;
- (nullable instancetype)initWithName:(NSString *)tzName data:(nullable NSData *)aData;
@property (readonly, copy) NSData *data;
@property (class, copy) NSDictionary<NSString *, NSString *> *abbreviationDictionary;
@property (class, readonly, copy) NSString *timeZoneDataVersion;
- (BOOL)isEqualToTimeZone:(NSTimeZone *)aTimeZone;
@end

NS_SWIFT_NAME(Formatter)
@interface NSFormatter : NSObject <NSCopying, NSCoding>
- (nullable NSString *)stringForObjectValue:(nullable id)obj;
- (nullable NSString *)editingStringForObjectValue:(id)obj;
- (nullable NSAttributedString *)attributedStringForObjectValue:(nullable id)obj withDefaultAttributes:(nullable NSDictionary<NSString *, id> *)attrs;
- (BOOL)getObjectValue:(out id _Nullable *_Nullable)obj forString:(NSString *)string errorDescription:(out NSString *_Nullable *_Nullable)error;
- (BOOL)isPartialStringValid:(NSString *)partialString newEditingString:(NSString *_Nullable *_Nullable)newString
            errorDescription:(NSString *_Nullable *_Nullable)error;
- (BOOL)isPartialStringValid:(NSString *_Nonnull *_Nonnull)partialStringPtr proposedSelectedRange:(nullable NSRangePointer)proposedSelRangePtr
              originalString:(NSString *)origString originalSelectedRange:(NSRange)origSelRange
            errorDescription:(NSString *_Nullable *_Nullable)error;
@end

typedef NS_OPTIONS(NSUInteger, NSISO8601DateFormatOptions) {
    NSISO8601DateFormatWithYear = 1UL << 0,
    NSISO8601DateFormatWithMonth = 1UL << 1,
    NSISO8601DateFormatWithWeekOfYear = 1UL << 2,
    NSISO8601DateFormatWithDay = 1UL << 4,
    NSISO8601DateFormatWithTime = 1UL << 5,
    NSISO8601DateFormatWithTimeZone = 1UL << 6,
    NSISO8601DateFormatWithSpaceBetweenDateAndTime = 1UL << 7,
    NSISO8601DateFormatWithDashSeparatorInDate = 1UL << 8,
    NSISO8601DateFormatWithColonSeparatorInTime = 1UL << 9,
    NSISO8601DateFormatWithColonSeparatorInTimeZone = 1UL << 10,
    NSISO8601DateFormatWithFractionalSeconds = 1UL << 11,
    NSISO8601DateFormatWithFullDate = (1UL << 0) | (1UL << 1) | (1UL << 4) | (1UL << 8),
    NSISO8601DateFormatWithFullTime = (1UL << 5) | (1UL << 6) | (1UL << 9) | (1UL << 10),
    NSISO8601DateFormatWithInternetDateTime = (1UL << 0) | (1UL << 1) | (1UL << 4) | (1UL << 8) | (1UL << 5) |
                                              (1UL << 6) | (1UL << 9) | (1UL << 10),
} NS_SWIFT_NAME(ISO8601DateFormatter.Options);

NS_SWIFT_NAME(ISO8601DateFormatter)
@interface NSISO8601DateFormatter : NSFormatter
@property (null_resettable, copy) NSTimeZone *timeZone;
@property NSISO8601DateFormatOptions formatOptions;
- (NSString *)stringFromDate:(NSDate *)date;
- (nullable NSDate *)dateFromString:(NSString *)string;
+ (NSString *)stringFromDate:(NSDate *)date timeZone:(NSTimeZone *)timeZone formatOptions:(NSISO8601DateFormatOptions)formatOptions;
@end

NS_SWIFT_NAME(ListFormatter)
@interface NSListFormatter : NSFormatter
+ (NSString *)localizedStringByJoiningStrings:(NSArray<NSString *> *)strings;
- (nullable NSString *)stringFromItems:(NSArray *)items NS_SWIFT_NAME(string(from:));
@property (nullable, copy) NSFormatter *itemFormatter;
@property (null_resettable, copy) NSLocale *locale;
@end

/* ---- date, byte-count, components and relative formatters ---- */
typedef NS_ENUM(NSInteger, NSFormattingContext) {
    NSFormattingContextUnknown = 0, NSFormattingContextDynamic = 1, NSFormattingContextStandalone = 2,
    NSFormattingContextListItem = 3, NSFormattingContextBeginningOfSentence = 4, NSFormattingContextMiddleOfSentence = 5,
} NS_SWIFT_NAME(Formatter.Context);
typedef NS_ENUM(NSUInteger, NSDateFormatterStyle) {
    NSDateFormatterNoStyle NS_SWIFT_NAME(none) = 0, NSDateFormatterShortStyle NS_SWIFT_NAME(short) = 1,
    NSDateFormatterMediumStyle NS_SWIFT_NAME(medium) = 2, NSDateFormatterLongStyle NS_SWIFT_NAME(long) = 3,
    NSDateFormatterFullStyle NS_SWIFT_NAME(full) = 4,
} NS_SWIFT_NAME(DateFormatter.Style);
typedef NS_ENUM(NSUInteger, NSDateFormatterBehavior) {
    NSDateFormatterBehaviorDefault = 0, NSDateFormatterBehavior10_0 = 1000, NSDateFormatterBehavior10_4 = 1040,
} NS_SWIFT_NAME(DateFormatter.Behavior);
typedef NSString *NSCalendarIdentifier;
extern NSCalendarIdentifier const NSCalendarIdentifierGregorian;
extern NSCalendarIdentifier const NSCalendarIdentifierBuddhist;
extern NSCalendarIdentifier const NSCalendarIdentifierChinese;
extern NSCalendarIdentifier const NSCalendarIdentifierCoptic;
extern NSCalendarIdentifier const NSCalendarIdentifierEthiopicAmeteMihret;
extern NSCalendarIdentifier const NSCalendarIdentifierEthiopicAmeteAlem;
extern NSCalendarIdentifier const NSCalendarIdentifierHebrew;
extern NSCalendarIdentifier const NSCalendarIdentifierISO8601;
extern NSCalendarIdentifier const NSCalendarIdentifierIndian;
extern NSCalendarIdentifier const NSCalendarIdentifierIslamic;
extern NSCalendarIdentifier const NSCalendarIdentifierIslamicCivil;
extern NSCalendarIdentifier const NSCalendarIdentifierJapanese;
extern NSCalendarIdentifier const NSCalendarIdentifierPersian;
extern NSCalendarIdentifier const NSCalendarIdentifierRepublicOfChina;
extern NSCalendarIdentifier const NSCalendarIdentifierIslamicTabular;
extern NSCalendarIdentifier const NSCalendarIdentifierIslamicUmmAlQura;

extern NSString *const NSGregorianCalendar;
extern NSString *const NSBuddhistCalendar;
extern NSString *const NSChineseCalendar;
extern NSString *const NSHebrewCalendar;
extern NSString *const NSIslamicCalendar;
extern NSString *const NSIslamicCivilCalendar;
extern NSString *const NSJapaneseCalendar;
extern NSString *const NSRepublicOfChinaCalendar;
extern NSString *const NSPersianCalendar;
extern NSString *const NSIndianCalendar;
extern NSString *const NSISO8601Calendar;

typedef NS_OPTIONS(NSUInteger, NSCalendarUnit) {
    NSCalendarUnitEra = 1UL << 1, NSCalendarUnitYear = 1UL << 2, NSCalendarUnitMonth = 1UL << 3,
    NSCalendarUnitDay = 1UL << 4, NSCalendarUnitHour = 1UL << 5, NSCalendarUnitMinute = 1UL << 6,
    NSCalendarUnitSecond = 1UL << 7, NSCalendarUnitWeekday = 1UL << 9, NSCalendarUnitWeekdayOrdinal = 1UL << 10,
    NSCalendarUnitQuarter = 1UL << 11, NSCalendarUnitWeekOfMonth = 1UL << 12, NSCalendarUnitWeekOfYear = 1UL << 13,
    NSCalendarUnitYearForWeekOfYear = 1UL << 14, NSCalendarUnitNanosecond = 1UL << 15, NSCalendarUnitDayOfYear = 1UL << 16,
    NSCalendarUnitCalendar = 1UL << 20, NSCalendarUnitTimeZone = 1UL << 21,
};

enum : NSInteger { NSDateComponentUndefined = NSIntegerMax, NSUndefinedDateComponent = NSDateComponentUndefined };
typedef NS_OPTIONS(NSUInteger, NSCalendarOptions) {
    NSCalendarWrapComponents = 1UL << 0, NSCalendarMatchStrictly = 1UL << 1, NSCalendarSearchBackwards = 1UL << 2,
    NSCalendarMatchPreviousTimePreservingSmallerUnits = 1UL << 8, NSCalendarMatchNextTimePreservingSmallerUnits = 1UL << 9,
    NSCalendarMatchNextTime = 1UL << 10, NSCalendarMatchFirst = 1UL << 12, NSCalendarMatchLast = 1UL << 13,
};

@class NSCalendar;
@interface NSDateComponents : NSObject <NSCopying>
@property (nullable, copy) NSCalendar *calendar;
@property (nullable, copy) NSTimeZone *timeZone;
@property NSInteger era, year, month, day, hour, minute, second, nanosecond;
@property NSInteger weekday, weekdayOrdinal, quarter, weekOfMonth, weekOfYear, yearForWeekOfYear, dayOfYear;
@property (getter=isLeapMonth) BOOL leapMonth;
@property (nullable, readonly, copy) NSDate *date;
- (NSInteger)valueForComponent:(NSCalendarUnit)unit;
- (void)setValue:(NSInteger)value forComponent:(NSCalendarUnit)unit;
@property (readonly, getter=isValidDate) BOOL validDate;
- (BOOL)isValidDateInCalendar:(NSCalendar *)calendar;
@end

@interface NSCalendar : NSObject <NSCopying>
@property (class, readonly, copy) NSCalendar *currentCalendar;
@property (class, readonly, strong) NSCalendar *autoupdatingCurrentCalendar;
@property (readonly, copy) NSCalendarIdentifier calendarIdentifier;
@property (nullable, copy) NSLocale *locale;
@property (copy) NSTimeZone *timeZone;
@property NSUInteger firstWeekday;
@property NSUInteger minimumDaysInFirstWeek;
+ (nullable NSCalendar *)calendarWithIdentifier:(NSCalendarIdentifier)calendarIdentifierConstant;
- (nullable instancetype)initWithCalendarIdentifier:(NSCalendarIdentifier)ident;
- (NSDateComponents *)components:(NSCalendarUnit)unitFlags fromDate:(NSDate *)date;
- (NSInteger)component:(NSCalendarUnit)unit fromDate:(NSDate *)date;
- (NSUInteger)ordinalityOfUnit:(NSCalendarUnit)smaller inUnit:(NSCalendarUnit)larger forDate:(NSDate *)date;
- (nullable NSDate *)dateFromComponents:(NSDateComponents *)comps;
- (NSDateComponents *)components:(NSCalendarUnit)unitFlags fromDate:(NSDate *)startDate toDate:(NSDate *)endDate options:(NSCalendarOptions)opts;
- (nullable NSDate *)dateByAddingComponents:(NSDateComponents *)comps toDate:(NSDate *)date options:(NSCalendarOptions)opts;
- (NSDate *)startOfDayForDate:(NSDate *)date;
- (BOOL)isDate:(NSDate *)date1 inSameDayAsDate:(NSDate *)date2;
- (BOOL)isDateInToday:(NSDate *)date;
- (BOOL)isDateInYesterday:(NSDate *)date;
- (BOOL)isDateInTomorrow:(NSDate *)date;
- (BOOL)isDateInWeekend:(NSDate *)date;
- (BOOL)isDate:(NSDate *)date1 equalToDate:(NSDate *)date2 toUnitGranularity:(NSCalendarUnit)unit;
- (NSComparisonResult)compareDate:(NSDate *)date1 toDate:(NSDate *)date2 toUnitGranularity:(NSCalendarUnit)unit;
- (BOOL)date:(NSDate *)date matchesComponents:(NSDateComponents *)components;
- (NSRange)minimumRangeOfUnit:(NSCalendarUnit)unit;
- (NSRange)maximumRangeOfUnit:(NSCalendarUnit)unit;
- (NSRange)rangeOfUnit:(NSCalendarUnit)smaller inUnit:(NSCalendarUnit)larger forDate:(NSDate *)date;
- (BOOL)rangeOfUnit:(NSCalendarUnit)unit startDate:(NSDate *_Nullable *_Nullable)datep interval:(nullable NSTimeInterval *)tip forDate:(NSDate *)date;
- (NSDateComponents *)components:(NSCalendarUnit)unitFlags fromDateComponents:(NSDateComponents *)startingDateComp toDateComponents:(NSDateComponents *)resultDateComp options:(NSCalendarOptions)options;
- (NSDateComponents *)componentsInTimeZone:(NSTimeZone *)timezone fromDate:(NSDate *)date;
- (nullable NSDate *)dateByAddingUnit:(NSCalendarUnit)unit value:(NSInteger)value toDate:(NSDate *)date options:(NSCalendarOptions)options;
- (nullable NSDate *)dateBySettingUnit:(NSCalendarUnit)unit value:(NSInteger)v ofDate:(NSDate *)date options:(NSCalendarOptions)opts;
- (nullable NSDate *)dateBySettingHour:(NSInteger)h minute:(NSInteger)m second:(NSInteger)s ofDate:(NSDate *)date options:(NSCalendarOptions)opts;
- (nullable NSDate *)dateWithEra:(NSInteger)eraValue year:(NSInteger)yearValue month:(NSInteger)monthValue day:(NSInteger)dayValue hour:(NSInteger)hourValue minute:(NSInteger)minuteValue second:(NSInteger)secondValue nanosecond:(NSInteger)nanosecondValue;
- (nullable NSDate *)dateWithEra:(NSInteger)eraValue yearForWeekOfYear:(NSInteger)yearValue weekOfYear:(NSInteger)weekValue weekday:(NSInteger)weekdayValue hour:(NSInteger)hourValue minute:(NSInteger)minuteValue second:(NSInteger)secondValue nanosecond:(NSInteger)nanosecondValue;
- (void)getEra:(nullable NSInteger *)eraValuePointer year:(nullable NSInteger *)yearValuePointer month:(nullable NSInteger *)monthValuePointer day:(nullable NSInteger *)dayValuePointer fromDate:(NSDate *)date;
- (void)getEra:(nullable NSInteger *)eraValuePointer yearForWeekOfYear:(nullable NSInteger *)yearValuePointer weekOfYear:(nullable NSInteger *)weekValuePointer weekday:(nullable NSInteger *)weekdayValuePointer fromDate:(NSDate *)date;
- (void)getHour:(nullable NSInteger *)hourValuePointer minute:(nullable NSInteger *)minuteValuePointer second:(nullable NSInteger *)secondValuePointer nanosecond:(nullable NSInteger *)nanosecondValuePointer fromDate:(NSDate *)date;
- (void)enumerateDatesStartingAfterDate:(NSDate *)start matchingComponents:(NSDateComponents *)comps options:(NSCalendarOptions)opts usingBlock:(void (^)(NSDate *_Nullable date, BOOL exactMatch, BOOL *stop))block;
- (nullable NSDate *)nextDateAfterDate:(NSDate *)date matchingComponents:(NSDateComponents *)comps options:(NSCalendarOptions)options;
- (nullable NSDate *)nextDateAfterDate:(NSDate *)date matchingUnit:(NSCalendarUnit)unit value:(NSInteger)value options:(NSCalendarOptions)options;
- (nullable NSDate *)nextDateAfterDate:(NSDate *)date matchingHour:(NSInteger)hourValue minute:(NSInteger)minuteValue second:(NSInteger)secondValue options:(NSCalendarOptions)options;
- (BOOL)rangeOfWeekendStartDate:(NSDate *_Nullable *_Nullable)datep interval:(nullable NSTimeInterval *)tip containingDate:(NSDate *)date;
- (BOOL)nextWeekendStartDate:(NSDate *_Nullable *_Nullable)datep interval:(nullable NSTimeInterval *)tip options:(NSCalendarOptions)options afterDate:(NSDate *)date;
@property (readonly, copy) NSArray<NSString *> *eraSymbols, *longEraSymbols, *monthSymbols, *shortMonthSymbols, *veryShortMonthSymbols,
    *standaloneMonthSymbols, *shortStandaloneMonthSymbols, *veryShortStandaloneMonthSymbols, *weekdaySymbols, *shortWeekdaySymbols,
    *veryShortWeekdaySymbols, *standaloneWeekdaySymbols, *shortStandaloneWeekdaySymbols, *veryShortStandaloneWeekdaySymbols,
    *quarterSymbols, *shortQuarterSymbols, *standaloneQuarterSymbols, *shortStandaloneQuarterSymbols;
@property (readonly, copy) NSString *AMSymbol, *PMSymbol;
@end

typedef NS_ENUM(NSUInteger, NSNumberFormatterStyle) {
    NSNumberFormatterNoStyle NS_SWIFT_NAME(none) = 0,
    NSNumberFormatterDecimalStyle NS_SWIFT_NAME(decimal) = 1,
    NSNumberFormatterCurrencyStyle NS_SWIFT_NAME(currency) = 2,
    NSNumberFormatterPercentStyle NS_SWIFT_NAME(percent) = 3,
    NSNumberFormatterScientificStyle NS_SWIFT_NAME(scientific) = 4,
    NSNumberFormatterSpellOutStyle NS_SWIFT_NAME(spellOut) = 5,
    NSNumberFormatterOrdinalStyle NS_SWIFT_NAME(ordinal) = 6,
    NSNumberFormatterCurrencyISOCodeStyle NS_SWIFT_NAME(currencyISOCode) = 8,
    NSNumberFormatterCurrencyPluralStyle NS_SWIFT_NAME(currencyPlural) = 9,
    NSNumberFormatterCurrencyAccountingStyle NS_SWIFT_NAME(currencyAccounting) = 10,
} NS_SWIFT_NAME(NumberFormatter.Style);
typedef NS_ENUM(NSUInteger, NSNumberFormatterRoundingMode) {
    NSNumberFormatterRoundCeiling NS_SWIFT_NAME(ceiling), NSNumberFormatterRoundFloor NS_SWIFT_NAME(floor),
    NSNumberFormatterRoundDown NS_SWIFT_NAME(down), NSNumberFormatterRoundUp NS_SWIFT_NAME(up),
    NSNumberFormatterRoundHalfEven NS_SWIFT_NAME(halfEven), NSNumberFormatterRoundHalfDown NS_SWIFT_NAME(halfDown),
    NSNumberFormatterRoundHalfUp NS_SWIFT_NAME(halfUp)
} NS_SWIFT_NAME(NumberFormatter.RoundingMode);

NS_SWIFT_NAME(Scanner)
@interface NSScanner : NSObject <NSCopying>
+ (instancetype)scannerWithString:(NSString *)string;
+ (id)localizedScannerWithString:(NSString *)string;
- (instancetype)initWithString:(NSString *)string;
@property (readonly, copy) NSString *string;
@property NSUInteger scanLocation;
@property (nullable, copy) NSCharacterSet *charactersToBeSkipped;
@property BOOL caseSensitive;
@property (nullable, retain) id locale;
@property (getter=isAtEnd, readonly) BOOL atEnd;
- (BOOL)scanInt:(nullable int *)result NS_SWIFT_NAME(scanInt32(_:));
- (BOOL)scanInteger:(nullable NSInteger *)result;
- (BOOL)scanLongLong:(nullable long long *)result NS_SWIFT_NAME(scanInt64(_:));
- (BOOL)scanUnsignedLongLong:(nullable unsigned long long *)result;
- (BOOL)scanFloat:(nullable float *)result;
- (BOOL)scanDouble:(nullable double *)result;
- (BOOL)scanHexInt:(nullable unsigned *)result NS_SWIFT_NAME(scanHexInt32(_:));
- (BOOL)scanHexLongLong:(nullable unsigned long long *)result NS_SWIFT_NAME(scanHexInt64(_:));
- (BOOL)scanHexDouble:(nullable double *)result;
- (BOOL)scanHexFloat:(nullable float *)result;
- (BOOL)scanDecimal:(nullable NSDecimal *)dcm;
- (BOOL)scanString:(NSString *)string intoString:(NSString *_Nullable *_Nullable)result;
- (BOOL)scanCharactersFromSet:(NSCharacterSet *)set intoString:(NSString *_Nullable *_Nullable)result;
- (BOOL)scanUpToString:(NSString *)string intoString:(NSString *_Nullable *_Nullable)result NS_SWIFT_NAME(scanUpTo(_:into:));
- (BOOL)scanUpToCharactersFromSet:(NSCharacterSet *)set intoString:(NSString *_Nullable *_Nullable)result;
@end

typedef NS_ENUM(NSUInteger, NSNumberFormatterBehavior) {
    NSNumberFormatterBehaviorDefault = 0, NSNumberFormatterBehavior10_0 = 1000, NSNumberFormatterBehavior10_4 = 1040
} NS_SWIFT_NAME(NumberFormatter.Behavior);
typedef NS_ENUM(NSUInteger, NSNumberFormatterPadPosition) {
    NSNumberFormatterPadBeforePrefix = 0, NSNumberFormatterPadAfterPrefix, NSNumberFormatterPadBeforeSuffix, NSNumberFormatterPadAfterSuffix
} NS_SWIFT_NAME(NumberFormatter.PadPosition);
NS_SWIFT_NAME(NumberFormatter)
@interface NSNumberFormatter : NSFormatter
@property NSNumberFormatterStyle numberStyle;
@property (null_resettable, copy) NSLocale *locale;
@property NSUInteger minimumIntegerDigits, maximumIntegerDigits, minimumFractionDigits, maximumFractionDigits;
@property NSUInteger minimumSignificantDigits, maximumSignificantDigits;
@property BOOL usesSignificantDigits, usesGroupingSeparator, allowsFloats, alwaysShowsDecimalSeparator, generatesDecimalNumbers;
@property (getter=isLenient) BOOL lenient;
@property NSUInteger groupingSize, secondaryGroupingSize, formatWidth;
@property NSNumberFormatterRoundingMode roundingMode;
@property (nullable, copy) NSNumber *roundingIncrement, *multiplier, *minimum, *maximum;
@property (null_resettable, copy) NSString *decimalSeparator, *groupingSeparator, *currencyDecimalSeparator,
    *currencyGroupingSeparator, *currencyCode, *currencySymbol, *internationalCurrencySymbol, *percentSymbol,
    *minusSign, *plusSign, *exponentSymbol, *notANumberSymbol, *positiveInfinitySymbol, *negativeInfinitySymbol,
    *positivePrefix, *positiveSuffix, *negativePrefix, *negativeSuffix, *positiveFormat, *negativeFormat,
    *paddingCharacter, *nilSymbol;
@property (null_resettable, copy) NSString *perMillSymbol;
@property (nullable, copy) NSString *zeroSymbol;
- (nullable NSString *)stringFromNumber:(NSNumber *)number;
- (nullable NSNumber *)numberFromString:(NSString *)string;
+ (NSString *)localizedStringFromNumber:(NSNumber *)num numberStyle:(NSNumberFormatterStyle)nstyle;
- (BOOL)getObjectValue:(out id _Nullable *_Nullable)obj forString:(NSString *)string range:(inout nullable NSRange *)rangep error:(NSError **)error;
@property (class) NSNumberFormatterBehavior defaultFormatterBehavior;
@property NSNumberFormatterBehavior formatterBehavior;
@property NSFormattingContext formattingContext;
@property NSNumberFormatterPadPosition paddingPosition;
@property NSInteger minimumGroupingDigits;
@property (getter=isPartialStringValidationEnabled) BOOL partialStringValidationEnabled;
@property (nullable, copy) NSDictionary<NSString *, id> *textAttributesForPositiveValues, *textAttributesForNegativeValues, *textAttributesForZero,
    *textAttributesForNil, *textAttributesForNotANumber, *textAttributesForPositiveInfinity, *textAttributesForNegativeInfinity;
@property (null_resettable, copy) NSString *format, *thousandSeparator;
@property BOOL hasThousandSeparators, localizesFormat;
@property (null_resettable, copy) NSAttributedString *attributedStringForZero, *attributedStringForNil, *attributedStringForNotANumber;
@property (null_resettable, copy) NSDecimalNumberHandler *roundingBehavior;
@end

NS_SWIFT_NAME(DateFormatter)
@interface NSDateFormatter : NSFormatter
@property (null_resettable, copy) NSString *dateFormat;
@property NSDateFormatterStyle dateStyle;
@property NSDateFormatterStyle timeStyle;
@property (null_resettable, copy) NSLocale *locale;
@property (null_resettable, copy) NSTimeZone *timeZone;
@property (nullable, copy) id calendar;
@property (getter=isLenient) BOOL lenient;
@property BOOL doesRelativeDateFormatting;
@property (nullable, copy) NSDate *defaultDate;
@property (nullable, copy) NSDate *twoDigitStartDate;
@property (null_resettable, copy) NSString *AMSymbol;
@property (null_resettable, copy) NSString *PMSymbol;
@property NSFormattingContext formattingContext;
@property NSDateFormatterBehavior formatterBehavior;
@property (class) NSDateFormatterBehavior defaultFormatterBehavior;
@property (nullable, copy) NSDate *gregorianStartDate;
- (id)initWithDateFormat:(NSString *)format allowNaturalLanguage:(BOOL)flag __attribute__((swift_private));
- (BOOL)allowsNaturalLanguage;
@property BOOL generatesCalendarDates;
@property (null_resettable, copy) NSArray<NSString *> *monthSymbols;
@property (null_resettable, copy) NSArray<NSString *> *shortMonthSymbols;
@property (null_resettable, copy) NSArray<NSString *> *veryShortMonthSymbols;
@property (null_resettable, copy) NSArray<NSString *> *standaloneMonthSymbols;
@property (null_resettable, copy) NSArray<NSString *> *shortStandaloneMonthSymbols;
@property (null_resettable, copy) NSArray<NSString *> *weekdaySymbols;
@property (null_resettable, copy) NSArray<NSString *> *shortWeekdaySymbols;
@property (null_resettable, copy) NSArray<NSString *> *veryShortWeekdaySymbols;
@property (null_resettable, copy) NSArray<NSString *> *standaloneWeekdaySymbols;
@property (null_resettable, copy) NSArray<NSString *> *shortStandaloneWeekdaySymbols;
@property (null_resettable, copy) NSArray<NSString *> *eraSymbols;
@property (null_resettable, copy) NSArray<NSString *> *longEraSymbols;
@property (null_resettable, copy) NSArray<NSString *> *quarterSymbols;
@property (null_resettable, copy) NSArray<NSString *> *shortQuarterSymbols;
@property (null_resettable, copy) NSArray<NSString *> *standaloneQuarterSymbols;
@property (null_resettable, copy) NSArray<NSString *> *shortStandaloneQuarterSymbols;
@property (null_resettable, copy) NSArray<NSString *> *veryShortStandaloneMonthSymbols;
@property (null_resettable, copy) NSArray<NSString *> *veryShortStandaloneWeekdaySymbols;
- (NSString *)stringFromDate:(NSDate *)date;
- (nullable NSDate *)dateFromString:(NSString *)string;
- (BOOL)getObjectValue:(out id _Nullable *_Nullable)obj forString:(NSString *)string range:(inout nullable NSRange *)rangep error:(NSError **)error;
+ (NSString *)localizedStringFromDate:(NSDate *)date dateStyle:(NSDateFormatterStyle)dstyle timeStyle:(NSDateFormatterStyle)tstyle;
+ (nullable NSString *)dateFormatFromTemplate:(NSString *)tmplate options:(NSUInteger)opts locale:(nullable NSLocale *)locale;
- (void)setLocalizedDateFormatFromTemplate:(NSString *)dateFormatTemplate;
@end

typedef NS_OPTIONS(NSUInteger, NSByteCountFormatterUnits) {
    NSByteCountFormatterUseDefault = 0, NSByteCountFormatterUseBytes = 1UL << 0, NSByteCountFormatterUseKB = 1UL << 1,
    NSByteCountFormatterUseMB = 1UL << 2, NSByteCountFormatterUseGB = 1UL << 3, NSByteCountFormatterUseTB = 1UL << 4,
    NSByteCountFormatterUsePB = 1UL << 5, NSByteCountFormatterUseEB = 1UL << 6, NSByteCountFormatterUseZB = 1UL << 7,
    NSByteCountFormatterUseYBOrHigher = 0x0FFUL << 8, NSByteCountFormatterUseAll = 0x0FFFFUL,
} NS_SWIFT_NAME(ByteCountFormatter.Units);
typedef NS_ENUM(NSInteger, NSByteCountFormatterCountStyle) {
    NSByteCountFormatterCountStyleFile = 0, NSByteCountFormatterCountStyleMemory = 1,
    NSByteCountFormatterCountStyleDecimal = 2, NSByteCountFormatterCountStyleBinary = 3,
} NS_SWIFT_NAME(ByteCountFormatter.CountStyle);
NS_SWIFT_NAME(ByteCountFormatter)
@interface NSByteCountFormatter : NSFormatter
+ (NSString *)stringFromByteCount:(long long)byteCount countStyle:(NSByteCountFormatterCountStyle)countStyle;
- (NSString *)stringFromByteCount:(long long)byteCount;
@property NSByteCountFormatterUnits allowedUnits;
@property NSByteCountFormatterCountStyle countStyle;
@property BOOL allowsNonnumericFormatting;
@property BOOL includesUnit;
@property BOOL includesCount;
@property BOOL includesActualByteCount;
@property (getter=isAdaptive) BOOL adaptive;
@property BOOL zeroPadsFractionDigits;
@property NSFormattingContext formattingContext;
@end

typedef NS_ENUM(NSInteger, NSFormattingUnitStyle) {
    NSFormattingUnitStyleShort = 1,
    NSFormattingUnitStyleMedium = 2,
    NSFormattingUnitStyleLong = 3,
} NS_SWIFT_NAME(Formatter.UnitStyle);
typedef NS_OPTIONS(NSUInteger, NSMeasurementFormatterUnitOptions) {
    NSMeasurementFormatterUnitOptionsProvidedUnit = (1UL << 0),
    NSMeasurementFormatterUnitOptionsNaturalScale = (1UL << 1),
    NSMeasurementFormatterUnitOptionsTemperatureWithoutUnit = (1UL << 2),
} NS_SWIFT_NAME(MeasurementFormatter.UnitOptions);
NS_SWIFT_NAME(MeasurementFormatter)
@interface NSMeasurementFormatter : NSFormatter
@property NSMeasurementFormatterUnitOptions unitOptions;
@property NSFormattingUnitStyle unitStyle;
@property (null_resettable, copy) NSLocale *locale;
@property (null_resettable, copy) NSNumberFormatter *numberFormatter;
- (NSString *)stringFromMeasurement:(id)measurement;
- (NSString *)stringFromUnit:(id)unit;
@end

typedef NS_ENUM(NSInteger, NSDateComponentsFormatterUnitsStyle) {
    NSDateComponentsFormatterUnitsStylePositional = 0, NSDateComponentsFormatterUnitsStyleAbbreviated,
    NSDateComponentsFormatterUnitsStyleShort, NSDateComponentsFormatterUnitsStyleFull,
    NSDateComponentsFormatterUnitsStyleSpellOut, NSDateComponentsFormatterUnitsStyleBrief,
} NS_SWIFT_NAME(DateComponentsFormatter.UnitsStyle);
typedef NS_OPTIONS(NSUInteger, NSDateComponentsFormatterZeroFormattingBehavior) {
    NSDateComponentsFormatterZeroFormattingBehaviorNone = 0, NSDateComponentsFormatterZeroFormattingBehaviorDefault = 1 << 0,
    NSDateComponentsFormatterZeroFormattingBehaviorDropLeading = 1 << 1,
    NSDateComponentsFormatterZeroFormattingBehaviorDropMiddle = 1 << 2,
    NSDateComponentsFormatterZeroFormattingBehaviorDropTrailing = 1 << 3,
    NSDateComponentsFormatterZeroFormattingBehaviorDropAll = (1 << 1) | (1 << 2) | (1 << 3),
    NSDateComponentsFormatterZeroFormattingBehaviorPad = 1 << 16,
} NS_SWIFT_NAME(DateComponentsFormatter.ZeroFormattingBehavior);
NS_SWIFT_NAME(DateComponentsFormatter)
@interface NSDateComponentsFormatter : NSFormatter
- (nullable NSString *)stringFromTimeInterval:(NSTimeInterval)ti NS_SWIFT_NAME(string(from:));
- (nullable NSString *)stringFromDate:(NSDate *)startDate toDate:(NSDate *)endDate;
+ (nullable NSString *)localizedStringFromTimeInterval:(NSTimeInterval)ti unitsStyle:(NSDateComponentsFormatterUnitsStyle)unitsStyle;
- (nullable NSString *)stringFromDateComponents:(NSDateComponents *)components NS_SWIFT_NAME(string(from:));
+ (nullable NSString *)localizedStringFromDateComponents:(NSDateComponents *)components
                                              unitsStyle:(NSDateComponentsFormatterUnitsStyle)unitsStyle NS_SWIFT_NAME(localizedString(from:unitsStyle:));
@property NSDateComponentsFormatterUnitsStyle unitsStyle;
@property NSCalendarUnit allowedUnits;
@property NSDateComponentsFormatterZeroFormattingBehavior zeroFormattingBehavior;
@property (nullable, copy) id calendar;
@property (nullable, copy) NSDate *referenceDate;
@property BOOL allowsFractionalUnits;
@property NSInteger maximumUnitCount;
@property BOOL collapsesLargestUnit;
@property BOOL includesApproximationPhrase;
@property BOOL includesTimeRemainingPhrase;
@property NSFormattingContext formattingContext;
@end

typedef NS_ENUM(NSInteger, NSRelativeDateTimeFormatterStyle) {
    NSRelativeDateTimeFormatterStyleNumeric = 0, NSRelativeDateTimeFormatterStyleNamed,
} NS_SWIFT_NAME(RelativeDateTimeFormatter.DateTimeStyle);
typedef NS_ENUM(NSInteger, NSRelativeDateTimeFormatterUnitsStyle) {
    NSRelativeDateTimeFormatterUnitsStyleFull = 0, NSRelativeDateTimeFormatterUnitsStyleSpellOut,
    NSRelativeDateTimeFormatterUnitsStyleShort, NSRelativeDateTimeFormatterUnitsStyleAbbreviated,
} NS_SWIFT_NAME(RelativeDateTimeFormatter.UnitsStyle);
NS_SWIFT_NAME(RelativeDateTimeFormatter)
@interface NSRelativeDateTimeFormatter : NSFormatter
@property NSRelativeDateTimeFormatterStyle dateTimeStyle;
@property NSRelativeDateTimeFormatterUnitsStyle unitsStyle;
@property NSFormattingContext formattingContext;
@property (null_resettable, copy) id calendar;
@property (null_resettable, copy) NSLocale *locale;
- (NSString *)localizedStringFromTimeInterval:(NSTimeInterval)timeInterval;
- (NSString *)localizedStringForDate:(NSDate *)date relativeToDate:(NSDate *)referenceDate;
- (NSString *)localizedStringFromDateComponents:(NSDateComponents *)dateComponents NS_SWIFT_NAME(localizedString(from:));
@end

/* ---- regular expressions and text checking ---- */
typedef NS_OPTIONS(uint64_t, NSTextCheckingType) {
    NSTextCheckingTypeOrthography = 1ULL << 0, NSTextCheckingTypeSpelling = 1ULL << 1,
    NSTextCheckingTypeGrammar = 1ULL << 2, NSTextCheckingTypeDate = 1ULL << 3, NSTextCheckingTypeAddress = 1ULL << 4,
    NSTextCheckingTypeLink = 1ULL << 5, NSTextCheckingTypeQuote = 1ULL << 6, NSTextCheckingTypeDash = 1ULL << 7,
    NSTextCheckingTypeReplacement = 1ULL << 8, NSTextCheckingTypeCorrection = 1ULL << 9,
    NSTextCheckingTypeRegularExpression = 1ULL << 10, NSTextCheckingTypePhoneNumber = 1ULL << 11,
    NSTextCheckingTypeTransitInformation = 1ULL << 12,
} NS_SWIFT_NAME(NSTextCheckingResult.CheckingType);
typedef uint64_t NSTextCheckingTypes;
enum : NSTextCheckingTypes {
    NSTextCheckingAllSystemTypes = 0xffffffffULL,
    NSTextCheckingAllCustomTypes = 0xffffffffULL << 32,
    NSTextCheckingAllTypes = NSTextCheckingAllSystemTypes | NSTextCheckingAllCustomTypes
};
typedef NSString *NSTextCheckingKey NS_TYPED_EXTENSIBLE_ENUM;
extern NSTextCheckingKey const NSTextCheckingNameKey, NSTextCheckingJobTitleKey, NSTextCheckingOrganizationKey, NSTextCheckingStreetKey,
    NSTextCheckingCityKey, NSTextCheckingStateKey, NSTextCheckingZIPKey, NSTextCheckingCountryKey, NSTextCheckingPhoneKey,
    NSTextCheckingAirlineKey, NSTextCheckingFlightKey;
typedef NS_OPTIONS(NSUInteger, NSRegularExpressionOptions) {
    NSRegularExpressionCaseInsensitive = 1 << 0, NSRegularExpressionAllowCommentsAndWhitespace = 1 << 1,
    NSRegularExpressionIgnoreMetacharacters = 1 << 2, NSRegularExpressionDotMatchesLineSeparators = 1 << 3,
    NSRegularExpressionAnchorsMatchLines = 1 << 4, NSRegularExpressionUseUnixLineSeparators = 1 << 5,
    NSRegularExpressionUseUnicodeWordBoundaries = 1 << 6,
} NS_SWIFT_NAME(NSRegularExpression.Options);
typedef NS_OPTIONS(NSUInteger, NSMatchingOptions) {
    NSMatchingReportProgress = 1 << 0, NSMatchingReportCompletion = 1 << 1, NSMatchingAnchored = 1 << 2,
    NSMatchingWithTransparentBounds = 1 << 3, NSMatchingWithoutAnchoringBounds = 1 << 4,
} NS_SWIFT_NAME(NSRegularExpression.MatchingOptions);
typedef NS_OPTIONS(NSUInteger, NSMatchingFlags) {
    NSMatchingProgress = 1 << 0, NSMatchingCompleted = 1 << 1, NSMatchingHitEnd = 1 << 2,
    NSMatchingRequiredEnd = 1 << 3, NSMatchingInternalError = 1 << 4,
} NS_SWIFT_NAME(NSRegularExpression.MatchingFlags);
@class NSRegularExpression, NSOrthography;
@interface NSTextCheckingResult : NSObject <NSCopying>
@property (readonly) NSTextCheckingType resultType;
@property (readonly) NSRange range;
@property (readonly) NSUInteger numberOfRanges;
- (NSRange)rangeAtIndex:(NSUInteger)idx;
- (NSRange)rangeWithName:(NSString *)name;
- (NSTextCheckingResult *)resultByAdjustingRangesWithOffset:(NSInteger)offset;
@property (nullable, readonly, copy) NSRegularExpression *regularExpression;
@property (nullable, readonly, copy) NSURL *URL;
@property (nullable, readonly, copy) NSString *phoneNumber;
@property (nullable, readonly, copy) NSDate *date;
@property (nullable, readonly, copy) NSTimeZone *timeZone;
@property (readonly) NSTimeInterval duration;
@property (nullable, readonly, copy) NSString *replacementString;
@property (nullable, readonly, copy) NSArray<NSString *> *alternativeStrings;
@property (nullable, readonly, copy) NSDictionary<NSTextCheckingKey, NSString *> *addressComponents;
@property (nullable, readonly, copy) NSDictionary<NSTextCheckingKey, NSString *> *components;
@property (nullable, readonly, copy) NSOrthography *orthography;
@property (nullable, readonly, copy) NSArray<NSDictionary<NSString *, id> *> *grammarDetails;
+ (NSTextCheckingResult *)regularExpressionCheckingResultWithRanges:(NSRangePointer)ranges count:(NSUInteger)count regularExpression:(NSRegularExpression *)regularExpression;
+ (NSTextCheckingResult *)dateCheckingResultWithRange:(NSRange)range date:(NSDate *)date;
+ (NSTextCheckingResult *)linkCheckingResultWithRange:(NSRange)range URL:(NSURL *)url;
+ (NSTextCheckingResult *)phoneNumberCheckingResultWithRange:(NSRange)range phoneNumber:(NSString *)phoneNumber;
+ (NSTextCheckingResult *)dateCheckingResultWithRange:(NSRange)range date:(NSDate *)date timeZone:(nullable NSTimeZone *)timeZone
                                             duration:(NSTimeInterval)duration;
+ (NSTextCheckingResult *)addressCheckingResultWithRange:(NSRange)range
                                              components:(NSDictionary<NSTextCheckingKey, NSString *> *)components;
+ (NSTextCheckingResult *)transitInformationCheckingResultWithRange:(NSRange)range
                                                         components:(NSDictionary<NSTextCheckingKey, NSString *> *)components;
+ (NSTextCheckingResult *)orthographyCheckingResultWithRange:(NSRange)range orthography:(NSOrthography *)orthography;
+ (NSTextCheckingResult *)spellCheckingResultWithRange:(NSRange)range;
+ (NSTextCheckingResult *)grammarCheckingResultWithRange:(NSRange)range details:(NSArray<NSDictionary<NSString *, id> *> *)details;
+ (NSTextCheckingResult *)quoteCheckingResultWithRange:(NSRange)range replacementString:(NSString *)replacementString;
+ (NSTextCheckingResult *)dashCheckingResultWithRange:(NSRange)range replacementString:(NSString *)replacementString;
+ (NSTextCheckingResult *)replacementCheckingResultWithRange:(NSRange)range replacementString:(NSString *)replacementString;
+ (NSTextCheckingResult *)correctionCheckingResultWithRange:(NSRange)range replacementString:(NSString *)replacementString;
+ (NSTextCheckingResult *)correctionCheckingResultWithRange:(NSRange)range replacementString:(NSString *)replacementString
                                         alternativeStrings:(NSArray<NSString *> *)alternativeStrings;
@end

@interface NSRegularExpression : NSObject <NSCopying>
+ (nullable instancetype)regularExpressionWithPattern:(NSString *)pattern options:(NSRegularExpressionOptions)options error:(NSError **)error;
- (nullable instancetype)initWithPattern:(NSString *)pattern options:(NSRegularExpressionOptions)options error:(NSError **)error;
@property (readonly, copy) NSString *pattern;
@property (readonly) NSRegularExpressionOptions options;
@property (readonly) NSUInteger numberOfCaptureGroups;
+ (NSString *)escapedPatternForString:(NSString *)string;
+ (NSString *)escapedTemplateForString:(NSString *)string;
- (void)enumerateMatchesInString:(NSString *)string options:(NSMatchingOptions)options range:(NSRange)range usingBlock:(void (__attribute__((noescape)) ^)(NSTextCheckingResult *_Nullable result, NSMatchingFlags flags, BOOL *stop))block;
- (NSArray<NSTextCheckingResult *> *)matchesInString:(NSString *)string options:(NSMatchingOptions)options range:(NSRange)range;
- (NSUInteger)numberOfMatchesInString:(NSString *)string options:(NSMatchingOptions)options range:(NSRange)range;
- (nullable NSTextCheckingResult *)firstMatchInString:(NSString *)string options:(NSMatchingOptions)options range:(NSRange)range;
- (NSRange)rangeOfFirstMatchInString:(NSString *)string options:(NSMatchingOptions)options range:(NSRange)range;
- (NSString *)stringByReplacingMatchesInString:(NSString *)string options:(NSMatchingOptions)options range:(NSRange)range withTemplate:(NSString *)templ;
- (NSUInteger)replaceMatchesInString:(NSMutableString *)string options:(NSMatchingOptions)options range:(NSRange)range withTemplate:(NSString *)templ;
- (NSString *)replacementStringForResult:(NSTextCheckingResult *)result inString:(NSString *)string offset:(NSInteger)offset template:(NSString *)templ;
@end
/* Archiving (NSValueCoding.m). */
@interface NSUUID (NSSecureCoding) <NSSecureCoding>
@end
@interface NSLocale (NSSecureCoding) <NSSecureCoding>
@end
@interface NSTimeZone (NSSecureCoding) <NSSecureCoding>
@end
@interface NSCalendar (NSSecureCoding) <NSSecureCoding>
@end
@interface NSDateComponents (NSSecureCoding) <NSSecureCoding>
@end
@interface NSRegularExpression (NSSecureCoding) <NSSecureCoding>
@end
@interface NSNotification (NSCoding) <NSCoding>
@end

@interface NSDataDetector : NSRegularExpression
+ (nullable instancetype)dataDetectorWithTypes:(NSTextCheckingTypes)checkingTypes error:(NSError **)error;
- (nullable instancetype)initWithTypes:(NSTextCheckingTypes)checkingTypes error:(NSError **)error;
@property (readonly) NSTextCheckingTypes checkingTypes;
@end

/* ---- XML: the event-driven parser and the node tree ---- */
extern NSString *const NSXMLParserErrorDomain NS_SWIFT_NAME(XMLParser.errorDomain);
typedef NS_ENUM(NSInteger, NSXMLParserError) {
    NSXMLParserInternalError = 1, NSXMLParserOutOfMemoryError = 2, NSXMLParserDocumentStartError = 3,
    NSXMLParserEmptyDocumentError = 4, NSXMLParserPrematureDocumentEndError = 5,
    NSXMLParserInvalidHexCharacterRefError = 6, NSXMLParserInvalidDecimalCharacterRefError = 7,
    NSXMLParserInvalidCharacterRefError = 8, NSXMLParserInvalidCharacterError = 9,
    NSXMLParserCharacterRefAtEOFError = 10, NSXMLParserEntityRefAtEOFError = 14,
    NSXMLParserEntityRefLoopError = 89, NSXMLParserUndeclaredEntityError = 26,
    NSXMLParserLessThanSymbolInAttributeError = 38, NSXMLParserAttributeNotStartedError = 39,
    NSXMLParserAttributeNotFinishedError = 40, NSXMLParserAttributeWithoutValueError = 41,
    NSXMLParserAttributeRedefinedError = 42, NSXMLParserLiteralNotStartedError = 43,
    NSXMLParserLiteralNotFinishedError = 44, NSXMLParserCommentNotFinishedError = 45,
    NSXMLParserProcessingInstructionNotStartedError = 46, NSXMLParserProcessingInstructionNotFinishedError = 47,
    NSXMLParserXMLDeclNotStartedError = 56, NSXMLParserXMLDeclNotFinishedError = 57,
    NSXMLParserDOCTYPEDeclNotFinishedError = 61, NSXMLParserMisplacedCDATAEndStringError = 62,
    NSXMLParserCDATANotFinishedError = 63, NSXMLParserMisplacedXMLDeclarationError = 64,
    NSXMLParserSpaceRequiredError = 65, NSXMLParserNameRequiredError = 68, NSXMLParserGTRequiredError = 73,
    NSXMLParserLTSlashRequiredError = 74, NSXMLParserEqualExpectedError = 75, NSXMLParserTagNameMismatchError = 76,
    NSXMLParserUnfinishedTagError = 77, NSXMLParserNotWellBalancedError = 85, NSXMLParserDelegateAbortedParseError = 512,
} NS_SWIFT_NAME(XMLParser.ErrorCode);
typedef NS_ENUM(NSUInteger, NSXMLParserExternalEntityResolvingPolicy) {
    NSXMLParserResolveExternalEntitiesNever = 0, NSXMLParserResolveExternalEntitiesNoNetwork,
    NSXMLParserResolveExternalEntitiesSameOriginOnly, NSXMLParserResolveExternalEntitiesAlways,
} NS_SWIFT_NAME(XMLParser.ExternalEntityResolvingPolicy);

@protocol NSXMLParserDelegate;
NS_SWIFT_NAME(XMLParser)
@interface NSXMLParser : NSObject
- (nullable instancetype)initWithContentsOfURL:(NSURL *)url;
- (instancetype)initWithData:(NSData *)data;
- (instancetype)initWithStream:(NSInputStream *)stream;
@property (nullable, weak) id<NSXMLParserDelegate> delegate;
@property BOOL shouldProcessNamespaces;
@property BOOL shouldReportNamespacePrefixes;
@property BOOL shouldResolveExternalEntities;
@property NSXMLParserExternalEntityResolvingPolicy externalEntityResolvingPolicy;
@property (nullable, copy) NSSet<NSURL *> *allowedExternalEntityURLs;
- (BOOL)parse;
- (void)abortParsing;
@property (nullable, readonly, copy) NSError *parserError;
@property (nullable, readonly, copy) NSString *publicID;
@property (nullable, readonly, copy) NSString *systemID;
@property (readonly) NSInteger lineNumber;
@property (readonly) NSInteger columnNumber;
@end

NS_SWIFT_NAME(XMLParserDelegate)
@protocol NSXMLParserDelegate <NSObject>
@optional
- (void)parserDidStartDocument:(NSXMLParser *)parser;
- (void)parserDidEndDocument:(NSXMLParser *)parser;
- (void)parser:(NSXMLParser *)parser foundNotationDeclarationWithName:(NSString *)name publicID:(nullable NSString *)publicID systemID:(nullable NSString *)systemID;
- (void)parser:(NSXMLParser *)parser foundUnparsedEntityDeclarationWithName:(NSString *)name publicID:(nullable NSString *)publicID systemID:(nullable NSString *)systemID notationName:(nullable NSString *)notationName;
- (void)parser:(NSXMLParser *)parser foundAttributeDeclarationWithName:(NSString *)attributeName forElement:(NSString *)elementName type:(nullable NSString *)type defaultValue:(nullable NSString *)defaultValue;
- (void)parser:(NSXMLParser *)parser foundElementDeclarationWithName:(NSString *)elementName model:(NSString *)model;
- (void)parser:(NSXMLParser *)parser foundInternalEntityDeclarationWithName:(NSString *)name value:(nullable NSString *)value;
- (void)parser:(NSXMLParser *)parser foundExternalEntityDeclarationWithName:(NSString *)name publicID:(nullable NSString *)publicID systemID:(nullable NSString *)systemID;
- (void)parser:(NSXMLParser *)parser didStartElement:(NSString *)elementName namespaceURI:(nullable NSString *)namespaceURI qualifiedName:(nullable NSString *)qName attributes:(NSDictionary<NSString *, NSString *> *)attributeDict;
- (void)parser:(NSXMLParser *)parser didEndElement:(NSString *)elementName namespaceURI:(nullable NSString *)namespaceURI qualifiedName:(nullable NSString *)qName;
- (void)parser:(NSXMLParser *)parser didStartMappingPrefix:(NSString *)prefix toURI:(NSString *)namespaceURI;
- (void)parser:(NSXMLParser *)parser didEndMappingPrefix:(NSString *)prefix;
- (void)parser:(NSXMLParser *)parser foundCharacters:(NSString *)string;
- (void)parser:(NSXMLParser *)parser foundIgnorableWhitespace:(NSString *)whitespaceString;
- (void)parser:(NSXMLParser *)parser foundProcessingInstructionWithTarget:(NSString *)target data:(nullable NSString *)data;
- (void)parser:(NSXMLParser *)parser foundComment:(NSString *)comment;
- (void)parser:(NSXMLParser *)parser foundCDATA:(NSData *)CDATABlock;
- (nullable NSData *)parser:(NSXMLParser *)parser resolveExternalEntityName:(NSString *)name systemID:(nullable NSString *)systemID;
- (void)parser:(NSXMLParser *)parser parseErrorOccurred:(NSError *)parseError;
- (void)parser:(NSXMLParser *)parser validationErrorOccurred:(NSError *)validationError;
@end

typedef NS_ENUM(NSUInteger, NSXMLNodeKind) {
    NSXMLInvalidKind NS_SWIFT_NAME(invalid) = 0, NSXMLDocumentKind NS_SWIFT_NAME(document),
    NSXMLElementKind NS_SWIFT_NAME(element), NSXMLAttributeKind NS_SWIFT_NAME(attribute),
    NSXMLNamespaceKind NS_SWIFT_NAME(namespace), NSXMLProcessingInstructionKind NS_SWIFT_NAME(processingInstruction),
    NSXMLCommentKind NS_SWIFT_NAME(comment), NSXMLTextKind NS_SWIFT_NAME(text), NSXMLDTDKind NS_SWIFT_NAME(DTDKind),
    NSXMLEntityDeclarationKind NS_SWIFT_NAME(entityDeclaration), NSXMLAttributeDeclarationKind NS_SWIFT_NAME(attributeDeclaration),
    NSXMLElementDeclarationKind NS_SWIFT_NAME(elementDeclaration), NSXMLNotationDeclarationKind NS_SWIFT_NAME(notationDeclaration),
} NS_SWIFT_NAME(XMLNode.Kind);
typedef NS_OPTIONS(NSUInteger, NSXMLNodeOptions) {
    NSXMLNodeOptionsNone = 0, NSXMLNodeIsCDATA = 1UL << 0, NSXMLNodeExpandEmptyElement = 1UL << 1,
    NSXMLNodeCompactEmptyElement = 1UL << 2, NSXMLNodeUseSingleQuotes = 1UL << 3, NSXMLNodeUseDoubleQuotes = 1UL << 4,
    NSXMLNodeNeverEscapeContents = 1UL << 5, NSXMLDocumentTidyHTML = 1UL << 9, NSXMLDocumentTidyXML = 1UL << 10,
    NSXMLDocumentValidate = 1UL << 13, NSXMLNodeLoadExternalEntitiesAlways = 1UL << 14,
    NSXMLNodeLoadExternalEntitiesSameOriginOnly = 1UL << 15, NSXMLNodeLoadExternalEntitiesNever = 1UL << 19,
    NSXMLDocumentXInclude = 1UL << 16, NSXMLNodePrettyPrint = 1UL << 17, NSXMLDocumentIncludeContentTypeDeclaration = 1UL << 18,
    NSXMLNodePreserveNamespaceOrder = 1UL << 20, NSXMLNodePreserveAttributeOrder = 1UL << 21,
    NSXMLNodePreserveEntities = 1UL << 22, NSXMLNodePreservePrefixes = 1UL << 23, NSXMLNodePreserveCDATA = 1UL << 24,
    NSXMLNodePreserveWhitespace = 1UL << 25, NSXMLNodePreserveDTD = 1UL << 26,
    NSXMLNodePreserveCharacterReferences = 1UL << 27, NSXMLNodePromoteSignificantWhitespace = 1UL << 28,
    NSXMLNodePreserveEmptyElements = (1UL << 1) | (1UL << 2), NSXMLNodePreserveQuotes = (1UL << 3) | (1UL << 4),
    NSXMLNodePreserveAll = 0xFFF00000UL | (1UL << 1) | (1UL << 2) | (1UL << 3) | (1UL << 4),
} NS_SWIFT_NAME(XMLNode.Options);
typedef NS_ENUM(NSUInteger, NSXMLDocumentContentKind) {
    NSXMLDocumentXMLKind NS_SWIFT_NAME(xml) = 0, NSXMLDocumentXHTMLKind NS_SWIFT_NAME(xhtml),
    NSXMLDocumentHTMLKind NS_SWIFT_NAME(html), NSXMLDocumentTextKind NS_SWIFT_NAME(text),
} NS_SWIFT_NAME(XMLDocument.ContentKind);

@class NSXMLElement, NSXMLDocument;
NS_SWIFT_NAME(XMLNode)
@interface NSXMLNode : NSObject <NSCopying>
- (instancetype)initWithKind:(NSXMLNodeKind)kind;
- (instancetype)initWithKind:(NSXMLNodeKind)kind options:(NSXMLNodeOptions)options;
+ (id)document;
+ (id)documentWithRootElement:(NSXMLElement *)element;
+ (id)elementWithName:(NSString *)name;
+ (id)elementWithName:(NSString *)name URI:(NSString *)URI;
+ (id)elementWithName:(NSString *)name stringValue:(NSString *)string;
+ (id)elementWithName:(NSString *)name children:(nullable NSArray<NSXMLNode *> *)children attributes:(nullable NSArray<NSXMLNode *> *)attributes;
+ (id)attributeWithName:(NSString *)name stringValue:(NSString *)stringValue;
+ (id)attributeWithName:(NSString *)name URI:(NSString *)URI stringValue:(NSString *)stringValue;
+ (id)namespaceWithName:(NSString *)name stringValue:(NSString *)stringValue;
+ (id)processingInstructionWithName:(NSString *)name stringValue:(NSString *)stringValue;
+ (id)commentWithStringValue:(NSString *)stringValue;
+ (id)textWithStringValue:(NSString *)stringValue;
+ (NSString *)localNameForName:(NSString *)name;
+ (nullable NSString *)prefixForName:(NSString *)name;
+ (nullable NSXMLNode *)predefinedNamespaceForPrefix:(NSString *)name;
@property (readonly) NSXMLNodeKind kind;
@property (nullable, copy) NSString *name;
@property (nullable, strong) id objectValue;
@property (nullable, copy) NSString *stringValue;
- (void)setStringValue:(NSString *)string resolvingEntities:(BOOL)resolve;
@property (readonly) NSUInteger index;
@property (readonly) NSUInteger level;
@property (nullable, readonly, strong) NSXMLDocument *rootDocument;
@property (nullable, readonly, copy) NSXMLNode *parent;
@property (readonly) NSUInteger childCount;
@property (nullable, readonly, copy) NSArray<NSXMLNode *> *children;
- (nullable NSXMLNode *)childAtIndex:(NSUInteger)index;
@property (nullable, readonly, copy) NSXMLNode *previousSibling;
@property (nullable, readonly, copy) NSXMLNode *nextSibling;
@property (nullable, readonly, copy) NSXMLNode *previousNode;
@property (nullable, readonly, copy) NSXMLNode *nextNode;
- (void)detach;
@property (nullable, readonly, copy) NSString *XPath;
@property (nullable, readonly, copy) NSString *localName;
@property (nullable, readonly, copy) NSString *prefix;
@property (nullable, copy) NSString *URI;
@property (readonly, copy) NSString *XMLString;
- (NSString *)XMLStringWithOptions:(NSXMLNodeOptions)options;
- (NSString *)canonicalXMLStringPreservingComments:(BOOL)comments;
- (nullable NSArray<__kindof NSXMLNode *> *)nodesForXPath:(NSString *)xpath error:(NSError **)error;
- (nullable NSArray *)objectsForXQuery:(NSString *)xquery error:(NSError **)error;
@end

NS_SWIFT_NAME(XMLElement)
@interface NSXMLElement : NSXMLNode
- (instancetype)initWithName:(NSString *)name;
- (instancetype)initWithName:(NSString *)name URI:(nullable NSString *)URI;
- (instancetype)initWithName:(NSString *)name stringValue:(nullable NSString *)string;
- (nullable instancetype)initWithXMLString:(NSString *)string error:(NSError **)error;
- (NSArray<NSXMLElement *> *)elementsForName:(NSString *)name;
- (NSArray<NSXMLElement *> *)elementsForLocalName:(NSString *)localName URI:(nullable NSString *)URI;
- (void)addAttribute:(NSXMLNode *)attribute;
- (void)removeAttributeForName:(NSString *)name;
@property (nullable, copy) NSArray<NSXMLNode *> *attributes;
- (void)setAttributesWithDictionary:(NSDictionary<NSString *, NSString *> *)attributes;
- (nullable NSXMLNode *)attributeForName:(NSString *)name;
- (nullable NSXMLNode *)attributeForLocalName:(NSString *)localName URI:(nullable NSString *)URI;
- (void)addNamespace:(NSXMLNode *)aNamespace;
- (void)removeNamespaceForPrefix:(NSString *)name;
@property (nullable, copy) NSArray<NSXMLNode *> *namespaces;
- (nullable NSXMLNode *)namespaceForPrefix:(NSString *)name;
- (nullable NSXMLNode *)resolveNamespaceForName:(NSString *)name;
- (nullable NSString *)resolvePrefixForNamespaceURI:(NSString *)namespaceURI;
- (void)insertChild:(NSXMLNode *)child atIndex:(NSUInteger)index;
- (void)insertChildren:(NSArray<NSXMLNode *> *)children atIndex:(NSUInteger)index;
- (void)removeChildAtIndex:(NSUInteger)index;
- (void)setChildren:(nullable NSArray<NSXMLNode *> *)children;
- (void)addChild:(NSXMLNode *)child;
- (void)replaceChildAtIndex:(NSUInteger)index withNode:(NSXMLNode *)node;
- (void)normalizeAdjacentTextNodesPreservingCDATA:(BOOL)preserve;
@end

NS_SWIFT_NAME(XMLDTD)
@interface NSXMLDTD : NSXMLNode
@property (nullable, copy) NSString *publicID;
@property (nullable, copy) NSString *systemID;
@end

NS_SWIFT_NAME(XMLDocument)
@interface NSXMLDocument : NSXMLNode
- (instancetype)init;
- (nullable instancetype)initWithXMLString:(NSString *)string options:(NSXMLNodeOptions)mask error:(NSError **)error;
- (nullable instancetype)initWithContentsOfURL:(NSURL *)url options:(NSXMLNodeOptions)mask error:(NSError **)error;
- (nullable instancetype)initWithData:(NSData *)data options:(NSXMLNodeOptions)mask error:(NSError **)error;
- (instancetype)initWithRootElement:(nullable NSXMLElement *)element;
+ (Class)replacementClassForClass:(Class)cls;
@property (nullable, copy) NSString *characterEncoding;
@property (nullable, copy) NSString *version;
@property (getter=isStandalone) BOOL standalone;
@property NSXMLDocumentContentKind documentContentKind;
@property (nullable, copy) NSString *MIMEType;
@property (nullable, copy) NSXMLDTD *DTD;
- (void)setRootElement:(NSXMLElement *)root;
- (nullable NSXMLElement *)rootElement;
- (void)insertChild:(NSXMLNode *)child atIndex:(NSUInteger)index;
- (void)insertChildren:(NSArray<NSXMLNode *> *)children atIndex:(NSUInteger)index;
- (void)removeChildAtIndex:(NSUInteger)index;
- (void)setChildren:(nullable NSArray<NSXMLNode *> *)children;
- (void)addChild:(NSXMLNode *)child;
- (void)replaceChildAtIndex:(NSUInteger)index withNode:(NSXMLNode *)node;
@property (readonly, copy) NSData *XMLData;
- (NSData *)XMLDataWithOptions:(NSXMLNodeOptions)options;
- (BOOL)validateAndReturnError:(NSError **)error;
@end

/* Foundation's attributed string keys (NSAttributedStringKeys.m). */
extern NSAttributedStringKey const NSPresentationIntentAttributeName;
extern NSAttributedStringKey const NSInlinePresentationIntentAttributeName;
extern NSAttributedStringKey const NSAlternateDescriptionAttributeName;
extern NSAttributedStringKey const NSLanguageIdentifierAttributeName;
extern NSAttributedStringKey const NSLinkAttributeName;
#pragma clang assume_nonnull end

#import <Foundation/NSAppleEvent.h>
#import <Foundation/NSArchiver.h>
#import <Foundation/NSAppleScript.h>
#import <Foundation/NSUserScriptTask.h>
#import <Foundation/NSSortDescriptor.h>
#import <Foundation/NSMetadata.h>
#import <Foundation/NSNetService.h>
#import <Foundation/NSNotificationQueue.h>
#import <Foundation/NSPredicate.h>
#import <Foundation/NSTask.h>
#import <Foundation/NSXPCConnection.h>
#import <Foundation/NSConnection.h>
#import <Foundation/NSURLSession.h>
#import <Foundation/NSURLComponents.h>
#import <Foundation/NSURLConnection.h>
#import <Foundation/NSURLProtocol.h>
#import <Foundation/NSUserNotification.h>
#import <Foundation/NSStringEncodings.h>
#import <Foundation/NSDateInterval.h>
#import <Foundation/NSCollections.h>
#import <Foundation/NSMemory.h>
#import <Foundation/NSLinguisticTagger.h>
#import <Foundation/NSPresentationIntent.h>
#import <Foundation/NSPersonNameComponents.h>
#import <Foundation/NSZone.h>
#import <Foundation/NSFileWrapper.h>
#import <Foundation/NSUnit.h>

#pragma clang assume_nonnull begin
extern NSNotificationName const NSUbiquityIdentityDidChangeNotification;
NSString *_Null_unspecified NSFileTypeForHFSTypeCode(OSType hfsFileTypeCode);
OSType NSHFSTypeCodeFromFileType(NSString *_Null_unspecified fileTypeString);
NSString *_Null_unspecified NSHFSTypeOfFile(NSString *_Null_unspecified fullFilePath);
#pragma clang assume_nonnull end
#endif
