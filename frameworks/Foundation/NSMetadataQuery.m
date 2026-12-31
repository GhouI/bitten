/* NSMetadataQuery: a Spotlight search without an index. What an index would
 * hold is walked when the query starts, on a thread of its own: everything
 * under the scopes but hidden files and what lies inside packages. Results and
 * notifications arrive on the operation queue, or on the run loop the query was
 * started from. After the gathering, changes come through FSEvents until the
 * query stops. Nothing here is on a network volume or in iCloud. */
#import "FoundationInternal.h"
#include <dirent.h>
#include <dlfcn.h>
#include <stdatomic.h>
#include <string.h>

#define KEYS(X) \
    X(AcquisitionMake) X(AcquisitionModel) X(Album) X(Altitude) X(Aperture) X(AppleLoopDescriptors) X(AppleLoopsKeyFilterType) X(AppleLoopsLoopMode) \
    X(AppleLoopsRootKey) X(ApplicationCategories) X(AttributeChangeDate) X(Audiences) X(AudioBitRate) X(AudioChannelCount) \
    X(AudioEncodingApplication) X(AudioSampleRate) X(AudioTrackNumber) X(AuthorAddresses) X(AuthorEmailAddresses) X(Authors) X(BitsPerSample) \
    X(CFBundleIdentifier) X(CameraOwner) X(City) X(Codecs) X(ColorSpace) X(Comment) X(Composer) X(ContactKeywords) X(ContentCreationDate) \
    X(ContentModificationDate) X(ContentType) X(ContentTypeTree) X(Contributors) X(Copyright) X(Country) X(Coverage) X(Creator) X(DateAdded) \
    X(DeliveryType) X(Description) X(Director) X(DisplayName) X(DownloadedDate) X(DueDate) X(DurationSeconds) X(EXIFGPSVersion) X(EXIFVersion) \
    X(Editors) X(EmailAddresses) X(EncodingApplications) X(ExecutableArchitectures) X(ExecutablePlatform) X(ExposureMode) X(ExposureProgram) \
    X(ExposureTimeSeconds) X(ExposureTimeString) X(FNumber) X(FSContentChangeDate) X(FSCreationDate) X(FSName) X(FSSize) X(FinderComment) \
    X(FlashOnOff) X(FocalLength35mm) X(FocalLength) X(Fonts) X(GPSAreaInformation) X(GPSDOP) X(GPSDateStamp) X(GPSDestBearing) X(GPSDestDistance) \
    X(GPSDestLatitude) X(GPSDestLongitude) X(GPSDifferental) X(GPSMapDatum) X(GPSMeasureMode) X(GPSProcessingMethod) X(GPSStatus) X(GPSTrack) \
    X(Genre) X(HasAlphaChannel) X(Headline) X(ISOSpeed) X(Identifier) X(ImageDirection) X(Information) X(InstantMessageAddresses) X(Instructions) \
    X(IsApplicationManaged) X(IsGeneralMIDISequence) X(IsLikelyJunk) X(KeySignature) X(Keywords) X(Kind) X(Languages) X(LastUsedDate) X(Latitude) \
    X(LayerNames) X(LensModel) X(Longitude) X(Lyricist) X(MaxAperture) X(MediaTypes) X(MeteringMode) X(MusicalGenre) X(MusicalInstrumentCategory) \
    X(MusicalInstrumentName) X(NamedLocation) X(NumberOfPages) X(Organizations) X(Orientation) X(OriginalFormat) X(OriginalSource) X(PageHeight) \
    X(PageWidth) X(Participants) X(Path) X(Performers) X(PhoneNumbers) X(PixelCount) X(PixelHeight) X(PixelWidth) X(Producer) X(ProfileName) \
    X(Projects) X(Publishers) X(RecipientAddresses) X(RecipientEmailAddresses) X(Recipients) X(RecordingDate) X(RecordingYear) X(RedEyeOnOff) \
    X(ResolutionHeightDPI) X(ResolutionWidthDPI) X(Rights) X(SecurityMethod) X(Speed) X(StarRating) X(StateOrProvince) X(Streamable) X(Subject) \
    X(Tempo) X(TextContent) X(Theme) X(TimeSignature) X(Timestamp) X(Title) X(TotalBitRate) X(URL) X(Version) X(VideoBitRate) X(WhereFroms) \
    X(WhiteBalance)
#define KEY(n) NSString *const NSMetadataItem##n##Key = @"kMDItem" #n;
KEYS(KEY)
#define OWN(X) \
    X(NSMetadataItemIsUbiquitousKey) X(NSMetadataUbiquitousItemHasUnresolvedConflictsKey) X(NSMetadataUbiquitousItemIsDownloadedKey) \
    X(NSMetadataUbiquitousItemIsDownloadingKey) X(NSMetadataUbiquitousItemIsUploadedKey) X(NSMetadataUbiquitousItemIsUploadingKey) \
    X(NSMetadataUbiquitousItemPercentDownloadedKey) X(NSMetadataUbiquitousItemPercentUploadedKey) \
    X(NSMetadataUbiquitousItemDownloadingStatusKey) X(NSMetadataUbiquitousItemDownloadingErrorKey) \
    X(NSMetadataUbiquitousItemUploadingErrorKey) X(NSMetadataUbiquitousItemContainerDisplayNameKey) \
    X(NSMetadataUbiquitousItemURLInLocalContainerKey) X(NSMetadataUbiquitousItemDownloadRequestedKey) \
    X(NSMetadataUbiquitousItemIsExternalDocumentKey) X(NSMetadataUbiquitousItemDownloadingStatusNotDownloaded) \
    X(NSMetadataUbiquitousItemDownloadingStatusDownloaded) X(NSMetadataUbiquitousItemDownloadingStatusCurrent) \
    X(NSMetadataQueryDidStartGatheringNotification) X(NSMetadataQueryGatheringProgressNotification) \
    X(NSMetadataQueryDidFinishGatheringNotification) X(NSMetadataQueryDidUpdateNotification) X(NSMetadataQueryUbiquitousDocumentsScope) \
    X(NSMetadataQueryUbiquitousDataScope) X(NSMetadataQueryAccessibleUbiquitousExternalDocumentsScope)
#define NAMED(n) NSString *const n = @#n;
OWN(NAMED)
NSString *const NSMetadataQueryUpdateAddedItemsKey = @"kMDQueryUpdateAddedItems", *const NSMetadataQueryUpdateChangedItemsKey = @"kMDQueryUpdateChangedItems",
         *const NSMetadataQueryUpdateRemovedItemsKey = @"kMDQueryUpdateRemovedItems",
         *const NSMetadataQueryResultContentRelevanceAttribute = @"kMDQueryResultContentRelevance",
         *const NSMetadataQueryUserHomeScope = @"kMDQueryScopeHome", *const NSMetadataQueryLocalComputerScope = @"kMDQueryScopeComputer",
         *const NSMetadataQueryNetworkScope = @"kMDQueryScopeNetwork", *const NSMetadataQueryIndexedLocalComputerScope = @"kMDQueryScopeComputerIndexed",
         *const NSMetadataQueryIndexedNetworkScope = @"kMDQueryScopeNetworkIndexed";

extern void *FSEventStreamCreate(CFAllocatorRef, void *callback, void *context, CFArrayRef paths, uint64_t since, double latency, uint32_t flags);
extern void FSEventStreamSetDispatchQueue(void *, dispatch_queue_t), FSEventStreamStop(void *), FSEventStreamInvalidate(void *), FSEventStreamRelease(void *);
extern Boolean FSEventStreamStart(void *);
struct stream_context {
    CFIndex version;
    void *info;
    const void *(*retain)(const void *);
    void (*release)(const void *);
    void *describe;
};

@interface NSMetadataItem (BittenQuery)
- (NSString *)_bn_path;
@end

static BOOL below(NSString *path, NSString *folder) {
    return [path hasPrefix:folder] && (path.length == folder.length || [folder isEqual:@"/"] || [path characterAtIndex:folder.length] == '/');
}
static BOOL package(NSString *path) {
    id is = nil;
    return path.pathExtension.length && [[NSURL fileURLWithPath:path isDirectory:YES] getResourceValue:&is forKey:NSURLIsPackageKey error:NULL] && [is boolValue];
}

/* One started search: walks, watches, and hands blocks over to the thread that
 * the query's results belong to. */
@interface BNMetadataSearch : NSObject {
  @public
    NSPredicate *_predicate;
    NSArray<NSString *> *_folders;
    NSArray<NSMetadataItem *> *_items;
    NSTimeInterval _interval;
    void (^_found)(NSArray<NSMetadataItem *> *items, BOOL finished);
    void (^_changed)(NSArray<NSString *> *paths, NSArray<NSMetadataItem *> *matching);
}
@end
@implementation BNMetadataSearch {
    NSMutableArray<void (^)(void)> *_waiting;
    NSOperationQueue *_queue;
    CFRunLoopRef _loop;
    CFRunLoopSourceRef _source;
    void *_stream;
    NSMutableArray<NSMetadataItem *> *_batch;
    NSDate *_handed;
    _Atomic BOOL _cancelled;
}
static void perform(void *info) { [(__bridge BNMetadataSearch *)info deliver]; }
- (instancetype)initWithQueue:(NSOperationQueue *)queue {
    if (!(self = [super init])) return nil;
    _waiting = [NSMutableArray array];
    _batch = [NSMutableArray array];
    _queue = queue;
    if (!queue) {
        CFRunLoopSourceContext context = {.info = (__bridge void *)self, .retain = CFRetain, .release = CFRelease, .perform = perform};
        _loop = (CFRunLoopRef)CFRetain(CFRunLoopGetCurrent());
        _source = CFRunLoopSourceCreate(NULL, 0, &context);
        CFRunLoopAddSource(_loop, _source, kCFRunLoopCommonModes);
    }
    return self;
}
- (void)dealloc {
    if (_source) CFRelease(_source);
    if (_loop) CFRelease(_loop);
}
- (void)hand:(void (^)(void))block {
    @synchronized(_waiting) { [_waiting addObject:[block copy]]; }
    if (_queue) [_queue addOperationWithBlock:^{ [self deliver]; }];
    else {
        CFRunLoopSourceSignal(_source);
        CFRunLoopWakeUp(_loop);
    }
}
/* In the order they were handed over, one at a time. */
- (void)deliver {
    @synchronized(self) {
        for (;;) {
            void (^next)(void);
            @synchronized(_waiting) {
                next = _waiting.firstObject;
                if (next) [_waiting removeObjectAtIndex:0];
            }
            if (!next) return;
            next();
        }
    }
}
- (void)cancel {
    if (atomic_exchange(&_cancelled, YES)) return;
    if (_source) CFRunLoopSourceInvalidate(_source);
    @synchronized(_batch) { [self unwatch]; }
}
- (void)unwatch {
    if (!_stream) return;
    FSEventStreamStop(_stream);
    FSEventStreamInvalidate(_stream);
    FSEventStreamRelease(_stream);
    _stream = NULL;
}
- (BOOL)matches:(NSMetadataItem *)item {
    @try {
        return [_predicate evaluateWithObject:item];
    } @catch (NSException *e) {
        return NO; /* an attribute of another kind than the predicate compares with */
    }
}
- (void)take:(NSMetadataItem *)item {
    if (item && [self matches:item]) [_batch addObject:item];
    if (!_batch.count || -_handed.timeIntervalSinceNow < _interval) return;
    [self handBatch:NO];
}
- (void)handBatch:(BOOL)finished {
    NSArray *batch = [_batch copy];
    [_batch removeAllObjects];
    _handed = [NSDate date];
    [self hand:^{ if (self->_found) self->_found(batch, finished); }];
}
- (void)walk:(NSString *)folder take:(void (^)(NSString *path))take {
    DIR *dir = opendir(folder.fileSystemRepresentation);
    if (!dir) return;
    for (struct dirent *e; !_cancelled && (e = readdir(dir));) @autoreleasepool {
        if (e->d_name[0] == '.') continue;
        NSString *name = [[NSFileManager defaultManager] stringWithFileSystemRepresentation:e->d_name length:strlen(e->d_name)];
        if (!name) continue;
        NSString *path = [folder stringByAppendingPathComponent:name];
        take(path);
        if (e->d_type == DT_DIR && !package(path)) [self walk:path take:take];
    }
    closedir(dir);
}
- (void)gather {
    _handed = [NSDate date];
    [self watch]; /* first, so that nothing changes unseen between the walk and the watching */
    for (NSMetadataItem *item in _items)
        if (!_cancelled) [self take:item];
    for (NSString *folder in _folders)
        [self walk:folder take:^(NSString *path) { [self take:[[NSMetadataItem alloc] initWithURL:[NSURL fileURLWithPath:path]]]; }];
    if (!_cancelled) [self handBatch:YES];
}
/* Whether the walk would come to this path. */
- (BOOL)reaches:(NSString *)path {
    for (NSString *folder in _folders) {
        if (!below(path, folder) || path.length == folder.length) continue;
        NSString *at = folder;
        BOOL inside = YES;
        for (NSString *part in [path substringFromIndex:folder.length].pathComponents) {
            if ([part isEqual:@"/"]) continue;
            if ([part hasPrefix:@"."] || (at != folder && package(at))) inside = NO;
            at = [at stringByAppendingPathComponent:part];
        }
        if (inside) return YES;
    }
    return NO;
}
static void events(const void *stream, void *info, size_t count, void *paths, const uint32_t *flags, const uint64_t *ids) {
    [(__bridge BNMetadataSearch *)info changed:count paths:paths flags:flags];
}
- (void)changed:(size_t)count paths:(char *const *)raw flags:(const uint32_t *)flags {
    NSMutableOrderedSet<NSString *> *paths = [NSMutableOrderedSet orderedSet];
    for (size_t i = 0; i < count && !_cancelled; i++) {
        NSString *path = @(raw[i]);
        if (path.length > 1 && [path hasSuffix:@"/"]) path = [path substringToIndex:path.length - 1];
        if (!path) continue;
        if ([self reaches:path]) [paths addObject:path];
        if (flags[i] & 1 /* scan it again */) [self walk:path take:^(NSString *p) { if ([self reaches:p]) [paths addObject:p]; }];
    }
    if (!paths.count || _cancelled) return;
    NSMutableArray *matching = [NSMutableArray array];
    for (NSString *path in paths) {
        NSMetadataItem *item = [[NSMetadataItem alloc] initWithURL:[NSURL fileURLWithPath:path]];
        if (item && [self matches:item]) [matching addObject:item];
    }
    [self hand:^{ if (self->_changed) self->_changed(paths.array, matching); }];
}
- (void)watch {
    if (!_folders.count) return;
    struct stream_context context = {0, (__bridge void *)self, CFRetain, CFRelease, NULL};
    @synchronized(_batch) {
        if (_cancelled) return;
        _stream = FSEventStreamCreate(NULL, events, &context, (__bridge CFArrayRef)_folders, UINT64_MAX, _interval, 0x10 /* each file */);
        if (!_stream) return;
        FSEventStreamSetDispatchQueue(_stream, dispatch_queue_create("com.apple.metadata.query", DISPATCH_QUEUE_SERIAL));
        FSEventStreamStart(_stream);
    }
}
@end

@interface NSMetadataQueryAttributeValueTuple ()
@property (copy) NSString *attribute;
@property (retain) id value;
@property NSUInteger count;
@end
@implementation NSMetadataQueryAttributeValueTuple
@end

@interface NSMetadataQueryResultGroup ()
@property (copy) NSString *attribute;
@property (retain) id value;
@property (copy) NSArray *subgroups, *results;
@end
@implementation NSMetadataQueryResultGroup
- (NSUInteger)resultCount { return self.results.count; }
- (id)resultAtIndex:(NSUInteger)index { return self.results[index]; }
@end

@implementation NSMetadataQuery {
    BNMetadataSearch *_search;
    NSMutableArray<NSMetadataItem *> *_found;
    NSMapTable *_replacements; /* what the delegate gave for an item */
    NSMutableArray<void (^)(void)> *_held;
    NSInteger _disabled;
    __unsafe_unretained id<NSMetadataQueryDelegate> _delegate;
}
@synthesize predicate = _predicate, sortDescriptors = _sortDescriptors, valueListAttributes = _valueListAttributes, groupingAttributes = _groupingAttributes,
            notificationBatchingInterval = _notificationBatchingInterval, searchScopes = _searchScopes, searchItems = _searchItems,
            operationQueue = _operationQueue, started = _started, gathering = _gathering, stopped = _stopped, delegate = _delegate;
- (instancetype)init {
    if ((self = [super init])) {
        _notificationBatchingInterval = 1;
        _sortDescriptors = @[];
        _valueListAttributes = @[];
        _searchScopes = @[];
        _found = [NSMutableArray array];
        _held = [NSMutableArray array];
        _replacements = [NSMapTable strongToStrongObjectsMapTable];
    }
    return self;
}
- (void)dealloc { [_search cancel]; }

- (NSArray<NSString *> *)_bn_folders {
    if (_searchItems) return @[];
    NSMutableArray *all = [NSMutableArray array];
    for (id scope in _searchScopes.count ? _searchScopes : @[ NSMetadataQueryLocalComputerScope ]) {
        NSString *path = [scope isKindOfClass:[NSURL class]] ? [scope path] : scope;
        BOOL computer = [path isEqual:NSMetadataQueryLocalComputerScope] || [path isEqual:NSMetadataQueryIndexedLocalComputerScope];
        if (computer || [path isEqual:NSMetadataQueryUserHomeScope]) [all addObject:NSHomeDirectory()];
        /* what Spotlight goes through on a Mac's own disk, and the other disks */
        if (computer) [all addObjectsFromArray:@[ @"/Applications", @"/Library", @"/System/Applications", @"/Users", @"/Volumes" ]];
        else if ([path hasPrefix:@"/"]) [all addObject:path.stringByStandardizingPath];
    }
    NSMutableArray *apart = [NSMutableArray array]; /* none within another */
    for (NSString *path in [all sortedArrayUsingSelector:@selector(compare:)]) {
        BOOL within = NO;
        for (NSString *other in apart) within |= below(path, other);
        if (!within && [[NSFileManager defaultManager] fileExistsAtPath:path]) [apart addObject:path];
    }
    return apart;
}
- (BOOL)startQuery {
    if (!_predicate || (_started && !_stopped)) return NO;
    [self _bn_change:^{
        [self->_found removeAllObjects];
        [self->_replacements removeAllObjects];
    }];
    [_held removeAllObjects];
    _started = _gathering = YES;
    _stopped = NO;
    BNMetadataSearch *search = _search = [[BNMetadataSearch alloc] initWithQueue:_operationQueue];
    search->_predicate = _predicate;
    search->_interval = _notificationBatchingInterval;
    search->_folders = [self _bn_folders];
    NSMutableArray *items = [NSMutableArray array];
    for (id item in _searchItems) {
        NSMetadataItem *one = [item isKindOfClass:[NSURL class]] ? [[NSMetadataItem alloc] initWithURL:item] : item;
        if (one) [items addObject:one];
    }
    search->_items = items;
    __weak NSMetadataQuery *weak = self;
    __weak BNMetadataSearch *from = search;
    search->_found = ^(NSArray *found, BOOL finished) { [weak _bn_from:from do:^{ [weak _bn_took:found finished:finished]; }]; };
    search->_changed = ^(NSArray *paths, NSArray *matching) { [weak _bn_from:from do:^{ [weak _bn_changed:paths matching:matching]; }]; };
    [search hand:^{ [weak _bn_from:from do:^{ [weak _bn_post:NSMetadataQueryDidStartGatheringNotification info:nil]; }]; }];
    [NSThread detachNewThreadWithBlock:^{ [search gather]; }];
    return YES;
}
- (void)stopQuery {
    if (!_started || _stopped) return;
    BNMetadataSearch *search = _search;
    if (_gathering) [search deliver]; /* what was found and not yet seen */
    [search cancel];
    _search = nil;
    _gathering = NO;
    _stopped = YES;
}
/* While updates are disabled, what a search brings waits. */
- (void)_bn_from:(BNMetadataSearch *)search do:(void (^)(void))block {
    if (!search || search != _search) return;
    if (_disabled > 0) [_held addObject:block];
    else block();
}
- (void)disableUpdates { _disabled++; }
- (void)enableUpdates {
    if (_disabled > 0) _disabled--;
    while (!_disabled && _held.count) {
        void (^block)(void) = _held[0];
        [_held removeObjectAtIndex:0];
        block();
    }
}
- (void)_bn_post:(NSString *)name info:(NSDictionary *)info {
    [[NSNotificationCenter defaultCenter] postNotificationName:name object:self userInfo:info];
}
- (void)_bn_change:(void (^)(void))change {
    [self willChangeValueForKey:@"results"];
    [self willChangeValueForKey:@"resultCount"];
    change();
    [self didChangeValueForKey:@"resultCount"];
    [self didChangeValueForKey:@"results"];
}
- (void)_bn_sort {
    if (_sortDescriptors.count) [_found setArray:[_found sortedArrayUsingDescriptors:_sortDescriptors]];
}
- (void)_bn_took:(NSArray *)found finished:(BOOL)finished {
    if (found.count) [self _bn_change:^{
        [self->_found addObjectsFromArray:found];
        [self _bn_sort];
    }];
    if (finished) _gathering = NO;
    [self _bn_post:finished ? NSMetadataQueryDidFinishGatheringNotification : NSMetadataQueryGatheringProgressNotification info:nil];
}
- (void)_bn_changed:(NSArray<NSString *> *)paths matching:(NSArray<NSMetadataItem *> *)matching {
    NSMutableArray *added = [NSMutableArray array], *changed = [NSMutableArray array], *removed = [NSMutableArray array];
    NSMutableIndexSet *gone = [NSMutableIndexSet indexSet];
    NSFileManager *files = [NSFileManager defaultManager];
    [_found enumerateObjectsUsingBlock:^(NSMetadataItem *item, NSUInteger i, BOOL *stop) {
        NSString *path = [item _bn_path];
        for (NSString *p in paths)
            if ([path isEqual:p] ? ![matching containsObject:item] : below(path, p) && ![files attributesOfItemAtPath:path error:NULL]) {
                [gone addIndex:i];
                [removed addObject:[self _bn_resultFor:item]];
                break;
            }
    }];
    NSMutableArray *new = [NSMutableArray array];
    for (NSMetadataItem *item in matching) {
        BOOL known = [_found containsObject:item];
        if (!known) [new addObject:item];
        [known ? changed : added addObject:[self _bn_resultFor:item]];
    }
    if (!added.count && !changed.count && !removed.count) return;
    [self _bn_change:^{
        for (NSMetadataItem *item in [self->_found objectsAtIndexes:gone]) [self->_replacements removeObjectForKey:item];
        [self->_found removeObjectsAtIndexes:gone];
        [self->_found addObjectsFromArray:new];
        [self _bn_sort];
    }];
    [self _bn_post:NSMetadataQueryDidUpdateNotification info:@{
        NSMetadataQueryUpdateAddedItemsKey : added, NSMetadataQueryUpdateChangedItemsKey : changed, NSMetadataQueryUpdateRemovedItemsKey : removed
    }];
}

- (id)_bn_resultFor:(NSMetadataItem *)item {
    if (![_delegate respondsToSelector:@selector(metadataQuery:replacementObjectForResultObject:)]) return item;
    id result = [_replacements objectForKey:item];
    if (!result) {
        result = [_delegate metadataQuery:self replacementObjectForResultObject:item] ?: item;
        [_replacements setObject:result forKey:item];
    }
    return result;
}
- (id)_bn_value:(NSString *)attribute of:(NSMetadataItem *)item {
    id value = [item valueForAttribute:attribute];
    if (value && [_delegate respondsToSelector:@selector(metadataQuery:replacementValueForAttribute:value:)])
        value = [_delegate metadataQuery:self replacementValueForAttribute:attribute value:value];
    return value;
}
- (NSUInteger)resultCount { return _found.count; }
- (id)resultAtIndex:(NSUInteger)index { return [self _bn_resultFor:_found[index]]; }
- (NSArray *)results {
    NSMutableArray *all = [NSMutableArray array];
    for (NSMetadataItem *item in _found) [all addObject:[self _bn_resultFor:item]];
    return all;
}
- (NSUInteger)indexOfResult:(id)result { return [self.results indexOfObject:result]; }
- (void)enumerateResultsUsingBlock:(void (^)(id, NSUInteger, BOOL *))block { [self enumerateResultsWithOptions:0 usingBlock:block]; }
- (void)enumerateResultsWithOptions:(NSEnumerationOptions)options usingBlock:(void (^)(id, NSUInteger, BOOL *))block {
    [self disableUpdates];
    [self.results enumerateObjectsWithOptions:options usingBlock:block];
    [self enableUpdates];
}
- (id)valueOfAttribute:(NSString *)attribute forResultAtIndex:(NSUInteger)index { return [self _bn_value:attribute of:_found[index]]; }

/* The items by an attribute's values, in the order the values first come. */
- (void)_bn_split:(NSArray *)items by:(NSString *)attribute into:(void (^)(id value, NSArray *items))into {
    NSMutableOrderedSet *values = [NSMutableOrderedSet orderedSet];
    NSMutableArray<NSMutableArray *> *parts = [NSMutableArray array];
    for (NSMetadataItem *item in items) {
        id value = [self _bn_value:attribute of:item] ?: [NSNull null];
        NSUInteger at = [values indexOfObject:value];
        if (at == NSNotFound) {
            at = values.count;
            [values addObject:value];
            [parts addObject:[NSMutableArray array]];
        }
        [parts[at] addObject:item];
    }
    for (NSUInteger i = 0; i < parts.count; i++) into(values[i], parts[i]);
}
- (NSDictionary *)valueLists {
    NSMutableDictionary *lists = [NSMutableDictionary dictionary];
    for (NSString *attribute in _valueListAttributes) {
        NSMutableArray *list = lists[attribute] = [NSMutableArray array];
        [self _bn_split:_found by:attribute into:^(id value, NSArray *items) {
            NSMetadataQueryAttributeValueTuple *one = [NSMetadataQueryAttributeValueTuple new];
            one.attribute = attribute;
            one.value = value == [NSNull null] ? nil : value;
            one.count = items.count;
            [list addObject:one];
        }];
    }
    return lists;
}
- (NSArray *)_bn_groups:(NSArray *)items by:(NSArray<NSString *> *)attributes {
    if (!attributes.count) return nil;
    NSMutableArray *groups = [NSMutableArray array];
    [self _bn_split:items by:attributes[0] into:^(id value, NSArray *part) {
        NSMetadataQueryResultGroup *group = [NSMetadataQueryResultGroup new];
        NSMutableArray *results = [NSMutableArray array];
        for (NSMetadataItem *item in part) [results addObject:[self _bn_resultFor:item]];
        group.attribute = attributes[0];
        group.value = value;
        group.results = results;
        group.subgroups = [self _bn_groups:part by:[attributes subarrayWithRange:NSMakeRange(1, attributes.count - 1)]];
        [groups addObject:group];
    }];
    return groups;
}
- (NSArray *)groupedResults { return [self _bn_groups:_found by:_groupingAttributes] ?: @[]; }
@end
