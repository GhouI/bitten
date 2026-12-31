/* NSItemProvider: representations registered by type identifier (data,
 * files or objects), loaded asynchronously on a global queue. */
#import "FoundationInternal.h"
#import <UniformTypeIdentifiers/UniformTypeIdentifiers.h>

@interface _BNItemRep : NSObject {
  @public
    NSString *_type;
    NSProgress * (^_data)(void (^)(NSData *, NSError *));
    NSProgress * (^_file)(void (^)(NSURL *, BOOL, NSError *));
    NSItemProviderLoadHandler _item; /* made for the class it is asked as */
    BOOL _inPlace;
}
@end
@implementation _BNItemRep
@end

NSString *const NSItemProviderErrorDomain = @"NSItemProviderErrorDomain";
NSString *const NSItemProviderPreferredImageSizeKey = @"NSItemProviderPreferredImageSizeKey";
static NSError *item_error(NSItemProviderErrorCode code, NSString *text) {
    return [NSError errorWithDomain:NSItemProviderErrorDomain code:code userInfo:@{NSLocalizedDescriptionKey : text}];
}

/* The class a completion handler's first parameter is declared with, which
 * its signature names (v24@?0@"NSData"8@"NSError"16); nil for id. */
extern const char *_Block_signature(void *block);
static Class expected_class(id handler) {
    const char *types = handler ? _Block_signature((__bridge void *)handler) : NULL;
    const char *at = types ? strstr(types, "@?") : NULL; /* the block itself */
    if (!at) return nil;
    for (at += 2; *at >= '0' && *at <= '9'; at++) {}
    if (at[0] != '@' || at[1] != '"') return nil;
    const char *end = strpbrk(at + 2, "<\"");
    return end && end > at + 2 ? NSClassFromString([[NSString alloc] initWithBytes:at + 2 length:(NSUInteger)(end - at - 2)
                                                                           encoding:NSUTF8StringEncoding]) : nil;
}
/* An item as the class it is wanted as, or nil. */
static id coerced(id item, Class wanted, NSString *type) {
    if (!item || !wanted || [item isKindOfClass:wanted]) return item;
    if (wanted == [NSData class]) {
        if ([item isKindOfClass:[NSString class]]) return [(NSString *)item dataUsingEncoding:NSUTF8StringEncoding];
        if ([item isKindOfClass:[NSURL class]])
            return [item isFileURL] ? [NSData dataWithContentsOfURL:item] : [(NSURL *)item dataRepresentation];
        return nil;
    }
    if (wanted == [NSURL class])
        return [item isKindOfClass:[NSData class]]     ? [NSURL URLWithDataRepresentation:item relativeToURL:nil]
               : [item isKindOfClass:[NSString class]] ? [NSURL URLWithString:item] : nil;
    NSData *data = coerced(item, [NSData class], type);
    if (!data) return nil;
    if (wanted == [NSString class]) return [[NSString alloc] initWithData:data encoding:NSUTF8StringEncoding];
    if ([wanted respondsToSelector:@selector(objectWithItemProviderData:typeIdentifier:error:)])
        return [wanted objectWithItemProviderData:data typeIdentifier:type error:NULL];
    Class image = NSClassFromString(@"NSImage"); /* AppKit's, when it is loaded */
    return image && [wanted isSubclassOfClass:image] ? [[wanted alloc] initWithData:data] : nil;
}

/* A type nobody declared is some kind of data all the same. */
extern Boolean UTTypeConformsTo(CFStringRef type, CFStringRef to);
static BOOL conforms(NSString *have, NSString *want) {
    if ([have isEqualToString:want] || UTTypeConformsTo((__bridge CFStringRef)have, (__bridge CFStringRef)want)) return YES;
    return ([want isEqualToString:@"public.data"] || [want isEqualToString:@"public.item"]) && ![UTType typeWithIdentifier:have];
}

@implementation NSItemProvider {
    NSMutableArray<_BNItemRep *> *_reps;
    NSString *_suggestedName;
    NSItemProviderLoadHandler _preview;
}
- (instancetype)init {
    if ((self = [super init])) _reps = [NSMutableArray array];
    return self;
}
- (id)copyWithZone:(NSZone *)zone {
    NSItemProvider *c = [NSItemProvider new];
    c->_reps = [_reps mutableCopy];
    c->_suggestedName = _suggestedName;
    c->_preview = _preview;
    return c;
}
- (instancetype)initWithObject:(id<NSItemProviderWriting>)object {
    if ((self = [self init])) [self registerObject:object visibility:NSItemProviderRepresentationVisibilityAll];
    return self;
}
- (instancetype)initWithContentsOfURL:(NSURL *)url {
    if (!url) return nil;
    if ((self = [self init])) {
        NSString *type = [UTType typeWithFilenameExtension:url.pathExtension].identifier ?: @"public.data";
        NSURL *u = url;
        [self registerFileRepresentationForTypeIdentifier:type fileOptions:0
                                               visibility:NSItemProviderRepresentationVisibilityAll
                                              loadHandler:^NSProgress *(void (^done)(NSURL *, BOOL, NSError *)) {
                                                  done(u, NO, nil);
                                                  return nil;
                                              }];
        _suggestedName = url.lastPathComponent.stringByDeletingPathExtension;
    }
    return self;
}
- (instancetype)initWithItem:(id)item typeIdentifier:(NSString *)typeIdentifier {
    if ((self = [self init]) && item && typeIdentifier) {
        [self registerItemForTypeIdentifier:typeIdentifier loadHandler:^(NSItemProviderCompletionHandler done, Class wanted, NSDictionary *o) {
            done(item, nil);
        }];
    }
    return self;
}
- (void)registerDataRepresentationForTypeIdentifier:(NSString *)type visibility:(NSItemProviderRepresentationVisibility)v
                                        loadHandler:(NSProgress * (^)(void (^)(NSData *, NSError *)))handler {
    _BNItemRep *r = [_BNItemRep new];
    r->_type = [type copy];
    r->_data = [handler copy];
    [_reps addObject:r];
}
- (void)registerFileRepresentationForTypeIdentifier:(NSString *)type fileOptions:(NSItemProviderFileOptions)options
                                         visibility:(NSItemProviderRepresentationVisibility)v
                                        loadHandler:(NSProgress * (^)(void (^)(NSURL *, BOOL, NSError *)))handler {
    _BNItemRep *r = [_BNItemRep new];
    r->_type = [type copy];
    r->_file = [handler copy];
    r->_inPlace = (options & NSItemProviderFileOptionOpenInPlace) != 0;
    [_reps addObject:r];
}
- (void)registerItemForTypeIdentifier:(NSString *)type loadHandler:(NSItemProviderLoadHandler)handler {
    _BNItemRep *r = [_BNItemRep new];
    r->_type = [type copy];
    r->_item = [handler copy];
    [_reps addObject:r];
}
- (void)registerObjectOfClass:(Class<NSItemProviderWriting>)cls visibility:(NSItemProviderRepresentationVisibility)v
                  loadHandler:(NSProgress * (^)(void (^)(id<NSItemProviderWriting>, NSError *)))handler {
    for (NSString *t in [cls writableTypeIdentifiersForItemProvider])
        [self registerDataRepresentationForTypeIdentifier:t visibility:v
                                              loadHandler:^NSProgress *(void (^done)(NSData *, NSError *)) {
                                                  return handler(^(id<NSItemProviderWriting> object, NSError *error) {
                                                      if (object) [object loadDataWithTypeIdentifier:t forItemProviderCompletionHandler:done];
                                                      else done(nil, error);
                                                  });
                                              }];
}
- (void)registerObject:(id<NSItemProviderWriting>)object visibility:(NSItemProviderRepresentationVisibility)v {
    NSArray *types = [object respondsToSelector:@selector(writableTypeIdentifiersForItemProvider)]
                         ? object.writableTypeIdentifiersForItemProvider
                         : [[(id)object class] writableTypeIdentifiersForItemProvider];
    for (NSString *t in types) {
        [self registerDataRepresentationForTypeIdentifier:t visibility:v
                                              loadHandler:^NSProgress *(void (^done)(NSData *, NSError *)) {
                                                  return [object loadDataWithTypeIdentifier:t forItemProviderCompletionHandler:done];
                                              }];
    }
}
- (NSArray<NSString *> *)registeredTypeIdentifiers {
    NSMutableArray *a = [NSMutableArray array];
    for (_BNItemRep *r in _reps) if (![a containsObject:r->_type]) [a addObject:r->_type];
    return a;
}
- (NSArray<NSString *> *)registeredTypeIdentifiersWithFileOptions:(NSItemProviderFileOptions)options {
    if (!(options & NSItemProviderFileOptionOpenInPlace)) return self.registeredTypeIdentifiers;
    NSMutableArray *a = [NSMutableArray array];
    for (_BNItemRep *r in _reps) if (r->_inPlace && ![a containsObject:r->_type]) [a addObject:r->_type];
    return a;
}
- (_BNItemRep *)_rep:(NSString *)type {
    for (_BNItemRep *r in _reps) if (conforms(r->_type, type)) return r;
    return nil;
}
- (BOOL)hasItemConformingToTypeIdentifier:(NSString *)type { return [self _rep:type] != nil; }
- (BOOL)hasRepresentationConformingToTypeIdentifier:(NSString *)type fileOptions:(NSItemProviderFileOptions)o {
    if (!(o & NSItemProviderFileOptionOpenInPlace)) return [self _rep:type] != nil;
    for (_BNItemRep *r in _reps) if (r->_inPlace && conforms(r->_type, type)) return YES;
    return NO;
}
static NSError *unavailable(NSString *type) {
    return item_error(NSItemProviderItemUnavailableError, [NSString stringWithFormat:@"No %@ representation", type]);
}
static NSError *no_coercion(id item, Class wanted) {
    return item_error(NSItemProviderUnavailableCoercionError,
                      [NSString stringWithFormat:@"Could not coerce an item of class %@ to class %@", [item class], wanted]);
}
/* A registered item's data. */
static void load_item_data(_BNItemRep *r, void (^done)(NSData *, NSError *)) {
    r->_item(^(id item, NSError *error) {
        NSData *data = coerced(item, [NSData class], r->_type);
        done(data, data ? nil : error ?: item ? no_coercion(item, [NSData class]) : unavailable(r->_type));
    }, [NSData class], @{});
}
- (NSProgress *)loadDataRepresentationForTypeIdentifier:(NSString *)type
                                      completionHandler:(void (^)(NSData *, NSError *))handler {
    _BNItemRep *r = [self _rep:type];
    NSProgress *progress = [NSProgress discreteProgressWithTotalUnitCount:1];
    void (^done)(NSData *, NSError *) = ^(NSData *d, NSError *e) {
        progress.completedUnitCount = 1;
        handler(d, e);
    };
    dispatch_async(dispatch_get_global_queue(0, 0), ^{
        if (!r) done(nil, unavailable(type));
        else if (r->_data) r->_data(done);
        else if (r->_item) load_item_data(r, done);
        else r->_file(^(NSURL *url, BOOL coordinated, NSError *error) {
            done(url ? [NSData dataWithContentsOfFile:url.path] : nil, error);
        });
    });
    return progress;
}
- (NSProgress *)loadFileRepresentationForTypeIdentifier:(NSString *)type
                                      completionHandler:(void (^)(NSURL *, NSError *))handler {
    _BNItemRep *r = [self _rep:type];
    NSProgress *progress = [NSProgress discreteProgressWithTotalUnitCount:1];
    void (^done)(NSURL *, NSError *) = ^(NSURL *u, NSError *e) {
        progress.completedUnitCount = 1;
        handler(u, e);
    };
    NSString *name = _suggestedName;
    dispatch_async(dispatch_get_global_queue(0, 0), ^{
        if (!r) {
            done(nil, unavailable(type));
        } else if (r->_file) {
            r->_file(^(NSURL *url, BOOL coordinated, NSError *error) { done(url, error); });
        } else {
            /* A data representation: written to a temporary file for the call. */
            void (^write)(NSData *, NSError *) = ^(NSData *data, NSError *error) {
                if (!data) {
                    done(nil, error ?: unavailable(type));
                    return;
                }
                NSString *path = [NSTemporaryDirectory()
                    stringByAppendingPathComponent:[NSString stringWithFormat:@"%@-%@", name ?: @"item", [NSUUID UUID].UUIDString]];
                [data writeToFile:path atomically:YES];
                NSURL *u = [NSURL fileURLWithPath:path];
                done(u, nil);
                [[NSFileManager defaultManager] removeItemAtPath:path error:NULL];
            };
            if (r->_item) load_item_data(r, write);
            else r->_data(write);
        }
    });
    return progress;
}
- (NSProgress *)loadInPlaceFileRepresentationForTypeIdentifier:(NSString *)type
                                            completionHandler:(void (^)(NSURL *, BOOL, NSError *))done {
    BOOL inPlace = [self _rep:type] && [self _rep:type]->_inPlace;
    return [self loadFileRepresentationForTypeIdentifier:type completionHandler:^(NSURL *url, NSError *error) {
        done(url, url && inPlace, error);
    }];
}
- (BOOL)canLoadObjectOfClass:(Class)cls {
    if ([cls respondsToSelector:@selector(readableTypeIdentifiersForItemProvider)])
        for (NSString *t in [cls readableTypeIdentifiersForItemProvider])
            if ([self _rep:t]) return YES;
    return NO;
}
- (NSProgress *)loadObjectOfClass:(Class)cls completionHandler:(void (^)(id, NSError *))done {
    NSArray *types = [cls respondsToSelector:@selector(readableTypeIdentifiersForItemProvider)]
                         ? [cls readableTypeIdentifiersForItemProvider]
                         : @[];
    for (NSString *t in types) {
        if (![self _rep:t]) continue;
        return [self loadDataRepresentationForTypeIdentifier:t completionHandler:^(NSData *data, NSError *error) {
            if (!data) {
                done(nil, error);
                return;
            }
            NSError *e = nil;
            id o = [cls objectWithItemProviderData:data typeIdentifier:t error:&e];
            done(o, e);
        }];
    }
    NSProgress *progress = [NSProgress discreteProgressWithTotalUnitCount:1];
    dispatch_async(dispatch_get_global_queue(0, 0), ^{
        progress.completedUnitCount = 1;
        done(nil, unavailable(NSStringFromClass(cls)));
    });
    return progress;
}
- (void)loadItemForTypeIdentifier:(NSString *)type options:(NSDictionary *)options
                completionHandler:(void (^)(id, NSError *))done {
    if (!done) return;
    Class wanted = expected_class(done);
    void (^give)(id, NSError *) = ^(id item, NSError *error) {
        id made = coerced(item, wanted, type);
        done(made, made ? nil : error ?: item ? no_coercion(item, wanted) : unavailable(type));
    };
    _BNItemRep *r = [self _rep:type];
    dispatch_async(dispatch_get_global_queue(0, 0), ^{
        if (!r) give(nil, unavailable(type));
        else if (r->_item) r->_item(give, wanted, options ?: @{});
        else if (r->_file) r->_file(^(NSURL *url, BOOL coordinated, NSError *error) { give(url, error); });
        else r->_data(give);
    });
}
- (NSItemProviderLoadHandler)previewImageHandler { return _preview; }
- (void)setPreviewImageHandler:(NSItemProviderLoadHandler)handler { _preview = [handler copy]; }
- (void)loadPreviewImageWithOptions:(NSDictionary *)options completionHandler:(NSItemProviderCompletionHandler)done {
    if (!done) return;
    Class wanted = expected_class(done);
    NSItemProviderLoadHandler preview = _preview;
    dispatch_async(dispatch_get_global_queue(0, 0), ^{
        if (!preview) {
            done(nil, item_error(NSItemProviderItemUnavailableError, @"The item has no preview image"));
            return;
        }
        preview(^(id item, NSError *error) {
            id made = coerced(item, wanted, @"public.image");
            done(made, made ? nil : error ?: item ? no_coercion(item, wanted) : unavailable(@"public.image"));
        }, wanted, options ?: @{});
    });
}
- (NSString *)suggestedName { return _suggestedName; }
- (void)setSuggestedName:(NSString *)n { _suggestedName = [n copy]; }
@end

@implementation NSString (NSItemProvider)
+ (NSArray<NSString *> *)writableTypeIdentifiersForItemProvider { return @[ @"public.utf8-plain-text" ]; }
+ (NSArray<NSString *> *)readableTypeIdentifiersForItemProvider { return @[ @"public.utf8-plain-text", @"public.utf16-plain-text", @"public.plain-text" ]; }
- (NSProgress *)loadDataWithTypeIdentifier:(NSString *)type forItemProviderCompletionHandler:(void (^)(NSData *, NSError *))done {
    done([self dataUsingEncoding:NSUTF8StringEncoding], nil);
    return nil;
}
+ (instancetype)objectWithItemProviderData:(NSData *)data typeIdentifier:(NSString *)type error:(NSError **)error {
    NSStringEncoding encoding = [type isEqualToString:@"public.utf16-plain-text"] ? NSUTF16StringEncoding : NSUTF8StringEncoding;
    NSString *text = [[self alloc] initWithData:data encoding:encoding];
    if (!text && error) *error = no_coercion(data, self);
    return text;
}
@end

@implementation NSURL (NSItemProvider)
+ (NSArray<NSString *> *)writableTypeIdentifiersForItemProvider { return @[ @"public.url" ]; }
- (NSArray<NSString *> *)writableTypeIdentifiersForItemProvider { return @[ self.isFileURL ? @"public.file-url" : @"public.url" ]; }
+ (NSArray<NSString *> *)readableTypeIdentifiersForItemProvider { return @[ @"public.url" ]; }
- (NSProgress *)loadDataWithTypeIdentifier:(NSString *)type forItemProviderCompletionHandler:(void (^)(NSData *, NSError *))done {
    done(self.dataRepresentation, nil);
    return nil;
}
+ (instancetype)objectWithItemProviderData:(NSData *)data typeIdentifier:(NSString *)type error:(NSError **)error {
    NSURL *url = [self URLWithDataRepresentation:data relativeToURL:nil];
    if (!url && error) *error = no_coercion(data, self);
    return url;
}
@end

/* ---- what passes between an app and an extension ---- */

NSString *const NSExtensionItemAttributedTitleKey = @"NSExtensionItemAttributedTitleKey";
NSString *const NSExtensionItemAttributedContentTextKey = @"NSExtensionItemAttributedContentTextKey";
NSString *const NSExtensionItemAttachmentsKey = @"NSExtensionItemAttachmentsKey";

/* The properties live in the dictionary, so whichever was set last holds. */
@implementation NSExtensionItem {
    NSMutableDictionary *_userInfo;
}
+ (BOOL)supportsSecureCoding { return YES; }
- (id)copyWithZone:(NSZone *)zone {
    NSExtensionItem *c = [[self class] new];
    c.userInfo = _userInfo;
    return c;
}
/* Attachments stay behind: their loaders are code of this process. */
- (void)encodeWithCoder:(NSCoder *)coder {
    NSMutableDictionary *info = [_userInfo mutableCopy];
    [info removeObjectForKey:NSExtensionItemAttachmentsKey];
    [coder encodeObject:info forKey:@"userInfo"];
}
- (instancetype)initWithCoder:(NSCoder *)coder {
    if ((self = [super init])) {
        NSSet *classes = [NSSet setWithObjects:[NSDictionary class], [NSArray class], [NSString class], [NSNumber class], [NSData class],
                                               [NSDate class], [NSURL class], [NSAttributedString class], nil];
        self.userInfo = [coder decodeObjectOfClasses:classes forKey:@"userInfo"];
    }
    return self;
}
- (NSDictionary *)userInfo { return [_userInfo copy]; }
- (void)setUserInfo:(NSDictionary *)info { _userInfo = [info mutableCopy]; }
- (void)_bn_set:(id)value for:(NSString *)key {
    if (!_userInfo) _userInfo = [NSMutableDictionary dictionary];
    _userInfo[key] = value;
}
- (NSAttributedString *)attributedTitle { return _userInfo[NSExtensionItemAttributedTitleKey]; }
- (void)setAttributedTitle:(NSAttributedString *)title { [self _bn_set:[title copy] for:NSExtensionItemAttributedTitleKey]; }
- (NSAttributedString *)attributedContentText { return _userInfo[NSExtensionItemAttributedContentTextKey]; }
- (void)setAttributedContentText:(NSAttributedString *)text { [self _bn_set:[text copy] for:NSExtensionItemAttributedContentTextKey]; }
- (NSArray<NSItemProvider *> *)attachments { return _userInfo[NSExtensionItemAttachmentsKey]; }
- (void)setAttachments:(NSArray<NSItemProvider *> *)attachments { [self _bn_set:[attachments copy] for:NSExtensionItemAttachmentsKey]; }
@end
