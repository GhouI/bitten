/* Promised files: made by the provider's delegate when a drop asks for them. */
#import <AppKit/AppKit.h>

static NSString *const kContentType = @"com.apple.pasteboard.promised-file-content-type";
static NSString *const kPromise = @"com.apple.NSFilePromiseItemMetaData";

/* The providers whose promises are on a pasteboard, by the number written there. */
static NSMapTable<NSNumber *, NSFilePromiseProvider *> *providers(void) {
    static NSMapTable *all;
    static dispatch_once_t once;
    dispatch_once(&once, ^{ all = [NSMapTable strongToStrongObjectsMapTable]; });
    return all;
}

@implementation NSFilePromiseProvider
- (instancetype)initWithFileType:(NSString *)type delegate:(id<NSFilePromiseProviderDelegate>)delegate {
    if ((self = [super init])) {
        _fileType = [type copy];
        _delegate = delegate;
    }
    return self;
}
- (NSArray<NSString *> *)writableTypesForPasteboard:(NSPasteboard *)pasteboard { return @[kPromise, kContentType]; }
- (id)pasteboardPropertyListForType:(NSString *)type {
    if ([type isEqualToString:kContentType]) return _fileType;
    if (![type isEqualToString:kPromise]) return nil;
    static NSInteger last;
    @synchronized(providers()) {
        [providers() setObject:self forKey:@(++last)];
        [providers() removeObjectForKey:@(last - 256)]; /* long since replaced by later drags */
        return @{@"type": _fileType ?: @"", @"promise": @(last)};
    }
}
@end

@implementation NSFilePromiseReceiver {
    NSNumber *_promise;
}
+ (NSArray<NSString *> *)readableDraggedTypes { return @[kPromise, kContentType]; }
+ (NSArray<NSString *> *)readableTypesForPasteboard:(NSPasteboard *)pasteboard { return @[kPromise]; }
+ (NSPasteboardReadingOptions)readingOptionsForType:(NSString *)type pasteboard:(NSPasteboard *)pasteboard { return NSPasteboardReadingAsPropertyList; }
- (instancetype)initWithPasteboardPropertyList:(id)list ofType:(NSString *)type {
    if (![list isKindOfClass:NSDictionary.class] || !(self = [super init])) return nil;
    _promise = list[@"promise"];
    _fileTypes = @[list[@"type"] ?: @""];
    _fileNames = @[];
    return self;
}
/* A name of its own in the folder, as Finder gives a second copy. */
static NSURL *unused(NSURL *folder, NSString *name) {
    NSURL *url = [folder URLByAppendingPathComponent:name];
    for (int n = 2; [NSFileManager.defaultManager fileExistsAtPath:url.path]; n++) {
        NSString *numbered = [NSString stringWithFormat:@"%@ %d", name.stringByDeletingPathExtension, n];
        if (name.pathExtension.length) numbered = [numbered stringByAppendingPathExtension:name.pathExtension];
        url = [folder URLByAppendingPathComponent:numbered];
    }
    return url;
}
- (void)receivePromisedFilesAtDestination:(NSURL *)folder options:(NSDictionary *)options operationQueue:(NSOperationQueue *)queue
                                   reader:(void (^)(NSURL *, NSError *))reader {
    NSFilePromiseProvider *provider;
    @synchronized(providers()) { provider = [providers() objectForKey:_promise]; }
    id<NSFilePromiseProviderDelegate> delegate = provider.delegate;
    if (!delegate) {
        NSError *gone = [NSError errorWithDomain:NSCocoaErrorDomain code:NSFileNoSuchFileError userInfo:nil];
        [queue addOperationWithBlock:^{ reader(folder, gone); }];
        return;
    }
    NSURL *url = unused(folder, [delegate filePromiseProvider:provider fileNameForType:provider.fileType]);
    _fileNames = @[url.lastPathComponent];
    NSOperationQueue *writes = [delegate respondsToSelector:@selector(operationQueueForFilePromiseProvider:)]
                                   ? [delegate operationQueueForFilePromiseProvider:provider] : NSOperationQueue.mainQueue;
    [writes addOperationWithBlock:^{
        [delegate filePromiseProvider:provider writePromiseToURL:url completionHandler:^(NSError *error) {
            [queue addOperationWithBlock:^{ reader(url, error); }];
        }];
    }];
}
@end
