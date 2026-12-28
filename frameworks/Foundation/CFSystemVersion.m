/* The private dictionary of the system's version, as in SystemVersion.plist. */
#import <Foundation/Foundation.h>
#include <sys/sysctl.h>

const CFStringRef _kCFSystemVersionProductNameKey = (__bridge CFStringRef)@"ProductName";
const CFStringRef _kCFSystemVersionProductVersionKey = (__bridge CFStringRef)@"ProductVersion";
const CFStringRef _kCFSystemVersionProductVersionExtraKey = (__bridge CFStringRef)@"ProductVersionExtra";
const CFStringRef _kCFSystemVersionBuildVersionKey = (__bridge CFStringRef)@"ProductBuildVersion";

static NSString *value(const char *name) {
    char text[64] = "";
    size_t size = sizeof text - 1;
    return sysctlbyname(name, text, &size, NULL, 0) ? @"" : @(text);
}
CFDictionaryRef _CFCopySystemVersionDictionary(void) {
    return (__bridge_retained CFDictionaryRef)@{
        @"ProductName" : @"macOS",
        @"ProductVersion" : value("kern.osproductversion"),
        @"ProductUserVisibleVersion" : value("kern.osproductversion"),
        @"ProductBuildVersion" : value("kern.osversion"),
    };
}
