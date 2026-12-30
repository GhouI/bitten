/* Data promised on a pasteboard and made when it is read, and the classes a
 * pasteboard's items are read as. */
#import <AppKit/AppKit.h>
#include <stdio.h>
#include <stdlib.h>

#define CHECK(...) do { if (!(__VA_ARGS__)) { printf("FAIL %s:%d: %s\n", __FILE__, __LINE__, #__VA_ARGS__); exit(1); } } while (0)

@interface Giver : NSObject <NSPasteboardItemDataProvider> {
  @public
    int asked, finished;
}
@end
@implementation Giver
- (void)pasteboard:(NSPasteboard *)board item:(NSPasteboardItem *)item provideDataForType:(NSString *)type {
    asked++;
    [item setString:[@"made " stringByAppendingString:type] forType:type];
}
- (void)pasteboardFinishedWithDataProvider:(NSPasteboard *)board { finished++; }
@end

@interface Owner : NSObject <NSPasteboardTypeOwner> {
  @public
    int asked, changed;
}
@end
@implementation Owner
- (void)pasteboard:(NSPasteboard *)board provideDataForType:(NSString *)type {
    asked++;
    [board setString:@"owned" forType:type];
}
- (void)pasteboardChangedOwner:(NSPasteboard *)board { changed++; }
@end

/* A program's own class, made from a type of its own. */
@interface Card : NSObject <NSPasteboardReading, NSPasteboardWriting>
@property NSDictionary *fields;
@end
@implementation Card
+ (NSArray *)readableTypesForPasteboard:(NSPasteboard *)board { return @[@"org.bitten.card"]; }
+ (NSPasteboardReadingOptions)readingOptionsForType:(NSString *)type pasteboard:(NSPasteboard *)board { return NSPasteboardReadingAsPropertyList; }
- (id)initWithPasteboardPropertyList:(id)list ofType:(NSString *)type {
    if ((self = [super init])) _fields = list;
    return self;
}
- (NSArray *)writableTypesForPasteboard:(NSPasteboard *)board { return @[@"org.bitten.card"]; }
- (id)pasteboardPropertyListForType:(NSString *)type { return _fields; }
@end

int main(void) {
    @autoreleasepool {
        NSPasteboard *board = [NSPasteboard pasteboardWithUniqueName];
        Giver *giver = [Giver new];
        NSPasteboardItem *item = [NSPasteboardItem new];
        CHECK([item setDataProvider:giver forTypes:@[@"a", @"b"]]);
        CHECK([item.types isEqual:@[@"a", @"b"]]);
        NSInteger count = [board clearContents];
        CHECK([board writeObjects:@[item]] && board.changeCount == count);
        CHECK([board.types isEqual:@[@"a", @"b"]] && !giver->asked);
        CHECK([[board stringForType:@"b"] isEqual:@"made b"] && [[board stringForType:@"b"] isEqual:@"made b"] && giver->asked == 1);
        CHECK(!giver->finished);
        [board clearContents];
        CHECK(giver->finished == 1 && giver->asked == 1);

        Owner *owner = [Owner new];
        count = board.changeCount;
        CHECK([board declareTypes:@[@"x", @"y"] owner:owner] == count + 1);
        CHECK([[board availableTypeFromArray:@[@"z", @"y"]] isEqual:@"y"] && !owner->asked);
        CHECK([[board stringForType:@"y"] isEqual:@"owned"] && owner->asked == 1 && board.changeCount == count + 1);
        [board declareTypes:@[@"x"] owner:nil];
        CHECK(owner->changed == 1 && [board.types isEqual:@[@"x"]] && ![board stringForType:@"x"]);

        Card *card = [Card new];
        card.fields = @{@"name": @"Ada"};
        NSURL *web = [NSURL URLWithString:@"https://example.org/a.png"], *file = [NSURL fileURLWithPath:@"/tmp/a.png"];
        [board clearContents];
        CHECK([board writeObjects:@[card, web, file, @"text"]]);
        NSArray *got = [board readObjectsForClasses:@[Card.class, NSURL.class] options:nil];
        CHECK(got.count == 3 && [((Card *)got[0]).fields isEqual:card.fields] && [got[1] isEqual:web] && [got[2] isEqual:file]);
        got = [board readObjectsForClasses:@[NSURL.class] options:@{NSPasteboardURLReadingFileURLsOnlyKey: @YES}];
        CHECK([got isEqual:@[file]]);
        CHECK([[board readObjectsForClasses:@[NSURL.class] options:@{NSPasteboardURLReadingContentsConformToTypesKey: @[@"public.image"]}] containsObject:file]);
        CHECK(![board canReadObjectForClasses:@[NSURL.class] options:@{NSPasteboardURLReadingContentsConformToTypesKey: @[@"public.movie"]}]);
        CHECK([board readObjectsForClasses:@[Card.class, NSPasteboardItem.class] options:nil].count == 4);

        NSImage *image = [NSImage imageWithSize:NSMakeSize(6, 4) flipped:NO drawingHandler:^BOOL(NSRect r) {
            [NSColor.redColor set];
            NSRectFill(r);
            return YES;
        }];
        [board clearContents];
        CHECK([board writeObjects:@[image]]);
        got = [board readObjectsForClasses:@[NSImage.class] options:nil];
        CHECK(got.count == 1 && NSEqualSizes([got[0] size], NSMakeSize(6, 4)));
    }
    puts("pasteboard_promises ok");
    return 0;
}
