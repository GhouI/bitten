/* bitten SDK: NSTextStorage, the typesetter class programs subclass, and
 * the key binding manager. */
#ifndef BITTEN_APPKIT_TEXTSTORAGE_H
#define BITTEN_APPKIT_TEXTSTORAGE_H
#import <AppKit/AppKitCore.h>

#pragma clang assume_nonnull begin

@protocol NSTextStorageDelegate <NSObject>
@optional
- (void)textStorage:(NSTextStorage *)textStorage willProcessEditing:(NSTextStorageEditActions)editedMask
              range:(NSRange)editedRange changeInLength:(NSInteger)delta;
- (void)textStorage:(NSTextStorage *)textStorage didProcessEditing:(NSTextStorageEditActions)editedMask
              range:(NSRange)editedRange changeInLength:(NSInteger)delta;
@end

@interface NSTextStorage : NSMutableAttributedString
@property (readonly, copy) NSArray<NSLayoutManager *> *layoutManagers;
- (void)addLayoutManager:(NSLayoutManager *)aLayoutManager;
- (void)removeLayoutManager:(NSLayoutManager *)aLayoutManager;
@property (readonly) NSTextStorageEditActions editedMask;
@property (readonly) NSRange editedRange;
@property (readonly) NSInteger changeInLength;
@property (nullable, weak) id<NSTextStorageDelegate> delegate;
- (void)edited:(NSTextStorageEditActions)editedMask range:(NSRange)editedRange changeInLength:(NSInteger)delta;
- (void)processEditing;
@property (readonly) BOOL fixesAttributesLazily;
- (void)invalidateAttributesInRange:(NSRange)range;
- (void)ensureAttributesAreFixedInRange:(NSRange)range;
@end
@interface NSMutableAttributedString (NSAttributedStringAttributeFixing)
- (void)fixAttributesInRange:(NSRange)range;
- (void)fixParagraphStyleAttributeInRange:(NSRange)range;
- (void)fixAttachmentAttributeInRange:(NSRange)range;
@end

APPKIT_EXTERN NSNotificationName const NSTextStorageWillProcessEditingNotification;
APPKIT_EXTERN NSNotificationName const NSTextStorageDidProcessEditingNotification;

@interface NSTypesetter : NSObject
- (CGFloat)baselineOffsetInLayoutManager:(NSLayoutManager *)layoutManager glyphIndex:(NSUInteger)glyphIndex;
@end
@interface NSATSTypesetter : NSTypesetter
@end

enum { NSNullGlyph = 0, NSControlGlyph = 0xFFFFFF };
APPKIT_EXTERN NSAttributedStringKey const NSAttachmentAttributeName;
@interface NSLayoutManager (BittenGlyphs)
- (void)drawGlyphsForGlyphRange:(NSRange)glyphs atPoint:(NSPoint)origin;
- (void)drawBackgroundForGlyphRange:(NSRange)glyphs atPoint:(NSPoint)origin;
- (NSRect)lineFragmentRectForGlyphAtIndex:(NSUInteger)glyph effectiveRange:(nullable NSRangePointer)range;
- (NSRect)lineFragmentRectForGlyphAtIndex:(NSUInteger)glyph effectiveRange:(nullable NSRangePointer)range
                  withoutAdditionalLayout:(BOOL)only;
- (NSRect)lineFragmentUsedRectForGlyphAtIndex:(NSUInteger)glyph effectiveRange:(nullable NSRangePointer)range;
- (NSRect)lineFragmentUsedRectForGlyphAtIndex:(NSUInteger)glyph effectiveRange:(nullable NSRangePointer)range
                      withoutAdditionalLayout:(BOOL)only;
@property (readonly) NSRect extraLineFragmentUsedRect;
- (NSPoint)locationForGlyphAtIndex:(NSUInteger)glyph;
- (nullable NSTextContainer *)textContainerForGlyphAtIndex:(NSUInteger)glyph effectiveRange:(nullable NSRangePointer)range;
- (nullable NSRect *)rectArrayForGlyphRange:(NSRange)glyphs withinSelectedGlyphRange:(NSRange)selected
                            inTextContainer:(NSTextContainer *)container rectCount:(NSUInteger *)count;
- (nullable NSRect *)rectArrayForCharacterRange:(NSRange)characters withinSelectedCharacterRange:(NSRange)selected
                                inTextContainer:(NSTextContainer *)container rectCount:(NSUInteger *)count;
- (NSUInteger)glyphIndexForPoint:(NSPoint)point inTextContainer:(NSTextContainer *)container;
- (NSUInteger)glyphIndexForPoint:(NSPoint)point inTextContainer:(NSTextContainer *)container
    fractionOfDistanceThroughGlyph:(nullable CGFloat *)fraction;
- (NSUInteger)characterIndexForPoint:(NSPoint)point inTextContainer:(NSTextContainer *)container
    fractionOfDistanceBetweenInsertionPoints:(nullable CGFloat *)fraction;
- (NSRange)glyphRangeForBoundingRect:(NSRect)rect inTextContainer:(NSTextContainer *)container;
- (NSGlyph)glyphAtIndex:(NSUInteger)glyph;
- (NSUInteger)getGlyphs:(nullable NSGlyph *)glyphs range:(NSRange)range;
- (NSUInteger)getGlyphsInRange:(NSRange)range glyphs:(nullable NSGlyph *)glyphs characterIndexes:(nullable NSUInteger *)characters
             glyphInscriptions:(nullable NSUInteger *)inscriptions elasticBits:(nullable BOOL *)elastic
                    bidiLevels:(nullable unsigned char *)levels;
- (void)addTemporaryAttribute:(NSString *)name value:(id)value forCharacterRange:(NSRange)range;
- (void)addTemporaryAttributes:(NSDictionary *)attributes forCharacterRange:(NSRange)range;
- (void)setTemporaryAttributes:(NSDictionary *)attributes forCharacterRange:(NSRange)range;
- (void)removeTemporaryAttribute:(NSString *)name forCharacterRange:(NSRange)range;
- (NSDictionary *)temporaryAttributesAtCharacterIndex:(NSUInteger)index effectiveRange:(nullable NSRangePointer)range;
@end
@interface NSAttributedString (BittenWords)
- (NSUInteger)nextWordFromIndex:(NSUInteger)location forward:(BOOL)forward;
@end

@interface NSKeyBindingManager : NSObject
+ (NSKeyBindingManager *)sharedKeyBindingManager;
@property (nullable, copy) NSDictionary *dictionary;
@end

#pragma clang assume_nonnull end
#endif
