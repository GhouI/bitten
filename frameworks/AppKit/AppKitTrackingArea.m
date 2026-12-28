/* NSTrackingArea, and a view's tracking areas and cursor rects. AppKitEvents.m
 * sends the events. */
#import <AppKit/AppKit.h>
#import <objc/runtime.h>
#import "AppKitAssociated.h"

@implementation NSTrackingArea {
    NSRect _rect;
    NSTrackingAreaOptions _options;
    __weak id _owner;
    NSDictionary *_userInfo;
}
- (instancetype)initWithRect:(NSRect)rect options:(NSTrackingAreaOptions)options owner:(id)owner
                    userInfo:(NSDictionary *)userInfo {
    self = [super init];
    _rect = rect;
    _options = options;
    _owner = owner;
    _userInfo = [userInfo copy];
    return self;
}
- (NSRect)rect { return _rect; }
- (NSTrackingAreaOptions)options { return _options; }
- (id)owner { return _owner; }
- (NSDictionary *)userInfo { return _userInfo; }
- (id)copyWithZone:(NSZone *)zone {
    return [[NSTrackingArea alloc] initWithRect:_rect options:_options owner:_owner userInfo:_userInfo];
}
@end

static const char k_tracking;

@implementation NSView (BittenTrackingArea)
- (void)updateTrackingAreas {}
- (NSArray<NSTrackingArea *> *)trackingAreas { return [assoc(self, &k_tracking) copy] ?: @[]; }
- (void)addTrackingArea:(NSTrackingArea *)a {
    NSMutableArray *t = assoc(self, &k_tracking);
    if (!t) set_assoc(self, &k_tracking, t = [NSMutableArray array]);
    if (a) [t addObject:a];
}
- (void)removeTrackingArea:(NSTrackingArea *)a { [assoc(self, &k_tracking) removeObject:a]; }
/* The older form of a tracking area; its tag is the area's address. */
- (NSInteger)addTrackingRect:(NSRect)rect owner:(id)owner userData:(void *)data assumeInside:(BOOL)inside {
    NSTrackingArea *a = [[NSTrackingArea alloc]
        initWithRect:rect
             options:NSTrackingMouseEnteredAndExited | NSTrackingActiveAlways | (inside ? NSTrackingAssumeInside : 0)
               owner:owner
            userInfo:nil];
    objc_setAssociatedObject(a, "BNTrackingData", [NSValue valueWithPointer:data], OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    [self addTrackingArea:a];
    return (NSInteger)(__bridge void *)a;
}
- (void)removeTrackingRect:(NSInteger)tag {
    for (NSTrackingArea *a in self.trackingAreas)
        if ((NSInteger)(__bridge void *)a == tag) [self removeTrackingArea:a];
}
- (void)addCursorRect:(NSRect)rect cursor:(NSCursor *)cursor {}
- (void)removeCursorRect:(NSRect)rect cursor:(NSCursor *)cursor {}
- (void)resetCursorRects {}
- (void)discardCursorRects {}
@end
