/* An application with plug-ins: bundles it loads, the types it declares, and
 * QuickLook generators, one with its own type and one with another's. */
#import <QuickLook/QuickLook.h>
#import <QuickLookThumbnailing/QuickLookThumbnailing.h>
#import <QuickLookUI/QuickLookUI.h>
#include <dlfcn.h>
#include <stdio.h>
#include <stdlib.h>

#define CFSTR(text) ((__bridge CFStringRef)@text)
#define CFBridgingRelease(object) ((__bridge_transfer id)(object))
#include <string.h>

#define CHECK(...) do { if (!(__VA_ARGS__)) { printf("FAIL %s:%d: %s\n", __FILE__, __LINE__, #__VA_ARGS__); exit(1); } } while (0)

@interface UTType : NSObject
+ (UTType *)typeWithIdentifier:(NSString *)identifier;
+ (UTType *)typeWithFilenameExtension:(NSString *)extension;
@property (readonly) NSString *identifier, *localizedDescription, *preferredMIMEType;
@property (readonly) NSURL *referenceURL;
- (BOOL)conformsToType:(UTType *)type;
@end
extern CFStringRef UTTypeCreatePreferredIdentifierForTag(CFStringRef, CFStringRef, CFStringRef) CF_RETURNS_RETAINED;
extern CFURLRef UTTypeCopyDeclaringBundleURL(CFStringRef) CF_RETURNS_RETAINED;

static NSBundle *inside(NSString *path) {
    return [NSBundle bundleWithPath:[NSBundle.mainBundle.bundlePath stringByAppendingPathComponent:path]];
}
static NSString *file(NSString *name, NSString *text) {
    NSString *path = [NSTemporaryDirectory() stringByAppendingPathComponent:name];
    CHECK([text writeToFile:path atomically:YES encoding:NSUTF8StringEncoding error:NULL]);
    return path;
}

static void bundles(void) {
    NSBundle *extra = inside(@"Contents/PlugIns/Extra.plugin");
    CHECK(NSBundle.mainBundle.isLoaded && [NSBundle bundleForClass:[NSString class]].isLoaded);
    CHECK(extra && !extra.isLoaded && !getenv("EXTRA_LOAD") && !NSClassFromString(@"ExtraFirst"));
    CHECK([extra.executableArchitectures isEqual:@[ @(NSBundleExecutableArchitectureX86_64) ]] && [extra preflightAndReturnError:NULL] && !extra.isLoaded);
    __block int notices = 0;
    [NSNotificationCenter.defaultCenter addObserverForName:NSBundleDidLoadNotification object:extra queue:nil usingBlock:^(NSNotification *note) {
        NSSet *classes = [NSSet setWithArray:note.userInfo[NSLoadedClasses]];
        CHECK([classes isEqual:[NSSet setWithObjects:@"ExtraFirst", @"ExtraPrincipal", nil]] && getenv("EXTRA_LOAD"));
        notices++;
    }];
    NSError *error = nil;
    CHECK([extra loadAndReturnError:&error] && !error && extra.isLoaded && notices == 1);
    CHECK(!strcmp(getenv("EXTRA_START"), "after") && !getenv("EXTRA_INITIALIZE"));
    CHECK([extra load] && notices == 1);
    CHECK(extra.principalClass == NSClassFromString(@"ExtraPrincipal") && extra.principalClass);
    CHECK([NSBundle bundleForClass:extra.principalClass] == extra);
    CHECK([[[extra classNamed:@"ExtraFirst"] new] isKindOfClass:NSClassFromString(@"ExtraFirst")] && getenv("EXTRA_INITIALIZE"));
    CHECK(![extra classNamed:@"NSString"] && ![extra classNamed:@"NoSuchClass"]);
    int *value = CFBundleGetDataPointerForName((__bridge CFBundleRef)extra, CFSTR("extra_value"));
    CHECK(value && *value == 42 && !CFBundleGetFunctionPointerForName((__bridge CFBundleRef)extra, CFSTR("CFRelease")));
    CFBundleRef foundation = CFBundleGetBundleWithIdentifier(CFSTR("com.apple.CoreFoundation"));
    CHECK(foundation && CFBundleGetFunctionPointerForName(foundation, CFSTR("CFRelease")));

    CHECK(![inside(@"Contents/PlugIns/Empty.plugin") loadAndReturnError:&error] && error.code == NSFileNoSuchFileError);
    CHECK(![inside(@"Contents/PlugIns/Arm.plugin") loadAndReturnError:&error] && error.code == NSExecutableArchitectureMismatchError);
    CHECK([error.domain isEqual:NSCocoaErrorDomain] && !inside(@"Contents/PlugIns/Arm.plugin").principalClass);
}

static void types(void) {
    UTType *note = [UTType typeWithFilenameExtension:@"BNOTE"];
    CHECK([note.identifier isEqual:@"org.bitten.test.note"] && [note.localizedDescription isEqual:@"Test note"]);
    CHECK([note conformsToType:[UTType typeWithIdentifier:@"public.data"]] && [note.preferredMIMEType isEqual:@"application/x-bnote"]);
    CHECK([note.referenceURL.host isEqual:@"example.com"]);
    CHECK([[UTType typeWithFilenameExtension:@"png"].identifier isEqual:@"public.png"]);
    /* A plug-in's Info.plist counts too, and cannot change the system's. */
    CHECK([[UTType typeWithFilenameExtension:@"bpage"].identifier isEqual:@"org.bitten.test.page"]);
    NSString *same = CFBridgingRelease(UTTypeCreatePreferredIdentifierForTag(CFSTR("public.filename-extension"), CFSTR("bnote"), NULL));
    CHECK([same isEqual:note.identifier]);
    NSURL *by = CFBridgingRelease(UTTypeCopyDeclaringBundleURL(CFSTR("org.bitten.test.note")));
    CHECK([by.path isEqual:NSBundle.mainBundle.bundlePath]);
    /* CoreServices' own functions, for programs that do not go through Foundation */
    CFStringRef (*preferred)(CFStringRef, CFStringRef, CFStringRef) =
        dlsym(dlopen("/System/Library/Frameworks/CoreServices.framework/CoreServices", RTLD_LAZY), "UTTypeCreatePreferredIdentifierForTag");
    CHECK(preferred && [CFBridgingRelease(preferred(CFSTR("public.mime-type"), CFSTR("application/x-bnote"), NULL)) isEqual:note.identifier]);

    id type = nil;
    CHECK([[NSURL fileURLWithPath:file(@"a.bnote", @"hello")] getResourceValue:&type forKey:NSURLTypeIdentifierKey error:NULL] && [type isEqual:note.identifier]);
    CHECK([[NSURL fileURLWithPath:NSTemporaryDirectory()] getResourceValue:&type forKey:NSURLTypeIdentifierKey error:NULL] && [type isEqual:@"public.folder"]);
}

static void plugins(void) {
    NSArray *all = CFBridgingRelease(CFPlugInFindFactoriesForPlugInType(kQLGeneratorTypeID));
    NSUInteger before = all.count;
    CFBundleRef red = CFBundleCreate(NULL, (__bridge CFURLRef)inside(@"Contents/Library/QuickLook/Red.qlgenerator").bundleURL);
    CFPlugInRef blue = CFPlugInCreate(NULL, (__bridge CFURLRef)inside(@"Contents/Library/QuickLook/Blue.qlgenerator").bundleURL);
    CHECK(red && blue && CFPlugInGetBundle(blue) == (CFBundleRef)blue && CFBundleGetPlugIn(red) == (CFPlugInRef)red && !CFBundleGetPlugIn(CFBundleGetMainBundle()));
    all = CFBridgingRelease(CFPlugInFindFactoriesForPlugInType(kQLGeneratorTypeID));
    CHECK(before <= 2 && all.count == 2);
    NSArray *its = CFBridgingRelease(CFPlugInFindFactoriesForPlugInTypeInPlugIn(kQLGeneratorTypeID, blue));
    CHECK(its.count == 1);
    void *a = CFBundleGetFunctionPointerForName(red, CFSTR("TestGeneratorFactory"));
    void *b = CFBundleGetFunctionPointerForName((CFBundleRef)blue, CFSTR("TestGeneratorFactory"));
    CHECK(a && b && a != b);
    CFUUIDRef other = CFUUIDCreate(NULL);
    CHECK(!CFPlugInInstanceCreate(NULL, (__bridge CFUUIDRef)its[0], other) && !CFPlugInInstanceCreate(NULL, other, kQLGeneratorTypeID));
    QLGeneratorInterfaceStruct **made = CFPlugInInstanceCreate(NULL, (__bridge CFUUIDRef)its[0], kQLGeneratorTypeID);
    void *found = &found;
    CHECK(made && (*made)->QueryInterface(made, CFUUIDGetUUIDBytes(other), &found) && !found && (*made)->Release(made) == 0);
    /* a factory of the program's own */
    CHECK(CFPlugInRegisterFactoryFunction(other, (CFPlugInFactoryFunction)b) && CFPlugInRegisterPlugInType(other, kQLGeneratorTypeID));
    made = CFPlugInInstanceCreate(NULL, other, kQLGeneratorTypeID);
    CHECK(made && (*made)->Release(made) == 0 && CFPlugInUnregisterFactory(other) && !CFPlugInInstanceCreate(NULL, other, kQLGeneratorTypeID));
    CFRelease(other);
    CFRelease(red);
    CFRelease(blue);
}

/* The colour in the middle, as 0xRRGGBB, and whether all is white. */
static unsigned colour(CGImageRef image) {
    uint8_t pixel[4] = {0};
    CGColorSpaceRef rgb = CGColorSpaceCreateDeviceRGB();
    CGContextRef one = CGBitmapContextCreate(pixel, 1, 1, 8, 4, rgb, kCGImageAlphaPremultipliedLast);
    size_t w = CGImageGetWidth(image), h = CGImageGetHeight(image);
    CGContextDrawImage(one, CGRectMake(-(CGFloat)(w / 2), -(CGFloat)(h / 2), w, h), image);
    return (unsigned)pixel[0] << 16 | (unsigned)pixel[1] << 8 | pixel[2];
}
static CGImageRef thumbnail(NSString *path, CGFloat side, NSDictionary *options) {
    return QLThumbnailImageCreate(NULL, (__bridge CFURLRef)[NSURL fileURLWithPath:path], CGSizeMake(side, side), (__bridge CFDictionaryRef)options);
}
static void thumbnails(void) {
    NSString *note = file(@"a.bnote", @"hello"), *page = file(@"b.bpage", @"some words on a page");
    CGImageRef image = thumbnail(note, 64, nil);
    CHECK(image && CGImageGetWidth(image) == 64 && CGImageGetHeight(image) == 32 && colour(image) == 0xff0000);
    image = thumbnail(note, 64, @{(__bridge id)kQLThumbnailOptionScaleFactorKey: @2});
    CHECK(image && CGImageGetWidth(image) == 128 && CGImageGetHeight(image) == 64);
    image = thumbnail(page, 100, nil);
    CHECK(image && CGImageGetHeight(image) == 100 && CGImageGetWidth(image) == 77);
    CHECK(!thumbnail(note, 8, nil)); /* below QLThumbnailMinimumSize */
    CHECK(!thumbnail(file(@"c.bnote", @"nothing"), 64, nil) && !thumbnail(file(@"d.unknown", @"x"), 64, nil) && !thumbnail(@"/nowhere", 64, nil));

    dispatch_semaphore_t done = dispatch_semaphore_create(0);
    __block QLThumbnailRepresentation *best = nil;
    QLThumbnailGenerationRequest *request = [[QLThumbnailGenerationRequest alloc] initWithFileAtURL:[NSURL fileURLWithPath:note] size:CGSizeMake(40, 40)
        scale:2 representationTypes:QLThumbnailGenerationRequestRepresentationTypeThumbnail];
    [QLThumbnailGenerator.sharedGenerator generateBestRepresentationForRequest:request completionHandler:^(QLThumbnailRepresentation *made, NSError *error) {
        best = made;
        dispatch_semaphore_signal(done);
    }];
    CHECK(!dispatch_semaphore_wait(done, dispatch_time(DISPATCH_TIME_NOW, 20 * NSEC_PER_SEC)));
    CHECK(best.type == QLThumbnailRepresentationTypeThumbnail && CGImageGetWidth(best.CGImage) == 80 && colour(best.CGImage) == 0xff0000);
}

@interface Source : NSObject <QLPreviewPanelDataSource>
@property NSArray<NSURL *> *items;
@end
@implementation Source
- (NSInteger)numberOfPreviewItemsInPreviewPanel:(QLPreviewPanel *)panel { return (NSInteger)self.items.count; }
- (id<QLPreviewItem>)previewPanel:(QLPreviewPanel *)panel previewItemAtIndex:(NSInteger)index { return self.items[(NSUInteger)index]; }
@end
/* The view the panel comes to show for an item. */
static NSView *shown(QLPreviewPanel *panel, NSInteger index, Class kind) {
    panel.currentPreviewItemIndex = index;
    for (int i = 0; i < 2000 && ![panel.contentView isKindOfClass:kind]; i++)
        [NSRunLoop.currentRunLoop runUntilDate:[NSDate dateWithTimeIntervalSinceNow:0.01]];
    CHECK([panel.contentView isKindOfClass:kind]);
    return panel.contentView;
}
static void previews(void) {
    Source *source = [Source new];
    source.items = @[ [NSURL fileURLWithPath:file(@"a.bnote", @"hello")], [NSURL fileURLWithPath:file(@"b.bpage", @"x")],
                      [NSURL fileURLWithPath:file(@"c.txt", @"plain words")] ];
    QLPreviewPanel *panel = QLPreviewPanel.sharedPreviewPanel;
    panel.dataSource = source;
    NSScrollView *scroll = (NSScrollView *)shown(panel, 0, [NSScrollView class]);
    CHECK([((NSTextView *)scroll.documentView).string isEqual:@"red: hello"] && [panel.title isEqual:@"A red note"]);
    CHECK(scroll.frame.size.width == 300 && scroll.frame.size.height == 200);
    NSImageView *picture = (NSImageView *)shown(panel, 1, [NSImageView class]);
    CHECK(picture.image.size.width == 50 && picture.image.size.height == 40 && [panel.title isEqual:@"b.bpage"]);
    CHECK(colour([picture.image CGImageForProposedRect:NULL context:nil hints:nil]) == 0x0000ff);
    scroll = (NSScrollView *)shown(panel, 2, [NSScrollView class]);
    CHECK([((NSTextView *)scroll.documentView).string isEqual:@"plain words"]);
}

int main(void) {
    @autoreleasepool {
        [NSApplication sharedApplication];
        bundles();
        types();
        plugins();
        thumbnails();
        previews();
        puts("ok");
    }
    return 0;
}
