#import <AppKit/AppKit.h>
#include <stdio.h>
#include <stdlib.h>

@interface Probe : NSView <NSMenuDelegate>
@property BOOL insertWhileOpen;
@property (strong) NSMenu *saved;
@property BOOL blockSubmenu;
@property (strong) NSStatusItem *status;
@property (strong) NSMenu *statusMenu;
@end

static NSMenu *submenu(NSMenu *menu, NSString *name) {
    NSMenu *sub = [[NSMenu alloc] initWithTitle:name];
    [menu addItemWithTitle:name action:NULL keyEquivalent:@""].submenu = sub;
    return sub;
}

@implementation Probe
- (BOOL)acceptsFirstResponder { return YES; }
- (void)choose:(NSMenuItem *)item {
    if (self.statusMenu) printf("event %ld\n", (long)NSApp.currentEvent.type);
    printf("choice %s %ld %s\n", item.menu.title.UTF8String, (long)item.tag, NSApp.keyWindow.title.UTF8String);
    fflush(stdout);
}
/* The item has a menu only while its button is clicked from here. */
- (void)statusClicked:(id)sender {
    printf("clicked %ld\n", (long)NSApp.currentEvent.type);
    fflush(stdout);
    self.status.menu = self.statusMenu;
    [self.status.button performClick:nil];
    self.status.menu = nil;
}
- (void)add:(NSMenu *)menu tag:(NSInteger)tag {
    NSMenuItem *item = [menu addItemWithTitle:[NSString stringWithFormat:@"Row %ld", (long)tag]
                                       action:@selector(choose:) keyEquivalent:tag == 1 ? @"j" : @""];
    item.target = self;
    item.tag = tag;
}
- (void)menuWillOpen:(NSMenu *)menu {
    if (self.insertWhileOpen) {
        self.insertWhileOpen = NO;
        dispatch_async(dispatch_get_main_queue(), ^{
            [self add:menu tag:70];
        });
    }
    printf("open %s\n", menu.title.UTF8String);
    fflush(stdout);
    if (self.blockSubmenu && [menu.title isEqual:@"More"]) {
        self.blockSubmenu = NO;
        getchar();
    }
}
- (BOOL)validateMenuItem:(NSMenuItem *)item { return item.tag != 2; }
- (void)keyDown:(NSEvent *)event {
    switch ([event.characters characterAtIndex:0]) {
    case 'h': [NSMenu setMenuBarVisible:NO]; break;
    case 's': [NSMenu setMenuBarVisible:YES]; break;
    case 'f': [self.window toggleFullScreen:nil]; break;
    case 'p': NSApp.presentationOptions = NSApplicationPresentationHideMenuBar; break;
    case 'a': NSApp.presentationOptions = NSApplicationPresentationAutoHideMenuBar; break;
    case 'n': NSApp.presentationOptions = 0; break;
    case 'r': [NSApp.mainMenu itemAtIndex:1].hidden = YES; break;
    case 'm': self.insertWhileOpen = YES; break;
    case 't': self.saved = NSApp.mainMenu; NSApp.mainMenu = nil; break;
    case 'u': NSApp.mainMenu = self.saved; break;
    case 'c':
        self.statusMenu = self.status.menu;
        self.status.menu = nil;
        self.status.button.target = self;
        self.status.button.action = @selector(statusClicked:);
        break;
    case 'b': self.blockSubmenu = YES; break;
    }
    NSRect f = NSScreen.mainScreen.visibleFrame;
    printf("frame %.0f %.0f %.0f %.0f %.0f\n", f.origin.x, f.origin.y, f.size.width, f.size.height,
           NSStatusBar.systemStatusBar.thickness);
    fflush(stdout);
}
@end

int main(void) {
    @autoreleasepool {
        [NSApplication sharedApplication];
        Probe *v = [Probe new];
        NSMenu *menu = [NSMenu new];
        NSMenu *app = submenu(menu, @"App"), *file = submenu(menu, @"File"), *edit = submenu(menu, @"Edit");
        [v add:app tag:1];
        [v add:app tag:2];
        [app addItem:NSMenuItem.separatorItem];
        NSMenu *more = submenu(app, @"More");
        [v add:more tag:3];
        [v add:file tag:4];
        for (int i = 10; i < 70; i++) [v add:edit tag:i];
        NSStatusItem *status = [NSStatusBar.systemStatusBar statusItemWithLength:60];
        v.status = status;
        status.button.title = @"Status";
        status.menu = [[NSMenu alloc] initWithTitle:@"Status"];
        [v add:status.menu tag:5];
        for (NSMenu *m in @[app, file, edit, more, status.menu]) m.delegate = v;
        NSApp.mainMenu = menu;
        NSWindow *w = [[NSWindow alloc] initWithContentRect:NSMakeRect(120, 50, 230, 90) styleMask:NSWindowStyleMaskTitled
                                                   backing:NSBackingStoreBuffered defer:NO];
        w.title = @"Probe";
        w.contentView = v;
        [w makeKeyAndOrderFront:nil];
        [w makeFirstResponder:v];
        [NSApp run];
    }
    return 0;
}
