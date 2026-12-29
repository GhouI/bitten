/* The types programs declare in Info.plist: UTExportedTypeDeclarations are
 * the program's own, UTImportedTypeDeclarations others' it knows of. macOS
 * registers every installed application's; here it is those of the
 * application that runs, with the plug-ins inside it. */
#import "UTTypeDeclarations.h"

static NSArray<NSString *> *strings(id value, BOOL lower) {
    NSMutableArray *found = [NSMutableArray array];
    for (id each in [value isKindOfClass:[NSArray class]] ? value : value ? @[ value ] : @[])
        if ([each isKindOfClass:[NSString class]] && [each length]) [found addObject:lower ? [each lowercaseString] : each];
    return found;
}
/* The outermost application, as a helper inside one sees its types too. */
static NSString *application(void) {
    NSString *found = NSBundle.mainBundle.bundlePath;
    for (NSString *path = found; path.length > 1; path = path.stringByDeletingLastPathComponent)
        if ([path.pathExtension.lowercaseString isEqualToString:@"app"]) found = path;
    return found;
}
static NSArray<NSString *> *bundles(void) {
    NSFileManager *files = NSFileManager.defaultManager;
    NSString *app = application(), *contents = [app stringByAppendingPathComponent:@"Contents"];
    NSMutableOrderedSet *found = [NSMutableOrderedSet orderedSetWithObjects:app, NSBundle.mainBundle.bundlePath, nil];
    NSMutableArray *folders = [NSMutableArray arrayWithObject:[contents stringByAppendingPathComponent:@"PlugIns"]];
    NSString *library = [contents stringByAppendingPathComponent:@"Library"];
    for (NSString *name in [files contentsOfDirectoryAtPath:library error:NULL]) [folders addObject:[library stringByAppendingPathComponent:name]];
    for (NSString *folder in folders)
        for (NSString *name in [files contentsOfDirectoryAtPath:folder error:NULL])
            if (name.pathExtension.length) [found addObject:[folder stringByAppendingPathComponent:name]];
    return found.array;
}
NSArray<NSArray *> *bn_declared_types(void) {
    static NSArray *all;
    static dispatch_once_t once;
    dispatch_once(&once, ^{
        NSMutableArray *found = [NSMutableArray array];
        NSArray<NSString *> *paths = bundles();
        for (NSString *key in @[ @"UTExportedTypeDeclarations", @"UTImportedTypeDeclarations" ])
            for (NSString *path in paths) {
                id list = [NSBundle bundleWithPath:path].infoDictionary[key];
                for (NSDictionary *type in [list isKindOfClass:[NSArray class]] ? list : @[]) {
                    if (![type isKindOfClass:[NSDictionary class]]) continue;
                    NSString *ident = strings(type[@"UTTypeIdentifier"], NO).firstObject;
                    if (!ident) continue;
                    NSDictionary *tags = type[@"UTTypeTagSpecification"];
                    if (![tags isKindOfClass:[NSDictionary class]]) tags = @{};
                    [found addObject:@[ strings(type[@"UTTypeConformsTo"], YES), strings(tags[@"public.filename-extension"], YES),
                                        strings(tags[@"public.mime-type"], YES), strings(type[@"UTTypeDescription"], NO).firstObject ?: ident,
                                        ident, path, type ]];
                }
            }
        all = found;
    });
    return all;
}
NSDictionary<NSString *, id> *bn_declaration(NSArray *entry) { return entry.count > 6 ? entry[6] : nil; }
NSString *bn_declaring_bundle(NSArray *entry) { return entry.count > 5 ? entry[5] : nil; }
