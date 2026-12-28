/* CFNotificationCenter: the C face of the notification centers. The local
 * and distributed centers are Foundation's; the Darwin one carries names
 * only and, like the distributed one, stays within the process. */
#import <Foundation/Foundation.h>

typedef void (*Callback)(void *center, void *observer, CFStringRef name, const void *object, CFDictionaryRef info);

@interface BNCFObserver : NSObject {
  @public
    __unsafe_unretained NSNotificationCenter *_center;
    void *_observer;
    Callback _callback;
    NSString *_name;
    const void *_object;
}
@end
@implementation BNCFObserver
- (void)deliver:(NSNotification *)n {
    _callback((__bridge void *)_center, _observer, (__bridge CFStringRef)n.name, (__bridge const void *)n.object,
              (__bridge CFDictionaryRef)n.userInfo);
}
@end

static NSMutableArray<BNCFObserver *> *observers(void) {
    static NSMutableArray *all;
    static dispatch_once_t once;
    dispatch_once(&once, ^{ all = [NSMutableArray array]; });
    return all;
}

void *CFNotificationCenterGetLocalCenter(void) { return (__bridge void *)[NSNotificationCenter defaultCenter]; }
void *CFNotificationCenterGetDistributedCenter(void) {
    return (__bridge void *)[NSDistributedNotificationCenter defaultCenter];
}
void *CFNotificationCenterGetDarwinNotifyCenter(void) {
    static NSNotificationCenter *darwin;
    static dispatch_once_t once;
    dispatch_once(&once, ^{ darwin = [NSNotificationCenter new]; });
    return (__bridge void *)darwin;
}
CFTypeID CFNotificationCenterGetTypeID(void) { return CFGetTypeID(CFNotificationCenterGetLocalCenter()); }

void CFNotificationCenterAddObserver(void *center, const void *observer, Callback callback, CFStringRef name,
                                     const void *object, CFIndex suspension) {
    if (!center || !callback) return;
    BNCFObserver *o = [BNCFObserver new];
    o->_center = (__bridge NSNotificationCenter *)center;
    o->_observer = (void *)observer;
    o->_callback = callback;
    o->_name = [(__bridge NSString *)name copy];
    o->_object = center == CFNotificationCenterGetDarwinNotifyCenter() ? NULL : object;
    @synchronized(observers()) { [observers() addObject:o]; }
    [o->_center addObserver:o selector:@selector(deliver:) name:o->_name object:(__bridge id)o->_object];
}
void CFNotificationCenterRemoveObserver(void *center, const void *observer, CFStringRef name, const void *object) {
    NSMutableArray<BNCFObserver *> *gone = [NSMutableArray array];
    @synchronized(observers()) {
        for (BNCFObserver *o in observers())
            if ((__bridge void *)o->_center == center && o->_observer == observer &&
                (!name || [o->_name isEqualToString:(__bridge NSString *)name]) && (!object || o->_object == object))
                [gone addObject:o];
        [observers() removeObjectsInArray:gone];
    }
    for (BNCFObserver *o in gone) [o->_center removeObserver:o];
}
void CFNotificationCenterRemoveEveryObserver(void *center, const void *observer) {
    CFNotificationCenterRemoveObserver(center, observer, NULL, NULL);
}
void CFNotificationCenterPostNotificationWithOptions(void *center, CFStringRef name, const void *object,
                                                     CFDictionaryRef info, CFOptionFlags options) {
    if (!center || !name) return;
    BOOL darwin = center == CFNotificationCenterGetDarwinNotifyCenter();
    [(__bridge NSNotificationCenter *)center postNotificationName:(__bridge NSString *)name
                                                           object:darwin ? nil : (__bridge id)object
                                                         userInfo:darwin ? nil : (__bridge NSDictionary *)info];
}
void CFNotificationCenterPostNotification(void *center, CFStringRef name, const void *object, CFDictionaryRef info,
                                          Boolean immediately) {
    CFNotificationCenterPostNotificationWithOptions(center, name, object, info, 0);
}
