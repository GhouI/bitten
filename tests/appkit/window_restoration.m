/* What windows, views, controllers and documents record of how they look,
 * and that a program whose user keeps windows gets them back at its next
 * launch, while any other starts afresh. Runs itself as that program. */
#import <AppKit/AppKit.h>
#include <stdio.h>
#include <stdlib.h>

#define CHECK(c) do { if (!(c)) { printf("FAIL %s:%d: %s\n", __FILE__, __LINE__, #c); exit(1); } } while (0)

@interface Dial : NSView
@property (copy) NSString *reading;
@property NSInteger turns;
@end
@implementation Dial
+ (NSArray<NSString *> *)restorableStateKeyPaths { return @[@"reading"]; }
+ (NSArray<Class> *)allowedClassesForRestorableStateKeyPath:(NSString *)path { return @[[NSString class]]; }
- (void)encodeRestorableStateWithCoder:(NSCoder *)coder backgroundQueue:(NSOperationQueue *)queue {
    [super encodeRestorableStateWithCoder:coder backgroundQueue:queue];
    NSInteger turns = _turns;
    [queue addOperationWithBlock:^{ [coder encodeInteger:turns forKey:@"turns"]; }];
}
- (void)restoreStateWithCoder:(NSCoder *)coder {
    [super restoreStateWithCoder:coder];
    _turns = [coder decodeIntegerForKey:@"turns"];
}
@end

static NSWindow *window;
static Dial *dial;
static NSTabView *tabs;
@interface Program : NSObject <NSApplicationDelegate, NSWindowDelegate, NSWindowRestoration>
@property NSString *phase, *heard;
@end
@implementation Program
+ (void)make {
    window = [[NSWindow alloc] initWithContentRect:NSMakeRect(40, 40, 300, 200) styleMask:NSWindowStyleMaskTitled | NSWindowStyleMaskResizable
                                           backing:NSBackingStoreBuffered defer:NO];
    window.identifier = @"main";
    window.restorationClass = self;
    window.delegate = (id)NSApp.delegate;
    dial = [[Dial alloc] initWithFrame:NSMakeRect(0, 0, 50, 50)];
    dial.identifier = @"dial";
    tabs = [[NSTabView alloc] initWithFrame:NSMakeRect(60, 0, 200, 150)];
    for (NSString *name in @[@"a", @"b", @"c"]) [tabs addTabViewItem:[[NSTabViewItem alloc] initWithIdentifier:name]];
    [window.contentView addSubview:tabs];
    [window.contentView addSubview:dial];
}
+ (void)restoreWindowWithIdentifier:(NSString *)identifier state:(NSCoder *)state completionHandler:(void (^)(NSWindow *, NSError *))done {
    if (![identifier isEqual:@"main"]) return done(nil, [NSError errorWithDomain:NSCocoaErrorDomain code:4 userInfo:nil]);
    [self make];
    done(window, nil);
}
- (BOOL)applicationSupportsSecureRestorableState:(NSApplication *)app { return YES; }
- (void)application:(NSApplication *)app willEncodeRestorableState:(NSCoder *)coder { [coder encodeObject:@"mine" forKey:@"app"]; }
- (void)application:(NSApplication *)app didDecodeRestorableState:(NSCoder *)coder {
    _heard = [coder decodeObjectOfClass:[NSString class] forKey:@"app"];
}
- (void)window:(NSWindow *)w willEncodeRestorableState:(NSCoder *)coder { [coder encodeObject:@"extra" forKey:@"note"]; }
- (void)window:(NSWindow *)w didDecodeRestorableState:(NSCoder *)coder {
    CHECK([[coder decodeObjectOfClass:[NSString class] forKey:@"note"] isEqual:@"extra"]);
    _heard = [_heard stringByAppendingString:@"+window"];
}
- (void)applicationDidFinishLaunching:(NSNotification *)n {
    if ([_phase isEqual:@"save"]) {
        CHECK(!window);
        [Program make];
        [window setFrame:NSMakeRect(90, 80, 420, 310) display:YES];
        dial.reading = @"seven";
        dial.turns = 7;
        [tabs selectTabViewItemAtIndex:2];
        [window makeKeyAndOrderFront:nil];
    } else if ([_phase isEqual:@"back"]) {
        CHECK(window && window.isVisible && NSEqualRects(window.frame, NSMakeRect(90, 80, 420, 310)));
        CHECK([dial.reading isEqual:@"seven"] && dial.turns == 7 && [tabs.selectedTabViewItem.identifier isEqual:@"c"]);
        CHECK([_heard isEqual:@"mine+window"]);
    } else {
        CHECK(!window && !_heard);
    }
    [NSApp terminate:nil];
}
@end

static int launched(NSString *phase, BOOL keeps, NSString *home) {
    NSTask *task = [NSTask new];
    task.executableURL = [NSBundle mainBundle].executableURL;
    task.arguments = @[phase, @"-NSQuitAlwaysKeepsWindows", keeps ? @"YES" : @"NO"];
    NSMutableDictionary *environment = [[NSProcessInfo processInfo].environment mutableCopy];
    environment[@"HOME"] = environment[@"CFFIXED_USER_HOME"] = home;
    task.environment = environment;
    CHECK([task launchAndReturnError:NULL]);
    [task waitUntilExit];
    return task.terminationStatus;
}

int main(int argc, char **argv) {
    @autoreleasepool {
        NSApplication *app = [NSApplication sharedApplication];
        if (argc > 1) {
            Program *program = [Program new];
            program.phase = @(argv[1]);
            app.delegate = program;
            [app run];
            return 3;
        }
        // by hand, as programs with their own files do
        NSWindow *w = [[NSWindow alloc] initWithContentRect:NSMakeRect(30, 30, 200, 100) styleMask:NSWindowStyleMaskTitled | NSWindowStyleMaskResizable
                                                    backing:NSBackingStoreBuffered defer:NO];
        NSWindow *bare = [[NSWindow alloc] initWithContentRect:NSMakeRect(0, 0, 9, 9) styleMask:0 backing:NSBackingStoreBuffered defer:NO];
        CHECK(w.isRestorable && !bare.isRestorable && !w.restorationClass);
        bare.restorable = YES;
        CHECK(bare.isRestorable);
        NSRect frame = NSMakeRect(70, 60, 260, 190);
        [w setFrame:frame display:NO];
        NSKeyedArchiver *out = [[NSKeyedArchiver alloc] initRequiringSecureCoding:YES];
        [w encodeRestorableStateWithCoder:out];
        [out finishEncoding];
        [w setFrame:NSMakeRect(0, 0, 100, 100) display:NO];
        [w invalidateRestorableState];
        [w restoreStateWithCoder:[[NSKeyedUnarchiver alloc] initForReadingFromData:out.encodedData error:NULL]];
        CHECK(NSEqualRects(w.frame, frame));
        CHECK([NSResponder restorableStateKeyPaths].count == 0);

        NSString *home = [NSTemporaryDirectory() stringByAppendingPathComponent:[NSUUID UUID].UUIDString];
        [[NSFileManager defaultManager] createDirectoryAtPath:home withIntermediateDirectories:YES attributes:nil error:NULL];
        CHECK(launched(@"save", YES, home) == 0);
        CHECK(launched(@"back", YES, home) == 0);
        CHECK(launched(@"none", NO, home) == 0);  // and forgets what was kept
        CHECK(launched(@"none", YES, home) == 0);
        [[NSFileManager defaultManager] removeItemAtPath:home error:NULL];
    }
    puts("window restoration ok");
    return 0;
}
