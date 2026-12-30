/* The protocols Apple's frameworks carry are there by name, whether or not
 * anything in the program or the frameworks was compiled against them. */
#import <AppKit/AppKit.h>
#import <objc/runtime.h>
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
        static const char *const names[] = {
            "CALayerDelegate", "CAAnimationDelegate", "CALayoutManager", "CAAction", "NSToolbarDelegate", "NSTouchBarDelegate",
            "NSTextInputClient", "NSDraggingSource", "NSDraggingDestination", "NSServicesMenuRequestor", "NSSharingServiceDelegate",
            "NSCollectionViewDelegateFlowLayout", "NSAccessibilityButton", "NSAccessibilityStaticText", "NSOpenSavePanelDelegate",
            "NSTextFinderClient", "NSUserActivityRestoring", "NSTokenFieldDelegate", "NSRuleEditorDelegate", "NSBrowserDelegate",
            "NSURLSessionDataDelegate", "NSXMLParserDelegate", "NSStreamDelegate", "NSNetServiceBrowserDelegate", "NSItemProviderWriting",
        };
        for (size_t i = 0; i < sizeof names / sizeof *names; i++) {
            Protocol *p = objc_getProtocol(names[i]);
            if (!p) { printf("FAIL no protocol %s\n", names[i]); return 1; }
            CHECK(!strcmp(protocol_getName(p), names[i]));
            CHECK(objc_getProtocol(names[i]) == p);
            CHECK(NSProtocolFromString(@(names[i])) == p);
        }
        CHECK(!objc_getProtocol("BNNoSuchDelegate"));

        /* what it asks for, and what it only allows */
        CHECK(method("CALayerDelegate", "displayLayer:", NO).name == sel_registerName("displayLayer:"));
        CHECK(!strcmp(method("CALayerDelegate", "displayLayer:", NO).types, "v24@0:8@16"));
        CHECK(!method("CALayerDelegate", "displayLayer:", YES).name);
        CHECK(!strcmp(method("NSTextInputClient", "setMarkedText:selectedRange:replacementRange:", YES).types,
                      "v56@0:8@16{_NSRange=QQ}24{_NSRange=QQ}40"));

        /* one protocol takes in another */
        CHECK(protocol_conformsToProtocol(objc_getProtocol("NSURLSessionDataDelegate"), objc_getProtocol("NSURLSessionDelegate")));
        CHECK(!protocol_conformsToProtocol(objc_getProtocol("NSURLSessionDelegate"), objc_getProtocol("NSURLSessionDataDelegate")));

        /* a class made at run time takes one on, as toolkits without a compiler for it do */
        Class made = objc_allocateClassPair(NSObject.class, "BNMadeDelegate", 0);
        CHECK(class_addProtocol(made, objc_getProtocol("CALayerDelegate")));
        CHECK(class_addMethod(made, sel_registerName("displayLayer:"), (IMP)drew, method("CALayerDelegate", "displayLayer:", NO).types));
        objc_registerClassPair(made);
        CHECK([[made new] conformsToProtocol:objc_getProtocol("CALayerDelegate")]);
        CHECK(![[NSObject new] conformsToProtocol:objc_getProtocol("CALayerDelegate")]);
    }
    puts("documented_protocols ok");
    return 0;
}
