// The applications a program can find: in the Applications folders, brought
// along inside it, and the one it is inside of; what each opens; and starting
// them for real, with their files and links. This program runs again as an
// application of its own to receive what the first sends it.
#import <AppKit/AppKit.h>
#import <UniformTypeIdentifiers/UniformTypeIdentifiers.h>
#include <signal.h>
#include <stdio.h>
#include <stdlib.h>
#include <unistd.h>

#define CHECK(c) do { if (!(c)) { printf("FAIL %s:%d: %s\n", __FILE__, __LINE__, #c); exit(1); } } while (0)
#define SAME(a, b) do { id x = (a), y = (b); if (x != y && ![x isEqual:y]) { printf("FAIL %s:%d: %s is %s\n", __FILE__, __LINE__, #a, [[x description] UTF8String]); exit(1); } } while (0)

typedef int OSStatus;
typedef unsigned OSType, UInt32;
CFStringRef LSCopyDefaultRoleHandlerForContentType(CFStringRef, UInt32), LSCopyDefaultHandlerForURLScheme(CFStringRef);
CFArrayRef LSCopyAllRoleHandlersForContentType(CFStringRef, UInt32), LSCopyAllHandlersForURLScheme(CFStringRef);
OSStatus LSCanURLAcceptURL(CFURLRef, CFURLRef, UInt32, UInt32, Boolean *), LSGetApplicationForURL(CFURLRef, UInt32, void *, CFURLRef *);
OSStatus LSFindApplicationForInfo(OSType, CFStringRef, CFStringRef, void *, CFURLRef *), LSOpenCFURLRef(CFURLRef, CFURLRef *);
OSStatus LSCopyKindStringForTypeInfo(OSType, OSType, CFStringRef, CFStringRef *), LSCopyDisplayNameForURL(CFURLRef, CFStringRef *);
CFURLRef LSCopyDefaultApplicationURLForContentType(CFStringRef, UInt32, CFErrorRef *);
struct spec { CFURLRef app; CFArrayRef items; const void *params; UInt32 flags; void *async; };
OSStatus LSOpenFromURLSpec(const struct spec *, CFURLRef *);
enum { Viewer = 2, Editor = 4, All = 0xffffffff, NotFound = -10814 };

static NSFileManager *files;
static NSWorkspace *workspace;
static NSString *folder;

static BOOL waited(BOOL (^done)(void)) {
    for (int i = 0; i < 1500 && !done(); i++) [[NSRunLoop currentRunLoop] runUntilDate:[NSDate dateWithTimeIntervalSinceNow:0.01]];
    return done();
}
static NSString *text(NSString *path) { return [NSString stringWithContentsOfFile:path encoding:NSUTF8StringEncoding error:NULL]; }
/* An application whose program is a shell script. */
static NSURL *application(NSString *path, NSDictionary *more, NSString *script) {
    NSMutableDictionary *info = [@{@"CFBundleExecutable" : @"run", @"CFBundlePackageType" : @"APPL"} mutableCopy];
    [info addEntriesFromDictionary:more];
    NSString *run = [path stringByAppendingPathComponent:@"Contents/MacOS/run"];
    CHECK([files createDirectoryAtPath:run.stringByDeletingLastPathComponent withIntermediateDirectories:YES attributes:nil error:NULL]);
    CHECK([info writeToFile:[path stringByAppendingPathComponent:@"Contents/Info.plist"] atomically:YES]);
    CHECK([[@"#!/bin/sh\n" stringByAppendingString:script] writeToFile:run atomically:YES encoding:NSUTF8StringEncoding error:NULL]);
    CHECK([files setAttributes:@{NSFilePosixPermissions : @0755} ofItemAtPath:run error:NULL]);
    return [NSURL fileURLWithPath:path];
}
static NSDictionary *kind(NSArray *types, NSString *role, NSString *rank) {
    return @{@"LSItemContentTypes" : types, @"CFBundleTypeRole" : role, @"LSHandlerRank" : rank};
}

/* ---- as the application that is started ---- */

@interface Child : NSObject <NSApplicationDelegate>
@end
@implementation Child {
    NSMutableArray *_said;
    BOOL _launched, _asked;
}
- (void)application:(NSApplication *)app openURLs:(NSArray<NSURL *> *)urls {
    if (!_said) _said = [NSMutableArray array];
    for (NSURL *url in urls) [_said addObject:[NSString stringWithFormat:@"%@ %@", _launched ? @"later" : @"launch", url.isFileURL ? url.lastPathComponent : url.absoluteString]];
    if (_asked) [self finish];
}
- (BOOL)applicationShouldOpenUntitledFile:(NSApplication *)app {
    [_said addObject:@"untitled"];
    return NO;
}
- (void)applicationDidFinishLaunching:(NSNotification *)n {
    _launched = YES;
    dispatch_async(dispatch_get_main_queue(), ^{ [self look]; });
}
- (void)look {
    NSURL *me = [NSBundle mainBundle].bundleURL;
    if (getenv("BITTEN_LAUNCH_URLS")) [_said addObject:@"left in the environment"];
    if (![[workspace URLForApplicationWithBundleIdentifier:@"test.bitten.inside"].lastPathComponent isEqual:@"Inside.app"]) [_said addObject:@"no login item"];
    if (![[workspace URLForApplicationWithBundleIdentifier:@"test.bitten.child"] isEqual:me]) [_said addObject:@"not itself"];
    if (![[workspace fullPathForApplication:@"Around"].lastPathComponent isEqual:@"Around.app"]) [_said addObject:@"nothing around"];
    if (![(__bridge_transfer NSString *)LSCopyDefaultHandlerForURLScheme(CFSTR("bn-child")) isEqual:@"test.bitten.child"]) [_said addObject:@"no scheme"];
    _asked = YES;
    if (![workspace openURL:[NSURL URLWithString:@"bn-child:again"]]) [_said addObject:@"refused"];
}
- (void)finish {
    [[_said componentsJoinedByString:@"\n"] writeToFile:@(getenv("BN_OUT")) atomically:YES encoding:NSUTF8StringEncoding error:NULL];
    [NSApp terminate:nil];
}
@end

/* ---- as the one that starts it ---- */

static void test_finding(void) {
    NSString *own = [NSHomeDirectory() stringByAppendingPathComponent:@"Applications"];
    NSURL *reader = application([own stringByAppendingPathComponent:@"Bn Reader.app"], @{
        @"CFBundleIdentifier" : @"test.bitten.reader",
        @"CFBundleDocumentTypes" : @[ kind(@[ @"public.text" ], @"Viewer", @"Alternate"), kind(@[ @"public.png" ], @"Editor", @"None") ],
    }, @"exit 0\n");
    NSURL *writer = application([own stringByAppendingPathComponent:@"Bn Writer.app"], @{
        @"CFBundleIdentifier" : @"test.bitten.writer",
        @"CFBundleDocumentTypes" : @[ kind(@[ @"public.plain-text" ], @"Editor", @"Owner"), @{@"CFBundleTypeExtensions" : @[ @"bnx" ], @"CFBundleTypeRole" : @"Editor"} ],
        @"CFBundleURLTypes" : @[ @{@"CFBundleURLSchemes" : @[ @"bn-write" ]}, @"not a dictionary" ],
    }, @"exit 0\n");
    application([own stringByAppendingPathComponent:@"Bn Broken.app"], @{@"CFBundleIdentifier" : @"test.bitten.broken", @"CFBundleExecutable" : @"gone"}, @"");

    SAME([workspace URLForApplicationWithBundleIdentifier:@"test.bitten.reader"], reader);
    SAME([workspace URLsForApplicationsWithBundleIdentifier:@"test.bitten.reader"], @[ reader ]);
    SAME([workspace URLsForApplicationsWithBundleIdentifier:@"test.bitten.none"], @[]);
    SAME([workspace URLForApplicationWithBundleIdentifier:@"test.bitten.broken"], nil);
    SAME([workspace fullPathForApplication:@"Bn Writer"], writer.path);
    SAME([workspace fullPathForApplication:@"Bn Writer.app"], writer.path);
    SAME([workspace fullPathForApplication:writer.path], writer.path);
    SAME([workspace fullPathForApplication:@"Bn Nothing"], nil);

    NSURL *note = [NSURL fileURLWithPath:[folder stringByAppendingPathComponent:@"note.txt"]], *odd = [NSURL fileURLWithPath:[folder stringByAppendingPathComponent:@"a.bnx"]];
    CHECK([@"hello" writeToURL:note atomically:YES encoding:NSUTF8StringEncoding error:NULL] && [@"x" writeToURL:odd atomically:YES encoding:NSUTF8StringEncoding error:NULL]);
    SAME([workspace URLsForApplicationsToOpenURL:note], (@[ writer, reader ])); // the owner first
    SAME([workspace URLForApplicationToOpenURL:odd], writer);
    SAME([workspace URLForApplicationToOpenURL:[NSURL URLWithString:@"BN-Write:x"]], writer);
    SAME([workspace URLForApplicationToOpenURL:[NSURL fileURLWithPath:folder]], nil);
    SAME([workspace URLsForApplicationsToOpenContentType:[UTType typeWithIdentifier:@"public.html"]], @[ reader ]);
    SAME([workspace URLForApplicationToOpenContentType:[UTType typeWithIdentifier:@"public.png"]], nil); // ranked None

    SAME((__bridge_transfer id)LSCopyDefaultRoleHandlerForContentType(CFSTR("public.plain-text"), All), @"test.bitten.writer");
    SAME((__bridge_transfer id)LSCopyDefaultRoleHandlerForContentType(CFSTR("public.plain-text"), Viewer), @"test.bitten.reader");
    SAME((__bridge_transfer id)LSCopyAllRoleHandlersForContentType(CFSTR("public.plain-text"), All), (@[ @"test.bitten.writer", @"test.bitten.reader" ]));
    CHECK(!LSCopyAllRoleHandlersForContentType(CFSTR("public.png"), All) && !LSCopyDefaultRoleHandlerForContentType(NULL, All));
    SAME((__bridge_transfer id)LSCopyAllHandlersForURLScheme(CFSTR("bn-write")), @[ @"test.bitten.writer" ]);
    CHECK(!LSCopyDefaultHandlerForURLScheme(CFSTR("bn-none")));
    CFErrorRef why = NULL;
    CHECK(!LSCopyDefaultApplicationURLForContentType(CFSTR("public.png"), All, &why) && CFErrorGetCode(why) == NotFound);
    Boolean takes = 0;
    CHECK(!LSCanURLAcceptURL((__bridge CFURLRef)note, (__bridge CFURLRef)reader, Viewer, 1, &takes) && takes);
    CHECK(!LSCanURLAcceptURL((__bridge CFURLRef)note, (__bridge CFURLRef)reader, Editor, 1, &takes) && !takes);
    CFURLRef found = NULL;
    CHECK(!LSGetApplicationForURL((__bridge CFURLRef)note, All, NULL, &found));
    SAME((__bridge_transfer id)found, writer);
    CHECK(!LSFindApplicationForInfo(0, NULL, CFSTR("Bn Reader.app"), NULL, &found));
    SAME((__bridge_transfer id)found, reader);
    CHECK(LSFindApplicationForInfo(0, CFSTR("test.bitten.none"), NULL, NULL, &found) == NotFound && !found);
    CFStringRef said = NULL;
    CHECK(!LSCopyKindStringForTypeInfo(0, 0, CFSTR("txt"), &said) && CFStringGetLength(said));
    CHECK(!LSCopyDisplayNameForURL((__bridge CFURLRef)note, &said));
    SAME((__bridge_transfer id)said, @"note.txt");
}

static void test_starting(void) {
    NSString *out = [folder stringByAppendingPathComponent:@"out"];
    NSURL *app = application([folder stringByAppendingPathComponent:@"Slow.app"], @{@"CFBundleIdentifier" : @"test.bitten.slow", @"CFBundleName" : @"Slow One"},
                             [NSString stringWithFormat:@"echo \"$1 $COLOUR $BITTEN_LAUNCH_URLS\" > '%@.part' && mv '%@.part' '%@'\nexec sleep 100\n", out, out, out]);
    NSMutableArray *heard = [NSMutableArray array];
    for (NSString *name in @[ NSWorkspaceWillLaunchApplicationNotification, NSWorkspaceDidLaunchApplicationNotification, NSWorkspaceDidTerminateApplicationNotification ])
        [workspace.notificationCenter addObserverForName:name object:workspace queue:nil usingBlock:^(NSNotification *n) {
            [heard addObject:@[ name, [n.userInfo[NSWorkspaceApplicationKey] bundleIdentifier] ?: @"" ]];
        }];
    NSWorkspaceOpenConfiguration *how = [NSWorkspaceOpenConfiguration configuration];
    how.arguments = @[ @"--one" ];
    how.environment = @{@"COLOUR" : @"red"};
    __block NSRunningApplication *running = nil;
    [workspace openApplicationAtURL:app configuration:how completionHandler:^(NSRunningApplication *made, NSError *error) { running = error ? nil : made; }];
    CHECK(waited(^{ return (BOOL)(running && [files fileExistsAtPath:out]); }));
    SAME(text(out), @"--one red \n");
    CHECK(running.processIdentifier > 0 && running.processIdentifier != getpid() && !kill(running.processIdentifier, 0));
    SAME(running.bundleIdentifier, @"test.bitten.slow");
    SAME(running.localizedName, @"Slow One");
    SAME(running.bundleURL, app);
    CHECK(!running.terminated && running.launchDate && !running.active && workspace.runningApplications.count == 2);
    SAME([NSRunningApplication runningApplicationsWithBundleIdentifier:@"test.bitten.slow"], @[ running ]);
    SAME([NSRunningApplication runningApplicationWithProcessIdentifier:running.processIdentifier], running);
    SAME([NSRunningApplication runningApplicationWithProcessIdentifier:1], nil);
    CHECK(workspace.launchedApplications.count == 2 && [workspace.activeApplication[@"NSApplicationProcessIdentifier"] intValue] == getpid());

    /* asked for again, it is the same one; or another when that is asked for */
    CHECK([workspace launchApplication:app.path] && workspace.runningApplications.count == 2);
    NSError *error = nil;
    NSRunningApplication *second = [workspace launchApplicationAtURL:app options:NSWorkspaceLaunchNewInstance configuration:@{} error:&error];
    CHECK(second && !error && ![second isEqual:running] && workspace.runningApplications.count == 3);
    CHECK([running terminate] && [second forceTerminate]);
    CHECK(waited(^{ return (BOOL)(running.terminated && second.terminated); }) && workspace.runningApplications.count == 1);
    CHECK(![running terminate]);
    NSArray *will = @[ NSWorkspaceWillLaunchApplicationNotification, @"test.bitten.slow" ], *did = @[ NSWorkspaceDidLaunchApplicationNotification, @"test.bitten.slow" ];
    NSArray *ended = @[ NSWorkspaceDidTerminateApplicationNotification, @"test.bitten.slow" ];
    SAME(heard, (@[ will, did, will, did, ended, ended ]));

    /* what is not there is an error, not a success */
    NSURL *gone = [NSURL fileURLWithPath:[folder stringByAppendingPathComponent:@"Gone.app"]];
    CHECK(![workspace launchApplicationAtURL:gone options:0 configuration:@{} error:&error] && error.code == NSFileNoSuchFileError);
    CHECK(![workspace launchApplication:@"Bn Nothing"] && ![workspace openURL:gone] && ![workspace openFile:@"/nowhere/at/all"]);
    CHECK(![workspace openURL:[NSURL URLWithString:@"bn-none:x"]] && ![workspace openFile:folder]);
    __block NSError *told = nil;
    [workspace openApplicationAtURL:gone configuration:how completionHandler:^(NSRunningApplication *made, NSError *e) { told = made ? nil : e; }];
    CHECK(waited(^{ return (BOOL)(told != nil); }));
    CHECK(LSOpenCFURLRef((__bridge CFURLRef)gone, NULL) == NotFound);
}

static void test_sending(void) {
    NSString *out = [folder stringByAppendingPathComponent:@"child"], *around = [folder stringByAppendingPathComponent:@"Around.app"];
    application(around, @{@"CFBundleIdentifier" : @"test.bitten.around"}, @"exit 0\n");
    NSString *path = [around stringByAppendingPathComponent:@"Contents/Library/LoginItems/Child.app"];
    NSURL *app = application(path, @{@"CFBundleIdentifier" : @"test.bitten.child", @"CFBundleURLTypes" : @[ @{@"CFBundleURLSchemes" : @[ @"bn-child" ]} ]}, @"");
    application([path stringByAppendingPathComponent:@"Contents/Library/LoginItems/Inside.app"], @{@"CFBundleIdentifier" : @"test.bitten.inside"}, @"exit 0\n");
    NSString *run = [path stringByAppendingPathComponent:@"Contents/MacOS/run"];
    CHECK([files removeItemAtPath:run error:NULL] && [files copyItemAtPath:[NSBundle mainBundle].executablePath toPath:run error:NULL]);
    setenv("BN_OUT", out.fileSystemRepresentation, 1);
    NSURL *note = [NSURL fileURLWithPath:[folder stringByAppendingPathComponent:@"note.txt"]], *link = [NSURL URLWithString:@"bn-child:first?a=b%20c"];
    NSString *want = @"launch bn-child:first?a=b%20c\nlaunch note.txt\nlater bn-child:again";

    NSError *error = nil;
    NSRunningApplication *made = [workspace openURLs:@[ note, link ] withApplicationAtURL:app options:0 configuration:@{} error:&error];
    CHECK(made && !error && waited(^{ return (BOOL)([files fileExistsAtPath:out] && made.terminated); }));
    SAME(text(out), want);
    CHECK([files removeItemAtPath:out error:NULL]);
    struct spec spec = {(__bridge CFURLRef)app, (__bridge CFArrayRef)@[ link, note ], NULL, 0, NULL};
    CFURLRef launched = NULL;
    CHECK(!LSOpenFromURLSpec(&spec, &launched));
    SAME((__bridge_transfer id)launched, app);
    CHECK(waited(^{ return [files fileExistsAtPath:out]; }));
    SAME(text(out), want);
}

static void test_files(void) {
    NSString *note = [folder stringByAppendingPathComponent:@"note.txt"], *other = [folder stringByAppendingPathComponent:@"other"];
    NSError *error = nil;
    SAME([workspace typeOfFile:note error:NULL], @"public.plain-text");
    CHECK([files createSymbolicLinkAtPath:[folder stringByAppendingPathComponent:@"link.txt"] withDestinationPath:note error:NULL]);
    SAME([workspace typeOfFile:[folder stringByAppendingPathComponent:@"link.txt"] error:NULL], @"public.symlink");
    CHECK(![workspace typeOfFile:@"/nowhere/at/all" error:&error] && error);
    CHECK([workspace type:@"public.plain-text" conformsToType:@"public.text"] && ![workspace type:@"public.text" conformsToType:@"public.plain-text"]);
    CHECK([workspace filenameExtension:@"txt" isValidForType:@"public.plain-text"] && ![workspace filenameExtension:@"png" isValidForType:@"public.plain-text"]);
    SAME([workspace preferredFilenameExtensionForType:@"public.png"], @"png");
    CHECK([workspace localizedDescriptionForType:@"public.png"].length);

    CHECK([files createDirectoryAtPath:other withIntermediateDirectories:YES attributes:nil error:NULL]);
    NSInteger tag = 7;
    NSString *there = [other stringByAppendingPathComponent:@"note.txt"];
    CHECK([workspace performFileOperation:NSWorkspaceCopyOperation source:folder destination:other files:@[ @"note.txt" ] tag:&tag] && !tag);
    SAME(text(there), @"hello");
    CHECK(![workspace performFileOperation:NSWorkspaceCopyOperation source:folder destination:other files:@[ @"note.txt" ] tag:&tag] && tag < 0);
    CHECK([workspace performFileOperation:NSWorkspaceDuplicateOperation source:other destination:@"" files:@[ @"note.txt" ] tag:NULL]);
    SAME(text([other stringByAppendingPathComponent:@"note copy.txt"]), @"hello");
    __block NSDictionary *made = nil;
    [workspace duplicateURLs:@[ [NSURL fileURLWithPath:there] ] completionHandler:^(NSDictionary *all, NSError *e) { made = e ? nil : all; }];
    CHECK(waited(^{ return (BOOL)(made != nil); }));
    SAME([made.allValues[0] lastPathComponent], @"note copy 2.txt");
    CHECK([workspace performFileOperation:NSWorkspaceDestroyOperation source:other destination:@"" files:@[ @"note copy.txt" ] tag:NULL]);
    CHECK([workspace performFileOperation:NSWorkspaceRecycleOperation source:other destination:@"" files:@[ @"note.txt" ] tag:NULL]);
    CHECK(![files fileExistsAtPath:there] && ![files fileExistsAtPath:[other stringByAppendingPathComponent:@"note copy.txt"]]);
    CHECK(![workspace performFileOperation:NSWorkspaceCompressOperation source:folder destination:other files:@[ @"note.txt" ] tag:&tag] && tag < 0);

    /* no desktop picture, and no disk to eject */
    NSScreen *screen = [NSScreen mainScreen];
    CHECK(![workspace desktopImageURLForScreen:screen] && ![workspace desktopImageOptionsForScreen:screen]);
    error = nil;
    CHECK(![workspace setDesktopImageURL:[NSURL fileURLWithPath:note] forScreen:screen options:@{} error:&error] && error);
    error = nil;
    CHECK(![workspace unmountAndEjectDeviceAtURL:[NSURL fileURLWithPath:@"/"] error:&error] && error && ![workspace unmountAndEjectDeviceAtPath:@"/"]);
}

int main(void) {
    @autoreleasepool {
        files = [NSFileManager defaultManager];
        workspace = [NSWorkspace sharedWorkspace];
        [NSApplication sharedApplication];
        if ([[NSBundle mainBundle].bundleIdentifier isEqual:@"test.bitten.child"]) {
            Child *child = [Child new];
            NSApp.delegate = child;
            [NSApp run];
            return 0;
        }
        unsetenv("BITTEN_OPEN");
        folder = [NSTemporaryDirectory() stringByAppendingPathComponent:[NSString stringWithFormat:@"bn-apps-%d", getpid()]].stringByResolvingSymlinksInPath;
        setenv("HOME", folder.fileSystemRepresentation, 1);
        setenv("CFFIXED_USER_HOME", folder.fileSystemRepresentation, 1);
        CHECK([files createDirectoryAtPath:folder withIntermediateDirectories:YES attributes:nil error:NULL]);
        test_finding();
        test_starting();
        test_sending();
        test_files();
        [files removeItemAtPath:folder error:NULL];
        puts("workspace apps ok");
    }
    return 0;
}
