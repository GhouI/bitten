// Attributed strings from Markdown with their blocks as objects, and people's
// names from Objective-C.
#import <Foundation/Foundation.h>
#include <stdio.h>

static int failures;
#define CHECK(...) do { if (!(__VA_ARGS__)) { printf("FAIL %s:%d: %s\n", __FILE__, __LINE__, #__VA_ARGS__); failures++; } } while (0)
#define SAME(a, ...) do { id a_ = (a), b_ = (__VA_ARGS__); if (a_ != b_ && ![a_ isEqual:b_]) { \
    printf("FAIL %s:%d: %s is %s\n", __FILE__, __LINE__, #a, [a_ description].UTF8String); failures++; } } while (0)
#define RAISES(expected, ...) do { NSString *got = nil; @try { (void)(__VA_ARGS__); } @catch (NSException *e) { got = e.name; } SAME(got, expected); } while (0)


@interface NSPersonNameComponentsFormatter : NSFormatter
@property NSInteger style;
@property (getter=isPhonetic) BOOL phonetic;
+ (NSString *)localizedStringFromPersonNameComponents:(NSPersonNameComponents *)c style:(NSInteger)style options:(NSUInteger)options;
- (NSString *)stringFromPersonNameComponents:(NSPersonNameComponents *)c;
- (NSAttributedString *)annotatedStringFromPersonNameComponents:(NSPersonNameComponents *)c;
- (NSPersonNameComponents *)personNameComponentsFromString:(NSString *)s;
@end

static NSString *blocks(NSAttributedString *s) {
    NSMutableArray *out = [NSMutableArray array];
    [s enumerateAttribute:NSPresentationIntentAttributeName inRange:NSMakeRange(0, s.length) options:0
               usingBlock:^(NSPresentationIntent *i, NSRange r, BOOL *stop) {
                   NSMutableString *text = [[s.string substringWithRange:r] mutableCopy];
                   for (; i; i = i.parentIntent) [text appendFormat:@"<%ld", (long)i.intentKind];
                   [out addObject:text];
               }];
    return [out componentsJoinedByString:@"|"];
}

int main(void) {
    @autoreleasepool {
        NSError *e = nil;
        NSURL *base = [NSURL URLWithString:@"https://example.com/notes/"];
        NSAttributedString *s = [[NSAttributedString alloc]
            initWithMarkdownString:@"## News\n\nSome **bold** and [a link](more.html).\n\n- one\n- two" options:nil baseURL:base error:&e];
        SAME(s.string, @"NewsSome bold and a link.onetwo");
        SAME(blocks(s), @"News<1|Some bold and a link.<0|one<0<4<3|two<0<4<3");
        NSPresentationIntent *i = [s attribute:NSPresentationIntentAttributeName atIndex:0 effectiveRange:NULL];
        CHECK([i isKindOfClass:[NSPresentationIntent class]] && i.headerLevel == 2 && i.ordinal == 0 && !i.parentIntent);
        i = [s attribute:NSPresentationIntentAttributeName atIndex:s.length - 1 effectiveRange:NULL];
        CHECK(i.parentIntent.ordinal == 2 && i.indentationLevel == 1);
        NSNumber *bold = [s attribute:NSInlinePresentationIntentAttributeName atIndex:9 effectiveRange:NULL];
        SAME(bold, @(NSInlinePresentationIntentStronglyEmphasized));
        SAME([s attribute:NSLinkAttributeName atIndex:19 effectiveRange:NULL], [NSURL URLWithString:@"https://example.com/notes/more.html"]);

        NSAttributedStringMarkdownParsingOptions *o = [NSAttributedStringMarkdownParsingOptions new];
        o.interpretedSyntax = NSAttributedStringMarkdownInterpretedSyntaxInlineOnlyPreservingWhitespace;
        o.languageCode = @"en";
        s = [[NSMutableAttributedString alloc] initWithMarkdownString:@"# a\n *b*" options:o baseURL:nil error:&e];
        SAME(s.string, @"# a\n b");
        CHECK([s isKindOfClass:[NSMutableAttributedString class]]);
        SAME([s attribute:NSPresentationIntentAttributeName atIndex:0 effectiveRange:NULL], nil);
        SAME([s attribute:NSLanguageIdentifierAttributeName atIndex:0 effectiveRange:NULL], @"en");
        e = nil;
        SAME([[NSAttributedString alloc] initWithMarkdown:[NSData dataWithBytes:"\xff\xfe\xfd" length:3] options:nil baseURL:nil error:&e], nil);
        CHECK(e.code == NSFileReadInapplicableStringEncodingError);
        e = nil;
        SAME([[NSAttributedString alloc] initWithContentsOfMarkdownFileAtURL:[NSURL fileURLWithPath:@"/no/such.md"] options:nil baseURL:nil error:&e], nil);
        CHECK(e.code == NSFileReadNoSuchFileError);

        s = [[NSAttributedString alloc] initWithMarkdownString:@"| A | B |\n|---|--:|\n| 1 | 2\\|3 |" options:nil baseURL:nil error:&e];
        SAME(s.string, @"AB12|3");
        i = [s attribute:NSPresentationIntentAttributeName atIndex:3 effectiveRange:NULL];
        CHECK(i.intentKind == NSPresentationIntentKindTableCell && i.column == 1);
        CHECK(i.parentIntent.intentKind == NSPresentationIntentKindTableRow && i.parentIntent.row == 1);
        NSPresentationIntent *table = i.parentIntent.parentIntent;
        CHECK(table.columnCount == 2);
        SAME(table.columnAlignments, @[ @(NSPresentationIntentTableColumnAlignmentLeft), @(NSPresentationIntentTableColumnAlignmentRight) ]);
        NSData *data = [NSKeyedArchiver archivedDataWithRootObject:i requiringSecureCoding:YES error:NULL];
        SAME([NSKeyedUnarchiver unarchivedObjectOfClass:[NSPresentationIntent class] fromData:data error:NULL], i);
        NSPresentationIntent *a = [NSPresentationIntent codeBlockIntentWithIdentity:1 languageHint:@"c" nestedInsideIntent:nil];
        NSPresentationIntent *b = [NSPresentationIntent codeBlockIntentWithIdentity:2 languageHint:@"c" nestedInsideIntent:nil];
        CHECK([a isEquivalentToPresentationIntent:b] && ![a isEqual:b]);

        // names
        NSPersonNameComponents *n = [NSPersonNameComponents new];
        n.namePrefix = @"Dr.";
        n.givenName = @"Ada";
        n.middleName = @"King";
        n.familyName = @"Lovelace";
        NSPersonNameComponentsFormatter *f = [NSPersonNameComponentsFormatter new];
        SAME([f stringFromPersonNameComponents:n], @"Ada Lovelace");
        f.style = 3;
        SAME([f stringFromPersonNameComponents:n], @"Dr. Ada King Lovelace");
        f.style = 4;
        SAME([f stringFromPersonNameComponents:n], @"AL");
        SAME([NSPersonNameComponentsFormatter localizedStringFromPersonNameComponents:n style:1 options:0], @"Ada");
        n.phoneticRepresentation = [NSPersonNameComponents new];
        n.phoneticRepresentation.givenName = @"Ay-da";
        CHECK(!f.isPhonetic);
        SAME([NSPersonNameComponentsFormatter localizedStringFromPersonNameComponents:n style:0 options:1 << 1], @"Ay-da");
        f.style = 0;
        NSAttributedString *marked = [f annotatedStringFromPersonNameComponents:n];
        SAME(marked.string, @"Ada Lovelace");
        NSRange r;
        SAME([marked attribute:NSPersonNameComponentKey atIndex:6 effectiveRange:&r], NSPersonNameComponentFamilyName);
        CHECK(r.location == 4 && r.length == 8);
        SAME([marked attribute:NSPersonNameComponentKey atIndex:3 effectiveRange:NULL], NSPersonNameComponentDelimiter);
        NSPersonNameComponents *read = [f personNameComponentsFromString:@"Grace Brewster Hopper"];
        CHECK([read isKindOfClass:[NSPersonNameComponents class]]);
        SAME(read.familyName, @"Hopper");
        SAME(read.middleName, @"Brewster");
        SAME([n copy], n);
        data = [NSKeyedArchiver archivedDataWithRootObject:n requiringSecureCoding:YES error:NULL];
        SAME([NSKeyedUnarchiver unarchivedObjectOfClass:[NSPersonNameComponents class] fromData:data error:NULL], n);
        if (!failures) printf("markdown_names ok\n");
    }
    return failures != 0;
}
