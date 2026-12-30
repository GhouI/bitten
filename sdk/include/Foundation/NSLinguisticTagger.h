/* bitten SDK: NSLinguisticTagger and NSOrthography. */
#ifndef BITTEN_FOUNDATION_NSLINGUISTICTAGGER_H
#define BITTEN_FOUNDATION_NSLINGUISTICTAGGER_H
#import <Foundation/Foundation.h>

#pragma clang assume_nonnull begin

@interface NSOrthography : NSObject <NSCopying, NSSecureCoding>
@property (readonly, copy) NSString *dominantScript;
@property (readonly, copy) NSDictionary<NSString *, NSArray<NSString *> *> *languageMap;
- (instancetype)initWithDominantScript:(NSString *)script languageMap:(NSDictionary<NSString *, NSArray<NSString *> *> *)map;
- (nullable instancetype)initWithCoder:(NSCoder *)coder;
+ (instancetype)orthographyWithDominantScript:(NSString *)script languageMap:(NSDictionary<NSString *, NSArray<NSString *> *> *)map;
+ (instancetype)defaultOrthographyForLanguage:(NSString *)language;
- (nullable NSArray<NSString *> *)languagesForScript:(NSString *)script;
- (nullable NSString *)dominantLanguageForScript:(NSString *)script;
@property (readonly, copy) NSString *dominantLanguage;
@property (readonly, copy) NSArray<NSString *> *allScripts;
@property (readonly, copy) NSArray<NSString *> *allLanguages;
@end

typedef NSString *NSLinguisticTagScheme NS_TYPED_EXTENSIBLE_ENUM;
extern NSLinguisticTagScheme const NSLinguisticTagSchemeTokenType, NSLinguisticTagSchemeLexicalClass, NSLinguisticTagSchemeNameType,
    NSLinguisticTagSchemeNameTypeOrLexicalClass, NSLinguisticTagSchemeLemma, NSLinguisticTagSchemeLanguage, NSLinguisticTagSchemeScript;
typedef NSString *NSLinguisticTag NS_TYPED_EXTENSIBLE_ENUM;
extern NSLinguisticTag const NSLinguisticTagWord, NSLinguisticTagPunctuation, NSLinguisticTagWhitespace, NSLinguisticTagOther,
    NSLinguisticTagNoun, NSLinguisticTagVerb, NSLinguisticTagAdjective, NSLinguisticTagAdverb, NSLinguisticTagPronoun,
    NSLinguisticTagDeterminer, NSLinguisticTagParticle, NSLinguisticTagPreposition, NSLinguisticTagNumber, NSLinguisticTagConjunction,
    NSLinguisticTagInterjection, NSLinguisticTagClassifier, NSLinguisticTagIdiom, NSLinguisticTagOtherWord,
    NSLinguisticTagSentenceTerminator, NSLinguisticTagOpenQuote, NSLinguisticTagCloseQuote, NSLinguisticTagOpenParenthesis,
    NSLinguisticTagCloseParenthesis, NSLinguisticTagWordJoiner, NSLinguisticTagDash, NSLinguisticTagOtherPunctuation,
    NSLinguisticTagParagraphBreak, NSLinguisticTagOtherWhitespace, NSLinguisticTagPersonalName, NSLinguisticTagPlaceName,
    NSLinguisticTagOrganizationName;

typedef NS_ENUM(NSInteger, NSLinguisticTaggerUnit) {
    NSLinguisticTaggerUnitWord, NSLinguisticTaggerUnitSentence, NSLinguisticTaggerUnitParagraph, NSLinguisticTaggerUnitDocument
};
typedef NS_OPTIONS(NSUInteger, NSLinguisticTaggerOptions) {
    NSLinguisticTaggerOmitWords = 1 << 0, NSLinguisticTaggerOmitPunctuation = 1 << 1, NSLinguisticTaggerOmitWhitespace = 1 << 2,
    NSLinguisticTaggerOmitOther = 1 << 3, NSLinguisticTaggerJoinNames = 1 << 4
} NS_SWIFT_NAME(NSLinguisticTagger.Options);

@interface NSLinguisticTagger : NSObject
- (instancetype)initWithTagSchemes:(NSArray<NSLinguisticTagScheme> *)tagSchemes options:(NSUInteger)opts;
@property (readonly, copy) NSArray<NSLinguisticTagScheme> *tagSchemes;
@property (nullable, retain) NSString *string;
+ (NSArray<NSLinguisticTagScheme> *)availableTagSchemesForUnit:(NSLinguisticTaggerUnit)unit language:(NSString *)language;
+ (NSArray<NSLinguisticTagScheme> *)availableTagSchemesForLanguage:(NSString *)language;
- (void)setOrthography:(nullable NSOrthography *)orthography range:(NSRange)range;
- (nullable NSOrthography *)orthographyAtIndex:(NSUInteger)charIndex effectiveRange:(nullable NSRangePointer)effectiveRange;
- (void)stringEditedInRange:(NSRange)newRange changeInLength:(NSInteger)delta;
- (NSRange)tokenRangeAtIndex:(NSUInteger)charIndex unit:(NSLinguisticTaggerUnit)unit;
- (NSRange)sentenceRangeForRange:(NSRange)range;
- (void)enumerateTagsInRange:(NSRange)range unit:(NSLinguisticTaggerUnit)unit scheme:(NSLinguisticTagScheme)scheme
                     options:(NSLinguisticTaggerOptions)options
                  usingBlock:(void (NS_NOESCAPE ^)(NSLinguisticTag _Nullable tag, NSRange tokenRange, BOOL *stop))block;
- (nullable NSLinguisticTag)tagAtIndex:(NSUInteger)charIndex unit:(NSLinguisticTaggerUnit)unit scheme:(NSLinguisticTagScheme)scheme
                            tokenRange:(nullable NSRangePointer)tokenRange;
- (NSArray<NSLinguisticTag> *)tagsInRange:(NSRange)range unit:(NSLinguisticTaggerUnit)unit scheme:(NSLinguisticTagScheme)scheme
                                  options:(NSLinguisticTaggerOptions)options
                              tokenRanges:(NSArray<NSValue *> *_Nullable *_Nullable)tokenRanges;
- (void)enumerateTagsInRange:(NSRange)range scheme:(NSLinguisticTagScheme)tagScheme options:(NSLinguisticTaggerOptions)opts
                  usingBlock:(void (NS_NOESCAPE ^)(NSLinguisticTag _Nullable tag, NSRange tokenRange, NSRange sentenceRange, BOOL *stop))block;
- (nullable NSLinguisticTag)tagAtIndex:(NSUInteger)charIndex scheme:(NSLinguisticTagScheme)scheme
                            tokenRange:(nullable NSRangePointer)tokenRange sentenceRange:(nullable NSRangePointer)sentenceRange;
- (NSArray<NSString *> *)tagsInRange:(NSRange)range scheme:(NSString *)tagScheme options:(NSLinguisticTaggerOptions)opts
                         tokenRanges:(NSArray<NSValue *> *_Nullable *_Nullable)tokenRanges;
- (nullable NSArray<NSString *> *)possibleTagsAtIndex:(NSUInteger)charIndex scheme:(NSString *)tagScheme
                                           tokenRange:(nullable NSRangePointer)tokenRange sentenceRange:(nullable NSRangePointer)sentenceRange
                                               scores:(NSArray<NSValue *> *_Nullable *_Nullable)scores;
@property (nullable, readonly, copy) NSString *dominantLanguage;
+ (nullable NSString *)dominantLanguageForString:(NSString *)string;
+ (nullable NSLinguisticTag)tagForString:(NSString *)string atIndex:(NSUInteger)charIndex unit:(NSLinguisticTaggerUnit)unit
                                  scheme:(NSLinguisticTagScheme)scheme orthography:(nullable NSOrthography *)orthography
                              tokenRange:(nullable NSRangePointer)tokenRange;
+ (NSArray<NSLinguisticTag> *)tagsForString:(NSString *)string range:(NSRange)range unit:(NSLinguisticTaggerUnit)unit
                                     scheme:(NSLinguisticTagScheme)scheme options:(NSLinguisticTaggerOptions)options
                                orthography:(nullable NSOrthography *)orthography
                                tokenRanges:(NSArray<NSValue *> *_Nullable *_Nullable)tokenRanges;
+ (void)enumerateTagsForString:(NSString *)string range:(NSRange)range unit:(NSLinguisticTaggerUnit)unit
                        scheme:(NSLinguisticTagScheme)scheme options:(NSLinguisticTaggerOptions)options
                   orthography:(nullable NSOrthography *)orthography
                    usingBlock:(void (NS_NOESCAPE ^)(NSLinguisticTag _Nullable tag, NSRange tokenRange, BOOL *stop))block;
@end

@interface NSString (NSLinguisticAnalysis)
- (NSArray<NSLinguisticTag> *)linguisticTagsInRange:(NSRange)range scheme:(NSLinguisticTagScheme)scheme
                                            options:(NSLinguisticTaggerOptions)options orthography:(nullable NSOrthography *)orthography
                                        tokenRanges:(NSArray<NSValue *> *_Nullable *_Nullable)tokenRanges;
- (void)enumerateLinguisticTagsInRange:(NSRange)range scheme:(NSLinguisticTagScheme)scheme options:(NSLinguisticTaggerOptions)options
                           orthography:(nullable NSOrthography *)orthography
                            usingBlock:(void (NS_NOESCAPE ^)(NSLinguisticTag _Nullable tag, NSRange tokenRange, NSRange sentenceRange,
                                                             BOOL *stop))block;
@end

#pragma clang assume_nonnull end
#endif
