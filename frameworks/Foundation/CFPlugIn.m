/* CFPlugIn: bundles whose Info.plist names the types of plug-in they hold
 * (CFPlugInTypes) and the function that makes each (CFPlugInFactories). Such
 * a function returns a COM-style object, whose first field points to its
 * functions. A CFPlugIn is its bundle. */
#import <Foundation/Foundation.h>

@interface NSBundle (BNSymbol)
- (void *)_bn_symbol:(const char *)name;
@end

@interface BNFactory : NSObject {
@public
    CFPlugInFactoryFunction function;
    NSString *name;
    NSBundle *bundle;
    NSMutableOrderedSet<NSString *> *types;
}
@end
@implementation BNFactory
- (instancetype)init {
    if ((self = [super init])) types = [NSMutableOrderedSet orderedSet];
    return self;
}
@end

static NSMutableDictionary<NSString *, BNFactory *> *factories; /* guarded by itself */
static NSMutableArray<NSString *> *order;
static NSMutableSet<NSString *> *seen;

static NSString *key_of(CFUUIDRef uuid) { return uuid ? (__bridge_transfer NSString *)CFUUIDCreateString(NULL, uuid) : nil; }
static BNFactory *factory_named(NSString *key) {
    BNFactory *f = factories[key];
    if (!f) {
        factories[key] = f = [BNFactory new];
        [order addObject:key];
    }
    return f;
}
static NSDictionary *dictionary(id value) { return [value isKindOfClass:[NSDictionary class]] ? value : @{}; }

static void read_bundle(NSBundle *bundle) {
    NSDictionary *info = bundle.infoDictionary, *made = dictionary(info[@"CFPlugInFactories"]), *types = dictionary(info[@"CFPlugInTypes"]);
    if ([info[@"CFPlugInDynamicRegistration"] respondsToSelector:@selector(boolValue)] && [info[@"CFPlugInDynamicRegistration"] boolValue]) {
        /* The plug-in says itself what it holds. */
        NSString *name = info[@"CFPlugInDynamicRegisterFunction"];
        void (*say)(CFPlugInRef) = [bundle _bn_symbol:name.length ? name.UTF8String : "CFPlugInDynamicRegister"];
        if (say) say((__bridge CFPlugInRef)bundle);
        return;
    }
    @synchronized(factories) {
        for (NSString *key in made) {
            BNFactory *f = factory_named(key.uppercaseString);
            if (f->name || f->function) continue;
            f->name = [made[key] copy];
            f->bundle = bundle;
        }
        for (NSString *type in types)
            for (NSString *key in [types[type] isKindOfClass:[NSArray class]] ? types[type] : @[])
                [factory_named(key.uppercaseString)->types addObject:type.uppercaseString];
    }
}
/* Every bundle opened so far, as macOS reads them when they are made. */
static void read_bundles(void) {
    static dispatch_once_t once;
    dispatch_once(&once, ^{
        order = [NSMutableArray array];
        seen = [NSMutableSet set];
        factories = [NSMutableDictionary dictionary];
    });
    for (NSBundle *bundle in NSBundle.allBundles) {
        @synchronized(factories) {
            if ([seen containsObject:bundle.bundlePath]) continue;
            [seen addObject:bundle.bundlePath];
        }
        read_bundle(bundle);
    }
}
static CFArrayRef find(CFUUIDRef type, NSBundle *only) {
    read_bundles();
    NSString *wanted = key_of(type);
    NSMutableArray *found = [NSMutableArray array];
    @synchronized(factories) {
        for (NSString *key in order) {
            BNFactory *f = factories[key];
            if ((f->name || f->function) && [f->types containsObject:wanted] && (!only || f->bundle == only))
                [found addObject:(__bridge_transfer id)CFUUIDCreateFromString(NULL, (__bridge CFStringRef)key)];
        }
    }
    return (__bridge_retained CFArrayRef)found;
}

CFTypeID CFPlugInGetTypeID(void) { return CFGetTypeID((__bridge CFTypeRef)NSBundle.mainBundle); }
CFPlugInRef CFPlugInCreate(CFAllocatorRef allocator, CFURLRef url) {
    CFPlugInRef plugin = (CFPlugInRef)CFBundleCreate(allocator, url);
    if (plugin) read_bundles();
    return plugin;
}
CFBundleRef CFPlugInGetBundle(CFPlugInRef plugin) { return (CFBundleRef)plugin; }
CFPlugInRef CFBundleGetPlugIn(CFBundleRef bundle) {
    return ((__bridge NSBundle *)bundle).infoDictionary[@"CFPlugInFactories"] ? (CFPlugInRef)bundle : NULL;
}
CFArrayRef CFPlugInFindFactoriesForPlugInType(CFUUIDRef type) { return find(type, nil); }
CFArrayRef CFPlugInFindFactoriesForPlugInTypeInPlugIn(CFUUIDRef type, CFPlugInRef plugin) { return find(type, (__bridge NSBundle *)plugin); }

void *CFPlugInInstanceCreate(CFAllocatorRef allocator, CFUUIDRef factory, CFUUIDRef type) {
    read_bundles();
    CFPlugInFactoryFunction make = NULL;
    NSString *name = nil;
    NSBundle *bundle = nil;
    BNFactory *f = nil;
    @synchronized(factories) {
        f = factories[key_of(factory) ?: @""];
        if (!f || ![f->types containsObject:key_of(type)]) return NULL;
        make = f->function;
        name = f->name;
        bundle = f->bundle;
    }
    if (!make && name) make = (CFPlugInFactoryFunction)[bundle _bn_symbol:name.UTF8String];
    if (!make) return NULL;
    @synchronized(factories) { f->function = make; }
    return make(allocator, type);
}

static Boolean set_factory(CFUUIDRef factory, CFPlugInFactoryFunction function, CFPlugInRef plugin, CFStringRef name) {
    read_bundles();
    @synchronized(factories) {
        BNFactory *f = factory_named(key_of(factory));
        f->function = function;
        f->name = [(__bridge NSString *)name copy];
        f->bundle = (__bridge NSBundle *)plugin;
    }
    return true;
}
Boolean CFPlugInRegisterFactoryFunction(CFUUIDRef factory, CFPlugInFactoryFunction function) {
    return factory && function && set_factory(factory, function, NULL, NULL);
}
Boolean CFPlugInRegisterFactoryFunctionByName(CFUUIDRef factory, CFPlugInRef plugin, CFStringRef name) {
    return factory && plugin && name && set_factory(factory, NULL, plugin, name);
}
Boolean CFPlugInUnregisterFactory(CFUUIDRef factory) {
    read_bundles();
    NSString *key = key_of(factory);
    @synchronized(factories) {
        if (!key || !factories[key]) return false;
        [factories removeObjectForKey:key];
        [order removeObject:key];
    }
    return true;
}
Boolean CFPlugInRegisterPlugInType(CFUUIDRef factory, CFUUIDRef type) {
    if (!factory || !type) return false;
    read_bundles();
    @synchronized(factories) { [factory_named(key_of(factory))->types addObject:key_of(type)]; }
    return true;
}
Boolean CFPlugInUnregisterPlugInType(CFUUIDRef factory, CFUUIDRef type) {
    read_bundles();
    @synchronized(factories) {
        BNFactory *f = factories[key_of(factory) ?: @""];
        if (!type || ![f->types containsObject:key_of(type)]) return false;
        [f->types removeObject:key_of(type)];
    }
    return true;
}
/* macOS counts instances to know when a plug-in can be unloaded. None ever is here. */
void CFPlugInAddInstanceForFactory(CFUUIDRef factory) {}
void CFPlugInRemoveInstanceForFactory(CFUUIDRef factory) {}
