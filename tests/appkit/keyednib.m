#import <AppKit/AppKit.h>
#include <stdio.h>

extern BOOL _bn_load_nib_at_path(NSString *, id, NSArray **);

@interface BNKeyedFixtureView : NSView
@property BOOL awakened;
@end
@implementation BNKeyedFixtureView
- (void)awakeFromNib { self.awakened = YES; }
@end

@interface BNKeyedFixtureOwner : NSObject
@property(strong) NSWindow *window;
@property(strong) BNKeyedFixtureView *outlet;
@property BOOL awakened;
@end
@implementation BNKeyedFixtureOwner
- (void)awakeFromNib { self.awakened = self.outlet.awakened && self.window != nil; }
@end

static NSDictionary *uid(unsigned index) { return @{@"CF$UID": @(index)}; }

int main(void) {
    @autoreleasepool {
        [NSApplication sharedApplication];
        NSArray *objects = @[
            @"$null",
            @{@"$class":uid(2), @"NSRoot":uid(3), @"NSConnections":uid(4)},
            @{@"$classname":@"NSIBObjectData"},
            @{@"$class":uid(13), @"NSClassName":uid(14)},
            @{@"NS.objects":@[uid(5), uid(15)]},
            @{@"$class":uid(6), @"NSSource":uid(3), @"NSDestination":uid(7), @"NSLabel":uid(8)},
            @{@"$classname":@"NSNibOutletConnector"},
            @{@"$class":uid(9), @"NSWindowTitle":uid(10), @"NSWindowRect":uid(11),
              @"NSWindowView":uid(16), @"NSWindowStyleMask":@1},
            @"window",
            @{@"$classname":@"NSWindowTemplate"},
            @"Keyed nib window",
            @"{{20, 30}, {444, 223}}",
            @"outlet",
            @{@"$classname":@"NSCustomObject"},
            @"BNKeyedFixtureOwner",
            @{@"$class":uid(6), @"NSSource":uid(3), @"NSDestination":uid(17), @"NSLabel":uid(12)},
            @{@"$class":uid(18), @"NSFrame":uid(19), @"NSSubviews":uid(20)},
            @{@"$class":uid(21), @"NSClassName":uid(22), @"NSFrame":uid(23)},
            @{@"$classname":@"NSView"},
            @"{{0, 0}, {444, 223}}",
            @{@"NS.objects":@[uid(17)]},
            @{@"$classname":@"NSCustomView"},
            @"BNKeyedFixtureView",
            @"{{2, 3}, {40, 50}}",
        ];
        NSDictionary *archive = @{@"$archiver":@"NSKeyedArchiver", @"$version":@100000,
                                   @"$top":@{@"IB.objectdata":uid(1)}, @"$objects":objects};
        NSString *path = [NSTemporaryDirectory() stringByAppendingPathComponent:
            [[[NSUUID UUID] UUIDString] stringByAppendingString:@".nib"]];
        NSData *data = [NSPropertyListSerialization dataWithPropertyList:archive
                     format:NSPropertyListBinaryFormat_v1_0 options:0 error:NULL];
        if (![data writeToFile:path atomically:YES]) return 1;
        BNKeyedFixtureOwner *owner = [[BNKeyedFixtureOwner alloc] init];
        NSArray *top = nil;
        BOOL loaded = _bn_load_nib_at_path(path, owner, &top);
        [[NSFileManager defaultManager] removeItemAtPath:path error:NULL];
        if (!loaded || !owner.awakened || ![top containsObject:owner.window] ||
            ![owner.window.title isEqualToString:@"Keyed nib window"] ||
            owner.window.styleMask != NSWindowStyleMaskTitled ||
            owner.window.contentView.subviews.firstObject != owner.outlet ||
            owner.outlet.frame.origin.x != 2 || owner.outlet.frame.size.height != 50)
            return 2;
        puts("PASS binary keyed nib decodes custom views, window, outlets and lifecycle");
        return 0;
    }
}
