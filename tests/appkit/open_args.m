/* Files named on the command line reach the delegate at launch, before it
 * hears that launching is over; the values of "-key value" do not. */
#import <AppKit/AppKit.h>
#include <stdio.h>
#include <unistd.h>

@interface Delegate : NSObject <NSApplicationDelegate>
@end
@implementation Delegate {
    NSArray *_files;
}
- (void)application:(NSApplication *)app openFiles:(NSArray *)files { _files = files; }
- (BOOL)applicationOpenUntitledFile:(NSApplication *)app {
    puts("FAIL: an untitled file with a real one open");
    return YES;
}
- (void)applicationDidFinishLaunching:(NSNotification *)n {
    BOOL ok = _files.count == 1 && [_files[0] isEqual:NSBundle.mainBundle.executablePath];
    if (!ok) printf("FAIL: opened %s\n", _files.description.UTF8String);
    else puts("open args: ok");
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
        static Delegate *delegate;
        delegate = [Delegate new];
        [NSApplication sharedApplication].delegate = delegate;
        [NSApp run];
    }
    return 1;
}
