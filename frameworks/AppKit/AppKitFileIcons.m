/* The icons Finder would show: an app's own, a folder, a volume, or a sheet
 * of paper with the file's extension on it. */
#import <AppKit/AppKit.h>

static NSColor *rgb(CGFloat r, CGFloat g, CGFloat b) { return [NSColor colorWithSRGBRed:r green:g blue:b alpha:1]; }

static NSImage *drawn(void (^draw)(CGFloat unit, NSRect all)) {
    return [NSImage imageWithSize:NSMakeSize(32, 32) flipped:NO drawingHandler:^BOOL(NSRect r) {
        draw(r.size.width / 32, r);
        return YES;
    }];
}
static NSBezierPath *box(CGFloat u, CGFloat x, CGFloat y, CGFloat w, CGFloat h, CGFloat radius) {
    return [NSBezierPath bezierPathWithRoundedRect:NSMakeRect(x * u, y * u, w * u, h * u) xRadius:radius * u yRadius:radius * u];
}
static NSImage *folder_icon(void) {
    return drawn(^(CGFloat u, NSRect all) {
        [rgb(0.27, 0.62, 0.86) setFill];
        [box(u, 2, 14, 13, 13, 2) fill];
        [box(u, 2, 5, 28, 19, 2) fill];
        [rgb(0.46, 0.78, 0.96) setFill];
        [box(u, 2, 5, 28, 16.5, 2) fill];
    });
}
static NSImage *volume_icon(void) {
    return drawn(^(CGFloat u, NSRect all) {
        [rgb(0.62, 0.64, 0.67) setFill];
        [box(u, 2, 8, 28, 16, 3) fill];
        [rgb(0.85, 0.86, 0.88) setFill];
        [box(u, 2, 13, 28, 11, 3) fill];
        [rgb(0.35, 0.8, 0.4) setFill];
        [box(u, 25, 9.5, 2, 2, 1) fill];
    });
}
static NSImage *document_icon(NSString *extension) {
    NSString *label = extension.length && extension.length < 6 ? extension.uppercaseString : nil;
    return drawn(^(CGFloat u, NSRect all) {
        NSBezierPath *sheet = [NSBezierPath bezierPath];
        [sheet moveToPoint:NSMakePoint(5.5 * u, 1.5 * u)];
        [sheet lineToPoint:NSMakePoint(5.5 * u, 30.5 * u)];
        [sheet lineToPoint:NSMakePoint(18.5 * u, 30.5 * u)];
        [sheet lineToPoint:NSMakePoint(26.5 * u, 22.5 * u)];
        [sheet lineToPoint:NSMakePoint(26.5 * u, 1.5 * u)];
        [sheet closePath];
        [[NSColor whiteColor] setFill];
        [sheet fill];
        [rgb(0.66, 0.67, 0.69) setStroke];
        sheet.lineWidth = u;
        [sheet stroke];
        NSBezierPath *fold = [NSBezierPath bezierPath];
        [fold moveToPoint:NSMakePoint(18.5 * u, 30.5 * u)];
        [fold lineToPoint:NSMakePoint(18.5 * u, 22.5 * u)];
        [fold lineToPoint:NSMakePoint(26.5 * u, 22.5 * u)];
        [fold closePath];
        [rgb(0.88, 0.89, 0.9) setFill];
        [fold fill];
        fold.lineWidth = u;
        [fold stroke];
        if (!label) return;
        NSDictionary *look = @{NSFontAttributeName : [NSFont boldSystemFontOfSize:(label.length > 3 ? 6 : 7.5) * u],
                               NSForegroundColorAttributeName : rgb(0.45, 0.46, 0.48)};
        NSSize size = [label sizeWithAttributes:look];
        [label drawAtPoint:NSMakePoint(16 * u - size.width / 2, 4 * u) withAttributes:look];
    });
}

/* An application without an icon of its own: a tile with an A in it. */
static NSImage *generic_app_icon(void) {
    return drawn(^(CGFloat u, NSRect all) {
        [rgb(0.93, 0.95, 0.98) setFill];
        [box(u, 2.5, 2.5, 27, 27, 6) fill];
        [rgb(0.55, 0.65, 0.8) setStroke];
        NSBezierPath *edge = box(u, 2.5, 2.5, 27, 27, 6);
        edge.lineWidth = u;
        [edge stroke];
        NSBezierPath *a = [NSBezierPath bezierPath];
        [a moveToPoint:NSMakePoint(9 * u, 8.5 * u)];
        [a lineToPoint:NSMakePoint(16 * u, 24 * u)];
        [a lineToPoint:NSMakePoint(23 * u, 8.5 * u)];
        [a moveToPoint:NSMakePoint(8 * u, 13.5 * u)];
        [a lineToPoint:NSMakePoint(24 * u, 13.5 * u)];
        a.lineWidth = 2.2 * u;
        a.lineCapStyle = NSLineCapStyleRound;
        a.lineJoinStyle = NSLineJoinStyleRound;
        [rgb(0.25, 0.48, 0.85) setStroke];
        [a stroke];
    });
}
static BOOL is_app_type(NSString *type) {
    return [@[ @"app", @"com.apple.application", @"com.apple.application-bundle", @"com.apple.application-file", @"'APPL'" ] containsObject:type];
}
static NSImage *app_icon(NSString *path) {
    NSDictionary *info = [NSBundle bundleWithPath:path].infoDictionary;
    NSString *name = info[@"CFBundleIconFile"] ?: info[@"CFBundleIconName"];
    if (![name isKindOfClass:[NSString class]] || !name.length) return nil;
    if (!name.pathExtension.length) name = [name stringByAppendingPathExtension:@"icns"];
    NSString *file = [[path stringByAppendingPathComponent:@"Contents/Resources"] stringByAppendingPathComponent:name];
    NSImage *icon = [[NSImage alloc] initWithContentsOfFile:file];
    icon.size = NSMakeSize(32, 32);
    return icon;
}

/* The running program's icon, at its own size. */
NSImage *bn_program_icon(void) {
    static NSImage *icon;
    if (icon) return icon;
    icon = app_icon([NSBundle mainBundle].bundlePath) ?: generic_app_icon();
    icon.size = NSMakeSize(128, 128);
    return icon;
}

@implementation NSWorkspace (BittenFileIcons)
- (NSImage *)iconForFile:(NSString *)path {
    BOOL directory = NO;
    if (!path.length || ![[NSFileManager defaultManager] fileExistsAtPath:path isDirectory:&directory] || !directory)
        return document_icon(path.pathExtension);
    if ([path.stringByStandardizingPath isEqualToString:@"/"]) return volume_icon();
    if ([path.pathExtension.lowercaseString isEqualToString:@"app"]) return app_icon(path) ?: generic_app_icon();
    return [self isFilePackageAtPath:path] ? document_icon(path.pathExtension) : folder_icon();
}
- (NSImage *)iconForFiles:(NSArray<NSString *> *)paths {
    return paths.count == 1 ? [self iconForFile:paths[0]] : document_icon(nil);
}
/* An extension, a uniform type or a quoted HFS code. */
- (NSImage *)iconForFileType:(NSString *)type {
    if ([@[ @"public.folder", @"public.directory", @"'fldr'" ] containsObject:type]) return folder_icon();
    if ([type isEqualToString:@"public.volume"]) return volume_icon();
    if (is_app_type(type)) return generic_app_icon();
    return document_icon([type containsString:@"."] || [type hasPrefix:@"'"] ? nil : type);
}
- (NSImage *)iconForContentType:(id)type {
    NSString *extension = [type valueForKey:@"preferredFilenameExtension"];
    if (is_app_type([type valueForKey:@"identifier"])) return generic_app_icon();
    return extension.length ? document_icon(extension) : [self iconForFileType:[type valueForKey:@"identifier"]];
}
@end
