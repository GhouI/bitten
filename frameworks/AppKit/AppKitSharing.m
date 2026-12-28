/* NSSharingService and its picker. No service to share with exists, so a
 * service never can perform and a picker has an empty menu; asking for
 * either is safe. */
#import <AppKit/AppKit.h>
#import <objc/message.h>

#define SERVICE(name, value) NSString *const NSSharingServiceName##name = @"com.apple.share." value;
SERVICE(ComposeEmail, "Mail.compose")
SERVICE(ComposeMessage, "Messages.window")
SERVICE(SendViaAirDrop, "AirDrop.send")
SERVICE(AddToSafariReadingList, "ReadingList.add")

@interface NSSharingService : NSObject
@property (weak) id delegate;
@property (copy) NSString *subject, *menuItemTitle;
@property (copy) NSArray<NSString *> *recipients;
@property (readonly, strong) NSImage *image, *alternateImage;
@property (readonly, copy) NSString *title;
@end
@implementation NSSharingService {
    void (^_handler)(void);
}
+ (NSArray *)sharingServicesForItems:(NSArray *)items { return @[]; }
+ (NSSharingService *)sharingServiceNamed:(NSString *)name { return nil; }
- (instancetype)initWithTitle:(NSString *)title image:(NSImage *)image alternateImage:(NSImage *)alternate
                      handler:(void (^)(void))handler {
    if ((self = [super init])) {
        _title = [title copy];
        _menuItemTitle = [title copy];
        _image = image;
        _alternateImage = alternate;
        _handler = [handler copy];
    }
    return self;
}
- (BOOL)canPerformWithItems:(NSArray *)items { return _handler != nil; }
- (void)performWithItems:(NSArray *)items {
    if (_handler) _handler();
}
- (NSString *)messageBody { return nil; }
- (NSURL *)permanentLink { return nil; }
- (NSString *)accountName { return nil; }
- (NSArray<NSURL *> *)attachmentFileURLs { return @[]; }
@end

@interface NSSharingServicePicker : NSObject
@property (weak) id delegate;
@end
@implementation NSSharingServicePicker {
    NSArray *_items;
    NSMenuItem *_menuItem;
}
- (instancetype)initWithItems:(NSArray *)items {
    if ((self = [super init])) _items = [items copy];
    return self;
}
- (NSArray *)_offered {
    NSArray *services = @[];
    SEL choose = @selector(sharingServicePicker:sharingServicesForItems:proposedSharingServices:);
    id delegate = self.delegate;
    if ([delegate respondsToSelector:choose])
        services = ((NSArray * (*)(id, SEL, id, id, id))objc_msgSend)(delegate, choose, self, _items, services) ?: @[];
    return services;
}
- (void)_choose:(NSMenuItem *)item {
    NSSharingService *service = item.representedObject;
    id delegate = self.delegate;
    SEL chose = @selector(sharingServicePicker:didChooseSharingService:);
    if ([delegate respondsToSelector:chose]) ((void (*)(id, SEL, id, id))objc_msgSend)(delegate, chose, self, service);
    [service performWithItems:_items];
}
- (NSMenuItem *)standardShareMenuItem {
    if (_menuItem) return _menuItem;
    _menuItem = [[NSMenuItem alloc] initWithTitle:@"Share…" action:NULL keyEquivalent:@""];
    NSMenu *menu = [[NSMenu alloc] initWithTitle:@"Share"];
    for (NSSharingService *service in [self _offered]) {
        NSMenuItem *item = [menu addItemWithTitle:service.menuItemTitle ?: @"" action:@selector(_choose:) keyEquivalent:@""];
        item.target = self;
        item.representedObject = service;
        item.image = service.image;
    }
    _menuItem.submenu = menu;
    _menuItem.enabled = menu.numberOfItems > 0;
    return _menuItem;
}
- (void)showRelativeToRect:(NSRect)rect ofView:(NSView *)view preferredEdge:(NSRectEdge)edge {
    NSMenu *menu = self.standardShareMenuItem.submenu;
    if (menu.numberOfItems) [menu popUpMenuPositioningItem:nil atLocation:rect.origin inView:view];
}
- (void)close {}
@end

@interface NSPreviewRepresentingActivityItem : NSObject
@property (readonly, strong) id item;
@property (readonly, copy) NSString *title;
@property (readonly, strong) id imageProvider, iconProvider;
@end
@implementation NSPreviewRepresentingActivityItem
- (instancetype)initWithItem:(id)item title:(NSString *)title image:(NSImage *)image icon:(NSImage *)icon {
    return [self initWithItem:item title:title imageProvider:image iconProvider:icon];
}
- (instancetype)initWithItem:(id)item title:(NSString *)title imageProvider:(id)image iconProvider:(id)icon {
    if ((self = [super init])) {
        _item = item;
        _title = [title copy];
        _imageProvider = image;
        _iconProvider = icon;
    }
    return self;
}
@end

/* No other application offers services. */
BOOL NSPerformService(NSString *name, NSPasteboard *pasteboard) { return NO; }
