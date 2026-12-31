/* Files named on the command line reach the delegate at launch, before it
 * hears that launching is over; the values of "-key value" do not. A program
 * that turns NSTreatUnknownArgumentsAsOpen off, as wxWidgets does, gets none. */
#import <AppKit/AppKit.h>
#include <stdio.h>
#include <stdlib.h>
#include <unistd.h>

@interface Delegate : NSObject <NSApplicationDelegate>
@end
@implementation Delegate {
    NSArray *_files;
}
- (void)application:(NSApplication *)app openFiles:(NSArray *)files { _files = files; }
- (BOOL)applicationOpenUntitledFile:(NSApplication *)app {
    if (_files.count) puts("FAIL: an untitled file with a real one open");
    return YES;
}
- (void)applicationDidFinishLaunching:(NSNotification *)n {
    BOOL off = getenv("OPEN_ARGS_OFF") != NULL;
    /* why it was launched is the event it finishes launching in */
    NSAppleEventDescriptor *why = NSAppleEventManager.sharedAppleEventManager.currentAppleEvent;
    if (why.eventClass != kCoreEventClass || why.eventID != (off ? kAEOpenApplication : kAEOpenDocuments)) {
        printf("FAIL: launched by %s\n", why.description.UTF8String);
        _exit(1);
    }
    BOOL ok = off ? !_files : _files.count == 1 && [_files[0] isEqual:NSBundle.mainBundle.executablePath];
    if (!ok) printf("FAIL: opened %s\n", _files.description.UTF8String);
    else if (!off) {
        const char *self = NSBundle.mainBundle.executablePath.UTF8String;
        setenv("OPEN_ARGS_OFF", "1", 1);
        execl(self, self, self, (char *)0);
        perror("execl");
        ok = NO;
    } else puts("open args: ok");
    fflush(stdout);
    _exit(!ok);
}
@end

int main(int argc, char **argv) {
    @autoreleasepool {
        const char *self = NSBundle.mainBundle.executablePath.UTF8String;
        if (argc == 1) {
            execl(self, self, "-Key", "/tmp", self, "no-such-file", (char *)0);
            perror("execl");
            return 1;
        }
        if (getenv("OPEN_ARGS_OFF"))
            [NSUserDefaults.standardUserDefaults registerDefaults:@{@"NSTreatUnknownArgumentsAsOpen": @"NO"}];
        static Delegate *delegate;
        delegate = [Delegate new];
        [NSApplication sharedApplication].delegate = delegate;
        [NSApp run];
    }
    return 1;
}
