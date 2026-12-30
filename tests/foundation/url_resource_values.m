// The URL resource keys: Finder's flags, labels and quarantine are set and read
// back, a volume says what it is and what works on it, errors say what was left.
#import <Foundation/Foundation.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <sys/stat.h>
#include <sys/xattr.h>
#include <unistd.h>

#define CHECK(...) do { if (!(__VA_ARGS__)) { printf("FAIL %s:%d: %s\n", __FILE__, __LINE__, #__VA_ARGS__); exit(1); } } while (0)

static id value(NSURL *url, NSURLResourceKey key) {
    id found = nil;
    NSError *error = nil;
    CHECK([url getResourceValue:&found forKey:key error:&error] && !error);
    return found;
}
static BOOL set(NSURL *url, NSURLResourceKey key, id to) { return [url setResourceValue:to forKey:key error:NULL]; }

int main(void) {
    @autoreleasepool {
        NSString *folder = [NSTemporaryDirectory() stringByAppendingPathComponent:[NSUUID UUID].UUIDString];
        CHECK([[NSFileManager defaultManager] createDirectoryAtPath:folder withIntermediateDirectories:YES attributes:nil error:NULL]);
        NSURL *file = [NSURL fileURLWithPath:[folder stringByAppendingPathComponent:@"note.txt"]], *directory = [NSURL fileURLWithPath:folder isDirectory:YES];
        CHECK([@"hello" writeToURL:file atomically:NO encoding:NSUTF8StringEncoding error:NULL]);
        const char *path = strdup(file.path.fileSystemRepresentation);
        struct stat st;
        CHECK(!stat(path, &st));

        CHECK([value(file, NSURLFileIdentifierKey) unsignedLongLongValue] == st.st_ino);
        CHECK([value(directory, NSURLDirectoryEntryCountKey) intValue] == 1 && !value(file, NSURLDirectoryEntryCountKey));
        CHECK([value(file, NSURLPreferredIOBlockSizeKey) intValue] == st.st_blksize);
        CHECK(![value(file, NSURLIsPurgeableKey) boolValue] && ![value(file, NSURLIsMountTriggerKey) boolValue]);
        CHECK([value(file, NSURLLocalizedTypeDescriptionKey) length] && [value(file, NSURLCanonicalPathKey) hasSuffix:@"/note.txt"]);

        /* a second name of a file is the same object */
        NSURL *second = [NSURL fileURLWithPath:[folder stringByAppendingPathComponent:@"second"]];
        CHECK(!link(path, second.path.fileSystemRepresentation));
        CHECK([value(file, NSURLFileResourceIdentifierKey) isEqual:value(second, NSURLFileResourceIdentifierKey)]);
        CHECK(![value(file, NSURLFileResourceIdentifierKey) isEqual:value(directory, NSURLFileResourceIdentifierKey)]);
        id before = value(file, NSURLGenerationIdentifierKey);
        CHECK([before isEqual:value(file, NSURLGenerationIdentifierKey)]);
        CHECK([@"longer now" writeToURL:second atomically:NO encoding:NSUTF8StringEncoding error:NULL]);
        CHECK(![before isEqual:value(file, NSURLGenerationIdentifierKey)]);

        CHECK(![value(file, NSURLMayHaveExtendedAttributesKey) boolValue]);
        CHECK(![value(file, NSURLIsHiddenKey) boolValue] && set(file, NSURLIsHiddenKey, @YES) && [value(file, NSURLIsHiddenKey) boolValue]);
        CHECK([value(file, NSURLMayHaveExtendedAttributesKey) boolValue]);
        CHECK(set(file, NSURLHasHiddenExtensionKey, @YES) && [value(file, NSURLHasHiddenExtensionKey) boolValue]);
        CHECK([value(file, NSURLLocalizedNameKey) isEqual:@"note"] && [value(file, NSURLNameKey) isEqual:@"note.txt"]);
        CHECK(!value(file, NSURLLocalizedLabelKey) && set(file, NSURLLabelNumberKey, @6) && [value(file, NSURLLabelNumberKey) intValue] == 6);
        CHECK([value(file, NSURLLocalizedLabelKey) isEqual:@"Red"]);
        unsigned char info[32];
        CHECK(getxattr(path, "com.apple.FinderInfo", info, sizeof info, 0, 0) == 32 && info[8] == 0x40 && info[9] == 0x1c);
        CFTypeRef hidden = NULL;
        CHECK(CFURLCopyResourcePropertyForKey((__bridge CFURLRef)file, kCFURLIsHiddenKey, &hidden, NULL) && hidden == kCFBooleanTrue);
        CHECK(set(file, NSURLIsHiddenKey, @NO) && set(file, NSURLHasHiddenExtensionKey, @NO) && set(file, NSURLLabelNumberKey, @0));
        CHECK(getxattr(path, "com.apple.FinderInfo", info, sizeof info, 0, 0) < 0);

        CHECK(![value(file, NSURLIsExcludedFromBackupKey) boolValue] && set(file, NSURLIsExcludedFromBackupKey, @YES));
        CHECK([value(file, NSURLIsExcludedFromBackupKey) boolValue] && set(file, NSURLIsExcludedFromBackupKey, @NO));
        CHECK(![value(file, NSURLIsExcludedFromBackupKey) boolValue]);

        NSDate *when = [NSDate dateWithTimeIntervalSince1970:1700000000];
        CHECK(!value(file, NSURLQuarantinePropertiesKey));
        CHECK(set(file, NSURLQuarantinePropertiesKey, @{@"LSQuarantineAgentName" : @"Some Browser", @"LSQuarantineTimeStamp" : when}));
        NSDictionary *from = value(file, NSURLQuarantinePropertiesKey);
        CHECK([from[@"LSQuarantineAgentName"] isEqual:@"Some Browser"] && [from[@"LSQuarantineTimeStamp"] isEqual:when]);
        CHECK(set(file, NSURLQuarantinePropertiesKey, [NSNull null]) && !value(file, NSURLQuarantinePropertiesKey));

        /* "locked" cannot be kept here: refused, with what was not set */
        NSError *error = nil;
        CHECK(![value(file, NSURLIsUserImmutableKey) boolValue]);
        CHECK(![file setResourceValue:@YES forKey:NSURLIsUserImmutableKey error:&error]);
        CHECK([error.userInfo[NSURLKeysOfUnsetValuesKey] isEqual:@[ NSURLIsUserImmutableKey ]]);
        /* what can only be read is ignored */
        CHECK(set(file, NSURLFileSizeKey, @3) && [value(file, NSURLFileSizeKey) intValue] == 10);

        [file setTemporaryResourceValue:@"mine" forKey:@"org.bitten.key"];
        CHECK([value(file, @"org.bitten.key") isEqual:@"mine"]);
        [file removeCachedResourceValueForKey:@"org.bitten.key"];
        CHECK(!value(file, @"org.bitten.key"));

        CHECK([file setResourceValues:@{NSURLNameKey : @"other.txt", NSURLContentModificationDateKey : when} error:NULL]);
        NSURL *other = [directory URLByAppendingPathComponent:@"other.txt"];
        CHECK(access(path, F_OK) && [value(other, NSURLContentModificationDateKey) isEqual:when]);
        CHECK(![other setResourceValue:@"second" forKey:NSURLNameKey error:&error] && error);

        NSArray *facts = @[ NSURLVolumeTypeNameKey, NSURLVolumeLocalizedFormatDescriptionKey, NSURLVolumeMountFromLocationKey, NSURLVolumeResourceCountKey,
                            NSURLVolumeIsRootFileSystemKey, NSURLVolumeIsBrowsableKey, NSURLVolumeIsAutomountedKey, NSURLVolumeMaximumFileSizeKey,
                            NSURLVolumeAvailableCapacityForImportantUsageKey, NSURLVolumeAvailableCapacityForOpportunisticUsageKey ];
        CHECK([other resourceValuesForKeys:facts error:NULL].count == facts.count);
        CHECK([value([NSURL fileURLWithPath:@"/"], NSURLVolumeIsRootFileSystemKey) boolValue]);
        CHECK([value(other, NSURLVolumeSupportsHardLinksKey) boolValue] && [value(other, NSURLVolumeSupportsSymbolicLinksKey) boolValue]);
        CHECK([value(other, NSURLVolumeSupportsVolumeSizesKey) boolValue] && [value(other, NSURLVolumeSupportsExclusiveRenamingKey) boolValue]);
        CHECK(![value(other, NSURLVolumeSupportsImmutableFilesKey) boolValue] && ![value(other, NSURLVolumeSupportsFileProtectionKey) boolValue]);
        CHECK(!value(other, NSURLUbiquitousItemDownloadingStatusKey) && !value(other, NSURLVolumeUUIDStringKey));
        CHECK([[NSFileManager defaultManager] removeItemAtPath:folder error:NULL]);
        printf("url_resource_values ok\n");
    }
    return 0;
}
