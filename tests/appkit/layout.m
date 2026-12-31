// Auto Layout: anchors and constraints solved into frames, priorities,
// multipliers, intrinsic sizes, autoresizing masks, layout guides and stack
// views.
#import <AppKit/AppKit.h>
#include <math.h>
#include <stdio.h>
#include <stdlib.h>

#define CHECK(c) do { if (!(c)) { printf("FAIL %s:%d: %s\n", __FILE__, __LINE__, #c); exit(1); } } while (0)
#define RECT(v, X, Y, W, H) CHECK(fabs((v).frame.origin.x - (X)) < 0.6 && fabs((v).frame.origin.y - (Y)) < 0.6 && \
                                  fabs((v).frame.size.width - (W)) < 0.6 && fabs((v).frame.size.height - (H)) < 0.6)

@interface Flipped : NSView
@end
@implementation Flipped
- (BOOL)isFlipped { return YES; }
@end

/* Makes its width constraint in updateConstraints, when flagged. */
@interface Updating : NSView
@property NSLayoutConstraint *width;
@property CGFloat want;
@property int updates;
@end
@implementation Updating
- (void)updateConstraints {
    self.updates++;
    if (!self.width) {
        self.width = [self.widthAnchor constraintEqualToConstant:self.want];
        self.width.active = YES;
    }
    self.width.constant = self.want;
    [super updateConstraints];
}
@end

/* Places its child itself, in layout. */
@interface Manual : NSView
@property NSView *child;
@property int layouts;
@end
@implementation Manual
- (void)layout {
    self.layouts++;
    self.child.frame = NSInsetRect(self.bounds, 5, 5);
}
@end

@interface Sized : NSView
@property NSSize size;
@end
@implementation Sized
- (NSSize)intrinsicContentSize { return self.size; }
@end

/* Looks at a view's width when its window says it changed size. */
@interface Resized : NSObject <NSWindowDelegate>
@property NSView *view;
@property CGFloat width;
@end
@implementation Resized
- (void)windowDidResize:(NSNotification *)note { self.width = self.view.frame.size.width; }
@end

static NSView *auto_view(void) {
    NSView *v = [[NSView alloc] initWithFrame:NSZeroRect];
    v.translatesAutoresizingMaskIntoConstraints = NO;
    return v;
}

/* A scroll view places a clip view of the program's, and what is in it
 * stays at its place as the views around grow. */
@interface FlippedClip : NSClipView
@end
@implementation FlippedClip
- (BOOL)isFlipped { return YES; }
@end
static void scrolled_content(void) {
    NSView *host = [[NSView alloc] initWithFrame:NSMakeRect(0, 0, 300, 200)], *doc = auto_view(), *row = auto_view();
    NSScrollView *scroll = [[NSScrollView alloc] initWithFrame:NSZeroRect];
    scroll.translatesAutoresizingMaskIntoConstraints = NO;
    NSClipView *clip = [FlippedClip new];
    clip.translatesAutoresizingMaskIntoConstraints = NO;
    scroll.contentView = clip;
    scroll.documentView = doc;
    [doc addSubview:row];
    [host addSubview:scroll];
    NSDictionary *views = NSDictionaryOfVariableBindings(scroll, row, doc);
    for (NSString *f in @[ @"|-40-[scroll]|", @"V:|-30-[scroll]|", @"|[doc]|", @"|[row]|", @"V:|[row(500)]|" ])
        [NSLayoutConstraint activateConstraints:[NSLayoutConstraint constraintsWithVisualFormat:f options:0 metrics:nil views:views]];
    [host layoutSubtreeIfNeeded];
    RECT(scroll, 40, 0, 260, 170);
    RECT(clip, 0, 0, 260, 170);
    RECT(doc, 0, 0, 260, 500);
    [clip scrollToPoint:NSMakePoint(0, 100)];
    host.frame = NSMakeRect(0, 0, 400, 260);
    [host layoutSubtreeIfNeeded];
    RECT(clip, 0, 0, 360, 230);
    RECT(doc, 0, 0, 360, 500);
    CHECK(clip.bounds.origin.y == 100);
}

/* A box grows with what its content view holds. */
@interface NSBox (Used)
@property NSInteger titlePosition;
@property NSInteger boxType;
@property (getter=isTransparent) BOOL transparent;
@property NSSize contentViewMargins;
@property (strong) NSView *contentView;
@end
static void boxed_content(void) {
    NSView *host = [[NSView alloc] initWithFrame:NSMakeRect(0, 0, 200, 200)], *row = auto_view();
    NSBox *box = [NSBox new];
    box.translatesAutoresizingMaskIntoConstraints = NO;
    box.titlePosition = 0;
    box.contentViewMargins = NSMakeSize(3, 4);
    [box.contentView addSubview:row];
    [host addSubview:box];
    NSDictionary *views = NSDictionaryOfVariableBindings(box, row);
    for (NSString *f in @[ @"|-10-[box]-10-|", @"V:|[box]", @"|[row]|", @"V:|[row(50)]|" ])
        [NSLayoutConstraint activateConstraints:[NSLayoutConstraint constraintsWithVisualFormat:f options:0 metrics:nil views:views]];
    [host layoutSubtreeIfNeeded];
    RECT(box, 10, 140, 180, 60);
    RECT(box.contentView, 4, 5, 172, 50);
    RECT(row, 0, 0, 172, 50);
}
static void transparent_group(void) {
    NSView *host = [[NSView alloc] initWithFrame:NSMakeRect(0, 0, 200, 100)];
    NSBox *box = [NSBox new];
    box.translatesAutoresizingMaskIntoConstraints = NO;
    box.titlePosition = 0;
    box.transparent = YES;
    box.contentViewMargins = NSZeroSize;
    [host addSubview:box];
    NSButton *button = [NSButton buttonWithTitle:@"Inspect" target:nil action:NULL];
    button.translatesAutoresizingMaskIntoConstraints = NO;
    button.bezelStyle = NSBezelStyleTexturedRounded;
    [box.contentView addSubview:button];
    [NSLayoutConstraint activateConstraints:@[
        [box.centerXAnchor constraintEqualToAnchor:host.centerXAnchor],
        [box.centerYAnchor constraintEqualToAnchor:host.centerYAnchor],
        [box.widthAnchor constraintEqualToConstant:154], [box.heightAnchor constraintEqualToConstant:36],
        [button.centerXAnchor constraintEqualToAnchor:box.contentView.centerXAnchor],
        [button.topAnchor constraintEqualToAnchor:box.contentView.topAnchor constant:10],
        [button.bottomAnchor constraintEqualToAnchor:box.contentView.bottomAnchor constant:-10]
    ]];
    [host layoutSubtreeIfNeeded];
    RECT(box, 20, 28, 160, 42);
    RECT(box.contentView, 0, 0, 160, 42);
    CHECK(button.frame.size.height == 23 && button.frame.origin.y == 9);
    CHECK(NSEqualSizes(button.frame.size, button.fittingSize));
    box.titlePosition = 2;
    CHECK(box.needsLayout);
    [host layoutSubtreeIfNeeded];
    RECT(box, 23, 32, 154, 36);
    box.titlePosition = 0;
    [host layoutSubtreeIfNeeded];
    RECT(box, 20, 28, 160, 42);
    box.boxType = 4;
    CHECK(box.needsLayout);
    [host layoutSubtreeIfNeeded];
    RECT(box, 23, 32, 154, 36);
    box.boxType = 0;
    [host layoutSubtreeIfNeeded];
    RECT(box, 20, 28, 160, 42);
}

static BOOL refused(NSString *format, NSDictionary *views) {
    @try {
        [NSLayoutConstraint constraintsWithVisualFormat:format options:0 metrics:nil views:views];
    } @catch (NSException *e) {
        return [e.name isEqual:NSInvalidArgumentException] && [e.reason containsString:format];
    }
    return NO;
}
static NSView *lay_out(NSArray<NSString *> *formats, NSLayoutFormatOptions options, NSDictionary *views) {
    NSView *host = [[NSView alloc] initWithFrame:NSMakeRect(0, 0, 300, 100)];
    for (NSString *name in [views.allKeys sortedArrayUsingSelector:@selector(compare:)]) [host addSubview:views[name]];
    NSDictionary *metrics = @{@"wide" : @90, @"gap" : @12, @"weak" : @200};
    for (NSString *f in formats)
        [NSLayoutConstraint activateConstraints:[NSLayoutConstraint constraintsWithVisualFormat:f options:options metrics:metrics views:views]];
    [host layoutSubtreeIfNeeded];
    return host;
}
/* Room to spare goes to the view that keeps less to its own size: a field and
 * a button keep their heights, a plain view does not. */
static void hugging(void) {
    NSTextField *field = [NSTextField textFieldWithString:@"Name"];
    NSButton *push = [NSButton buttonWithTitle:@"Go" target:nil action:NULL];
    NSView *plain = auto_view();
    field.translatesAutoresizingMaskIntoConstraints = push.translatesAutoresizingMaskIntoConstraints = NO;
    CHECK([field contentHuggingPriorityForOrientation:NSLayoutConstraintOrientationVertical] == 750);
    CHECK([field contentHuggingPriorityForOrientation:NSLayoutConstraintOrientationHorizontal] == 250);
    CHECK([plain contentHuggingPriorityForOrientation:NSLayoutConstraintOrientationVertical] == 250);
    NSImageView *picture = [NSImageView imageViewWithImage:[[NSImage alloc] initWithSize:NSMakeSize(10, 10)]];
    picture.translatesAutoresizingMaskIntoConstraints = NO;
    lay_out(@[ @"V:|[picture][field][push]|", @"H:|[picture]|", @"H:|[field]|", @"H:|[push]|" ], 0, NSDictionaryOfVariableBindings(picture, field, push));
    CHECK(fabs(field.frame.size.height - field.intrinsicContentSize.height) < 0.6);
    CHECK(fabs([push alignmentRectForFrame:push.frame].size.height - push.intrinsicContentSize.height) < 0.6);
    CHECK(picture.frame.size.height > 40);
}
static CGFloat standard_gap(NSView *one, NSView *other, NSString *format) {
    NSView *host = [[NSView alloc] initWithFrame:NSMakeRect(0, 0, 300, 100)];
    [host addSubview:one];
    [host addSubview:other];
    return [NSLayoutConstraint constraintsWithVisualFormat:format options:0 metrics:nil views:NSDictionaryOfVariableBindings(one, other)]
        .firstObject.constant;
}
/* The gaps Interface Builder calls standard, and how tall its buttons are. */
static void standard_metrics(void) {
    NSString *across = @"[one]-[other]", *down = @"V:[one]-[other]";
    NSButton *ok = [NSButton buttonWithTitle:@"OK" target:nil action:NULL], *no = [NSButton buttonWithTitle:@"Cancel" target:nil action:NULL];
    NSButton *a = [NSButton checkboxWithTitle:@"A" target:nil action:NULL], *b = [NSButton checkboxWithTitle:@"B" target:nil action:NULL];
    NSTextField *label = [NSTextField labelWithString:@"Label"];
    NSPopUpButton *menu = [[NSPopUpButton alloc] initWithFrame:NSMakeRect(0, 0, 80, 20) pullsDown:NO];
    CHECK(standard_gap(ok, no, across) == 12 && standard_gap(ok, no, down) == 12);
    CHECK(standard_gap(a, b, across) == 8 && standard_gap(a, b, down) == 6);
    CHECK(standard_gap(label, ok, across) == 8 && standard_gap(label, ok, down) == 8);
    CHECK(standard_gap(auto_view(), ok, down) == 20 && standard_gap(a, menu, down) == 20 && standard_gap(a, menu, across) == 8);
    CHECK(ok.intrinsicContentSize.height == 20 && menu.intrinsicContentSize.height == 20);
    ok.controlSize = no.controlSize = menu.controlSize = NSControlSizeSmall;
    ok.font = menu.font = [NSFont systemFontOfSize:11];
    CHECK(standard_gap(ok, no, across) == 8 && standard_gap(auto_view(), ok, down) == 8);
    CHECK(ok.intrinsicContentSize.height < 20 && menu.intrinsicContentSize.height < 20);
}
/* A control's frame has room around what it shows, and constraints are of
 * what it shows, as other views have it at their edges. */
static void alignment_rects(void) {
    const struct { NSControlSize size; CGFloat push, menu; } sizes[] = {
        {NSControlSizeRegular, 32, 26}, {NSControlSizeSmall, 28, 22}, {NSControlSizeMini, 16, 16}};
    for (int i = 0; i < 3; i++) {
        NSButton *push = [NSButton buttonWithTitle:@"OK" target:nil action:NULL];
        NSPopUpButton *menu = [[NSPopUpButton alloc] initWithFrame:NSMakeRect(0, 0, 80, 20) pullsDown:NO];
        push.controlSize = menu.controlSize = sizes[i].size;
        push.font = menu.font = [NSFont systemFontOfSize:i == 0 ? 13 : i == 1 ? 11 : 9];
        [menu addItemWithTitle:@"One"];
        [push sizeToFit];
        [menu sizeToFit];
        CHECK(push.frame.size.height == sizes[i].push && menu.frame.size.height == sizes[i].menu);
    }
    for (int flipped = 0; flipped < 2; flipped++) {
        NSView *host = flipped ? [[FlippedClip alloc] initWithFrame:NSMakeRect(0, 0, 300, 100)] : [[NSView alloc] initWithFrame:NSMakeRect(0, 0, 300, 100)];
        NSButton *ok = [NSButton buttonWithTitle:@"OK" target:nil action:NULL], *no = [NSButton buttonWithTitle:@"No" target:nil action:NULL];
        NSView *plain = auto_view();
        ok.translatesAutoresizingMaskIntoConstraints = no.translatesAutoresizingMaskIntoConstraints = NO;
        for (NSView *v in @[ ok, no, plain ]) [host addSubview:v];
        NSDictionary *views = NSDictionaryOfVariableBindings(ok, no, plain);
        for (NSString *f in @[ @"|-20-[ok(80)]-12-[no(ok)]", @"V:|-20-[ok]-10-[plain]|" ])
            [NSLayoutConstraint activateConstraints:[NSLayoutConstraint constraintsWithVisualFormat:f options:0 metrics:nil views:views]];
        [no.centerYAnchor constraintEqualToAnchor:ok.centerYAnchor].active = YES;
        [plain.leadingAnchor constraintEqualToAnchor:ok.leadingAnchor].active = YES;
        [plain.trailingAnchor constraintEqualToAnchor:no.trailingAnchor].active = YES;
        [host layoutSubtreeIfNeeded];
        RECT(ok, 13, flipped ? 15 : 53, 94, 32);
        RECT(no, 105, flipped ? 15 : 53, 94, 32); /* the frames overlap by two */
        RECT(plain, 20, flipped ? 50 : 0, 172, 50);
        NSRect shown = [ok alignmentRectForFrame:ok.frame];
        CHECK(NSEqualRects(shown, NSMakeRect(20, flipped ? 20 : 60, 80, 20)) && NSEqualRects([ok frameForAlignmentRect:shown], ok.frame));
    }
}
static void visual_format(void) {
    NSView *a = auto_view(), *b = auto_view();
    NSDictionary *views = NSDictionaryOfVariableBindings(a, b);
    lay_out(@[ @"|-[a(wide)]-[b]-|", @"V:|[a]|", @"V:|-10-[b(30)]" ], 0, views); /* standard gaps */
    RECT(a, 20, 0, 90, 100);
    RECT(b, 118, 60, 162, 30);

    a = auto_view(), b = auto_view(), views = NSDictionaryOfVariableBindings(a, b);
    lay_out(@[ @"H:|-gap-[a(b)]-(>=4,==gap@weak)-[b]-0-|", @"V:[a(20)]-5-|" ], 0, views);
    RECT(a, 12, 5, 138, 20);
    RECT(b, 162, b.frame.origin.y, 138, b.frame.size.height);

    a = auto_view(), b = auto_view(), views = NSDictionaryOfVariableBindings(a, b);
    lay_out(@[ @"H:|[a(>=10,<=50,100@900)][b]|", @"V:|[a(40)]" ], NSLayoutFormatAlignAllTop | NSLayoutFormatAlignAllBottom, views);
    RECT(a, 0, 60, 50, 40);
    RECT(b, 50, 60, 250, 40);

    a = auto_view(), b = auto_view(), views = NSDictionaryOfVariableBindings(a, b);
    lay_out(@[ @"H:|-10-[a(40)]-5-[b(60)]", @"V:|[a]|", @"V:|[b]|" ], NSLayoutFormatDirectionRightToLeft, views);
    RECT(a, 250, 0, 40, 100);
    RECT(b, 185, 0, 60, 100);

    NSArray *cs = [NSLayoutConstraint constraintsWithVisualFormat:@"[a]-(<=7@300)-[b]" options:0 metrics:nil views:views];
    NSLayoutConstraint *c = cs.firstObject;
    CHECK(cs.count == 1 && c.firstItem == b && c.secondItem == a && c.firstAttribute == NSLayoutAttributeLeading &&
          c.secondAttribute == NSLayoutAttributeTrailing && c.constant == 7 && c.priority == 300 &&
          c.relation == NSLayoutRelationLessThanOrEqual && !c.active);
    CHECK(refused(@"H:|[a", views) && refused(@"[missing]", views) && refused(@"[a(tall)]", views) && refused(@"[a]-5[b]", views));
    [a removeFromSuperview];
    CHECK(refused(@"|[a]", views));
}

/* A view that leaves takes what tied it to the views above with it. */
static void leaving_views(void) {
    NSView *host = [[NSView alloc] initWithFrame:NSMakeRect(0, 0, 100, 100)], *v = auto_view(), *inner = auto_view(), *other = auto_view();
    [host addSubview:v];
    [host addSubview:other];
    [v addSubview:inner];
    [v.widthAnchor constraintEqualToConstant:30].active = YES;
    NSLayoutConstraint *left = [v.leftAnchor constraintEqualToAnchor:host.leftAnchor];
    NSLayoutConstraint *deep = [inner.topAnchor constraintEqualToAnchor:host.topAnchor];
    NSLayoutConstraint *kept = [other.topAnchor constraintEqualToAnchor:host.topAnchor];
    left.active = deep.active = kept.active = YES;
    [host addSubview:v]; /* to the front: nothing changes */
    CHECK(left.active && deep.active && host.constraints.count == 3);
    [v removeFromSuperview];
    CHECK(!left.active && !deep.active && kept.active && host.constraints.count == 1 && v.constraints.count == 1);

    NSStackView *stack = [NSStackView stackViewWithViews:@[ v, other ]];
    CHECK(!kept.active && stack.views.count == 2);
    [stack removeView:v];
    CHECK(!v.superview && stack.arrangedSubviews.count == 1);
    [other removeFromSuperview];
    CHECK(!stack.arrangedSubviews.count);
    [stack setVisibilityPriority:NSStackViewVisibilityPriorityNotVisible forView:other];
    CHECK(other.hidden && [stack visibilityPriorityForView:other] == 0 && [stack visibilityPriorityForView:v] == 1000);

    /* A window's delegate that hears of a new size finds the views laid out. */
    NSWindow *w = [[NSWindow alloc] initWithContentRect:NSMakeRect(0, 0, 200, 100) styleMask:NSWindowStyleMaskTitled
                                                backing:NSBackingStoreBuffered defer:NO];
    Resized *delegate = [Resized new];
    delegate.view = auto_view();
    [w.contentView addSubview:delegate.view];
    [NSLayoutConstraint activateConstraints:[NSLayoutConstraint constraintsWithVisualFormat:@"|[v]|" options:0 metrics:nil
                                                                                      views:@{@"v" : delegate.view}]];
    w.delegate = delegate;
    [w setContentSize:NSMakeSize(320, 100)];
    CHECK(delegate.width == 320);
}

/* Views of different sizes in a stack keep each their own across it; one
 * that asks for no size is as large as the stack. */
static void sizes_across_a_stack(void) {
    NSView *host = [[NSView alloc] initWithFrame:NSMakeRect(0, 0, 400, 300)];
    NSStackView *stack = [NSStackView new];
    stack.translatesAutoresizingMaskIntoConstraints = NO;
    stack.orientation = NSUserInterfaceLayoutOrientationVertical;
    stack.alignment = NSLayoutAttributeLeading;
    for (NSString *title in @[ @"One", @"A longer title" ]) {
        NSButton *b = [NSButton buttonWithTitle:title target:nil action:NULL];
        b.bordered = NO;                    /* asks for less than the frame it was made with */
        [stack addArrangedSubview:b];
    }
    NSTextField *yielding = [NSTextField labelWithString:@"Yields"];
    [yielding setContentCompressionResistancePriority:NSLayoutPriorityDefaultLow
                                       forOrientation:NSLayoutConstraintOrientationHorizontal];
    [stack addArrangedSubview:yielding];
    NSView *plain = [NSView new];
    [plain.heightAnchor constraintEqualToConstant:10].active = YES;
    [stack addArrangedSubview:plain];
    [host addSubview:stack];
    [stack.leadingAnchor constraintEqualToAnchor:host.leadingAnchor].active = YES;
    [stack.topAnchor constraintEqualToAnchor:host.topAnchor].active = YES;
    [host layoutSubtreeIfNeeded];
    NSArray<NSView *> *views = stack.arrangedSubviews;
    for (int i = 0; i < 3; i++) CHECK(fabs(views[i].frame.size.width - views[i].intrinsicContentSize.width) < 1.0);
    CHECK(views[0].frame.size.width < views[1].frame.size.width);
    CHECK(fabs(stack.frame.size.width - views[1].frame.size.width) < 0.6);
    CHECK(fabs(plain.frame.size.width - stack.frame.size.width) < 0.6);
}

/* A row is as tall as the column in it, not pulled toward its short label;
 * the column's baseline is that of its first view. */
static void rows_of_a_form(void) {
    NSView *host = [[NSView alloc] initWithFrame:NSMakeRect(0, 0, 500, 400)];
    NSStackView *form = [NSStackView new];
    form.translatesAutoresizingMaskIntoConstraints = NO;
    form.orientation = NSUserInterfaceLayoutOrientationVertical;
    form.alignment = NSLayoutAttributeLeading;
    [form setHuggingPriority:1000 forOrientation:NSLayoutConstraintOrientationVertical];
    for (int i = 0; i < 2; i++) {
        NSStackView *column = [NSStackView new], *row = [NSStackView new];
        column.orientation = NSUserInterfaceLayoutOrientationVertical;
        column.alignment = NSLayoutAttributeLeading;
        [column setHuggingPriority:1000 forOrientation:NSLayoutConstraintOrientationVertical];
        for (NSString *title in @[ @"First", @"Second", @"Third" ])
            [column addArrangedSubview:[NSButton checkboxWithTitle:title target:nil action:NULL]];
        NSTextField *label = [NSTextField labelWithString:@"Options:"];
        [label setContentHuggingPriority:749 forOrientation:NSLayoutConstraintOrientationVertical];
        row.alignment = i ? NSLayoutAttributeCenterY : NSLayoutAttributeFirstBaseline;
        [row setHuggingPriority:750 forOrientation:NSLayoutConstraintOrientationVertical];
        [row addArrangedSubview:label];
        [row addArrangedSubview:column];
        [label.firstBaselineAnchor constraintEqualToAnchor:column.arrangedSubviews[0].firstBaselineAnchor].active = YES;
        [form addArrangedSubview:row];
    }
    [host addSubview:form];
    [form.leadingAnchor constraintEqualToAnchor:host.leadingAnchor].active = YES;
    [form.topAnchor constraintEqualToAnchor:host.topAnchor].active = YES;
    [host layoutSubtreeIfNeeded];
    for (NSStackView *row in form.arrangedSubviews) {
        NSTextField *label = row.arrangedSubviews[0];
        NSStackView *column = row.arrangedSubviews[1];
        CGFloat tall = 0;
        for (NSView *b in column.arrangedSubviews) {
            CGFloat h = [b alignmentRectForFrame:b.frame].size.height;
            CHECK(fabs(h - b.intrinsicContentSize.height) < 0.6);
            tall += h;
        }
        CHECK(fabs(column.frame.size.height - tall - 2 * column.spacing) < 0.6);
        CHECK(fabs(row.frame.size.height - column.frame.size.height) < 3);
        NSView *first = column.arrangedSubviews[0];
        CGFloat labelLine = NSMaxY([label convertRect:label.bounds toView:host]) - label.firstBaselineOffsetFromTop;
        CGFloat firstLine = NSMaxY([first convertRect:first.bounds toView:host]) - first.alignmentRectInsets.top - first.firstBaselineOffsetFromTop;
        CHECK(fabs(labelLine - firstLine) < 0.6);
    }
}

/* A window takes the size its content's constraints ask for, its top left
 * corner staying; what only hugs gives way to the window's size. */
static void window_follows_content(void) {
    NSWindow *w = [[NSWindow alloc] initWithContentRect:NSMakeRect(100, 100, 300, 300) styleMask:NSWindowStyleMaskTitled
                                                backing:NSBackingStoreBuffered defer:NO];
    NSView *box = auto_view(), *content = w.contentView;
    [content addSubview:box];
    NSLayoutConstraint *height = [box.heightAnchor constraintEqualToConstant:80];
    [NSLayoutConstraint activateConstraints:@[
        height, [box.widthAnchor constraintGreaterThanOrEqualToConstant:200],
        [box.topAnchor constraintEqualToAnchor:content.topAnchor constant:10],
        [box.leadingAnchor constraintEqualToAnchor:content.leadingAnchor constant:10],
        [content.trailingAnchor constraintEqualToAnchor:box.trailingAnchor constant:10],
        [content.bottomAnchor constraintEqualToAnchor:box.bottomAnchor constant:10]
    ]];
    CGFloat top = NSMaxY(w.frame);
    [w orderFront:nil];
    [w display];
    RECT(content, 0, 0, 300, 100);
    RECT(box, 10, 10, 280, 80);
    CHECK(fabs(NSMaxY(w.frame) - top) < 0.6 && fabs(w.frame.origin.x - 100) < 0.6);
    height.constant = 150;
    [w display];
    RECT(content, 0, 0, 300, 170);
    CHECK(fabs(NSMaxY(w.frame) - top) < 0.6);
    height.priority = NSLayoutPriorityDefaultLow;
    [w setContentSize:NSMakeSize(100, 400)];
    [w display];
    RECT(content, 0, 0, 220, 400);
    [w close];
}

/* A label that wraps is as tall as its text is in the width it is given. */
static void wrapped_text(void) {
    NSView *host = [[NSView alloc] initWithFrame:NSMakeRect(0, 0, 120, 300)];
    NSTextField *label = [NSTextField wrappingLabelWithString:@"Some words that do not fit in one line of so narrow a view"];
    label.translatesAutoresizingMaskIntoConstraints = NO;
    [label setContentCompressionResistancePriority:NSLayoutPriorityDefaultLow forOrientation:NSLayoutConstraintOrientationHorizontal];
    CGFloat line = label.intrinsicContentSize.height;
    NSView *below = [NSView new];
    below.translatesAutoresizingMaskIntoConstraints = NO;
    [host addSubview:label];
    [host addSubview:below];
    [NSLayoutConstraint activateConstraints:@[
        [label.topAnchor constraintEqualToAnchor:host.topAnchor], [label.leadingAnchor constraintEqualToAnchor:host.leadingAnchor],
        [label.trailingAnchor constraintEqualToAnchor:host.trailingAnchor], [below.topAnchor constraintEqualToAnchor:label.bottomAnchor],
        [below.leadingAnchor constraintEqualToAnchor:host.leadingAnchor], [below.widthAnchor constraintEqualToConstant:10],
        [below.heightAnchor constraintEqualToConstant:10]
    ]];
    [host layoutSubtreeIfNeeded];
    CGFloat narrow = label.frame.size.height;
    CHECK(label.frame.size.width == 120 && narrow > 2.5 * line);
    CHECK(fabs(NSMaxY(below.frame) - NSMinY(label.frame)) < 0.6);
    [host setFrameSize:NSMakeSize(240, 300)];
    [host layoutSubtreeIfNeeded];
    CHECK(label.frame.size.height < narrow && label.frame.size.height > 1.5 * line);
    [host setFrameSize:NSMakeSize(2000, 300)];
    [host layoutSubtreeIfNeeded];
    CHECK(fabs(label.frame.size.height - line) < 0.6);
}

int main(void) {
    [NSApplication sharedApplication];

    /* Edges with insets, in an unflipped root: y counts up from the bottom. */
    NSView *root = [[NSView alloc] initWithFrame:NSMakeRect(0, 0, 400, 300)];
    NSView *a = auto_view();
    [root addSubview:a];
    NSLayoutConstraint *lead = [a.leadingAnchor constraintEqualToAnchor:root.leadingAnchor constant:10];
    [NSLayoutConstraint activateConstraints:@[
        lead,
        [a.topAnchor constraintEqualToAnchor:root.topAnchor constant:20],
        [a.widthAnchor constraintEqualToConstant:100],
        [a.heightAnchor constraintEqualToAnchor:root.heightAnchor multiplier:0.5],
    ]];
    CHECK(lead.isActive && [root.constraints containsObject:lead] && lead.firstItem == a && lead.secondItem == root);
    CHECK(lead.firstAttribute == NSLayoutAttributeLeading && lead.priority == NSLayoutPriorityRequired);
    [root layoutSubtreeIfNeeded];
    RECT(a, 10, 130, 100, 150);

    /* Changing a constant lays out again. */
    lead.constant = 30;
    [root layoutSubtreeIfNeeded];
    RECT(a, 30, 130, 100, 150);

    /* A sibling placed after the first, centred, and the old-style API. */
    NSView *b = auto_view();
    [root addSubview:b];
    NSLayoutConstraint *trail = [NSLayoutConstraint constraintWithItem:b attribute:NSLayoutAttributeTrailing
        relatedBy:NSLayoutRelationEqual toItem:root attribute:NSLayoutAttributeTrailing multiplier:1 constant:-2];
    [root addConstraints:@[
        [NSLayoutConstraint constraintWithItem:b attribute:NSLayoutAttributeLeft relatedBy:NSLayoutRelationEqual
                                        toItem:a attribute:NSLayoutAttributeRight multiplier:1 constant:8],
        trail,
        [NSLayoutConstraint constraintWithItem:b attribute:NSLayoutAttributeCenterY relatedBy:NSLayoutRelationEqual
                                        toItem:a attribute:NSLayoutAttributeCenterY multiplier:1 constant:0],
        [NSLayoutConstraint constraintWithItem:b attribute:NSLayoutAttributeHeight relatedBy:NSLayoutRelationEqual
                                        toItem:nil attribute:NSLayoutAttributeNotAnAttribute multiplier:1 constant:50],
    ]];
    [root layoutSubtreeIfNeeded];
    RECT(b, 138, 180, 260, 50);

    /* Priorities: an optional width loses to a required maximum. */
    NSLayoutConstraint *wide = [b.widthAnchor constraintEqualToConstant:1000];
    wide.priority = NSLayoutPriorityDefaultHigh;
    trail.active = NO;
    CHECK(!trail.isActive && ![root.constraints containsObject:trail]);
    wide.active = YES;
    [[b.trailingAnchor constraintLessThanOrEqualToAnchor:root.trailingAnchor] setActive:YES];
    [root layoutSubtreeIfNeeded];
    RECT(b, 138, 180, 262, 50);

    /* Deactivating leaves the frame as it was. */
    wide.active = NO;
    [NSLayoutConstraint deactivateConstraints:root.constraints];
    CHECK(root.constraints.count == 0);
    [root layoutSubtreeIfNeeded];
    RECT(b, 138, 180, 262, 50);

    /* Flipped superviews, nested views, intrinsic sizes and hugging. */
    Flipped *top = [[Flipped alloc] initWithFrame:NSMakeRect(0, 0, 300, 200)];
    NSView *box = auto_view();
    Sized *label = [[Sized alloc] initWithFrame:NSZeroRect];
    label.translatesAutoresizingMaskIntoConstraints = NO;
    label.size = NSMakeSize(60, 20);
    [top addSubview:box];
    [box addSubview:label];
    [NSLayoutConstraint activateConstraints:@[
        [box.leadingAnchor constraintEqualToAnchor:top.leadingAnchor constant:5],
        [box.trailingAnchor constraintEqualToAnchor:top.trailingAnchor constant:-5],
        [box.topAnchor constraintEqualToAnchor:top.topAnchor constant:10],
        [box.bottomAnchor constraintEqualToAnchor:top.bottomAnchor constant:-10],
        [label.centerXAnchor constraintEqualToAnchor:box.centerXAnchor],
        [label.topAnchor constraintEqualToAnchor:box.topAnchor constant:4],
    ]];
    [top layoutSubtreeIfNeeded];
    RECT(box, 5, 10, 290, 180);
    RECT(label, 115, 156, 60, 20);   /* box is not flipped: y up from its bottom */

    /* Compression resistance holds the intrinsic size against a weak squeeze. */
    NSLayoutConstraint *squeeze = [label.widthAnchor constraintEqualToConstant:10];
    squeeze.priority = NSLayoutPriorityDefaultLow;
    squeeze.active = YES;
    [top layoutSubtreeIfNeeded];
    CHECK(fabs(label.frame.size.width - 60) < 0.6);
    squeeze.priority = 800;
    [top layoutSubtreeIfNeeded];
    CHECK(fabs(label.frame.size.width - 10) < 0.6);
    squeeze.active = NO;

    /* A view with an autoresizing mask keeps its frame and stretches. */
    NSView *masked = [[NSView alloc] initWithFrame:NSMakeRect(20, 20, 100, 40)];
    masked.autoresizingMask = NSViewWidthSizable;
    [top addSubview:masked];
    NSView *under = auto_view();
    [top addSubview:under];
    [NSLayoutConstraint activateConstraints:@[
        [under.topAnchor constraintEqualToAnchor:masked.bottomAnchor constant:6],
        [under.leadingAnchor constraintEqualToAnchor:masked.leadingAnchor],
        [under.widthAnchor constraintEqualToAnchor:masked.widthAnchor multiplier:0.5 constant:10],
        [under.heightAnchor constraintEqualToConstant:12],
    ]];
    [top layoutSubtreeIfNeeded];
    RECT(masked, 20, 20, 100, 40);
    RECT(under, 20, 66, 60, 12);

    /* Layout guides: the safe area, and one of the view's own. */
    NSLayoutGuide *g = [NSLayoutGuide new];
    [top addLayoutGuide:g];
    CHECK(g.owningView == top && top.layoutGuides.count == 1);
    NSView *inGuide = auto_view();
    [top addSubview:inGuide];
    [NSLayoutConstraint activateConstraints:@[
        [g.leadingAnchor constraintEqualToAnchor:top.safeAreaLayoutGuide.leadingAnchor constant:100],
        [g.widthAnchor constraintEqualToConstant:50],
        [g.topAnchor constraintEqualToAnchor:top.topAnchor],
        [g.heightAnchor constraintEqualToConstant:30],
        [inGuide.leadingAnchor constraintEqualToAnchor:g.leadingAnchor],
        [inGuide.trailingAnchor constraintEqualToAnchor:g.trailingAnchor],
        [inGuide.topAnchor constraintEqualToAnchor:g.bottomAnchor],
        [inGuide.heightAnchor constraintEqualToConstant:5],
    ]];
    [top layoutSubtreeIfNeeded];
    RECT(inGuide, 100, 30, 50, 5);
    CHECK(fabs(g.frame.origin.x - 100) < 0.6 && fabs(g.frame.size.width - 50) < 0.6);

    /* Stack views: horizontal with spacing, custom spacing and insets. */
    Flipped *host = [[Flipped alloc] initWithFrame:NSMakeRect(0, 0, 500, 100)];
    Sized *s1 = [Sized new], *s2 = [Sized new], *s3 = [Sized new];
    s1.size = NSMakeSize(40, 20);
    s2.size = NSMakeSize(60, 30);
    s3.size = NSMakeSize(20, 10);
    NSStackView *stack = [NSStackView stackViewWithViews:@[s1, s2, s3]];
    CHECK(stack.arrangedSubviews.count == 3 && s1.superview == stack && !s2.translatesAutoresizingMaskIntoConstraints);
    CHECK(stack.orientation == NSUserInterfaceLayoutOrientationHorizontal && stack.spacing == 8);
    stack.translatesAutoresizingMaskIntoConstraints = NO;
    stack.edgeInsets = NSEdgeInsetsMake(5, 10, 5, 10);
    [stack setCustomSpacing:20 afterView:s1];
    [host addSubview:stack];
    [NSLayoutConstraint activateConstraints:@[
        [stack.leadingAnchor constraintEqualToAnchor:host.leadingAnchor],
        [stack.topAnchor constraintEqualToAnchor:host.topAnchor],
    ]];
    [host layoutSubtreeIfNeeded];
    /* 10 + 40 + 20 + 60 + 8 + 20 + 10 wide, 5 + 30 + 5 tall */
    RECT(stack, 0, 0, 168, 40);
    RECT(s1, 10, 10, 40, 20);   /* centred: stack not flipped, y up */
    RECT(s2, 70, 5, 60, 30);
    RECT(s3, 138, 15, 20, 10);

    /* Hidden views drop out; vertical stacks fill equally. */
    s2.hidden = YES;
    stack.needsLayout = YES;
    [host layoutSubtreeIfNeeded];
    RECT(stack, 0, 0, 100, 30);
    RECT(s3, 70, 10, 20, 10);
    s2.hidden = NO;

    NSStackView *col = [NSStackView new];
    col.orientation = NSUserInterfaceLayoutOrientationVertical;
    col.distribution = NSStackViewDistributionFillEqually;
    col.alignment = NSLayoutAttributeLeading;
    col.spacing = 0;
    col.translatesAutoresizingMaskIntoConstraints = NO;
    NSView *r1 = auto_view(), *r2 = auto_view();
    [col addArrangedSubview:r1];
    [col addArrangedSubview:r2];
    [host addSubview:col];
    [NSLayoutConstraint activateConstraints:@[
        [col.leadingAnchor constraintEqualToAnchor:host.leadingAnchor constant:200],
        [col.topAnchor constraintEqualToAnchor:host.topAnchor],
        [col.bottomAnchor constraintEqualToAnchor:host.bottomAnchor],
        [col.widthAnchor constraintEqualToConstant:80],
        [r1.widthAnchor constraintEqualToConstant:30],
        [r2.widthAnchor constraintEqualToConstant:50],
    ]];
    [host layoutSubtreeIfNeeded];
    RECT(col, 200, 0, 80, 100);
    RECT(r1, 0, 50, 30, 50);
    RECT(r2, 0, 0, 50, 50);

    /* Windows lay out before they draw. */
    NSWindow *w = [[NSWindow alloc] initWithContentRect:NSMakeRect(0, 0, 320, 200) styleMask:NSWindowStyleMaskTitled
                                                backing:NSBackingStoreBuffered defer:NO];
    NSView *fill = auto_view();
    [w.contentView addSubview:fill];
    [NSLayoutConstraint activateConstraints:@[
        [fill.leadingAnchor constraintEqualToAnchor:w.contentView.leadingAnchor constant:16],
        [fill.trailingAnchor constraintEqualToAnchor:w.contentView.trailingAnchor constant:-16],
        [fill.topAnchor constraintEqualToAnchor:w.contentView.topAnchor constant:16],
        [fill.bottomAnchor constraintEqualToAnchor:w.contentView.bottomAnchor constant:-16],
    ]];
    [w makeKeyAndOrderFront:nil];
    [w display];
    RECT(fill, 16, 16, 288, 168);

    /* Views lay out the first time and whenever their size changes, without
     * being asked. */
    Manual *manual = [[Manual alloc] initWithFrame:NSMakeRect(0, 0, 100, 60)];
    manual.child = [[NSView alloc] initWithFrame:NSZeroRect];
    [manual addSubview:manual.child];
    [w.contentView addSubview:manual];
    [w display];
    RECT(manual.child, 5, 5, 90, 50);
    int before = manual.layouts;
    [w display];
    CHECK(manual.layouts == before);
    manual.frame = NSMakeRect(0, 0, 200, 60);
    [w display];
    RECT(manual.child, 5, 5, 190, 50);

    // updateConstraints runs for flagged views only, once per flag, nested too
    NSView *outer = [[NSView alloc] initWithFrame:NSMakeRect(0, 0, 300, 100)];
    NSView *mid = [[NSView alloc] initWithFrame:NSMakeRect(0, 0, 300, 100)];
    Updating *u = [[Updating alloc] initWithFrame:NSZeroRect];
    u.translatesAutoresizingMaskIntoConstraints = NO;
    [outer addSubview:mid];
    [mid addSubview:u];
    [u.leadingAnchor constraintEqualToAnchor:mid.leadingAnchor].active = YES;
    [u.topAnchor constraintEqualToAnchor:mid.topAnchor].active = YES;
    [u.heightAnchor constraintEqualToConstant:20].active = YES;
    u.want = 40;
    CHECK(!u.needsUpdateConstraints);
    u.needsUpdateConstraints = YES;
    CHECK(u.needsUpdateConstraints);
    [outer layoutSubtreeIfNeeded];
    CHECK(u.updates == 1 && !u.needsUpdateConstraints);
    CHECK(fabs(u.frame.size.width - 40) < 0.6);
    [outer layoutSubtreeIfNeeded];
    CHECK(u.updates == 1);
    u.want = 70;
    u.needsUpdateConstraints = YES;
    u.needsUpdateConstraints = NO;  // cleared before a pass: not updated
    [outer layoutSubtreeIfNeeded];
    CHECK(u.updates == 1);
    u.needsUpdateConstraints = YES;
    [outer layoutSubtreeIfNeeded];
    CHECK(u.updates == 2 && fabs(u.frame.size.width - 70) < 0.6);
    @autoreleasepool {  // a flagged view that goes leaves nothing behind
        NSView *gone = [NSView new];
        gone.needsUpdateConstraints = YES;
    }
    NSView *fresh = [NSView new];
    CHECK(!fresh.needsUpdateConstraints);

    /* fittingSize solves constraints on a zero-height NSStackView without mutating frames. */
    NSStackView *vstack = [[NSStackView alloc] initWithFrame:NSMakeRect(0, 0, 280, 0)];
    vstack.orientation = NSUserInterfaceLayoutOrientationVertical;
    vstack.spacing = 10;
    NSView *fs1 = auto_view(), *fs2 = auto_view();
    [fs1.widthAnchor constraintEqualToConstant:280].active = YES;
    [fs1.heightAnchor constraintEqualToConstant:120].active = YES;
    [fs2.widthAnchor constraintEqualToConstant:280].active = YES;
    [fs2.heightAnchor constraintEqualToConstant:80].active = YES;
    [vstack addArrangedSubview:fs1];
    [vstack addArrangedSubview:fs2];
    NSSize fitSz = vstack.fittingSize;
    CHECK(fabs(fitSz.width - 280) < 1.0 && fabs(fitSz.height - 210) < 1.0);
    CHECK(fabs(vstack.frame.size.height - 0) < 0.5);

    /* NSStackView gravity areas: leading pinned left, trailing pinned right. */
    NSView *gHost = [[NSView alloc] initWithFrame:NSMakeRect(0, 0, 300, 40)];
    NSStackView *gStack = [[NSStackView alloc] initWithFrame:NSMakeRect(0, 0, 300, 40)];
    gStack.orientation = NSUserInterfaceLayoutOrientationHorizontal;
    gStack.distribution = NSStackViewDistributionGravityAreas;
    gStack.edgeInsets = NSEdgeInsetsMake(0, 10, 0, 10);
    gStack.spacing = 8;
    Sized *gLead = [[Sized alloc] initWithFrame:NSZeroRect];
    gLead.size = NSMakeSize(50, 20);
    Sized *gTrail1 = [[Sized alloc] initWithFrame:NSZeroRect];
    gTrail1.size = NSMakeSize(20, 20);
    Sized *gTrail2 = [[Sized alloc] initWithFrame:NSZeroRect];
    gTrail2.size = NSMakeSize(80, 20);
    [gStack addView:gLead inGravity:NSStackViewGravityLeading];
    [gStack addView:gTrail1 inGravity:NSStackViewGravityTrailing];
    [gStack addView:gTrail2 inGravity:NSStackViewGravityTrailing];
    [gHost addSubview:gStack];
    [gHost layoutSubtreeIfNeeded];
    CHECK(fabs(gLead.frame.origin.x - 10) < 1.0);
    CHECK(fabs(NSMaxX(gTrail2.frame) - 290) < 1.0);
    CHECK(fabs(NSMaxX(gTrail1.frame) + 8 - gTrail2.frame.origin.x) < 1.0);

    visual_format();
    standard_metrics();
    alignment_rects();
    hugging();
    wrapped_text();
    sizes_across_a_stack();
    rows_of_a_form();
    window_follows_content();
    leaving_views();
    scrolled_content();
    boxed_content();
    transparent_group();

    printf("layout ok\n");
    return 0;
}
