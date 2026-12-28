/* NSTextView's commands and settings: paragraphs, the context menu, changes of
 * case, undo, and Writing Tools. */
#import <objc/message.h>
#import <objc/runtime.h>
#import "AppKitTextViewPrivate.h"

/* Writing Tools (an Apple Intelligence feature) is not offered here; the
 * settings are kept so they read back. Shared by text fields and views. */
static const char k_writing_allows, k_writing_behavior, k_writing_options, k_completion;
#define WRITING_TOOLS                                                                                         \
    -(BOOL)allowsWritingTools {                                                                               \
        NSNumber *n = objc_getAssociatedObject(self, &k_writing_allows);                                      \
        return n ? n.boolValue : YES;                                                                         \
    }                                                                                                         \
    -(void)setAllowsWritingTools : (BOOL)b {                                                                  \
        objc_setAssociatedObject(self, &k_writing_allows, @(b), OBJC_ASSOCIATION_RETAIN_NONATOMIC);           \
    }                                                                                                         \
    -(NSWritingToolsBehavior)writingToolsBehavior {                                                           \
        return [objc_getAssociatedObject(self, &k_writing_behavior) integerValue];                            \
    }                                                                                                         \
    -(void)setWritingToolsBehavior : (NSWritingToolsBehavior)b {                                              \
        objc_setAssociatedObject(self, &k_writing_behavior, @(b), OBJC_ASSOCIATION_RETAIN_NONATOMIC);         \
    }                                                                                                         \
    -(NSWritingToolsResultOptions)allowedWritingToolsResultOptions {                                          \
        return [objc_getAssociatedObject(self, &k_writing_options) unsignedIntegerValue];                     \
    }                                                                                                         \
    -(void)setAllowedWritingToolsResultOptions : (NSWritingToolsResultOptions)o {                             \
        objc_setAssociatedObject(self, &k_writing_options, @(o), OBJC_ASSOCIATION_RETAIN_NONATOMIC);          \
    }
@implementation NSTextField (BittenWritingTools)
WRITING_TOOLS
- (BOOL)isAutomaticTextCompletionEnabled { return [objc_getAssociatedObject(self, &k_completion) boolValue]; }
- (void)setAutomaticTextCompletionEnabled:(BOOL)b {
    objc_setAssociatedObject(self, &k_completion, @(b), OBJC_ASSOCIATION_RETAIN_NONATOMIC);
}
@end
/* The rest of NSText's and NSTextView's settings. Alignment, writing
 * direction and the default paragraph style shape the text (as a paragraph
 * style on the whole text and on what is typed next); the others are kept
 * and reported back. */
static const char k_tv_prediction;
@implementation NSTextView (BittenTextSettings)
- (NSInteger)inlinePredictionType { return [objc_getAssociatedObject(self, &k_tv_prediction) integerValue]; }
- (void)setInlinePredictionType:(NSInteger)t {
    objc_setAssociatedObject(self, &k_tv_prediction, @(t), OBJC_ASSOCIATION_RETAIN_NONATOMIC);
}
- (void)setMathExpressionCompletionType:(NSInteger)t {}
- (id)textContentStorage { return nil; } /* TextKit 1 only */
- (void)setSelectedRange:(NSRange)r affinity:(NSInteger)a stillSelecting:(BOOL)still { self.selectedRange = r; }
/* paragraph settings for part of the text */
- (void)_bn_paragraphs:(NSRange)r change:(void (^)(NSMutableParagraphStyle *))change {
    NSMutableAttributedString *storage = self.textStorage;
    if (NSMaxRange(r) > storage.length) return;
    if (!r.length) { /* an empty range sets what is typed there next */
        NSMutableDictionary *typing = [self.typingAttributes mutableCopy];
        NSMutableParagraphStyle *p = [(typing[NSParagraphStyleAttributeName] ?: NSParagraphStyle.defaultParagraphStyle) mutableCopy];
        change(p);
        typing[NSParagraphStyleAttributeName] = p;
        self.typingAttributes = typing;
        return;
    }
    NSRange whole = [storage.string paragraphRangeForRange:r];
    [storage enumerateAttribute:NSParagraphStyleAttributeName inRange:whole options:0
                     usingBlock:^(id value, NSRange sub, BOOL *stop) {
                         NSMutableParagraphStyle *p = [(value ?: NSParagraphStyle.defaultParagraphStyle) mutableCopy];
                         change(p);
                         [storage addAttribute:NSParagraphStyleAttributeName value:p range:sub];
                     }];
    self.needsDisplay = YES;
}
- (void)setAlignment:(NSTextAlignment)a range:(NSRange)r {
    [self _bn_paragraphs:r change:^(NSMutableParagraphStyle *p) { p.alignment = a; }];
}
- (void)setBaseWritingDirection:(NSWritingDirection)d range:(NSRange)r {
    [self _bn_paragraphs:r change:^(NSMutableParagraphStyle *p) { p.baseWritingDirection = d; }];
}
- (NSAttributedString *)attributedString { return [self.textStorage copy] ?: [[NSAttributedString alloc] init]; }
/* replaces text as typing would: asks first, then reports the change */
- (BOOL)performValidatedReplacementInRange:(NSRange)r withAttributedString:(NSAttributedString *)s {
    if (NSMaxRange(r) > self.textStorage.length) return NO;
    if (![self shouldChangeTextInRange:r replacementString:s.string]) return NO;
    [self.textStorage replaceCharactersInRange:r withAttributedString:s ?: [[NSAttributedString alloc] init]];
    self.selectedRange = NSMakeRange(r.location + s.length, 0);
    [self didChangeText];
    return YES;
}
- (void)showFindIndicatorForRange:(NSRange)r { [self scrollRangeToVisible:r]; }
- (void)breakUndoCoalescing {}
- (void)invalidateTextContainerOrigin {}
- (void)updateInsertionPointStateAndRestartTimer:(BOOL)restart { self.needsDisplay = YES; }
- (void)alignLeft:(id)sender { [self setAlignment:NSTextAlignmentLeft range:self.selectedRange]; }
- (void)alignRight:(id)sender { [self setAlignment:NSTextAlignmentRight range:self.selectedRange]; }
- (void)alignCenter:(id)sender { [self setAlignment:NSTextAlignmentCenter range:self.selectedRange]; }
- (void)alignJustified:(id)sender { [self setAlignment:NSTextAlignmentJustified range:self.selectedRange]; }
/* programmatic edits: no delegate check, as in AppKit */
- (void)replaceCharactersInRange:(NSRange)r withString:(NSString *)s {
    NSMutableAttributedString *storage = self.textStorage;
    if (NSMaxRange(r) > storage.length) return;
    [storage replaceCharactersInRange:r withAttributedString:[[NSAttributedString alloc] initWithString:s ?: @""
                                                                                            attributes:self.typingAttributes]];
    self.needsDisplay = YES;
}
- (void)delete:(id)sender {
    NSRange r = self.selectedRange;
    if (r.length && [self shouldChangeTextInRange:r replacementString:@""]) {
        [self.textStorage deleteCharactersInRange:r];
        self.selectedRange = NSMakeRange(r.location, 0);
        [self didChangeText];
    }
}
/* The context menu: the view's own menu if it has one, else AppKit's
 * standard text menu (Cut, Copy, Paste, and the case transformations),
 * which the delegate may change. */
+ (NSMenu *)defaultMenu {
    NSMenu *m = [[NSMenu alloc] initWithTitle:@"Text"];
    [m addItemWithTitle:@"Cut" action:@selector(cut:) keyEquivalent:@""];
    [m addItemWithTitle:@"Copy" action:@selector(copy:) keyEquivalent:@""];
    [m addItemWithTitle:@"Paste" action:@selector(paste:) keyEquivalent:@""];
    [m addItem:[NSMenuItem separatorItem]];
    NSMenuItem *transform = [m addItemWithTitle:@"Transformations" action:NULL keyEquivalent:@""];
    NSMenu *sub = [[NSMenu alloc] initWithTitle:@"Transformations"];
    [sub addItemWithTitle:@"Make Upper Case" action:@selector(uppercaseWord:) keyEquivalent:@""];
    [sub addItemWithTitle:@"Make Lower Case" action:@selector(lowercaseWord:) keyEquivalent:@""];
    [sub addItemWithTitle:@"Capitalize" action:@selector(capitalizeWord:) keyEquivalent:@""];
    transform.submenu = sub;
    return m;
}
- (NSMenu *)menuForEvent:(NSEvent *)event {
    if (self.menu) return self.menu;
    if (!_selectable) return nil;
    NSMenu *m = [[self class] defaultMenu];
    m.autoenablesItems = NO;
    BOOL hasText = [[NSPasteboard generalPasteboard] stringForType:NSPasteboardTypeString].length > 0;
    for (NSMenuItem *item in m.itemArray) {
        item.target = self;
        if (item.action == @selector(cut:)) item.enabled = _editable && _selected.length > 0;
        else if (item.action == @selector(copy:)) item.enabled = _selected.length > 0;
        else if (item.action == @selector(paste:)) item.enabled = _editable && hasText;
        for (NSMenuItem *subItem in item.submenu.itemArray) {
            subItem.target = self;
            subItem.enabled = _editable && _selected.length > 0;
        }
        if (item.submenu) item.submenu.autoenablesItems = NO;
    }
    id d = self.delegate;
    if ([d respondsToSelector:@selector(textView:menu:forEvent:atIndex:)]) {
        NSUInteger at = [self characterIndexForInsertionAtPoint:[self.window convertPointToScreen:event.locationInWindow]];
        m = ((NSMenu * (*)(id, SEL, NSTextView *, NSMenu *, NSEvent *, NSUInteger))objc_msgSend)(
            d, @selector(textView:menu:forEvent:atIndex:), self, m, event, at);
    }
    return m;
}
/* Case changes of the selection (the word at the insertion point when none). */
- (void)_bn_transformSelection:(NSString * (^)(NSString *))change {
    NSRange r = _selected;
    if (!r.length) {
        NSUInteger lo = [self _bn_wordLeftFrom:_selected.location], hi = [self _bn_wordRightFrom:lo];
        r = NSMakeRange(lo, hi - lo);
    }
    if (!r.length || !_editable) return;
    NSString *s = change([_storage.string substringWithRange:r]);
    [self _bn_replace:r with:s];
    self.selectedRange = NSMakeRange(r.location, s.length);
}
- (void)uppercaseWord:(id)sender { [self _bn_transformSelection:^(NSString *s) { return s.uppercaseString; }]; }
- (void)lowercaseWord:(id)sender { [self _bn_transformSelection:^(NSString *s) { return s.lowercaseString; }]; }
- (void)capitalizeWord:(id)sender { [self _bn_transformSelection:^(NSString *s) { return s.capitalizedString; }]; }

- (id)_bn_undoManager {
    return [self respondsToSelector:@selector(undoManager)] ? ((id (*)(id, SEL))objc_msgSend)(self, @selector(undoManager)) : nil;
}
- (void)undo:(id)sender { ((void (*)(id, SEL))objc_msgSend)(self._bn_undoManager, @selector(undo)); }
- (void)redo:(id)sender { ((void (*)(id, SEL))objc_msgSend)(self._bn_undoManager, @selector(redo)); }
- (void)setFont:(NSFont *)font range:(NSRange)r {
    if (font && NSMaxRange(r) <= self.textStorage.length) [self.textStorage addAttribute:NSFontAttributeName value:font range:r];
    self.needsDisplay = YES;
}
- (void)setTextColor:(NSColor *)color range:(NSRange)r {
    if (NSMaxRange(r) > self.textStorage.length) return;
    if (color) [self.textStorage addAttribute:NSForegroundColorAttributeName value:color range:r];
    else [self.textStorage removeAttribute:NSForegroundColorAttributeName range:r];
    self.needsDisplay = YES;
}
#define TOGGLE(action, get, set) -(void)action:(id)sender { [self set:![self get]]; }
TOGGLE(toggleContinuousSpellChecking, isContinuousSpellCheckingEnabled, setContinuousSpellCheckingEnabled)
TOGGLE(toggleGrammarChecking, isGrammarCheckingEnabled, setGrammarCheckingEnabled)
TOGGLE(toggleSmartInsertDelete, smartInsertDeleteEnabled, setSmartInsertDeleteEnabled)
TOGGLE(toggleAutomaticDashSubstitution, isAutomaticDashSubstitutionEnabled, setAutomaticDashSubstitutionEnabled)
TOGGLE(toggleAutomaticQuoteSubstitution, isAutomaticQuoteSubstitutionEnabled, setAutomaticQuoteSubstitutionEnabled)
TOGGLE(toggleAutomaticTextReplacement, isAutomaticTextReplacementEnabled, setAutomaticTextReplacementEnabled)
TOGGLE(toggleAutomaticSpellingCorrection, isAutomaticSpellingCorrectionEnabled, setAutomaticSpellingCorrectionEnabled)
TOGGLE(toggleAutomaticLinkDetection, isAutomaticLinkDetectionEnabled, setAutomaticLinkDetectionEnabled)
- (void)insertTabIgnoringFieldEditor:(id)sender { [self insertText:@"\t"]; }
- (void)makeTextWritingDirectionNatural:(id)sender { [self setBaseWritingDirection:-1]; }
- (void)makeTextWritingDirectionLeftToRight:(id)sender { [self setBaseWritingDirection:0]; }
- (void)makeTextWritingDirectionRightToLeft:(id)sender { [self setBaseWritingDirection:1]; }
/* Nothing here checks text. */
- (void)checkTextInDocument:(id)sender {}
- (void)checkTextInSelection:(id)sender {}
- (void)orderFrontSubstitutionsPanel:(id)sender {}
@end

@implementation NSTextView (BittenWritingTools)
WRITING_TOOLS
- (BOOL)usesAdaptiveColorMappingForDarkAppearance {
    return [objc_getAssociatedObject(self, @selector(usesAdaptiveColorMappingForDarkAppearance)) boolValue];
}
- (void)setUsesAdaptiveColorMappingForDarkAppearance:(BOOL)b {
    objc_setAssociatedObject(self, @selector(usesAdaptiveColorMappingForDarkAppearance), @(b), OBJC_ASSOCIATION_RETAIN_NONATOMIC);
}
@end
