/* Script suites and class descriptions, and scripts the user supplies. */
#import <Foundation/Foundation.h>
#include <stdio.h>
#include <stdlib.h>

#define CHECK(c) do { if (!(c)) { printf("FAIL %s:%d: %s\n", __FILE__, __LINE__, #c); exit(1); } } while (0)
#define SAME(a, ...) do { id a_ = (a), b_ = (__VA_ARGS__); if (!(a_ == b_ || [a_ isEqual:b_])) { \
    printf("FAIL %s:%d: %s is %s\n", __FILE__, __LINE__, #a, [a_ description].UTF8String); exit(1); } } while (0)

@interface Shape : NSObject
@end
@implementation Shape
@end
@interface Square : Shape
@end
@implementation Square
@end
@interface Late : NSObject
@end
@implementation Late
@end
@interface LateDescription : NSClassDescription
@end
@implementation LateDescription
- (NSArray *)attributeKeys { return @[ @"when" ]; }
- (NSString *)inverseForRelationshipKey:(NSString *)key { return [@"of " stringByAppendingString:key]; }
@end

static NSURL *script(NSString *name, NSString *text, int mode) {
    NSURL *url = [NSURL fileURLWithPath:[NSTemporaryDirectory() stringByAppendingPathComponent:name]];
    [text writeToURL:url atomically:YES encoding:NSUTF8StringEncoding error:NULL];
    [NSFileManager.defaultManager setAttributes:@{NSFilePosixPermissions : @(mode)} ofItemAtPath:url.path error:NULL];
    return url;
}
static NSError *finished(void (^start)(void (^)(NSError *))) {
    dispatch_semaphore_t done = dispatch_semaphore_create(0);
    __block NSError *result = nil;
    start(^(NSError *e) {
        result = e;
        dispatch_semaphore_signal(done);
    });
    CHECK(!dispatch_semaphore_wait(done, dispatch_time(DISPATCH_TIME_NOW, 20 * NSEC_PER_SEC)));
    return result;
}

int main(void) {
    @autoreleasepool {
        NSScriptSuiteRegistry *all = NSScriptSuiteRegistry.sharedScriptSuiteRegistry;
        [all loadSuiteWithDictionary:@{
            @"Name" : @"Drawing", @"AppleEventCode" : @"Draw",
            @"Classes" : @{@"Shape" : @{@"AppleEventCode" : @"shap", @"Attributes" : @{@"area" : @{@"Type" : @"NSNumber", @"AppleEventCode" : @"area"}},
                                        @"ToManyRelationships" : @{@"corners" : @{@"Type" : @"Corner", @"AppleEventCode" : @"corn"}}}},
            @"Commands" : @{@"Paint" : @{@"CommandClass" : @"NSScriptCommand", @"AppleEventClassCode" : @"Draw", @"AppleEventCode" : @"pant"}},
        } fromBundle:NSBundle.mainBundle];
        CHECK([all.suiteNames containsObject:@"Drawing"] && [all appleEventCodeForSuite:@"Drawing"] == 'Draw' && ![all appleEventCodeForSuite:@"None"]);
        SAME([all suiteForAppleEventCode:'Draw'], @"Drawing");
        SAME([all bundleForSuite:@"Drawing"], NSBundle.mainBundle);
        SAME([all classDescriptionsInSuite:@"Drawing"].allKeys, @[ @"Shape" ]);
        SAME([all commandDescriptionsInSuite:@"Drawing"][@"Paint"], [all commandDescriptionWithAppleEventClass:'Draw' andAppleEventCode:'pant']);
        SAME([all classDescriptionWithAppleEventCode:'shap'].className, @"Shape");
        CHECK(![all classDescriptionsInSuite:@"None"] && ![all commandDescriptionWithAppleEventClass:'Draw' andAppleEventCode:'none']);

        /* An object's description, which one of a subclass shares. */
        SAME([Square new].classDescription, [all classDescriptionWithAppleEventCode:'shap']);
        SAME([Square new].attributeKeys, @[ @"area" ]);
        SAME([Shape new].toManyRelationshipKeys, @[ @"corners" ]);
        CHECK([Square new].classCode == 'shap');

        /* One is asked for when it is needed. */
        CHECK(![Late new].classDescription);
        __block int asked = 0;
        [NSNotificationCenter.defaultCenter addObserverForName:NSClassDescriptionNeededForClassNotification object:nil queue:nil usingBlock:^(NSNotification *n) {
            asked++;
            if (n.object == [Late class]) [NSClassDescription registerClassDescription:[LateDescription new] forClass:[Late class]];
        }];
        SAME([Late new].attributeKeys, @[ @"when" ]);
        SAME([[Late new] inverseForRelationshipKey:@"x"], @"of x");
        CHECK(asked == 1);

        /* A shell script with arguments, input and output. */
        NSURL *echo = script(@"bitten-task.sh", @"#!/bin/sh\nread line\necho \"$line $1 $2\"\necho no >&2\n", 0755);
        NSError *error = nil;
        NSUserUnixTask *unix_task = [[NSUserUnixTask alloc] initWithURL:echo error:&error];
        SAME(unix_task.scriptURL, echo);
        NSPipe *in = [NSPipe pipe], *out = [NSPipe pipe];
        unix_task.standardInput = in.fileHandleForReading;
        unix_task.standardOutput = out.fileHandleForWriting;
        [in.fileHandleForWriting writeData:[@"said\n" dataUsingEncoding:NSUTF8StringEncoding]];
        CHECK(!finished(^(void (^done)(NSError *)) { [unix_task executeWithArguments:@[ @"a b", @"$HOME" ] completionHandler:done]; }));
        [out.fileHandleForWriting closeFile];
        SAME([[NSString alloc] initWithData:[out.fileHandleForReading readDataToEndOfFile] encoding:NSUTF8StringEncoding], @"said a b $HOME\n");
        CHECK(finished(^(void (^done)(NSError *)) { [unix_task executeWithCompletionHandler:done]; })); /* once each */

        /* The general class finds the kind; a script's failure is told. */
        NSUserScriptTask *any = [[NSUserScriptTask alloc] initWithURL:script(@"bitten-fail.sh", @"#!/bin/sh\nexit 3\n", 0755) error:NULL];
        CHECK([any isKindOfClass:[NSUserUnixTask class]]);
        error = finished(^(void (^done)(NSError *)) { [any executeWithCompletionHandler:done]; });
        CHECK(error.code == 3 && [error.domain isEqual:NSPOSIXErrorDomain]);
        CHECK(finished(^(void (^done)(NSError *)) {
            [[[NSUserUnixTask alloc] initWithURL:script(@"bitten-plain.sh", @"echo\n", 0644) error:NULL] executeWithCompletionHandler:done];
        }));
        error = nil;
        CHECK(![[NSUserScriptTask alloc] initWithURL:[NSURL fileURLWithPath:@"/tmp/bitten-no-such-file"] error:&error] && error);

        any = [[NSUserScriptTask alloc] initWithURL:script(@"bitten-task.applescript", @"beep", 0644) error:NULL];
        CHECK([any isKindOfClass:[NSUserAppleScriptTask class]]);
        error = finished(^(void (^done)(NSError *)) {
            [(NSUserAppleScriptTask *)any executeWithAppleEvent:nil completionHandler:^(NSAppleEventDescriptor *result, NSError *e) {
                CHECK(!result);
                done(e);
            }];
        });
        CHECK(error.code == -1762 && [error.domain isEqual:NSOSStatusErrorDomain]);
    }
    puts("scripting suites ok");
    return 0;
}
