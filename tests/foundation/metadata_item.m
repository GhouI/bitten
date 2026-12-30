// NSMetadataItem and MDItem: what the file system, a bundle's Info.plist and
// the file's own extended attributes tell, and nothing for what is not known.
#import <Foundation/Foundation.h>
#include <math.h>
#include <stdio.h>
#include <stdlib.h>
#include <unistd.h>

#define CHECK(...) do { if (!(__VA_ARGS__)) { printf("FAIL %s:%d: %s\n", __FILE__, __LINE__, #__VA_ARGS__); exit(1); } } while (0)

extern NSString *const kMDItemFSName, *const kMDItemFSSize, *const kMDItemPath, *const kMDItemContentType, *const kMDItemWhereFroms, *const kMDItemTitle,
    *const kMDItemFSNodeCount, *const kMDItemFSOwnerUserID, *const kMDItemCFBundleIdentifier, *const kMDItemVersion, *const kMDItemUserTags,
    *const kMDItemFSContentChangeDate;
CFTypeRef MDItemCreate(CFAllocatorRef, CFStringRef), MDItemCreateWithURL(CFAllocatorRef, CFURLRef), MDItemCopyAttribute(CFTypeRef, CFStringRef);
CFDictionaryRef MDItemCopyAttributes(CFTypeRef, CFArrayRef), MDItemCopyAttributeList(CFTypeRef, ...);
CFArrayRef MDItemCopyAttributeNames(CFTypeRef);
Boolean MDItemSetAttribute(CFTypeRef, CFStringRef, CFTypeRef);
#define S(x) ((__bridge CFStringRef)(x))

int main(void) {
    @autoreleasepool {
        NSFileManager *files = [NSFileManager defaultManager];
        NSString *folder = [NSTemporaryDirectory() stringByAppendingPathComponent:[NSUUID UUID].UUIDString];
        NSString *path = [folder stringByAppendingPathComponent:@"note.txt"], *app = [folder stringByAppendingPathComponent:@"Small.app"];
        CHECK([files createDirectoryAtPath:[app stringByAppendingPathComponent:@"Contents"] withIntermediateDirectories:YES attributes:nil error:NULL]);
        CHECK([@"hello" writeToFile:path atomically:YES encoding:NSUTF8StringEncoding error:NULL]);
        CHECK([@{@"CFBundleIdentifier" : @"test.small", @"CFBundleShortVersionString" : @"2.5"}
            writeToFile:[app stringByAppendingPathComponent:@"Contents/Info.plist"] atomically:YES]);

        NSMetadataItem *item = [[NSMetadataItem alloc] initWithURL:[NSURL fileURLWithPath:path]];
        CHECK([[item valueForAttribute:kMDItemFSName] isEqual:@"note.txt"] && [[item valueForAttribute:kMDItemPath] isEqual:path]);
        CHECK([[item valueForAttribute:kMDItemFSSize] isEqual:@5] && [[item valueForAttribute:kMDItemContentType] isEqual:@"public.plain-text"]);
        CHECK([[item valueForAttribute:kMDItemFSOwnerUserID] unsignedIntValue] == getuid());
        CHECK(fabs([[item valueForAttribute:kMDItemFSContentChangeDate] timeIntervalSinceNow]) < 60);
        CHECK(![item valueForAttribute:kMDItemTitle] && ![item valueForAttribute:kMDItemFSNodeCount]);
        CHECK([item.attributes containsObject:kMDItemFSName] && ![item.attributes containsObject:kMDItemTitle]);
        CHECK(![[NSMetadataItem alloc] initWithURL:[NSURL fileURLWithPath:[folder stringByAppendingPathComponent:@"none"]]]);

        CFTypeRef one = MDItemCreate(NULL, S(path)), two = MDItemCreateWithURL(NULL, (__bridge CFURLRef)[NSURL fileURLWithPath:path]);
        CHECK(one && two && CFEqual(one, two) && !MDItemCreate(NULL, CFSTR("/nothing/here")));
        CHECK(!MDItemCopyAttribute(one, S(kMDItemWhereFroms)));
        NSArray *from = @[ @"https://example.com/note.txt", @"https://example.com/" ];
        CHECK(MDItemSetAttribute(one, S(kMDItemWhereFroms), (__bridge CFTypeRef)from));
        CHECK([(__bridge id)MDItemCopyAttribute(two, S(kMDItemWhereFroms)) isEqual:from]);
        NSDictionary *some = (__bridge id)MDItemCopyAttributes(one, (__bridge CFArrayRef) @[ kMDItemFSName, kMDItemTitle, kMDItemWhereFroms ]);
        CHECK(some.count == 2 && [some[kMDItemFSName] isEqual:@"note.txt"]);
        CHECK([(__bridge id)MDItemCopyAttributeList(one, S(kMDItemFSName), S(kMDItemTitle), S(kMDItemWhereFroms), NULL) isEqual:some]);
        CHECK([(__bridge NSArray *)MDItemCopyAttributeNames(one) containsObject:kMDItemWhereFroms]);
        CHECK(MDItemSetAttribute(one, S(kMDItemWhereFroms), NULL) && !MDItemCopyAttribute(one, S(kMDItemWhereFroms)));
        CHECK([[NSURL fileURLWithPath:path] setResourceValue:@[ @"Work" ] forKey:NSURLTagNamesKey error:NULL]);
        CHECK([[item valueForAttribute:kMDItemUserTags] isEqual:@[ @"Work" ]]);

        NSMetadataItem *bundle = [[NSMetadataItem alloc] initWithURL:[NSURL fileURLWithPath:app]];
        CHECK([[bundle valueForAttribute:kMDItemCFBundleIdentifier] isEqual:@"test.small"] && [[bundle valueForAttribute:kMDItemVersion] isEqual:@"2.5"]);
        CHECK([[bundle valueForAttribute:kMDItemFSNodeCount] isEqual:@1]);
        [files removeItemAtPath:folder error:NULL];
        puts("metadata item: ok");
    }
    return 0;
}
