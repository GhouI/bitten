/* Programs find AppKit's protocols by name, though neither they nor anything
 * else was compiled with them, and make classes that take them on. */
#import <Foundation/Foundation.h>
#import <objc/runtime.h>
#include <dlfcn.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>

#define CHECK(...) do { if (!(__VA_ARGS__)) { printf("FAIL %s:%d: %s\n", __FILE__, __LINE__, #__VA_ARGS__); exit(1); } } while (0)

static struct objc_method_description method(const char *protocol, const char *name, BOOL required) {
    return protocol_getMethodDescription(objc_getProtocol(protocol), sel_registerName(name), required, YES);
}
static void drew(id self, SEL _cmd, id layer) {}

int main(void) {
    @autoreleasepool {
        CHECK(dlopen("/System/Library/Frameworks/AppKit.framework/AppKit", RTLD_NOW));
        CHECK(dlopen("/System/Library/Frameworks/QuartzCore.framework/QuartzCore", RTLD_NOW));
        for (NSString *name in @[@"NSWindowDelegate", @"NSWindowRestoration", @"NSPasteboardItemDataProvider", @"NSValidatedUserInterfaceItem",
                                 @"CALayerDelegate", @"CAAnimationDelegate", @"CAAction", @"NSTextInputClient", @"NSItemProviderReading"]) {
            Protocol *p = objc_getProtocol(name.UTF8String);
            if (!p) { printf("FAIL no protocol %s\n", name.UTF8String); return 1; }
            CHECK(!strcmp(protocol_getName(p), name.UTF8String) && NSProtocolFromString(name) == p);
        }
        CHECK(!objc_getProtocol("BNNoSuchDelegate"));

        CHECK(!strcmp(method("CALayerDelegate", "displayLayer:", NO).types, "v24@0:8@16"));
        CHECK(!method("CALayerDelegate", "displayLayer:", YES).name);
        CHECK(!strcmp(method("NSWindowDelegate", "windowWillResize:toSize:", NO).types, "{CGSize=dd}40@0:8@16{CGSize=dd}24"));
        CHECK(protocol_conformsToProtocol(objc_getProtocol("CALayerDelegate"), objc_getProtocol("NSObject")));

        Class made = objc_allocateClassPair(NSObject.class, "BNMadeDelegate", 0);
        CHECK(class_addProtocol(made, objc_getProtocol("CALayerDelegate")));
        CHECK(class_addMethod(made, sel_registerName("displayLayer:"), (IMP)drew, method("CALayerDelegate", "displayLayer:", NO).types));
        objc_registerClassPair(made);
        CHECK([[made new] conformsToProtocol:objc_getProtocol("CALayerDelegate")]);
        CHECK(![[NSObject new] conformsToProtocol:objc_getProtocol("CALayerDelegate")]);
    }
    puts("looked_up_protocols ok");
    return 0;
}
