/* QuickLook generators: .qlgenerator plug-ins of the running application, the
 * user and the computer. They run inside the program, as there is no
 * QuickLook service here: one that crashes takes the program down. */
#import "QLHost.h"

extern Boolean UTTypeConformsTo(CFStringRef type, CFStringRef to);
extern CFDictionaryRef UTTypeCopyDeclaration(CFStringRef type);

NSUInteger BNQLDistance(NSString *type, NSString *to) {
    if (!type || !to || !UTTypeConformsTo((__bridge CFStringRef)type, (__bridge CFStringRef)to)) return NSNotFound;
    NSArray<NSString *> *level = @[ type ];
    for (NSUInteger steps = 0; steps < 16 && level.count; steps++) {
        NSMutableArray *next = [NSMutableArray array];
        for (NSString *each in level) {
            if ([each caseInsensitiveCompare:to] == NSOrderedSame) return steps;
            NSDictionary *said = (__bridge_transfer NSDictionary *)UTTypeCopyDeclaration((__bridge CFStringRef)each);
            id parents = said[@"UTTypeConformsTo"];
            [next addObjectsFromArray:[parents isKindOfClass:[NSArray class]] ? parents : parents ? @[ parents ] : @[]];
        }
        level = next;
    }
    return 16; /* a type that nothing declares */
}

@implementation BNQLGenerator {
    QLGeneratorInterfaceStruct **_made;
    BOOL _tried;
}
- (instancetype)initWithBundle:(NSBundle *)bundle {
    if ((self = [super init])) _bundle = bundle;
    return self;
}
- (NSArray<NSString *> *)types {
    NSMutableArray *all = [NSMutableArray array];
    for (NSDictionary *each in _bundle.infoDictionary[@"CFBundleDocumentTypes"])
        if ([each[@"CFBundleTypeRole"] isEqual:@"QLGenerator"]) [all addObjectsFromArray:each[@"LSItemContentTypes"] ?: @[]];
    return all;
}
+ (NSArray<BNQLGenerator *> *)all {
    static NSArray *all;
    static dispatch_once_t once;
    dispatch_once(&once, ^{
        NSMutableArray *folders = [NSMutableArray array], *found = [NSMutableArray array];
        for (NSString *path = NSBundle.mainBundle.bundlePath; path.length > 1; path = path.stringByDeletingLastPathComponent)
            if ([path.pathExtension.lowercaseString isEqualToString:@"app"]) [folders addObject:[path stringByAppendingPathComponent:@"Contents/Library"]];
        [folders addObjectsFromArray:NSSearchPathForDirectoriesInDomains(NSLibraryDirectory, NSUserDomainMask | NSLocalDomainMask, YES)];
        for (NSString *folder in folders) {
            NSString *inside = [folder stringByAppendingPathComponent:@"QuickLook"];
            for (NSString *name in [[NSFileManager.defaultManager contentsOfDirectoryAtPath:inside error:NULL] sortedArrayUsingSelector:@selector(compare:)]) {
                if (![name.pathExtension.lowercaseString isEqualToString:@"qlgenerator"]) continue;
                NSBundle *bundle = [NSBundle bundleWithPath:[inside stringByAppendingPathComponent:name]];
                if (bundle) [found addObject:[[BNQLGenerator alloc] initWithBundle:bundle]];
            }
        }
        all = found;
    });
    return all;
}
/* The first of equals, so an application's own comes before the user's. */
+ (BNQLGenerator *)generatorForType:(NSString *)type distance:(NSUInteger *)distance {
    BNQLGenerator *best = nil;
    NSUInteger nearest = NSNotFound;
    for (BNQLGenerator *each in [self all])
        for (NSString *claimed in each.types) {
            NSUInteger d = BNQLDistance(type, claimed);
            if (d >= nearest || !each.interface) continue;
            nearest = d;
            best = each;
        }
    *distance = nearest;
    return best;
}
- (QLGeneratorInterfaceStruct **)interface {
    @synchronized(self) {
        if (_tried) return _made;
        _tried = YES;
        CFPlugInRef plugin = CFPlugInCreate(NULL, (__bridge CFURLRef)_bundle.bundleURL);
        NSArray *factories = plugin ? (__bridge_transfer NSArray *)CFPlugInFindFactoriesForPlugInTypeInPlugIn(kQLGeneratorTypeID, plugin) : nil;
        for (id factory in factories) {
            QLGeneratorInterfaceStruct **unknown = CFPlugInInstanceCreate(NULL, (__bridge CFUUIDRef)factory, kQLGeneratorTypeID);
            if (!unknown) continue;
            void *found = NULL;
            if ((*unknown)->QueryInterface(unknown, CFUUIDGetUUIDBytes(kQLGeneratorCallbacksInterfaceID), &found) == 0) _made = found;
            (*unknown)->Release(unknown);
            if (_made) break;
        }
        if (plugin) CFRelease(plugin);
        return _made;
    }
}
- (void)generate:(BNQLRequest *)request {
    QLGeneratorInterfaceStruct **made = self.interface;
    NSDictionary *info = _bundle.infoDictionary;
    if (!request.preview && MAX(request.size.width, request.size.height) < [info[@"QLThumbnailMinimumSize"] doubleValue]) return;
    void (^ask)(void) = ^{
        CFURLRef url = (__bridge CFURLRef)request.url;
        CFStringRef type = (__bridge CFStringRef)request.type;
        CFDictionaryRef options = (__bridge CFDictionaryRef)request.options;
        if (request.preview) {
            if ((*made)->GeneratePreviewForURL) (*made)->GeneratePreviewForURL(made, (__bridge void *)request, url, type, options);
        } else if ((*made)->GenerateThumbnailForURL)
            (*made)->GenerateThumbnailForURL(made, (__bridge void *)request, url, type, options, request.size);
    };
    if ([info[@"QLNeedsToBeRunInMainThread"] boolValue]) {
        if (NSThread.isMainThread) ask();
        else dispatch_sync(dispatch_get_main_queue(), ask);
    } else if ([info[@"QLSupportsConcurrentRequests"] boolValue]) {
        ask();
    } else {
        @synchronized(info) { ask(); }
    }
}
- (void)cancel:(BNQLRequest *)request {
    QLGeneratorInterfaceStruct **made = self.interface;
    if (request.preview) {
        if ((*made)->CancelPreviewGeneration) (*made)->CancelPreviewGeneration(made, (__bridge void *)request);
    } else if ((*made)->CancelThumbnailGeneration)
        (*made)->CancelThumbnailGeneration(made, (__bridge void *)request);
}
@end
