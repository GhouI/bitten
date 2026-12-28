/* The menus an application keeps up to date by itself: the windows listed
 * in the Window menu and the files in Open Recent. */

#import <AppKit/AppKit.h>
#import <objc/runtime.h>

static NSMenu *recent_menu(void) { return objc_getAssociatedObject(NSApp, "BNRecentMenu"); }

@implementation NSMenu (BittenAppMenus)
/* The name a nib or a program gives the menus the application knows. */
- (void)_setMenuName:(NSString *)name {
    if ([name isEqual:@"_NSMainMenu"]) NSApp.mainMenu = self;
    else if ([name isEqual:@"_NSServicesMenu"]) NSApp.servicesMenu = self;
    else if ([name isEqual:@"_NSWindowsMenu"]) NSApp.windowsMenu = self;
    else if ([name isEqual:@"_NSHelpMenu"]) NSApp.helpMenu = self;
    else if ([name isEqual:@"NSRecentDocumentsMenu"] || [name isEqual:@"_NSRecentDocumentsMenu"]) {
        objc_setAssociatedObject(NSApp, "BNRecentMenu", self, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
        [NSApp _bn_listRecentDocuments:[[NSDocumentController sharedDocumentController] recentDocumentURLs]];
    }
}
- (NSMenuItem *)insertItemWithTitle:(NSString *)title action:(SEL)action keyEquivalent:(NSString *)key atIndex:(NSInteger)i {
    NSMenuItem *item = [[NSMenuItem alloc] initWithTitle:title action:action keyEquivalent:key];
    [self insertItem:item atIndex:i];
    return item;
}
@end

@implementation NSApplication (BittenAppMenus)
/* The files come first, before what the menu has of its own (Clear Menu). */
- (void)_bn_listRecentDocuments:(NSArray<NSURL *> *)urls {
    NSMenu *menu = recent_menu();
    for (NSMenuItem *item in menu.itemArray)
        if (item.action == @selector(_bn_openRecentDocument:)) [menu removeItem:item];
    NSInteger i = 0;
    for (NSURL *u in urls) {
        NSMenuItem *item = [menu insertItemWithTitle:u.lastPathComponent ?: @"" action:@selector(_bn_openRecentDocument:)
                                       keyEquivalent:@"" atIndex:i++];
        item.target = self;
        item.representedObject = u;
    }
}
- (void)_bn_openRecentDocument:(NSMenuItem *)item { [self _bn_openURLs:@[ item.representedObject ]]; }

/* The Window menu lists windows after a separator, by title; a file's
 * window by its name and folder. */
static NSMenuItem *item_for(NSMenu *menu, NSWindow *w) {
    for (NSMenuItem *item in menu.itemArray)
        if (item.target == w && item.action == @selector(makeKeyAndOrderFront:)) return item;
    return nil;
}
- (void)addWindowsItem:(NSWindow *)w title:(NSString *)title filename:(BOOL)isFile {
    NSMenu *menu = self.windowsMenu;
    if (!menu || !w || !title.length) return;
    if (isFile)
        title = [NSString stringWithFormat:@"%@  —  %@", title.lastPathComponent, title.stringByDeletingLastPathComponent];
    NSMenuItem *item = item_for(menu, w);
    if (item) {
        item.title = title;
        return;
    }
    BOOL first = YES;
    for (NSMenuItem *i in menu.itemArray)
        if (i.action == @selector(makeKeyAndOrderFront:)) first = NO;
    if (first && menu.numberOfItems && !menu.itemArray.lastObject.isSeparatorItem) [menu addItem:[NSMenuItem separatorItem]];
    item = [[NSMenuItem alloc] initWithTitle:title action:@selector(makeKeyAndOrderFront:) keyEquivalent:@""];
    item.target = w;
    [menu addItem:item];
}
- (void)changeWindowsItem:(NSWindow *)w title:(NSString *)title filename:(BOOL)isFile {
    [self addWindowsItem:w title:title filename:isFile];
}
- (void)removeWindowsItem:(NSWindow *)w {
    NSMenu *menu = self.windowsMenu;
    NSMenuItem *item = item_for(menu, w);
    if (item) [menu removeItem:item];
}

/* How opening the files of an Apple event went. Nothing waits for the
 * answer: the sender has had its reply by then. */
- (void)replyToOpenOrPrint:(NSUInteger)reply {}
@end
