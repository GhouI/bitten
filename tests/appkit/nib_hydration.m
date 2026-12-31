/* NIB archive hydration: NIBArchive scroll/clip views, custom views with
 * subviews and constraints, binary/XML keyed NIBs, and scroll view coding. */
#import <AppKit/AppKit.h>
#include <stdio.h>
#include <stdlib.h>

#define CHECK(c) do { if (!(c)) { printf("FAIL %s:%d: %s\n", __FILE__, __LINE__, #c); exit(1); } } while (0)

extern BOOL _bn_load_nib_at_path(NSString *, id, NSArray **);

@interface NSBox (Test)
- (BOOL)isTransparent;
@end

@interface CustomNibTestView : NSView
@property BOOL awakened;
@property int awakeCount;
- (int)marker;
@end
@implementation CustomNibTestView
- (int)marker { return 42; }
- (void)awakeFromNib {
    self.awakened = YES;
    self.awakeCount++;
}
@end

@interface ScrollNibOwner : NSObject
@property (nonatomic, strong) NSScrollView *scroll;
@end
@implementation ScrollNibOwner
@end

@interface CustomNibOwner : NSObject
@property (nonatomic, strong) CustomNibTestView *custom;
@end
@implementation CustomNibOwner
@end

@interface KeyedNibOwner : NSObject
@property (strong) NSWindow *window;
@property (strong) CustomNibTestView *outlet;
@property (strong) NSView *fallbackView;
@property (strong) NSButton *actionButton;
@property (strong) NSScrollView *scrollView;
@property BOOL awakened;
@property int actionCalls;
@end
@implementation KeyedNibOwner
- (void)awakeFromNib {
    self.awakened = self.outlet.awakened && self.window != nil;
}
- (void)handleAction:(id)sender {
    (void)sender;
    self.actionCalls++;
}
@end

static NSDictionary *uid(unsigned index) { return @{@"CF$UID" : @(index)}; }

/* NIBArchive fixture: owner.scroll -> NSScrollView -> NSClipView -> NSView. */
static const unsigned char scroll_archive[] = {
    0x4e, 0x49, 0x42, 0x41, 0x72, 0x63, 0x68, 0x69, 0x76, 0x65, 0x01, 0x00,
    0x00, 0x00, 0x09, 0x00, 0x00, 0x00, 0x09, 0x00, 0x00, 0x00, 0x32, 0x00,
    0x00, 0x00, 0x07, 0x00, 0x00, 0x00, 0x4d, 0x00, 0x00, 0x00, 0x09, 0x00,
    0x00, 0x00, 0x9c, 0x00, 0x00, 0x00, 0x08, 0x00, 0x00, 0x00, 0xd5, 0x00,
    0x00, 0x00, 0x80, 0x80, 0x80, 0x81, 0x80, 0x81, 0x82, 0x81, 0x83, 0x83,
    0x84, 0x81, 0x84, 0x85, 0x81, 0x85, 0x86, 0x81, 0x84, 0x87, 0x81, 0x86,
    0x88, 0x80, 0x87, 0x88, 0x81, 0x86, 0x4e, 0x53, 0x52, 0x6f, 0x6f, 0x74,
    0x88, 0x4e, 0x53, 0x53, 0x6f, 0x75, 0x72, 0x63, 0x65, 0x8d, 0x4e, 0x53,
    0x44, 0x65, 0x73, 0x74, 0x69, 0x6e, 0x61, 0x74, 0x69, 0x6f, 0x6e, 0x87,
    0x4e, 0x53, 0x4c, 0x61, 0x62, 0x65, 0x6c, 0x8a, 0x4e, 0x53, 0x53, 0x75,
    0x62, 0x76, 0x69, 0x65, 0x77, 0x73, 0x94, 0x55, 0x49, 0x4e, 0x69, 0x62,
    0x45, 0x6e, 0x63, 0x6f, 0x64, 0x65, 0x72, 0x45, 0x6d, 0x70, 0x74, 0x79,
    0x4b, 0x65, 0x79, 0x88, 0x4e, 0x53, 0x2e, 0x62, 0x79, 0x74, 0x65, 0x73,
    0x80, 0x0a, 0x00, 0x00, 0x00, 0x00, 0x81, 0x0a, 0x00, 0x00, 0x00, 0x00,
    0x82, 0x0a, 0x03, 0x00, 0x00, 0x00, 0x83, 0x0a, 0x08, 0x00, 0x00, 0x00,
    0x84, 0x0a, 0x04, 0x00, 0x00, 0x00, 0x85, 0x0a, 0x05, 0x00, 0x00, 0x00,
    0x84, 0x0a, 0x06, 0x00, 0x00, 0x00, 0x85, 0x0a, 0x07, 0x00, 0x00, 0x00,
    0x86, 0x08, 0x86, 0x73, 0x63, 0x72, 0x6f, 0x6c, 0x6c, 0x89, 0x80, 0x4e,
    0x53, 0x4f, 0x62, 0x6a, 0x65, 0x63, 0x74, 0x00, 0x8f, 0x80, 0x4e, 0x53,
    0x49, 0x42, 0x4f, 0x62, 0x6a, 0x65, 0x63, 0x74, 0x44, 0x61, 0x74, 0x61,
    0x00, 0x95, 0x80, 0x4e, 0x53, 0x4e, 0x69, 0x62, 0x4f, 0x75, 0x74, 0x6c,
    0x65, 0x74, 0x43, 0x6f, 0x6e, 0x6e, 0x65, 0x63, 0x74, 0x6f, 0x72, 0x00,
    0x8d, 0x80, 0x4e, 0x53, 0x53, 0x63, 0x72, 0x6f, 0x6c, 0x6c, 0x56, 0x69,
    0x65, 0x77, 0x00, 0x88, 0x80, 0x4e, 0x53, 0x41, 0x72, 0x72, 0x61, 0x79,
    0x00, 0x8b, 0x80, 0x4e, 0x53, 0x43, 0x6c, 0x69, 0x70, 0x56, 0x69, 0x65,
    0x77, 0x00, 0x87, 0x80, 0x4e, 0x53, 0x56, 0x69, 0x65, 0x77, 0x00, 0x89,
    0x80, 0x4e, 0x53, 0x53, 0x74, 0x72, 0x69, 0x6e, 0x67, 0x00
};

/* NIBArchive fixture: owner.custom -> NSCustomView (CustomNibTestView) -> child NSView. */
static const unsigned char custom_view_archive[] = {
    0x4e, 0x49, 0x42, 0x41, 0x72, 0x63, 0x68, 0x69, 0x76, 0x65, 0x01, 0x00,
    0x00, 0x00, 0x09, 0x00, 0x00, 0x00, 0x08, 0x00, 0x00, 0x00, 0x32, 0x00,
    0x00, 0x00, 0x08, 0x00, 0x00, 0x00, 0x4a, 0x00, 0x00, 0x00, 0x09, 0x00,
    0x00, 0x00, 0xa5, 0x00, 0x00, 0x00, 0x07, 0x00, 0x00, 0x00, 0xec, 0x00,
    0x00, 0x00, 0x80, 0x80, 0x80, 0x81, 0x80, 0x81, 0x82, 0x81, 0x83, 0x83,
    0x84, 0x82, 0x84, 0x86, 0x81, 0x84, 0x87, 0x81, 0x85, 0x88, 0x81, 0x86,
    0x89, 0x80, 0x86, 0x4e, 0x53, 0x52, 0x6f, 0x6f, 0x74, 0x88, 0x4e, 0x53,
    0x53, 0x6f, 0x75, 0x72, 0x63, 0x65, 0x8d, 0x4e, 0x53, 0x44, 0x65, 0x73,
    0x74, 0x69, 0x6e, 0x61, 0x74, 0x69, 0x6f, 0x6e, 0x87, 0x4e, 0x53, 0x4c,
    0x61, 0x62, 0x65, 0x6c, 0x8b, 0x4e, 0x53, 0x43, 0x6c, 0x61, 0x73, 0x73,
    0x4e, 0x61, 0x6d, 0x65, 0x8a, 0x4e, 0x53, 0x53, 0x75, 0x62, 0x76, 0x69,
    0x65, 0x77, 0x73, 0x88, 0x4e, 0x53, 0x2e, 0x62, 0x79, 0x74, 0x65, 0x73,
    0x94, 0x55, 0x49, 0x4e, 0x69, 0x62, 0x45, 0x6e, 0x63, 0x6f, 0x64, 0x65,
    0x72, 0x45, 0x6d, 0x70, 0x74, 0x79, 0x4b, 0x65, 0x79, 0x80, 0x0a, 0x00,
    0x00, 0x00, 0x00, 0x81, 0x0a, 0x00, 0x00, 0x00, 0x00, 0x82, 0x0a, 0x03,
    0x00, 0x00, 0x00, 0x83, 0x0a, 0x04, 0x00, 0x00, 0x00, 0x84, 0x0a, 0x05,
    0x00, 0x00, 0x00, 0x85, 0x0a, 0x06, 0x00, 0x00, 0x00, 0x86, 0x08, 0x86,
    0x63, 0x75, 0x73, 0x74, 0x6f, 0x6d, 0x86, 0x08, 0x91, 0x43, 0x75, 0x73,
    0x74, 0x6f, 0x6d, 0x4e, 0x69, 0x62, 0x54, 0x65, 0x73, 0x74, 0x56, 0x69,
    0x65, 0x77, 0x87, 0x0a, 0x07, 0x00, 0x00, 0x00, 0x89, 0x80, 0x4e, 0x53,
    0x4f, 0x62, 0x6a, 0x65, 0x63, 0x74, 0x00, 0x8f, 0x80, 0x4e, 0x53, 0x49,
    0x42, 0x4f, 0x62, 0x6a, 0x65, 0x63, 0x74, 0x44, 0x61, 0x74, 0x61, 0x00,
    0x95, 0x80, 0x4e, 0x53, 0x4e, 0x69, 0x62, 0x4f, 0x75, 0x74, 0x6c, 0x65,
    0x74, 0x43, 0x6f, 0x6e, 0x6e, 0x65, 0x63, 0x74, 0x6f, 0x72, 0x00, 0x8d,
    0x80, 0x4e, 0x53, 0x43, 0x75, 0x73, 0x74, 0x6f, 0x6d, 0x56, 0x69, 0x65,
    0x77, 0x00, 0x89, 0x80, 0x4e, 0x53, 0x53, 0x74, 0x72, 0x69, 0x6e, 0x67,
    0x00, 0x88, 0x80, 0x4e, 0x53, 0x41, 0x72, 0x72, 0x61, 0x79, 0x00, 0x87,
    0x80, 0x4e, 0x53, 0x56, 0x69, 0x65, 0x77, 0x00
};

static NSString *temp_nib_path(void) {
    return [NSTemporaryDirectory() stringByAppendingPathComponent:
        [[[NSUUID UUID] UUIDString] stringByAppendingPathExtension:@"nib"]];
}

static void test_nibarchive_scroll_and_custom_view(void) {
    NSString *p1 = temp_nib_path();
    CHECK([[NSData dataWithBytes:scroll_archive length:sizeof(scroll_archive)] writeToFile:p1 atomically:YES]);
    ScrollNibOwner *sowner = [ScrollNibOwner new];
    CHECK(_bn_load_nib_at_path(p1, sowner, NULL));
    CHECK(sowner.scroll != nil && sowner.scroll.contentView.superview == sowner.scroll);
    CHECK(sowner.scroll.documentView != nil && sowner.scroll.documentView.superview == sowner.scroll.contentView);
    [[NSFileManager defaultManager] removeItemAtPath:p1 error:NULL];

    NSString *p2 = temp_nib_path();
    CHECK([[NSData dataWithBytes:custom_view_archive length:sizeof(custom_view_archive)] writeToFile:p2 atomically:YES]);
    CustomNibOwner *cowner = [CustomNibOwner new];
    CHECK(_bn_load_nib_at_path(p2, cowner, NULL));
    CHECK([cowner.custom isKindOfClass:[CustomNibTestView class]] && [cowner.custom marker] == 42);
    CHECK(cowner.custom.subviews.count == 1 && cowner.custom.subviews[0].superview == cowner.custom);
    CHECK(cowner.custom.awakeCount == 1);
    [[NSFileManager defaultManager] removeItemAtPath:p2 error:NULL];
}

static void test_keyed_nib_window_outlets_actions_scroll_constraints(NSPropertyListFormat fmt) {
    NSArray *objects = @[
        @"$null",                                                                                  /* 0 */
        @{@"$class" : uid(2), @"NSRoot" : uid(3), @"NSConnections" : uid(4)},                      /* 1: NSIBObjectData */
        @{@"$classname" : @"NSIBObjectData"},                                                      /* 2 */
        @{@"$class" : uid(13), @"NSClassName" : uid(14)},                                          /* 3: File's Owner */
        @{@"NS.objects" : @[ uid(5), uid(15), uid(24), uid(28), uid(32), uid(36) ]},               /* 4: connections */
        @{@"$class" : uid(6), @"NSSource" : uid(3), @"NSDestination" : uid(7), @"NSLabel" : uid(8)}, /* 5: window outlet */
        @{@"$classname" : @"NSNibOutletConnector"},                                                /* 6 */
        @{@"$class" : uid(9), @"NSWindowTitle" : uid(10), @"NSWindowRect" : uid(11),
          @"NSWindowView" : uid(16), @"NSWindowStyleMask" : @1},                                   /* 7: window */
        @"window",                                                                                 /* 8 */
        @{@"$classname" : @"NSWindowTemplate"},                                                    /* 9 */
        @"Keyed nib window",                                                                       /* 10 */
        @"{{20, 30}, {444, 223}}",                                                                 /* 11 */
        @"outlet",                                                                                 /* 12 */
        @{@"$classname" : @"NSCustomObject"},                                                      /* 13 */
        @"KeyedNibOwner",                                                                          /* 14 */
        @{@"$class" : uid(6), @"NSSource" : uid(3), @"NSDestination" : uid(17), @"NSLabel" : uid(12)}, /* 15: outlet */
        @{@"$class" : uid(18), @"NSFrame" : uid(19), @"NSSubviews" : uid(20)},                     /* 16: contentView */
        @{@"$class" : uid(21), @"NSClassName" : uid(22), @"NSFrame" : uid(23), @"NSSubviews" : uid(50),
          @"NSViewConstraints" : uid(38), @"NSViewTranslatesAutoresizingMaskIntoConstraints" : @NO}, /* 17: custom view */
        @{@"$classname" : @"NSView"},                                                              /* 18 */
        @"{{0, 0}, {444, 223}}",                                                                   /* 19 */
        @{@"NS.objects" : @[ uid(17), uid(25), uid(29), uid(33) ]},                                /* 20: content subviews */
        @{@"$classname" : @"NSCustomView"},                                                        /* 21 */
        @"CustomNibTestView",                                                                      /* 22 */
        @"{{2, 3}, {40, 50}}",                                                                     /* 23 */
        @{@"$class" : uid(6), @"NSSource" : uid(3), @"NSDestination" : uid(25), @"NSLabel" : uid(26)}, /* 24: fallback outlet */
        @{@"$class" : uid(21), @"NSClassName" : uid(27), @"NSFrame" : uid(23)},                    /* 25: unknown custom view */
        @"fallbackView",                                                                           /* 26 */
        @"NonExistentCustomViewClass",                                                             /* 27 */
        @{@"$class" : uid(6), @"NSSource" : uid(3), @"NSDestination" : uid(29), @"NSLabel" : uid(30)}, /* 28: button outlet */
        @{@"$class" : uid(31), @"NSFrame" : uid(23)},                                              /* 29: NSButton */
        @"actionButton",                                                                           /* 30 */
        @{@"$classname" : @"NSButton"},                                                            /* 31 */
        @{@"$class" : uid(35), @"NSSource" : uid(29), @"NSDestination" : uid(3), @"NSLabel" : uid(34)}, /* 32: action conn */
        @{@"$class" : uid(41), @"NSFrame" : uid(42), @"NSsFlags" : @0x11,
          @"NSContentView" : uid(43), @"NSVScroller" : uid(47)},                                   /* 33: NSScrollView */
        @"handleAction:",                                                                          /* 34 */
        @{@"$classname" : @"NSNibControlConnector"},                                               /* 35 */
        @{@"$class" : uid(6), @"NSSource" : uid(3), @"NSDestination" : uid(33), @"NSLabel" : uid(37)}, /* 36: scroll outlet */
        @"scrollView",                                                                             /* 37 */
        @{@"NS.objects" : @[ uid(39) ]},                                                           /* 38: view constraints */
        @{@"$class" : uid(40), @"NSFirstItem" : uid(17), @"NSFirstAttribute" : @(NSLayoutAttributeWidth),
          @"NSRelation" : @(NSLayoutRelationEqual), @"NSConstant" : @75.0},                      /* 39: constraint */
        @{@"$classname" : @"NSLayoutConstraint"},                                                  /* 40 */
        @{@"$classname" : @"NSScrollView"},                                                        /* 41 */
        @"{{10, 10}, {200, 100}}",                                                                 /* 42 */
        @{@"$class" : uid(44), @"NSFrame" : uid(42), @"NSBounds" : uid(45), @"NSDocView" : uid(46)}, /* 43: NSClipView */
        @{@"$classname" : @"NSClipView"},                                                          /* 44 */
        @"{{0, 12}, {200, 100}}",                                                                  /* 45: clip bounds */
        @{@"$class" : uid(18), @"NSFrame" : uid(49)},                                              /* 46: docView */
        @{@"$class" : uid(48), @"NSFrame" : uid(23)},                                              /* 47: vScroller */
        @{@"$classname" : @"NSScroller"},                                                          /* 48 */
        @"{{0, 0}, {200, 400}}",                                                                   /* 49: docFrame */
        @{@"NS.objects" : @[ uid(51), uid(52) ]},
        @{@"$class" : uid(31), @"NSFrame" : uid(23)},
        @{@"$class" : uid(53), @"NSFrame" : uid(23), @"NSTransparent" : @NO, @"NSFullyTransparent" : @YES},
        @{@"$classname" : @"NSBox"},
    ];

    NSDictionary *archive = @{
        @"$archiver" : @"NSKeyedArchiver",
        @"$version" : @100000,
        @"$top" : @{@"IB.objectdata" : uid(1)},
        @"$objects" : objects,
    };
    NSString *path = temp_nib_path();
    NSData *data = [NSPropertyListSerialization dataWithPropertyList:archive format:fmt options:0 error:NULL];
    CHECK(data != nil && [data writeToFile:path atomically:YES]);

    KeyedNibOwner *owner = [[KeyedNibOwner alloc] init];
    NSArray *top = nil;
    BOOL loaded = _bn_load_nib_at_path(path, owner, &top);
    [[NSFileManager defaultManager] removeItemAtPath:path error:NULL];

    CHECK(loaded);
    CHECK(owner.awakened && owner.outlet.awakeCount == 1);
    CHECK([top containsObject:owner.window]);
    CHECK([owner.window.title isEqualToString:@"Keyed nib window"]);
    CHECK(owner.window.styleMask == NSWindowStyleMaskTitled);
    CHECK(owner.window.contentView.subviews.firstObject == owner.outlet);
    CHECK([owner.outlet isKindOfClass:[CustomNibTestView class]]);
    CHECK(owner.outlet.frame.origin.x == 2 && owner.outlet.frame.size.height == 50);
    CHECK(!owner.outlet.translatesAutoresizingMaskIntoConstraints);
    CHECK(owner.outlet.constraints.count == 1 && owner.outlet.constraints[0].constant == 75.0);
    NSBox *box = (NSBox *)owner.outlet.subviews.firstObject;
    CHECK([box isKindOfClass:[NSBox class]] && box.isTransparent);
    CHECK([owner.outlet.subviews.lastObject isKindOfClass:[NSButton class]]);
    CHECK([owner.outlet hitTest:NSMakePoint(15, 15)] == owner.outlet.subviews.lastObject);

    /* Missing custom class falls back to plain NSView. */
    CHECK(owner.fallbackView != nil && [owner.fallbackView class] == [NSView class]);

    /* Control connector wired target & action. */
    CHECK(owner.actionButton.target == owner && owner.actionButton.action == @selector(handleAction:));
    [owner.actionButton performClick:nil];
    CHECK(owner.actionCalls == 1);

    /* Scroll view, clip view, bounds, document view, scroller and flags hydrated. */
    CHECK(owner.scrollView != nil && owner.scrollView.borderType == NSLineBorder);
    CHECK(owner.scrollView.hasVerticalScroller && !owner.scrollView.hasHorizontalScroller);
    CHECK(owner.scrollView.verticalScroller != nil);
    CHECK(owner.scrollView.documentView != nil && owner.scrollView.documentView.frame.size.height == 400);
    CHECK(owner.scrollView.contentView.bounds.origin.y == 12);

    /* Invalid archive data is rejected cleanly. */
    NSString *bad = temp_nib_path();
    CHECK([[@"not a nib" dataUsingEncoding:NSUTF8StringEncoding] writeToFile:bad atomically:YES]);
    CHECK(!_bn_load_nib_at_path(bad, owner, NULL));
    [[NSFileManager defaultManager] removeItemAtPath:bad error:NULL];
}

static void test_scroll_view_nscoding(void) {
    NSScrollView *sv = [[NSScrollView alloc] initWithFrame:NSMakeRect(0, 0, 240, 160)];
    sv.borderType = NSBezelBorder;
    sv.hasVerticalScroller = YES;
    sv.autohidesScrollers = YES;
    NSView *doc = [[NSView alloc] initWithFrame:NSMakeRect(0, 0, 240, 600)];
    sv.documentView = doc;
    [sv.contentView scrollToPoint:NSMakePoint(0, 40)];

    NSError *err = nil;
    NSData *data = [NSKeyedArchiver archivedDataWithRootObject:sv requiringSecureCoding:NO error:&err];
    CHECK(data != nil && err == nil);
    NSScrollView *decoded = [NSKeyedUnarchiver unarchiveTopLevelObjectWithData:data error:&err];
    CHECK([decoded isKindOfClass:[NSScrollView class]] && err == nil);
    CHECK(decoded.borderType == NSBezelBorder && decoded.hasVerticalScroller && decoded.autohidesScrollers);
    CHECK(decoded.documentView != nil && decoded.documentView.frame.size.height == 600);
    CHECK(decoded.contentView.bounds.origin.y == 40);
}

int main(void) {
    @autoreleasepool {
        [NSApplication sharedApplication];
        test_nibarchive_scroll_and_custom_view();
        test_keyed_nib_window_outlets_actions_scroll_constraints(NSPropertyListBinaryFormat_v1_0);
        test_keyed_nib_window_outlets_actions_scroll_constraints(NSPropertyListXMLFormat_v1_0);
        test_scroll_view_nscoding();
        printf("nib_hydration ok\n");
    }
    return 0;
}
