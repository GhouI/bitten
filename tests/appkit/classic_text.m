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

        CHECK([[NSColor.redColor colorWithSystemEffect:3] alphaComponent] == 0.5);
        CHECK([[NSColor.controlAccentColor colorWithSystemEffect:1] isKindOfClass:NSColor.class]);
        CHECK([[[NSColor.whiteColor colorWithSystemEffect:1] colorUsingColorSpace:NSColorSpace.sRGBColorSpace] redComponent] < 1);
        puts("classic text: ok");
    }
    return 0;
}
