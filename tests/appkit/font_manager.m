/* The font manager: a file in and out, its errors and scope; descriptors that must match; access to input events. */
#import <AppKit/AppKit.h>
#import <CoreText/CoreText.h>
#include <stdio.h>
#include <stdlib.h>

#define CHECK(...) do { if (!(__VA_ARGS__)) { printf("FAIL %s:%d: %s\n", __FILE__, __LINE__, #__VA_ARGS__); exit(1); } } while (0)

extern bool CGPreflightListenEventAccess(void), CGRequestListenEventAccess(void), CGPreflightPostEventAccess(void), CGRequestPostEventAccess(void);

static NSArray *matching(NSString *family) {
    NSFontDescriptor *d = [NSFontDescriptor fontDescriptorWithFontAttributes:@{NSFontFamilyAttribute : family}];
    return [d matchingFontDescriptorsWithMandatoryKeys:[NSSet setWithObject:NSFontFamilyAttribute]];
}

int main(void) {
    @autoreleasepool {
        /* a copy of an installed font under a name that nothing here has */
        NSURL *installed = nil;
        NSString *family = nil;
        NSMutableData *bytes = nil;
        for (NSString *name in NSFontManager.sharedFontManager.availableFontFamilies) {
            NSFontDescriptor *d = matching(name).firstObject;
            NSURL *url = (__bridge_transfer NSURL *)CTFontDescriptorCopyAttribute((__bridge CTFontDescriptorRef)d, kCTFontURLAttribute);
            NSData *old = [name dataUsingEncoding:NSUTF16BigEndianStringEncoding];
            NSMutableData *all = url ? [NSMutableData dataWithContentsOfURL:url] : nil;
            if (name.length < 4 || [url.pathExtension caseInsensitiveCompare:@"ttf"] || [all rangeOfData:old options:0 range:NSMakeRange(0, all.length)].location == NSNotFound) continue;
            installed = url;
            family = [@"Qx" stringByAppendingString:[name substringFromIndex:2]];
            NSData *new = [family dataUsingEncoding:NSUTF16BigEndianStringEncoding];
            for (NSRange r; (r = [all rangeOfData:old options:0 range:NSMakeRange(0, all.length)]).location != NSNotFound;) [all replaceBytesInRange:r withBytes:new.bytes];
            bytes = all;
            break;
        }
        if (!installed) {
            puts("font_manager ok (no fonts)");
            return 0;
        }
        NSURL *url = [NSURL fileURLWithPath:[NSTemporaryDirectory() stringByAppendingPathComponent:[NSUUID.UUID.UUIDString stringByAppendingString:@".ttf"]]];
        CFErrorRef error = NULL;
        CHECK(!CTFontManagerRegisterFontsForURL((__bridge CFURLRef)url, kCTFontManagerScopeProcess, &error) && error);
        NSError *e = (__bridge_transfer NSError *)error;
        CHECK(e.code == kCTFontManagerErrorFileNotFound && [e.domain isEqual:(__bridge NSString *)kCTFontManagerErrorDomain]);
        CHECK([e.userInfo[(__bridge NSString *)kCTFontManagerErrorFontURLsKey] isEqual:@[ url ]]);

        CHECK([bytes writeToURL:url atomically:YES] && !matching(family).count);
        CHECK(CTFontManagerIsSupportedFont((__bridge CFURLRef)url) && CTFontManagerGetScopeForURL((__bridge CFURLRef)url) == kCTFontManagerScopeNone);
        __block int changes = 0;
        [NSNotificationCenter.defaultCenter addObserverForName:(__bridge NSString *)kCTFontManagerRegisteredFontsChangedNotification object:nil queue:nil
                                                    usingBlock:^(NSNotification *n) { changes++; }];
        CHECK(CTFontManagerRegisterFontsForURL((__bridge CFURLRef)url, kCTFontManagerScopeProcess, &error) && !error);
        CHECK(changes == 1 && CTFontManagerGetScopeForURL((__bridge CFURLRef)url) == kCTFontManagerScopeProcess);
        CHECK(matching(family).count >= 1 && [[matching(family).firstObject objectForKey:NSFontFamilyAttribute] isEqual:family]);
        NSArray *mine = (__bridge_transfer NSArray *)CTFontManagerCopyRegisteredFontDescriptors(kCTFontManagerScopeProcess, true);
        CHECK(mine.count == 1);
        CHECK(!CTFontManagerRegisterFontsForURL((__bridge CFURLRef)url, kCTFontManagerScopeProcess, &error) && CFErrorGetCode(error) == kCTFontManagerErrorAlreadyRegistered);

        __block int told = 0;
        CTFontManagerUnregisterFontURLs((__bridge CFArrayRef)@[ url, installed ], kCTFontManagerScopeProcess, ^bool(CFArrayRef errors, bool done) {
            told += done && CFArrayGetCount(errors) == 1 && CFErrorGetCode((CFErrorRef)CFArrayGetValueAtIndex(errors, 0)) == kCTFontManagerErrorSystemRequired;
            return true;
        });
        CHECK(told == 1 && !matching(family).count);
        CHECK(!CTFontManagerUnregisterFontsForURL((__bridge CFURLRef)url, kCTFontManagerScopeProcess, &error) && CFErrorGetCode(error) == kCTFontManagerErrorNotRegistered);
        CHECK([@"not a font" writeToURL:url atomically:YES encoding:NSUTF8StringEncoding error:NULL] && !CTFontManagerIsSupportedFont((__bridge CFURLRef)url));
        CHECK(!CTFontManagerRegisterFontsForURL((__bridge CFURLRef)url, kCTFontManagerScopeProcess, &error) && CFErrorGetCode(error) == kCTFontManagerErrorUnrecognizedFormat);

        CHECK(CGPreflightListenEventAccess() && CGRequestListenEventAccess() && CGPreflightPostEventAccess() && CGRequestPostEventAccess());
        puts("font_manager ok");
    }
    return 0;
}
