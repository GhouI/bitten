/* MediaPlayer: process-local now-playing metadata, artwork, and remote
 * command registration. OS-level MPRIS/media-key integration is not attached. */
#import <MediaPlayer/MediaPlayer.h>
#import <objc/message.h>

NSString *const MPMediaItemPropertyPersistentID = @"persistentID";
NSString *const MPMediaItemPropertyMediaType = @"mediaType";
NSString *const MPMediaItemPropertyTitle = @"title";
NSString *const MPMediaItemPropertyAlbumTitle = @"albumTitle";
NSString *const MPMediaItemPropertyAlbumPersistentID = @"albumPID";
NSString *const MPMediaItemPropertyArtist = @"artist";
NSString *const MPMediaItemPropertyArtistPersistentID = @"artistPID";
NSString *const MPMediaItemPropertyAlbumArtist = @"albumArtist";
NSString *const MPMediaItemPropertyGenre = @"genre";
NSString *const MPMediaItemPropertyComposer = @"composer";
NSString *const MPMediaItemPropertyPlaybackDuration = @"playbackDuration";
NSString *const MPMediaItemPropertyAlbumTrackNumber = @"albumTrackNumber";
NSString *const MPMediaItemPropertyAlbumTrackCount = @"albumTrackCount";
NSString *const MPMediaItemPropertyDiscNumber = @"discNumber";
NSString *const MPMediaItemPropertyDiscCount = @"discCount";
NSString *const MPMediaItemPropertyArtwork = @"artwork";
NSString *const MPMediaItemPropertyComments = @"comments";
NSString *const MPMediaItemPropertyAssetURL = @"assetURL";
NSString *const MPMediaItemPropertyPodcastTitle = @"podcastTitle";

NSString *const MPNowPlayingInfoPropertyElapsedPlaybackTime = @"MPNowPlayingInfoPropertyElapsedPlaybackTime";
NSString *const MPNowPlayingInfoPropertyPlaybackRate = @"MPNowPlayingInfoPropertyPlaybackRate";
NSString *const MPNowPlayingInfoPropertyDefaultPlaybackRate = @"MPNowPlayingInfoPropertyDefaultPlaybackRate";
NSString *const MPNowPlayingInfoPropertyPlaybackQueueIndex = @"MPNowPlayingInfoPropertyPlaybackQueueIndex";
NSString *const MPNowPlayingInfoPropertyPlaybackQueueCount = @"MPNowPlayingInfoPropertyPlaybackQueueCount";
NSString *const MPNowPlayingInfoPropertyChapterNumber = @"MPNowPlayingInfoPropertyChapterNumber";
NSString *const MPNowPlayingInfoPropertyChapterCount = @"MPNowPlayingInfoPropertyChapterCount";
NSString *const MPNowPlayingInfoPropertyIsLiveStream = @"MPNowPlayingInfoPropertyIsLiveStream";
NSString *const MPNowPlayingInfoPropertyPlaybackProgress = @"MPNowPlayingInfoPropertyPlaybackProgress";
NSString *const MPNowPlayingInfoPropertyMediaType = @"MPNowPlayingInfoPropertyMediaType";
NSString *const MPNowPlayingInfoPropertyExternalContentIdentifier = @"MPNowPlayingInfoPropertyExternalContentIdentifier";
NSString *const MPNowPlayingInfoPropertyExternalUserProfileIdentifier = @"MPNowPlayingInfoPropertyExternalUserProfileIdentifier";
NSString *const MPNowPlayingInfoPropertyServiceIdentifier = @"MPNowPlayingInfoPropertyServiceIdentifier";
NSString *const MPNowPlayingInfoPropertyAssetURL = @"MPNowPlayingInfoPropertyAssetURL";
NSString *const MPNowPlayingInfoPropertyCurrentPlaybackDate = @"MPNowPlayingInfoPropertyCurrentPlaybackDate";

@implementation MPNowPlayingInfoCenter {
    NSDictionary<NSString *, id> *_nowPlayingInfo;
    MPNowPlayingPlaybackState _playbackState;
}
+ (MPNowPlayingInfoCenter *)defaultCenter {
    static MPNowPlayingInfoCenter *center;
    static dispatch_once_t once;
    dispatch_once(&once, ^{ center = [MPNowPlayingInfoCenter new]; });
    return center;
}
- (NSDictionary<NSString *, id> *)nowPlayingInfo {
    @synchronized(self) { return _nowPlayingInfo; }
}
- (void)setNowPlayingInfo:(NSDictionary<NSString *, id> *)info {
    NSDictionary<NSString *, id> *copied = [info copy];
    @synchronized(self) { _nowPlayingInfo = copied; }
}
- (MPNowPlayingPlaybackState)playbackState {
    @synchronized(self) { return _playbackState; }
}
- (void)setPlaybackState:(MPNowPlayingPlaybackState)state {
    @synchronized(self) { _playbackState = state; }
}
@end

@implementation MPMediaItemArtwork {
    NSImage *(^_request)(NSSize);
}
- (instancetype)initWithImage:(NSImage *)image {
    if (!image) return nil;
    return [self initWithBoundsSize:image.size requestHandler:^NSImage *(NSSize size) {
        if (NSEqualSizes(size, image.size)) return image;
        return [NSImage imageWithSize:size flipped:NO drawingHandler:^BOOL(NSRect rect) {
            [image drawInRect:rect];
            return YES;
        }];
    }];
}
- (instancetype)initWithBoundsSize:(NSSize)size requestHandler:(NSImage *(^)(NSSize))requestHandler {
    if ((self = [super init])) {
        _boundsSize = size;
        _request = [requestHandler copy];
    }
    return self;
}
- (NSImage *)imageWithSize:(NSSize)size { return _request ? _request(size) : nil; }
@end

@implementation MPRemoteCommandEvent
- (instancetype)_initWithCommand:(MPRemoteCommand *)command {
    if ((self = [super init])) {
        _command = command;
        _timestamp = [[NSDate date] timeIntervalSinceReferenceDate];
    }
    return self;
}
@end

@implementation MPChangePlaybackPositionCommandEvent
@end

@implementation MPChangePlaybackRateCommandEvent
@end

@implementation MPSkipIntervalCommandEvent
@end

@implementation MPSeekCommandEvent
@end

@implementation MPChangeRepeatModeCommandEvent
@end

@implementation MPChangeShuffleModeCommandEvent
@end

@interface _MPRemoteCommandTarget : NSObject {
  @public
    __weak id _target;
    SEL _action;
    MPRemoteCommandHandlerStatus (^_handler)(MPRemoteCommandEvent *);
    BOOL _isBlock;
}
@end
@implementation _MPRemoteCommandTarget
@end

@implementation MPRemoteCommand {
    NSMutableArray<_MPRemoteCommandTarget *> *_targets;
}
- (instancetype)init {
    if ((self = [super init])) {
        _enabled = YES;
        _targets = [NSMutableArray array];
    }
    return self;
}
- (void)_pruneDeadTargetsLocked {
    for (NSInteger i = (NSInteger)_targets.count - 1; i >= 0; i--) {
        _MPRemoteCommandTarget *entry = _targets[(NSUInteger)i];
        if (!entry->_isBlock && !entry->_target) [_targets removeObjectAtIndex:(NSUInteger)i];
    }
}
- (void)addTarget:(id)target action:(SEL)action {
    if (!target || !action) return;
    @synchronized(self) {
        [self _pruneDeadTargetsLocked];
        for (_MPRemoteCommandTarget *entry in _targets) {
            if (!entry->_isBlock && entry->_target == target && entry->_action == action) return;
        }
        _MPRemoteCommandTarget *entry = [_MPRemoteCommandTarget new];
        entry->_target = target;
        entry->_action = action;
        [_targets addObject:entry];
    }
}
- (void)removeTarget:(id)target action:(SEL)action {
    @synchronized(self) {
        if (!target) {
            [_targets removeAllObjects];
            return;
        }
        for (NSInteger i = (NSInteger)_targets.count - 1; i >= 0; i--) {
            _MPRemoteCommandTarget *entry = _targets[(NSUInteger)i];
            if (entry->_isBlock) {
                if (!action && entry == target) [_targets removeObjectAtIndex:(NSUInteger)i];
            } else {
                id t = entry->_target;
                if (!t || (t == target && (!action || entry->_action == action)))
                    [_targets removeObjectAtIndex:(NSUInteger)i];
            }
        }
    }
}
- (void)removeTarget:(id)target { [self removeTarget:target action:NULL]; }
- (id)addTargetWithHandler:(MPRemoteCommandHandlerStatus (^)(MPRemoteCommandEvent *))handler {
    if (!handler) return nil;
    _MPRemoteCommandTarget *entry = [_MPRemoteCommandTarget new];
    entry->_isBlock = YES;
    entry->_handler = [handler copy];
    @synchronized(self) {
        [self _pruneDeadTargetsLocked];
        [_targets addObject:entry];
    }
    return entry;
}
- (NSUInteger)_bn_targetCount {
    @synchronized(self) {
        [self _pruneDeadTargetsLocked];
        return _targets.count;
    }
}
- (MPRemoteCommandHandlerStatus)_bn_invokeWithEvent:(MPRemoteCommandEvent *)event {
    NSArray<_MPRemoteCommandTarget *> *snapshot;
    @synchronized(self) {
        if (!_enabled) return MPRemoteCommandHandlerStatusCommandFailed;
        [self _pruneDeadTargetsLocked];
        snapshot = [_targets copy];
    }
    if (!snapshot.count) return MPRemoteCommandHandlerStatusCommandFailed;
    MPRemoteCommandEvent *ev = event ?: [[MPRemoteCommandEvent alloc] _initWithCommand:self];
    MPRemoteCommandHandlerStatus last = MPRemoteCommandHandlerStatusSuccess;
    for (_MPRemoteCommandTarget *entry in snapshot) {
        if (entry->_isBlock && entry->_handler) {
            last = entry->_handler(ev);
        } else {
            id target = entry->_target;
            if (target && entry->_action) {
                last = ((MPRemoteCommandHandlerStatus (*)(id, SEL, id))objc_msgSend)(target, entry->_action, ev);
            }
        }
    }
    return last;
}
@end

@implementation MPSkipIntervalCommand
- (instancetype)init {
    if ((self = [super init])) {
        _preferredIntervals = @[@15];
    }
    return self;
}
@end

@implementation MPFeedbackCommand
- (instancetype)init {
    if ((self = [super init])) {
        _localizedTitle = @"";
        _localizedShortTitle = @"";
    }
    return self;
}
@end

@implementation MPRatingCommand
@end

@implementation MPChangePlaybackRateCommand
- (instancetype)init {
    if ((self = [super init])) {
        _supportedPlaybackRates = @[];
    }
    return self;
}
@end

@implementation MPChangePlaybackPositionCommand
@end

@implementation MPChangeRepeatModeCommand
@end

@implementation MPChangeShuffleModeCommand
@end

@implementation MPChangeLanguageOptionCommand
@end

@implementation MPRemoteCommandCenter
+ (MPRemoteCommandCenter *)sharedCommandCenter {
    static MPRemoteCommandCenter *center;
    static dispatch_once_t once;
    dispatch_once(&once, ^{ center = [MPRemoteCommandCenter new]; });
    return center;
}
- (instancetype)init {
    if ((self = [super init])) {
        _pauseCommand = [MPRemoteCommand new];
        _playCommand = [MPRemoteCommand new];
        _stopCommand = [MPRemoteCommand new];
        _togglePlayPauseCommand = [MPRemoteCommand new];
        _enableLanguageOptionCommand = [MPRemoteCommand new];
        _disableLanguageOptionCommand = [MPRemoteCommand new];
        _changePlaybackRateCommand = [MPChangePlaybackRateCommand new];
        _changeRepeatModeCommand = [MPChangeRepeatModeCommand new];
        _changeShuffleModeCommand = [MPChangeShuffleModeCommand new];
        _nextTrackCommand = [MPRemoteCommand new];
        _previousTrackCommand = [MPRemoteCommand new];
        _skipForwardCommand = [MPSkipIntervalCommand new];
        _skipBackwardCommand = [MPSkipIntervalCommand new];
        _seekForwardCommand = [MPRemoteCommand new];
        _seekBackwardCommand = [MPRemoteCommand new];
        _changePlaybackPositionCommand = [MPChangePlaybackPositionCommand new];
        _ratingCommand = [MPRatingCommand new];
        _likeCommand = [MPFeedbackCommand new];
        _dislikeCommand = [MPFeedbackCommand new];
        _bookmarkCommand = [MPFeedbackCommand new];
    }
    return self;
}
@end
