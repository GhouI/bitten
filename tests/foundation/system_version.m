// The system's version is the same wherever a program reads it: its file, the
// process information, sysctl and Gestalt's successors.
#import <Foundation/Foundation.h>
#include <stdio.h>
#include <sys/sysctl.h>

#define CHECK(c) do { if (!(c)) { printf("FAIL %s:%d: %s\n", __FILE__, __LINE__, #c); return 1; } } while (0)

static NSString *value(const char *name) {
    char text[64] = "";
    size_t size = sizeof text - 1;
    return sysctlbyname(name, text, &size, NULL, 0) ? nil : @(text);
}

int main(void) {
    @autoreleasepool {
        NSString *path = @"/System/Library/CoreServices/SystemVersion.plist";
        CHECK([[NSFileManager defaultManager] isReadableFileAtPath:path]);
        NSDictionary *file = [NSDictionary dictionaryWithContentsOfFile:path];
        CHECK([file[@"ProductName"] isEqual:@"macOS"]);
        CHECK([file[@"ProductVersion"] isEqual:value("kern.osproductversion")]);
        CHECK([file[@"ProductUserVisibleVersion"] isEqual:file[@"ProductVersion"]]);
        CHECK([file[@"ProductBuildVersion"] isEqual:value("kern.osversion")]);
        NSArray *parts = [file[@"ProductVersion"] componentsSeparatedByString:@"."];
        NSOperatingSystemVersion version = [NSProcessInfo processInfo].operatingSystemVersion;
        CHECK([parts[0] integerValue] == version.majorVersion && [parts[1] integerValue] == version.minorVersion);
        CHECK([[NSProcessInfo processInfo].operatingSystemVersionString containsString:file[@"ProductBuildVersion"]]);
    }
    puts("system version ok");
    return 0;
}
