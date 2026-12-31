/* Services this program offers itself: found in .service bundles, performed
 * by the application's provider or one it registered. */
#import <AppKit/AppKit.h>
#include <stdio.h>
#include <stdlib.h>
#include <unistd.h>

#define CHECK(...) do { if (!(__VA_ARGS__)) { printf("FAIL %s:%d: %s\n", __FILE__, __LINE__, #__VA_ARGS__); exit(1); } } while (0)

@interface Provider : NSObject {
  @public
    NSString *data;
}
@end
@implementation Provider
- (void)shout:(NSPasteboard *)board userData:(NSString *)d error:(NSString **)error {
    data = d;
    NSString *s = [board stringForType:NSPasteboardTypeString];
    if (!s.length) {
        *error = @"nothing to shout";
        return;
    }
    [board clearContents];
    [board setString:s.uppercaseString forType:NSPasteboardTypeString];
}
@end

static void offer(NSString *home, NSString *bundle, NSDictionary *service) {
    NSString *dir = [home stringByAppendingFormat:@"/Library/Services/%@.service/Contents", bundle];
    CHECK([NSFileManager.defaultManager createDirectoryAtPath:dir withIntermediateDirectories:YES attributes:nil error:NULL]);
    CHECK([@{ @"NSServices" : @[ service ] } writeToFile:[dir stringByAppendingString:@"/Info.plist"] atomically:YES]);
}

int main(void) {
    @autoreleasepool {
        char home[] = "/tmp/bitten-services-XXXXXX";
        CHECK(mkdtemp(home));
        setenv("HOME", home, 1);
        setenv("CFFIXED_USER_HOME", home, 1);
        [NSApplication sharedApplication];
        NSPasteboard *board = [NSPasteboard pasteboardWithUniqueName];
        [board setString:@"hello" forType:NSPasteboardTypeString];

        CHECK(!NSPerformService(@"Shout", board));
        NSString *me = NSProcessInfo.processInfo.processName;
        NSMutableDictionary *s = [@{ @"NSMenuItem" : @{ @"default" : @"Shout", @"de" : @"Rufen" }, @"NSMessage" : @"shout",
                                     @"NSPortName" : me, @"NSUserData" : @"loud", @"NSSendTypes" : @[ NSPasteboardTypeString ] } mutableCopy];
        offer(@(home), @"Shout", s);
        /* Known only once the program says that there are new ones. */
        Provider *p = [Provider new], *q = [Provider new];
        NSApp.servicesProvider = p;
        CHECK(!NSPerformService(@"Shout", board));
        NSUpdateDynamicServices();
        CHECK(NSPerformService(@"Shout", board));
        CHECK([[board stringForType:NSPasteboardTypeString] isEqual:@"HELLO"]);
        CHECK([p->data isEqual:@"loud"]);
        [board clearContents];
        [board setString:@"tag" forType:NSPasteboardTypeString];
        CHECK(NSPerformService(@"Rufen", board));

        /* Without what it needs, with an error, without a provider. */
        [board clearContents];
        CHECK(!NSPerformService(@"Shout", board));
        [board setString:@"" forType:NSPasteboardTypeString];
        CHECK(!NSPerformService(@"Shout", board));
        [board clearContents];
        [board setString:@"again" forType:NSPasteboardTypeString];
        NSApp.servicesProvider = nil;
        CHECK(!NSPerformService(@"Shout", board));

        s[@"NSMenuItem"] = @{ @"default" : @"Other" };
        s[@"NSPortName"] = @"Other Port";
        offer(@(home), @"Other", s);
        NSUpdateDynamicServices();
        NSApp.servicesProvider = p;
        CHECK(!NSPerformService(@"Other", board));
        NSRegisterServicesProvider(q, @"Other Port");
        CHECK(NSPerformService(@"Other", board) && q->data);
        NSUnregisterServicesProvider(@"Other Port");
        CHECK(!NSPerformService(@"Other", board));
        [NSFileManager.defaultManager removeItemAtPath:@(home) error:NULL];
        puts("services ok");
    }
    return 0;
}
