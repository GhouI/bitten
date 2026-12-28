// Volume values, bookmarks, settable resource values, a preference domain's
// keys, array appends and block timers, by their CoreFoundation names.
#import <Foundation/Foundation.h>
#include <stdio.h>
#include <stdlib.h>
#include <unistd.h>

CFDataRef CFURLCreateBookmarkData(CFAllocatorRef, CFURLRef, CFOptionFlags, CFArrayRef, CFURLRef, CFErrorRef *) CF_RETURNS_RETAINED;
CFDataRef CFURLCreateBookmarkDataFromFile(CFAllocatorRef, CFURLRef, CFErrorRef *) CF_RETURNS_RETAINED;
CFURLRef CFURLCreateByResolvingBookmarkData(CFAllocatorRef, CFDataRef, CFOptionFlags, CFURLRef, CFArrayRef, Boolean *, CFErrorRef *) CF_RETURNS_RETAINED;
CFArrayRef CFPreferencesCopyKeyList(CFStringRef, CFStringRef, CFStringRef) CF_RETURNS_RETAINED;
CFDictionaryRef CFPreferencesCopyMultiple(CFArrayRef, CFStringRef, CFStringRef, CFStringRef) CF_RETURNS_RETAINED;
void CFPreferencesSetMultiple(CFDictionaryRef, CFArrayRef, CFStringRef, CFStringRef, CFStringRef);

#define CHECK(c) do { if (!(c)) { printf("FAIL %s:%d: %s\n", __FILE__, __LINE__, #c); exit(1); } } while (0)

static void volumes(NSURL *file) {
    NSArray *keys = @[ (__bridge id)kCFURLVolumeTotalCapacityKey, (__bridge id)kCFURLVolumeAvailableCapacityKey,
                       (__bridge id)kCFURLVolumeURLKey, (__bridge id)kCFURLVolumeSupportsCaseSensitiveNamesKey,
                       (__bridge id)kCFURLNameKey, @"NSURLNoSuchKey" ];
    CFErrorRef error = NULL;
    NSDictionary *v = (__bridge_transfer id)(CFURLCopyResourcePropertiesForKeys((__bridge CFURLRef)file, (__bridge CFArrayRef)keys, &error));
    CHECK(v.count == 5 && !error);
    long long total = [v[NSURLVolumeTotalCapacityKey] longLongValue], available = [v[NSURLVolumeAvailableCapacityKey] longLongValue];
    CHECK(total > 0 && available >= 0 && available <= total);
    CHECK([v[NSURLVolumeURLKey] isFileURL] && [file.path hasPrefix:[v[NSURLVolumeURLKey] path]]);
    CHECK([v[NSURLVolumeSupportsCaseSensitiveNamesKey] boolValue] && [v[NSURLNameKey] isEqual:file.lastPathComponent]);
    CHECK([[file resourceValuesForKeys:@[ NSURLVolumeTotalCapacityKey ] error:NULL][NSURLVolumeTotalCapacityKey] longLongValue] == total);
    NSURL *gone = [file URLByAppendingPathExtension:@"gone"];
    CHECK(!CFURLCopyResourcePropertiesForKeys((__bridge CFURLRef)gone, (__bridge CFArrayRef)keys, &error) && error);
    CFRelease(error);
}

static void bookmarks(NSURL *file, NSString *dir) {
    CFDataRef data = CFURLCreateBookmarkData(NULL, (__bridge CFURLRef)file, 0, NULL, NULL, NULL);
    Boolean stale = true;
    NSURL *back = (__bridge_transfer id)(CFURLCreateByResolvingBookmarkData(NULL, data, 0, NULL, NULL, &stale, NULL));
    CHECK([back.path isEqual:file.path] && !stale);

    NSURL *link = [NSURL fileURLWithPath:[dir stringByAppendingPathComponent:@"link"]];
    CHECK(!symlink(file.path.fileSystemRepresentation, link.path.fileSystemRepresentation));
    NSData *linked = (__bridge_transfer id)(CFURLCreateBookmarkDataFromFile(NULL, (__bridge CFURLRef)link, NULL));
    back = [NSURL URLByResolvingBookmarkData:linked options:0 relativeToURL:nil bookmarkDataIsStale:NULL error:NULL];
    CHECK([back.lastPathComponent isEqual:@"file"]);

    NSURL *alias = [NSURL fileURLWithPath:[dir stringByAppendingPathComponent:@"alias"]];
    CHECK([NSURL writeBookmarkData:(__bridge NSData *)data toURL:alias options:0 error:NULL]);
    CHECK([[NSURL URLByResolvingAliasFileAtURL:alias options:0 error:NULL].path isEqual:file.path]);
    CHECK([[NSURL URLByResolvingAliasFileAtURL:file options:0 error:NULL].path isEqual:file.path]);

    CHECK(!CFURLCreateBookmarkDataFromFile(NULL, (__bridge CFURLRef)file, NULL)); /* an ordinary file */

    CHECK([[NSFileManager defaultManager] removeItemAtURL:file error:NULL]);
    CHECK(![NSURL URLByResolvingAliasFileAtURL:alias options:0 error:NULL] && ![NSURL URLByResolvingAliasFileAtURL:link options:0 error:NULL]);
    NSError *error = nil;
    CHECK(![NSURL URLByResolvingBookmarkData:(__bridge NSData *)data options:0 relativeToURL:nil bookmarkDataIsStale:NULL error:&error]);
    CHECK(error.code == NSFileReadNoSuchFileError);
    error = nil;
    CHECK(![NSURL URLByResolvingBookmarkData:[@"nonsense" dataUsingEncoding:NSUTF8StringEncoding] options:0
                                relativeToURL:nil bookmarkDataIsStale:NULL error:&error] && error);
    CFRelease(data);
}

static void preferences(void) {
    CFStringRef app = (__bridge CFStringRef)@"org.bitten.url-resources-test", any = (__bridge CFStringRef)@"kCFPreferencesAnyHost";
    CFPreferencesSetMultiple((__bridge CFDictionaryRef)@{@"a" : @1, @"b" : @"two"}, NULL, app, any, any);
    CFPreferencesSetMultiple((__bridge CFDictionaryRef)@{@"c" : @3}, (__bridge CFArrayRef)@[ @"a" ], app, any, any);
    NSArray *keys = (__bridge_transfer id)(CFPreferencesCopyKeyList(app, any, any));
    CHECK([[NSSet setWithArray:keys] isEqual:([NSSet setWithObjects:@"b", @"c", nil])]);
    NSDictionary *some = (__bridge_transfer id)(CFPreferencesCopyMultiple((__bridge CFArrayRef)@[ @"b", @"a" ], app, any, any));
    CHECK([some isEqual:@{@"b" : @"two"}]);
    CFPreferencesSetMultiple(NULL, (__bridge CFArrayRef)keys, app, any, any);
    CHECK(!CFPreferencesCopyKeyList(app, any, any));
}

int main(void) {
    @autoreleasepool {
        NSString *dir = [NSTemporaryDirectory() stringByAppendingPathComponent:[NSUUID UUID].UUIDString];
        CHECK([[NSFileManager defaultManager] createDirectoryAtPath:dir withIntermediateDirectories:YES attributes:nil error:NULL]);
        NSURL *file = [NSURL fileURLWithPath:[dir stringByAppendingPathComponent:@"file"]];
        CHECK([@"text" writeToURL:file atomically:NO encoding:NSUTF8StringEncoding error:NULL]);
        volumes(file);

        NSDate *date = [NSDate dateWithTimeIntervalSince1970:1000000000.5], *got = nil;
        CFErrorRef error = NULL;
        CHECK(CFURLSetResourcePropertyForKey((__bridge CFURLRef)file, (__bridge CFStringRef)NSURLContentModificationDateKey,
                                             (__bridge CFTypeRef)date, &error));
        CHECK([file getResourceValue:&got forKey:NSURLContentModificationDateKey error:NULL]);
        CHECK(got.timeIntervalSince1970 == 1000000000.5);

        bookmarks(file, dir);
        [[NSFileManager defaultManager] removeItemAtPath:dir error:NULL];
        preferences();

        CFMutableArrayRef a = CFArrayCreateMutable(NULL, 0, &kCFTypeArrayCallBacks);
        NSArray *more = @[ @"x", @"y", @"z" ];
        CFArrayAppendArray(a, (__bridge CFArrayRef)more, CFRangeMake(1, 2));
        CFArrayAppendArray(a, (__bridge CFArrayRef)more, CFRangeMake(2, 2));
        CHECK(([(__bridge NSArray *)a isEqual:@[ @"y", @"z" ]]));
        CFRelease(a);

        __block int fired = 0;
        CFRunLoopTimerRef timer = CFRunLoopTimerCreateWithHandler(NULL, CFAbsoluteTimeGetCurrent(), 0, 0, 0, ^(CFRunLoopTimerRef t) {
            fired++;
            CFRunLoopStop(CFRunLoopGetCurrent());
        });
        CFRunLoopAddTimer(CFRunLoopGetCurrent(), timer, kCFRunLoopDefaultMode);
        CFRunLoopRunInMode(kCFRunLoopDefaultMode, 5, false);
        CHECK(fired == 1);
        CFRelease(timer);
        printf("url resources ok\n");
    }
    return 0;
}
