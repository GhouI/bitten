/* MediaPlayer's process-local now-playing metadata. This is not an
 * OS-level remote command or media-session integration. */
#import <MediaPlayer/MediaPlayer.h>

NSString *const MPMediaItemPropertyAlbumTitle = @"albumTitle";
NSString *const MPMediaItemPropertyAlbumTrackNumber = @"albumTrackNumber";
NSString *const MPMediaItemPropertyArtist = @"artist";
NSString *const MPMediaItemPropertyArtwork = @"artwork";
NSString *const MPMediaItemPropertyPlaybackDuration = @"playbackDuration";
NSString *const MPMediaItemPropertyTitle = @"title";
NSString *const MPNowPlayingInfoPropertyElapsedPlaybackTime = @"MPNowPlayingInfoPropertyElapsedPlaybackTime";
NSString *const MPNowPlayingInfoPropertyIsLiveStream = @"MPNowPlayingInfoPropertyIsLiveStream";
NSString *const MPNowPlayingInfoPropertyPlaybackProgress = @"MPNowPlayingInfoPropertyPlaybackProgress";
NSString *const MPNowPlayingInfoPropertyPlaybackRate = @"MPNowPlayingInfoPropertyPlaybackRate";

@implementation MPNowPlayingInfoCenter
+ (instancetype)defaultCenter {
    static MPNowPlayingInfoCenter *center;
    @synchronized(self) {
        if (!center) center = [MPNowPlayingInfoCenter new];
    }
    return center;
}
@end

@implementation MPMediaItemArtwork {
    NSImage *(^_request)(NSSize);
}
- (instancetype)initWithImage:(NSImage *)image {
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
