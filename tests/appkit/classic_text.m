/* A text view's Edit menu actions, plain text from attributed strings and
 * colours under system effects. */
#import <AppKit/AppKit.h>
#include <stdio.h>
#define CHECK(...) do { if (!(__VA_ARGS__)) { printf("FAIL %s:%d: %s\n", __FILE__, __LINE__, #__VA_ARGS__); return 1; } } while (0)
extern NSString *const NSPlainTextDocumentType, *const NSDocumentTypeDocumentAttribute;
@interface NSObject (Calls)
- (NSColor *)colorWithSystemEffect:(NSInteger)effect;
- (NSData *)dataFromRange:(NSRange)range documentAttributes:(NSDictionary *)attributes error:(NSError **)error;
- (void)toggleAutomaticDashSubstitution:(id)sender;
- (BOOL)isAutomaticDashSubstitutionEnabled;
- (void)insertTabIgnoringFieldEditor:(id)sender;
- (void)setAlignment:(NSTextAlignment)alignment range:(NSRange)range;
- (BOOL)sendsWholeSearchString;
- (void)setSendsWholeSearchString:(BOOL)b;
@end

int main(void) {
    @autoreleasepool {
        [NSApplication sharedApplication];
        NSTextView *view = [[NSTextView alloc] initWithFrame:NSMakeRect(0, 0, 200, 100)];
        BOOL dashes = [view isAutomaticDashSubstitutionEnabled];
        [view toggleAutomaticDashSubstitution:nil];
        CHECK([view isAutomaticDashSubstitutionEnabled] == !dashes);
        [view insertTabIgnoringFieldEditor:nil];
        CHECK([view.string isEqual:@"\t"]);

        NSAttributedString *text = [[NSAttributedString alloc] initWithString:@"one two"];
        NSData *data = [text dataFromRange:NSMakeRange(4, 3) documentAttributes:@{NSDocumentTypeDocumentAttribute : NSPlainTextDocumentType} error:NULL];
        CHECK([data isEqual:[@"two" dataUsingEncoding:NSUTF8StringEncoding]]);
        NSError *error = nil;
        CHECK(![text dataFromRange:NSMakeRange(0, 3) documentAttributes:@{NSDocumentTypeDocumentAttribute : @"NSRTF"} error:&error] && error);

        NSMutableAttributedString *lines = [[NSMutableAttributedString alloc] initWithString:@"one\ntwo\n"];
        [lines setAlignment:NSTextAlignmentCenter range:NSMakeRange(5, 1)];
        CHECK(![lines attribute:NSParagraphStyleAttributeName atIndex:0 effectiveRange:NULL]);
        CHECK([[lines attribute:NSParagraphStyleAttributeName atIndex:4 effectiveRange:NULL] alignment] == NSTextAlignmentCenter);

        CHECK([[NSColor.redColor colorWithSystemEffect:3] alphaComponent] == 0.5);
        CHECK([[NSColor.controlAccentColor colorWithSystemEffect:1] isKindOfClass:NSColor.class]);
        CHECK([[[NSColor.whiteColor colorWithSystemEffect:1] colorUsingColorSpace:NSColorSpace.sRGBColorSpace] redComponent] < 1);
        NSSearchField *search = [[NSSearchField alloc] initWithFrame:NSMakeRect(0, 0, 100, 22)];
        CHECK([search.cell isKindOfClass:NSSearchFieldCell.class]);
        [search.cell setSendsWholeSearchString:YES];
        CHECK([search sendsWholeSearchString]);
        search.stringValue = @"word";
        CHECK([[search.cell stringValue] isEqual:@"word"]);
        puts("classic text: ok");
    }
    return 0;
}
