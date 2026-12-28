// What Qt's and VLC's interfaces ask of AppKit: colours that outlive their
// getter, outline views expanded from -reloadData, combo boxes, alerts of
// the older kind, print calls without a printer.
#import <AppKit/AppKit.h>
#import <objc/runtime.h>
#include <stdio.h>
#include <stdlib.h>

#define CHECK(c) do { if (!(c)) { printf("FAIL %s:%d: %s\n", __FILE__, __LINE__, #c); exit(1); } } while (0)

@interface NSColor (Toolkit)
- (NSInteger)type;
@end
@interface NSScreen (Toolkit)
- (NSInteger)depth;
@end
@interface NSOutlineView (Toolkit)
@property (weak) id dataSource, delegate;
@property (readonly) NSInteger numberOfRows;
- (void)reloadData;
- (void)expandItem:(id)i;
- (void)expandItem:(id)i expandChildren:(BOOL)c;
- (void)collapseItem:(id)i;
- (NSInteger)rowForItem:(id)i;
- (BOOL)isItemExpanded:(id)i;
- (void)setDropItem:(id)i dropChildIndex:(NSInteger)n;
@end
@interface NSAlert (Toolkit)
+ (NSAlert *)alertWithMessageText:(NSString *)m defaultButton:(NSString *)a alternateButton:(NSString *)b
                      otherButton:(NSString *)c informativeTextWithFormat:(NSString *)f, ...;
@end
@interface NSBezierPath (Toolkit)
- (void)appendBezierPathWithPoints:(NSPoint *)p count:(NSInteger)n;
@end
typedef struct { double top, left, bottom, right; } PMRect;
int PMCreatePageFormat(void **f), PMSetOrientation(void *f, uint16_t o, Boolean lock), PMGetAdjustedPageRect(void *f, PMRect *r);
int PMCreateSession(void **s), PMSessionBeginCGDocumentNoDialog(void *s, void *p, void *f), PMRelease(void *o);
int PMServerCreatePrinterList(void *server, CFArrayRef *list);

// Expands its first item each time it reloads, as PXSourceList does.
@interface Reloader : NSOutlineView
@property int reloads;
@end
@implementation Reloader
- (void)reloadData {
    CHECK(++self.reloads < 10);
    [super reloadData];
    [self expandItem:@"group"];
}
@end
@interface Tree : NSObject
@property int willExpand;
@end
@implementation Tree
- (NSInteger)outlineView:(NSOutlineView *)v numberOfChildrenOfItem:(id)i { return !i || [i isEqual:@"group"] ? 2 : 0; }
- (id)outlineView:(NSOutlineView *)v child:(NSInteger)n ofItem:(id)i {
    return i ? (n ? @"b" : @"a") : (n ? @"leaf" : @"group");
}
- (BOOL)outlineView:(NSOutlineView *)v isItemExpandable:(id)i { return [i isEqual:@"group"]; }
- (BOOL)outlineView:(NSOutlineView *)v shouldExpandItem:(id)i { self.willExpand++; return YES; }
@end

int main(void) {
    @autoreleasepool {
        [NSApplication sharedApplication];
        __weak NSColor *text, *red;
        @autoreleasepool {
            text = [NSColor controlTextColor];
            red = [NSColor redColor];
        }
        CHECK(text && text == [NSColor controlTextColor] && red == [NSColor redColor]);
        CHECK(text.type == 2 && red.type == 0);
        CHECK([[NSScreen mainScreen] depth] != 0);

        Tree *tree = [Tree new];
        Reloader *o = [[Reloader alloc] initWithFrame:NSMakeRect(0, 0, 200, 200)];
        o.dataSource = (id)tree;
        o.delegate = (id)tree;
        [o reloadData];
        CHECK([o isItemExpanded:@"group"] && o.numberOfRows == 4 && [o rowForItem:@"leaf"] == 3 && tree.willExpand == 1);
        [o expandItem:@"leaf"];
        CHECK(![o isItemExpanded:@"leaf"]);
        [o collapseItem:@"group"];
        CHECK(o.numberOfRows == 2);
        [o expandItem:nil expandChildren:YES];
        CHECK(o.numberOfRows == 4);
        [o setDropItem:@"group" dropChildIndex:-1];

        id combo = [[NSClassFromString(@"NSComboBox") alloc] initWithFrame:NSMakeRect(0, 0, 120, 24)];
        [combo performSelector:NSSelectorFromString(@"addItemsWithObjectValues:") withObject:(@[ @"one", @"two" ])];
        CHECK([[combo valueForKey:@"numberOfItems"] integerValue] == 2);

        NSAlert *alert = [NSAlert alertWithMessageText:@"m" defaultButton:nil alternateButton:@"No" otherButton:nil
                             informativeTextWithFormat:@"%d%%", 5];
        CHECK([alert.informativeText isEqual:@"5%"] && alert.buttons.count == 2);
        CHECK(alert.buttons[0].tag == 1 && [alert.buttons[0].title isEqual:@"OK"] && alert.buttons[1].tag == 0);
        alert.buttons[1].hidden = YES;
        [alert layout];
        CHECK(alert.buttons[0].superview && !alert.buttons[1].superview);

        NSBezierPath *path = [NSBezierPath bezierPath];
        NSPoint points[] = {{0, 0}, {10, 0}, {10, 20}};
        [path appendBezierPathWithPoints:points count:3];
        CHECK(NSEqualRects(path.bounds, NSMakeRect(0, 0, 10, 20)));

        void *format = NULL, *session = NULL;
        PMRect upright, turned;
        CHECK(PMCreatePageFormat(&format) == 0 && PMGetAdjustedPageRect(format, &upright) == 0);
        CHECK(upright.bottom > upright.right && PMSetOrientation(format, 2, false) == 0);
        CHECK(PMGetAdjustedPageRect(format, &turned) == 0 && turned.right == upright.bottom);
        CHECK(PMCreateSession(&session) == 0 && PMSessionBeginCGDocumentNoDialog(session, NULL, format) != 0);
        CFArrayRef printers = NULL;
        CHECK(PMServerCreatePrinterList(NULL, &printers) == 0 && CFArrayGetCount(printers) == 0);
        CFRelease(printers);
        PMRelease(format);
        PMRelease(session);
        puts("appkit toolkit ok");
    }
    return 0;
}
