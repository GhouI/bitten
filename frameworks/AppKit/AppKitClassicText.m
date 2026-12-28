/* More of what wxWidgets programs send (AppKitClassic.m has the first part):
 * a text view's Edit menu actions, colours under a system effect, attributed
 * strings as files, and starting other applications. */
#import <AppKit/AppKit.h>
#import <objc/runtime.h>

@interface NSTextView (BittenElsewhere)
- (BOOL)isContinuousSpellCheckingEnabled;
- (void)setContinuousSpellCheckingEnabled:(BOOL)b;
- (BOOL)isGrammarCheckingEnabled;
- (void)setGrammarCheckingEnabled:(BOOL)b;
- (BOOL)smartInsertDeleteEnabled;
- (void)setSmartInsertDeleteEnabled:(BOOL)b;
- (BOOL)isAutomaticDashSubstitutionEnabled;
- (BOOL)isAutomaticQuoteSubstitutionEnabled;
- (BOOL)isAutomaticTextReplacementEnabled;
- (BOOL)isAutomaticSpellingCorrectionEnabled;
- (BOOL)isAutomaticLinkDetectionEnabled;
- (void)setBaseWritingDirection:(NSInteger)d;
@end

@interface NSFontPanel : NSPanel
- (void)setPanelFont:(NSFont *)font isMultiple:(BOOL)multiple;
@end
@interface NSDatePicker : NSControl
@end

/* ---- colours ---- */

@implementation NSColor (BittenSystemEffect)
/* Effects: 0 none, 1 pressed, 2 deeply pressed, 3 disabled, 4 the pointer
 * is over it. */
- (NSColor *)colorWithSystemEffect:(NSInteger)effect {
    switch (effect) {
    case 1: return [self blendedColorWithFraction:0.15 ofColor:NSColor.blackColor] ?: self;
    case 2: return [self blendedColorWithFraction:0.25 ofColor:NSColor.blackColor] ?: self;
    case 3: return [self colorWithAlphaComponent:self.alphaComponent * 0.5];
    case 4: return [self blendedColorWithFraction:0.08 ofColor:NSColor.blackColor] ?: self;
    default: return self;
    }
}
@end

/* ---- text views ---- */

@implementation NSTextView (BittenEditMenu)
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
- (void)insertNewlineIgnoringFieldEditor:(id)sender { [self insertText:@"\n"]; }
- (void)makeTextWritingDirectionNatural:(id)sender { [self setBaseWritingDirection:-1]; }
- (void)makeTextWritingDirectionLeftToRight:(id)sender { [self setBaseWritingDirection:0]; }
- (void)makeTextWritingDirectionRightToLeft:(id)sender { [self setBaseWritingDirection:1]; }
/* Nothing here checks text. */
- (void)checkTextInDocument:(id)sender {}
- (void)checkTextInSelection:(id)sender {}
- (void)orderFrontSubstitutionsPanel:(id)sender {}
@end

/* ---- attributed strings ---- */

@implementation NSMutableAttributedString (BittenParagraphs)
- (void)_bn_paragraphs:(NSRange)range change:(void (^)(NSMutableParagraphStyle *))change {
    NSRange whole = [self.string paragraphRangeForRange:range];
    NSMutableArray *styles = [NSMutableArray array], *ranges = [NSMutableArray array];
    [self enumerateAttribute:NSParagraphStyleAttributeName inRange:whole options:0 usingBlock:^(id value, NSRange sub, BOOL *stop) {
        NSMutableParagraphStyle *p = [(value ?: NSParagraphStyle.defaultParagraphStyle) mutableCopy];
        change(p);
        [styles addObject:p];
        [ranges addObject:[NSValue valueWithRange:sub]];
    }];
    for (NSUInteger i = 0; i < styles.count; i++) [self addAttribute:NSParagraphStyleAttributeName value:styles[i] range:[ranges[i] rangeValue]];
}
- (void)setAlignment:(NSTextAlignment)alignment range:(NSRange)range {
    [self _bn_paragraphs:range change:^(NSMutableParagraphStyle *p) { p.alignment = alignment; }];
}
- (void)setBaseWritingDirection:(NSInteger)direction range:(NSRange)range {
    [self _bn_paragraphs:range change:^(NSMutableParagraphStyle *p) { p.baseWritingDirection = direction; }];
}
@end

/* ---- attributed strings as files ---- */

extern NSString *const NSDocumentTypeDocumentAttribute;
NSString *const NSPlainTextDocumentType = @"NSPlainText";
NSString *const NSCharacterEncodingDocumentAttribute = @"CharacterEncoding";

@implementation NSAttributedString (BittenFiles)
/* Plain text is the one format written here. */
- (NSData *)dataFromRange:(NSRange)range documentAttributes:(NSDictionary *)attributes error:(NSError **)error {
    NSString *type = attributes[NSDocumentTypeDocumentAttribute];
    if (type && ![type isEqualToString:NSPlainTextDocumentType]) {
        if (error) *error = [NSError errorWithDomain:NSCocoaErrorDomain code:66062 /* unsupported format */ userInfo:nil];
        return nil;
    }
    NSNumber *encoding = attributes[NSCharacterEncodingDocumentAttribute];
    return [[self.string substringWithRange:range] dataUsingEncoding:encoding ? encoding.unsignedIntegerValue : NSUTF8StringEncoding];
}
@end

/* ---- windows, panels, applications ---- */

@implementation NSWindow (BittenToolbarMenu)
- (void)runToolbarCustomizationPalette:(id)sender { [self.toolbar runCustomizationPalette:sender]; }
@end

@implementation NSOpenPanel (BittenAccessory)
- (void)setAccessoryViewDisclosed:(BOOL)flag { objc_setAssociatedObject(self, @selector(isAccessoryViewDisclosed), @(flag), OBJC_ASSOCIATION_RETAIN_NONATOMIC); }
- (BOOL)isAccessoryViewDisclosed { return [objc_getAssociatedObject(self, @selector(isAccessoryViewDisclosed)) boolValue]; }
@end

@implementation NSFontPanel (BittenAttributes)
- (void)setSelectedAttributes:(NSDictionary *)attributes isMultiple:(BOOL)multiple {
    NSFont *font = attributes[NSFontAttributeName];
    if (font) [self setPanelFont:font isMultiple:multiple];
}
@end
@implementation NSFontManager (BittenAttributes)
- (void)setSelectedAttributes:(NSDictionary *)attributes isMultiple:(BOOL)multiple {}
- (NSDictionary *)convertAttributes:(NSDictionary *)attributes {
    NSFont *font = attributes[NSFontAttributeName];
    if (!font) return attributes;
    NSMutableDictionary *converted = [attributes mutableCopy];
    converted[NSFontAttributeName] = [self convertFont:font];
    return converted;
}
@end

@implementation NSDatePicker (BittenCalendar)
- (void)setPresentsCalendarOverlay:(BOOL)flag {}
- (BOOL)presentsCalendarOverlay { return NO; }
@end

@implementation NSWorkspace (BittenLaunch)
/* What was started is not known here, so success has no application either. */
- (NSRunningApplication *)launchApplicationAtURL:(NSURL *)url options:(NSUInteger)options configuration:(NSDictionary *)configuration
                                           error:(NSError **)error {
    if (![self openFile:url.path] && error)
        *error = [NSError errorWithDomain:NSCocoaErrorDomain code:256 userInfo:url ? @{NSURLErrorKey : url} : nil];
    return nil;
}
@end
