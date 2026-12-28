/* NSFileCoordinator: no other process coordinates, so every access goes
 * ahead at once. */
#import "FoundationInternal.h"

@interface NSFileAccessIntent : NSObject
@property (readonly, copy) NSURL *URL;
+ (instancetype)readingIntentWithURL:(NSURL *)url options:(NSUInteger)options;
+ (instancetype)writingIntentWithURL:(NSURL *)url options:(NSUInteger)options;
@end

@implementation NSFileAccessIntent {
    NSURL *_URL;
    NSUInteger _options;
    BOOL _writing;
}
+ (instancetype)readingIntentWithURL:(NSURL *)url options:(NSUInteger)options {
    NSFileAccessIntent *i = [self new];
    i->_URL = [url copy];
    i->_options = options;
    return i;
}
+ (instancetype)writingIntentWithURL:(NSURL *)url options:(NSUInteger)options {
    NSFileAccessIntent *i = [self new];
    i->_URL = [url copy];
    i->_options = options;
    i->_writing = YES;
    return i;
}
- (NSURL *)URL { return _URL; }
@end

@interface NSFileCoordinator : NSObject
@property (copy) NSString *purposeIdentifier;
- (instancetype)initWithFilePresenter:(id)filePresenterOrNil;
@end

@implementation NSFileCoordinator {
    NSString *_purposeIdentifier;
    id _presenter;
}
+ (void)addFilePresenter:(id)filePresenter {}
+ (void)removeFilePresenter:(id)filePresenter {}
+ (NSArray *)filePresenters { return @[]; }
- (instancetype)initWithFilePresenter:(id)filePresenterOrNil {
    self = [super init];
    _presenter = filePresenterOrNil;
    return self;
}
- (NSString *)purposeIdentifier { return _purposeIdentifier; }
- (void)setPurposeIdentifier:(NSString *)p { _purposeIdentifier = [p copy]; }
- (void)coordinateReadingItemAtURL:(NSURL *)url options:(NSUInteger)options error:(NSError **)outError
                        byAccessor:(void (^)(NSURL *newURL))reader {
    (void)options;
    if (outError) *outError = nil;
    if (reader) reader(url);
}
- (void)coordinateWritingItemAtURL:(NSURL *)url options:(NSUInteger)options error:(NSError **)outError
                        byAccessor:(void (^)(NSURL *newURL))writer {
    (void)options;
    if (outError) *outError = nil;
    if (writer) writer(url);
}
- (void)coordinateReadingItemAtURL:(NSURL *)readingURL options:(NSUInteger)readingOptions
                  writingItemAtURL:(NSURL *)writingURL options:(NSUInteger)writingOptions
                             error:(NSError **)outError
                        byAccessor:(void (^)(NSURL *newReadingURL, NSURL *newWritingURL))readerWriter {
    (void)readingOptions; (void)writingOptions;
    if (outError) *outError = nil;
    if (readerWriter) readerWriter(readingURL, writingURL);
}
- (void)coordinateWritingItemAtURL:(NSURL *)url1 options:(NSUInteger)options1
                  writingItemAtURL:(NSURL *)url2 options:(NSUInteger)options2
                             error:(NSError **)outError
                        byAccessor:(void (^)(NSURL *newURL1, NSURL *newURL2))writer {
    (void)options1; (void)options2;
    if (outError) *outError = nil;
    if (writer) writer(url1, url2);
}
- (void)coordinateAccessWithIntents:(NSArray<NSFileAccessIntent *> *)intents queue:(NSOperationQueue *)queue
                         byAccessor:(void (^)(NSError *error))accessor {
    (void)intents;
    if (!accessor) return;
    if (queue) [queue addOperationWithBlock:^{ accessor(nil); }];
    else accessor(nil);
}
- (void)prepareForReadingItemsAtURLs:(NSArray<NSURL *> *)readingURLs options:(NSUInteger)readingOptions
                  writingItemsAtURLs:(NSArray<NSURL *> *)writingURLs options:(NSUInteger)writingOptions
                               error:(NSError **)outError byAccessor:(void (^)(void (^completionHandler)(void)))batchAccessor {
    (void)readingURLs; (void)readingOptions; (void)writingURLs; (void)writingOptions;
    if (outError) *outError = nil;
    if (batchAccessor) batchAccessor(^{});
}
- (void)itemAtURL:(NSURL *)oldURL willMoveToURL:(NSURL *)newURL {}
- (void)itemAtURL:(NSURL *)oldURL didMoveToURL:(NSURL *)newURL {}
- (void)cancel {}
@end
