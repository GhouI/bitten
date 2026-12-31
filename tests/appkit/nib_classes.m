/* Nib objects read themselves through -initWithCoder:, a program's own
 * subclasses included, with the keys Interface Builder writes. */
#import <AppKit/AppKit.h>
#import <objc/message.h>
#include <stdio.h>
#include <stdlib.h>

#define CHECK(c) do { if (!(c)) { printf("FAIL %s:%d: %s\n", __FILE__, __LINE__, #c); exit(1); } } while (0)
#define SEND(ret, o, sel) ((ret (*)(id, SEL))objc_msgSend)(o, @selector(sel))

@interface NSView (Coding)
- (instancetype)initWithCoder:(NSCoder *)coder;
@end
@interface GaugeView : NSView
@property BOOL fromCoder, fromFrame, hadSubviews;
@property (copy) NSString *caption;
@property NSInteger limit;
@end
@implementation GaugeView
- (instancetype)initWithFrame:(NSRect)frame {
    self.fromFrame = YES;
    return [super initWithFrame:frame];
}
- (instancetype)initWithCoder:(NSCoder *)coder {
    if ((self = [super initWithCoder:coder])) {
        self.fromCoder = YES;
        self.hadSubviews = self.subviews.count == 1;
    }
    return self;
}
@end

@interface Owner : NSObject <NSSplitViewDelegate>
@property (strong) NSView *root;
@property (strong) GaugeView *gauge;
@property (strong) NSTextField *field;
@property (strong) NSStepper *stepper;
@property (strong) NSTableView *table;
@property (strong) NSSplitView *split;
@end
@implementation Owner
- (BOOL)splitView:(NSSplitView *)s shouldAdjustSizeOfSubview:(NSView *)v {
    return v != s.arrangedSubviews.firstObject;
}
@end

@interface ResizingOwner : Owner
@property CGFloat initialWidth;
@end
@implementation ResizingOwner
- (void)splitView:(NSSplitView *)s resizeSubviewsWithOldSize:(NSSize)old {
    NSView *first = s.arrangedSubviews[0];
    self.initialWidth = first.frame.size.width;
    CGFloat x = ([s isSubviewCollapsed:first] ? 0 : self.initialWidth) + s.dividerThickness;
    s.arrangedSubviews[1].frame = NSMakeRect(x, 0, s.bounds.size.width - x, s.bounds.size.height);
}
@end

static NSMutableArray *objects;
static NSMutableDictionary *classes;

static NSDictionary *uid(NSUInteger i) { return @{@"CF$UID" : @(i)}; }
static NSDictionary *put(id o) {
    [objects addObject:o];
    return uid(objects.count - 1);
}
static NSDictionary *add(NSString *cls, NSDictionary *keys) {
    if (!classes[cls]) classes[cls] = put(@{@"$classname" : cls});
    NSMutableDictionary *d = [keys mutableCopy];
    d[@"$class"] = classes[cls];
    return put(d);
}
static NSDictionary *array(NSArray *refs) { return add(@"NSArray", @{@"NS.objects" : refs}); }
static NSDictionary *outlet(NSDictionary *from, NSString *label, NSDictionary *to) {
    return add(@"NSNibOutletConnector", @{@"NSSource" : from, @"NSDestination" : to, @"NSLabel" : put(label)});
}

int main(void) {
    @autoreleasepool {
        [NSApplication sharedApplication];
        objects = [@[ @"$null" ] mutableCopy];
        classes = [NSMutableDictionary dictionary];

        NSDictionary *owner = add(@"NSCustomObject", @{@"NSClassName" : put(@"Owner")});
        NSDictionary *child = add(@"NSView", @{@"NSFrame" : put(@"{{1, 1}, {5, 5}}"), @"NSvFlags" : @268});
        NSUInteger rootIndex = objects.count;
        [objects addObject:@"reserved"];
        NSUInteger gaugeIndex = objects.count;
        [objects addObject:@"reserved"];
        NSDictionary *guide = add(@"NSLayoutGuide", @{@"NSLayoutGuideIdentifier" : put(@"NSViewSafeAreaLayoutGuide")});
        NSDictionary *pin = add(@"NSLayoutConstraint", @{
            @"NSFirstItem" : uid(gaugeIndex), @"NSFirstAttributeV2" : @(NSLayoutAttributeTop),
            @"NSSecondItem" : guide, @"NSSecondAttributeV2" : @(NSLayoutAttributeTop),
        });

        NSDictionary *cell = add(@"NSTextFieldCell", @{
            @"NSCellFlags" : @342884417, @"NSCellFlags2" : @272630784, @"NSContents" : put(@"typed"),
            @"NSDrawsBackground" : @YES, @"NSPlaceholderString" : put(@"name"),
        });
        NSDictionary *field = add(@"NSTextField", @{
            @"NSFrame" : put(@"{{10, 10}, {120, 22}}"), @"NSvFlags" : @((int)0x80000109), @"NSEnabled" : @YES, @"NSCell" : cell,
        });
        NSDictionary *stepper = add(@"NSStepper", @{
            @"NSFrame" : put(@"{{140, 10}, {15, 22}}"), @"NSEnabled" : @YES,
            @"NSCell" : add(@"NSStepperCell", @{@"NSValue" : @14.0, @"NSMinValue" : @14.0, @"NSMaxValue" : @31.0, @"NSIncrement" : @2.0}),
        });
        NSDictionary *column = add(@"NSTableColumn", @{
            @"NSIdentifier" : put(@"size"), @"NSWidth" : @64.0, @"NSMinWidth" : @16.0, @"NSMaxWidth" : @300.0,
            @"NSHeaderCell" : add(@"NSTableHeaderCell", @{@"NSCellFlags" : @75497536, @"NSContents" : put(@"Size")}),
        });
        NSDictionary *table = add(@"NSTableView", @{
            @"NSFrame" : put(@"{{0, 40}, {200, 60}}"), @"NSRowHeight" : @24.0, @"NSTableColumns" : array(@[ column ]),
        });
        NSString *key = @"NSSplitView Subview Frames Nib Split";
        [[NSUserDefaults standardUserDefaults] setObject:@[ @"0, 0, 80, 100, NO, NO", @"81, 0, 419, 100, NO, NO" ] forKey:key];
        NSDictionary *split = add(@"NSSplitView", @{
            @"NSFrameSize" : put(@"{200, 100}"), @"NSIsVertical" : @YES, @"NSDividerStyle" : @(NSSplitViewDividerStyleThin),
            @"NSAutosaveName" : put(@"Nib Split"), @"NSSubviews" : array(@[
                add(@"NSView", @{@"NSFrameSize" : put(@"{60, 100}")}),
                add(@"NSView", @{@"NSFrameSize" : put(@"{139, 100}")}),
            ]),
        });

        objects[gaugeIndex] = @{
            @"$class" : (add(@"NSClassSwapper", @{}), classes[@"NSClassSwapper"]),
            @"NSClassName" : put(@"GaugeView"), @"NSOriginalClassName" : put(@"NSView"),
            @"NSFrame" : put(@"{{0, 0}, {40, 30}}"), @"NSvFlags" : @274, @"NSSubviews" : array(@[ child ]),
        };
        objects[rootIndex] = @{
            @"$class" : classes[@"NSView"], @"NSFrameSize" : put(@"{200, 120}"),
            @"NSSubviews" : array(@[ uid(gaugeIndex), field, stepper, table, split ]),
            @"NSViewLayoutGuides" : array(@[ guide ]), @"NSViewConstraints" : array(@[ pin ]),
        };
        NSDictionary *root = uid(rootIndex), *gauge = uid(gaugeIndex);
        NSArray *connections = @[
            outlet(owner, @"root", root), outlet(owner, @"gauge", gauge), outlet(owner, @"field", field),
            outlet(owner, @"stepper", stepper), outlet(owner, @"table", table),
            outlet(owner, @"split", split), outlet(split, @"delegate", owner),
            add(@"NSIBHelpConnector", @{@"NSDestination" : field, @"NSFile" : put(@"NSToolTipHelpKey"), @"NSMarker" : put(@"Your name")}),
            add(@"NSIBUserDefinedRuntimeAttributesConnector", @{
                @"NSObject" : gauge, @"NSKeyPaths" : array(@[ put(@"caption"), put(@"limit") ]),
                @"NSValues" : array(@[ put(@"Speed"), put(@7) ]),
            }),
        ];
        NSDictionary *data = add(@"NSIBObjectData", @{
            @"NSRoot" : owner, @"NSConnections" : array(connections), @"NSObjectsKeys" : array(@[ root ]),
            @"NSObjectsValues" : array(@[ owner ]),
        });
        NSDictionary *plist = @{
            @"$archiver" : @"NSKeyedArchiver", @"$version" : @100000, @"$top" : @{@"IB.objectdata" : data}, @"$objects" : objects,
        };
        NSData *nibData = [NSPropertyListSerialization dataWithPropertyList:plist format:NSPropertyListBinaryFormat_v1_0
                                                                    options:0 error:NULL];
        CHECK(nibData != nil);

        NSNib *nib = [[NSNib alloc] initWithNibData:nibData bundle:nil];
        Owner *o = [Owner new];
        NSArray *top = nil;
        CHECK([nib instantiateWithOwner:o topLevelObjects:&top]);
        CHECK(top.count == 1 && top[0] == o.root);

        CHECK([o.gauge isKindOfClass:[GaugeView class]]);
        CHECK(o.gauge.fromCoder && !o.gauge.fromFrame && o.gauge.hadSubviews);
        CHECK(o.gauge.superview == o.root && o.gauge.frame.size.width == 40);
        CHECK(o.gauge.autoresizingMask == (NSViewWidthSizable | NSViewHeightSizable));
        CHECK([o.gauge.caption isEqualToString:@"Speed"] && o.gauge.limit == 7);

        CHECK(o.root.constraints.count == 1 && o.root.constraints[0].firstItem == o.gauge);
        CHECK(o.root.constraints[0].secondItem == o.root.safeAreaLayoutGuide);

        CHECK(o.field.isEditable && o.field.isSelectable && o.field.isBezeled && o.field.drawsBackground);
        CHECK(o.field.isHidden && o.field.isEnabled && o.field.autoresizingMask == (NSViewMinXMargin | NSViewMinYMargin));
        CHECK([o.field.stringValue isEqualToString:@"typed"] && [o.field.placeholderString isEqualToString:@"name"]);
        CHECK([o.field.toolTip isEqualToString:@"Your name"]);

        CHECK(SEND(double, o.stepper, minValue) == 14 && SEND(double, o.stepper, maxValue) == 31);
        CHECK(SEND(double, o.stepper, increment) == 2 && o.stepper.doubleValue == 14);

        NSArray *columns = SEND(id, o.table, tableColumns);
        CHECK(columns.count == 1 && SEND(double, o.table, rowHeight) == 24);
        CHECK([SEND(id, columns[0], identifier) isEqual:@"size"] && [SEND(id, columns[0], title) isEqual:@"Size"]);
        CHECK(SEND(double, columns[0], width) == 64);
        CHECK(o.split.delegate == o && [o.split.autosaveName isEqual:@"Nib Split"]);
        [o.split setFrameSize:NSMakeSize(450, 100)];
        CHECK(o.split.arrangedSubviews[0].frame.size.width == 80);
        CHECK(o.split.arrangedSubviews[1].frame.size.width == 369);

        /* Each instantiation makes its own objects. */
        Owner *again = [Owner new];
        CHECK([nib instantiateWithOwner:again topLevelObjects:NULL] && again.gauge && again.gauge != o.gauge);
        [again.split layoutSubtreeIfNeeded];
        CHECK(again.split.arrangedSubviews[0].frame.size.width == 80);

        NSUserDefaults *defaults = [NSUserDefaults standardUserDefaults];
        NSArray *sizes = @[ @"0, 0, 80, 100, NO, NO", @"81, 0, 119, 100, NO, NO" ];
        [defaults setObject:sizes forKey:key];
        ResizingOwner *custom = [ResizingOwner new];
        CHECK([nib instantiateWithOwner:custom topLevelObjects:NULL]);
        [custom.split setFrameSize:NSMakeSize(500, 100)];
        CHECK(custom.initialWidth == 80 && custom.split.arrangedSubviews[1].frame.size.width == 419);
        CHECK([[[defaults arrayForKey:key][0] componentsSeparatedByString:@", "][2] doubleValue] == 80);

        [defaults setObject:@[ @"0, 0, 80, 100, YES, YES", @"1, 0, 199, 100, NO, NO" ] forKey:key];
        ResizingOwner *shut = [ResizingOwner new];
        CHECK([nib instantiateWithOwner:shut topLevelObjects:NULL]);
        [shut.split setFrameSize:NSMakeSize(500, 100)];
        CHECK([shut.split isSubviewCollapsed:shut.split.arrangedSubviews[0]]);
        CHECK(shut.split.arrangedSubviews[0].isHidden && shut.split.arrangedSubviews[1].frame.size.width == 499);
        CHECK([[defaults arrayForKey:key][0] hasSuffix:@", YES, YES"]);

        [defaults setObject:sizes forKey:key];
        Owner *adjusted = [Owner new];
        CHECK([nib instantiateWithOwner:adjusted topLevelObjects:NULL]);
        [adjusted.split adjustSubviews];
        CHECK(adjusted.split.arrangedSubviews[0].frame.size.width == 80);

        Owner *zero = [Owner new];
        CHECK([nib instantiateWithOwner:zero topLevelObjects:NULL]);
        [zero.split setFrameSize:NSMakeSize(0, 100)];
        CHECK([[defaults arrayForKey:key] isEqual:sizes]);
        [zero.split setFrameSize:NSMakeSize(500, 100)];
        CHECK(zero.split.arrangedSubviews[0].frame.size.width == 80);
        [defaults removeObjectForKey:key];
        printf("nib_classes ok\n");
    }
    return 0;
}
