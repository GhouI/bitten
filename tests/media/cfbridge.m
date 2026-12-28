// CoreFoundation over Foundation (bundle info dictionaries, preferences,
// character sets) and QuickLookUI's preview panel.
#import <QuickLookUI/QuickLookUI.h>
#include <stdio.h>
#include <stdlib.h>
#include <unistd.h>

#define CHECK(c) do { if (!(c)) { printf("FAIL %s:%d: %s\n", __FILE__, __LINE__, #c); exit(1); } } while (0)

CFTypeRef CFPreferencesCopyAppValue(CFStringRef, CFStringRef);
void CFPreferencesSetAppValue(CFStringRef, CFTypeRef, CFStringRef);
extern const CFStringRef kCFPreferencesCurrentApplication;
typedef struct { CFIndex location, length; } Range;
CFTypeRef CFCharacterSetCreateWithCharactersInRange(CFAllocatorRef, Range);

@interface Item : NSObject <QLPreviewItem>
@end
@implementation Item
- (NSURL *)previewItemURL { return [NSURL fileURLWithPath:@"/tmp/notes.txt"]; }
@end
@interface Source : NSObject <QLPreviewPanelDataSource>
@end
@implementation Source
- (NSInteger)numberOfPreviewItemsInPreviewPanel:(QLPreviewPanel *)p { return 1; }
- (id<QLPreviewItem>)previewPanel:(QLPreviewPanel *)p previewItemAtIndex:(NSInteger)i { return [Item new]; }
@end

int main(void) {
    @autoreleasepool {
        NSString *dir = [NSString stringWithFormat:@"/tmp/bitten-cfb-%d.app", getpid()];
        [[NSFileManager defaultManager] createDirectoryAtPath:[dir stringByAppendingPathComponent:@"Contents"]
                                  withIntermediateDirectories:YES attributes:nil error:NULL];
        NSDictionary *info = @{@"CFBundleIdentifier": @"com.example.cfb", @"CFBundleVersion": @"42"};
        NSData *plist = [NSPropertyListSerialization dataWithPropertyList:info format:NSPropertyListXMLFormat_v1_0
                                                                  options:0 error:NULL];
        CHECK([plist writeToFile:[dir stringByAppendingPathComponent:@"Contents/Info.plist"] atomically:YES]);
        NSDictionary *got = (__bridge_transfer id)(CFBundleCopyInfoDictionaryInDirectory((__bridge CFURLRef)[NSURL fileURLWithPath:dir]));
        CHECK([got[@"CFBundleIdentifier"] isEqualToString:@"com.example.cfb"] && [got[@"CFBundleVersion"] isEqualToString:@"42"]);
        CHECK(CFBundleCopyInfoDictionaryInDirectory((__bridge CFURLRef)[NSURL fileURLWithPath:@"/nonexistent"]) == NULL);

        NSString *resources = [dir stringByAppendingPathComponent:@"Contents/Resources/audio"];
        CHECK([[NSFileManager defaultManager] createDirectoryAtPath:resources
                             withIntermediateDirectories:YES attributes:nil error:NULL]);
        NSString *resource = [resources stringByAppendingPathComponent:@"samples.dat"];
        CHECK([plist writeToFile:resource atomically:YES]);
        NSString *frDir = [dir stringByAppendingPathComponent:@"Contents/Resources/fr.lproj/sub"];
        CHECK([[NSFileManager defaultManager] createDirectoryAtPath:frDir
                             withIntermediateDirectories:YES attributes:nil error:NULL]);
        NSString *frFile = [frDir stringByAppendingPathComponent:@"greeting.txt"];
        CHECK([@"bonjour" writeToFile:frFile atomically:YES encoding:NSUTF8StringEncoding error:NULL]);
        NSString *baseDir = [dir stringByAppendingPathComponent:@"Contents/Resources/Base.lproj"];
        CHECK([[NSFileManager defaultManager] createDirectoryAtPath:baseDir
                             withIntermediateDirectories:YES attributes:nil error:NULL]);
        NSString *baseFile = [baseDir stringByAppendingPathComponent:@"fallback.txt"];
        CHECK([@"base" writeToFile:baseFile atomically:YES encoding:NSUTF8StringEncoding error:NULL]);

        NSBundle *bundle = [NSBundle bundleWithPath:dir];
        NSURL *found = (__bridge_transfer NSURL *)CFBundleCopyResourceURL((__bridge CFBundleRef)bundle,
            (__bridge CFStringRef)@"samples", (__bridge CFStringRef)@"dat", (__bridge CFStringRef)@"audio");
        CHECK([found.path isEqualToString:resource]);
        NSURL *dotExt = (__bridge_transfer NSURL *)CFBundleCopyResourceURL((__bridge CFBundleRef)bundle,
            (__bridge CFStringRef)@"samples", (__bridge CFStringRef)@".dat", (__bridge CFStringRef)@"audio");
        CHECK([dotExt.path isEqualToString:resource]);
        NSURL *baseFound = (__bridge_transfer NSURL *)CFBundleCopyResourceURL((__bridge CFBundleRef)bundle,
            (__bridge CFStringRef)@"fallback", (__bridge CFStringRef)@"txt", NULL);
        CHECK([baseFound.path isEqualToString:baseFile]);
        NSURL *frFound = (__bridge_transfer NSURL *)CFBundleCopyResourceURLForLocalization(
            (__bridge CFBundleRef)bundle, (__bridge CFStringRef)@"greeting", (__bridge CFStringRef)@"txt",
            (__bridge CFStringRef)@"sub", (__bridge CFStringRef)@"fr");
        CHECK([frFound.path isEqualToString:frFile]);
        CHECK(CFBundleCopyResourceURL((__bridge CFBundleRef)bundle, (__bridge CFStringRef)@"missing", NULL, NULL) == NULL);
        CHECK(CFBundleCopyResourceURL(NULL, (__bridge CFStringRef)@"samples", NULL, NULL) == NULL);

        NSURL *plugins = (__bridge_transfer NSURL *)CFBundleCopyBuiltInPlugInsURL((__bridge CFBundleRef)bundle);
        CHECK([plugins.path isEqualToString:[dir stringByAppendingPathComponent:@"Contents/PlugIns"]]);
        CHECK(CFBundleCopyBuiltInPlugInsURL(NULL) == NULL);

        CFTypeRef property = NULL;
        CHECK(CFURLCopyResourcePropertyForKey((__bridge CFURLRef)found, kCFURLNameKey, &property, NULL));
        NSString *name = (__bridge_transfer id)property;
        CHECK([name isEqualToString:@"samples.dat"]);
        CHECK(CFURLCopyResourcePropertyForKey((__bridge CFURLRef)[NSURL fileURLWithPath:dir],
            kCFURLIsPackageKey, &property, NULL) && property == kCFBooleanTrue);
        CFRelease(property);
        /* Volume key and Foundation-delegated file size key both work through CFURLCopyResourcePropertyForKey. */
        CHECK(CFURLCopyResourcePropertyForKey((__bridge CFURLRef)found, kCFURLVolumeIsLocalKey, &property, NULL) &&
              property != NULL);
        CFRelease(property);
        CHECK(CFURLCopyResourcePropertyForKey((__bridge CFURLRef)found, (__bridge CFStringRef)NSURLFileSizeKey,
            &property, NULL) && property != NULL);
        NSNumber *fileSize = (__bridge_transfer id)property;
        CHECK(fileSize.unsignedLongLongValue == plist.length);
        CFErrorRef resourceError = NULL;
        CHECK(!CFURLCopyResourcePropertyForKey((__bridge CFURLRef)[NSURL fileURLWithPath:@"/nonexistent"],
            kCFURLNameKey, &property, &resourceError) && !property && resourceError);
        CFRelease(resourceError);

        [[NSFileManager defaultManager] removeItemAtPath:dir error:NULL];

        CFPreferencesSetAppValue((__bridge CFStringRef)@"BittenTestKey", (__bridge CFTypeRef)@"value", kCFPreferencesCurrentApplication);
        NSString *v = (__bridge_transfer id)(CFPreferencesCopyAppValue((__bridge CFStringRef)@"BittenTestKey", kCFPreferencesCurrentApplication));
        CHECK([v isEqualToString:@"value"]);
        CHECK(CFPreferencesCopyAppValue((__bridge CFStringRef)@"BittenNoSuchKey", kCFPreferencesCurrentApplication) == NULL);
        [[NSUserDefaults standardUserDefaults] removeObjectForKey:@"BittenTestKey"];

        NSCharacterSet *digits = (__bridge_transfer id)(CFCharacterSetCreateWithCharactersInRange(NULL, (Range){'0', 10}));
        CHECK([digits characterIsMember:'5'] && ![digits characterIsMember:'a']);

        CHECK(![QLPreviewPanel sharedPreviewPanelExists]);
        QLPreviewPanel *panel = [QLPreviewPanel sharedPreviewPanel];
        CHECK(panel && [QLPreviewPanel sharedPreviewPanelExists] && [QLPreviewPanel sharedPreviewPanel] == panel);
        Source *src = [Source new];
        panel.dataSource = src;
        panel.currentPreviewItemIndex = 0;
        CHECK([panel.title isEqualToString:@"notes.txt"] && panel.currentPreviewItem != nil);
    }
    printf("cfbridge ok\n");
    return 0;
}
