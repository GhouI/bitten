/* bitten SDK: Markdown into attributed strings, and the blocks its text is
 * in. */
#ifndef BITTEN_FOUNDATION_NSPRESENTATIONINTENT_H
#define BITTEN_FOUNDATION_NSPRESENTATIONINTENT_H
#import <Foundation/Foundation.h>

#pragma clang assume_nonnull begin

extern NSAttributedStringKey const NSImageURLAttributeName;

typedef NS_OPTIONS(NSUInteger, NSInlinePresentationIntent) {
    NSInlinePresentationIntentEmphasized = 1 << 0, NSInlinePresentationIntentStronglyEmphasized = 1 << 1,
    NSInlinePresentationIntentCode = 1 << 2, NSInlinePresentationIntentStrikethrough = 1 << 5,
    NSInlinePresentationIntentSoftBreak = 1 << 6, NSInlinePresentationIntentLineBreak = 1 << 7,
    NSInlinePresentationIntentInlineHTML = 1 << 8, NSInlinePresentationIntentBlockHTML = 1 << 9
};
typedef NS_ENUM(NSInteger, NSPresentationIntentKind) {
    NSPresentationIntentKindParagraph, NSPresentationIntentKindHeader, NSPresentationIntentKindOrderedList,
    NSPresentationIntentKindUnorderedList, NSPresentationIntentKindListItem, NSPresentationIntentKindCodeBlock,
    NSPresentationIntentKindBlockQuote, NSPresentationIntentKindThematicBreak, NSPresentationIntentKindTable,
    NSPresentationIntentKindTableHeaderRow, NSPresentationIntentKindTableRow, NSPresentationIntentKindTableCell
};
typedef NS_ENUM(NSInteger, NSPresentationIntentTableColumnAlignment) {
    NSPresentationIntentTableColumnAlignmentLeft, NSPresentationIntentTableColumnAlignmentCenter,
    NSPresentationIntentTableColumnAlignmentRight
};

@interface NSPresentationIntent : NSObject <NSCopying, NSSecureCoding>
@property (readonly) NSPresentationIntentKind intentKind;
@property (nullable, readonly, strong) NSPresentationIntent *parentIntent;
+ (NSPresentationIntent *)paragraphIntentWithIdentity:(NSInteger)identity nestedInsideIntent:(nullable NSPresentationIntent *)parent;
+ (NSPresentationIntent *)headerIntentWithIdentity:(NSInteger)identity level:(NSInteger)level
                                nestedInsideIntent:(nullable NSPresentationIntent *)parent;
+ (NSPresentationIntent *)codeBlockIntentWithIdentity:(NSInteger)identity languageHint:(nullable NSString *)languageHint
                                   nestedInsideIntent:(nullable NSPresentationIntent *)parent;
+ (NSPresentationIntent *)thematicBreakIntentWithIdentity:(NSInteger)identity nestedInsideIntent:(nullable NSPresentationIntent *)parent;
+ (NSPresentationIntent *)orderedListIntentWithIdentity:(NSInteger)identity nestedInsideIntent:(nullable NSPresentationIntent *)parent;
+ (NSPresentationIntent *)unorderedListIntentWithIdentity:(NSInteger)identity nestedInsideIntent:(nullable NSPresentationIntent *)parent;
+ (NSPresentationIntent *)listItemIntentWithIdentity:(NSInteger)identity ordinal:(NSInteger)ordinal
                                  nestedInsideIntent:(nullable NSPresentationIntent *)parent;
+ (NSPresentationIntent *)blockQuoteIntentWithIdentity:(NSInteger)identity nestedInsideIntent:(nullable NSPresentationIntent *)parent;
+ (NSPresentationIntent *)tableIntentWithIdentity:(NSInteger)identity columnCount:(NSInteger)columnCount
                                       alignments:(NSArray<NSNumber *> *)alignments
                               nestedInsideIntent:(nullable NSPresentationIntent *)parent;
+ (NSPresentationIntent *)tableHeaderRowIntentWithIdentity:(NSInteger)identity nestedInsideIntent:(nullable NSPresentationIntent *)parent;
+ (NSPresentationIntent *)tableRowIntentWithIdentity:(NSInteger)identity row:(NSInteger)row
                                  nestedInsideIntent:(nullable NSPresentationIntent *)parent;
+ (NSPresentationIntent *)tableCellIntentWithIdentity:(NSInteger)identity column:(NSInteger)column
                                   nestedInsideIntent:(nullable NSPresentationIntent *)parent;
@property (readonly) NSInteger identity;
@property (readonly) NSInteger ordinal;
@property (nullable, readonly) NSArray<NSNumber *> *columnAlignments;
@property (readonly) NSInteger columnCount;
@property (readonly) NSInteger headerLevel;
@property (nullable, readonly, copy) NSString *languageHint;
@property (readonly) NSInteger column;
@property (readonly) NSInteger row;
@property (readonly) NSInteger indentationLevel;
- (BOOL)isEquivalentToPresentationIntent:(NSPresentationIntent *)other;
@end

typedef NS_ENUM(NSInteger, NSAttributedStringMarkdownParsingFailurePolicy) {
    NSAttributedStringMarkdownParsingFailureReturnError = 0,
    NSAttributedStringMarkdownParsingFailureReturnPartiallyParsedIfPossible = 1
} NS_SWIFT_NAME(NSAttributedString.MarkdownParsingOptions.FailurePolicy);
typedef NS_ENUM(NSInteger, NSAttributedStringMarkdownInterpretedSyntax) {
    NSAttributedStringMarkdownInterpretedSyntaxFull = 0, NSAttributedStringMarkdownInterpretedSyntaxInlineOnly = 1,
    NSAttributedStringMarkdownInterpretedSyntaxInlineOnlyPreservingWhitespace = 2
} NS_SWIFT_NAME(NSAttributedString.MarkdownParsingOptions.InterpretedSyntax);
NS_SWIFT_NAME(NSAttributedString.MarkdownParsingOptions)
@interface NSAttributedStringMarkdownParsingOptions : NSObject <NSCopying>
@property BOOL allowsExtendedAttributes;
@property NSAttributedStringMarkdownInterpretedSyntax interpretedSyntax;
@property NSAttributedStringMarkdownParsingFailurePolicy failurePolicy;
@property (nullable, copy) NSString *languageCode;
@property BOOL appliesSourcePositionAttributes;
@end

@interface NSAttributedString (NSAttributedStringCreateFromMarkdown)
- (nullable instancetype)initWithContentsOfMarkdownFileAtURL:(NSURL *)markdownFile
                                                     options:(nullable NSAttributedStringMarkdownParsingOptions *)options
                                                     baseURL:(nullable NSURL *)baseURL error:(NSError **)error;
- (nullable instancetype)initWithMarkdown:(NSData *)markdown options:(nullable NSAttributedStringMarkdownParsingOptions *)options
                                  baseURL:(nullable NSURL *)baseURL error:(NSError **)error;
- (nullable instancetype)initWithMarkdownString:(NSString *)markdownString
                                        options:(nullable NSAttributedStringMarkdownParsingOptions *)options
                                        baseURL:(nullable NSURL *)baseURL error:(NSError **)error;
@end

#pragma clang assume_nonnull end
#endif
