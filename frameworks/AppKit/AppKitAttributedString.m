/* What AppKit adds to strings: attributed strings by paragraph, measured and
 * drawn with options, and made into files. */
#import <AppKit/AppKit.h>

NSString *const NSAttachmentAttributeName = @"NSAttachment";
NSString *const NSCursorAttributeName = @"NSCursor";
NSString *const NSStrikethroughColorAttributeName = @"NSStrikethroughColor";
NSString *const NSStrokeWidthAttributeName = @"NSStrokeWidth";
NSString *const NSKernAttributeName = @"NSKern";
NSString *const NSDocumentTypeDocumentAttribute = @"DocumentType";
NSString *const NSRTFTextDocumentType = @"NSRTF";
NSString *const NSStringEncodingDetectionAllowLossyKey = @"NSStringEncodingDetectionAllowLossyKey";
NSString *const NSStringEncodingDetectionLikelyLanguageKey = @"NSStringEncodingDetectionLikelyLanguageKey";
NSString *const NSPlainTextDocumentType = @"NSPlainText";
NSString *const NSCharacterEncodingDocumentAttribute = @"CharacterEncoding";

@implementation NSAttributedString (BittenAttributedString)
- (NSArray *)paragraphs {
    NSMutableArray *all = [NSMutableArray array];
    NSString *text = self.string;
    for (NSUInteger at = 0; at < text.length;) {
        NSRange r = [text paragraphRangeForRange:NSMakeRange(at, 0)];
        [all addObject:[self attributedSubstringFromRange:r]];
        at = NSMaxRange(r);
    }
    return all;
}
- (NSRect)boundingRectWithSize:(NSSize)size options:(NSStringDrawingOptions)options {
    return [self boundingRectWithSize:size options:options context:nil];
}
- (void)drawWithRect:(NSRect)rect options:(NSStringDrawingOptions)options { [self drawInRect:rect]; }
- (void)drawWithRect:(NSRect)rect options:(NSStringDrawingOptions)options context:(id)context {
    [self drawInRect:rect];
}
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

@implementation NSString (BittenAttributedString)
- (NSRect)boundingRectWithSize:(NSSize)size options:(NSStringDrawingOptions)options attributes:(NSDictionary *)attrs {
    return [[[NSAttributedString alloc] initWithString:self attributes:attrs] boundingRectWithSize:size
                                                                                            options:options
                                                                                            context:nil];
}
- (void)drawWithRect:(NSRect)rect options:(NSStringDrawingOptions)options attributes:(NSDictionary *)attrs {
    [self drawInRect:rect withAttributes:attrs];
}
@end

@implementation NSMutableAttributedString (BittenAttributedString)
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
