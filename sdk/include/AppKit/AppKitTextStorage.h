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

@interface NSATSTypesetter : NSObject
@end

@interface NSKeyBindingManager : NSObject
+ (NSKeyBindingManager *)sharedKeyBindingManager;
@property (nullable, copy) NSDictionary *dictionary;
@end

#pragma clang assume_nonnull end
#endif
