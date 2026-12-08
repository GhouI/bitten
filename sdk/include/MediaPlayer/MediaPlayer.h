#ifndef BITTEN_MEDIAPLAYER_H
#define BITTEN_MEDIAPLAYER_H
#import <AppKit/AppKit.h>

typedef NS_ENUM(NSUInteger, MPNowPlayingPlaybackState) {
    MPNowPlayingPlaybackStateUnknown = 0,
    MPNowPlayingPlaybackStatePlaying = 1,
    MPNowPlayingPlaybackStatePaused = 2,
    MPNowPlayingPlaybackStateStopped = 3,
    MPNowPlayingPlaybackStateInterrupted = 4,
};

extern NSString *const MPMediaItemPropertyAlbumTitle;
extern NSString *const MPMediaItemPropertyAlbumTrackNumber;
extern NSString *const MPMediaItemPropertyArtist;
extern NSString *const MPMediaItemPropertyArtwork;
extern NSString *const MPMediaItemPropertyPlaybackDuration;
extern NSString *const MPMediaItemPropertyTitle;
extern NSString *const MPNowPlayingInfoPropertyElapsedPlaybackTime;
extern NSString *const MPNowPlayingInfoPropertyIsLiveStream;
extern NSString *const MPNowPlayingInfoPropertyPlaybackProgress;
extern NSString *const MPNowPlayingInfoPropertyPlaybackRate;

@interface MPNowPlayingInfoCenter : NSObject
+ (instancetype)defaultCenter;
@property (nullable, copy) NSDictionary<NSString *, id> *nowPlayingInfo;
@property MPNowPlayingPlaybackState playbackState;
@end

@interface MPMediaItemArtwork : NSObject
- (instancetype)initWithImage:(NSImage *)image;
- (instancetype)initWithBoundsSize:(NSSize)size requestHandler:(NSImage *(^)(NSSize))requestHandler;
@property (readonly) NSSize boundsSize;
- (NSImage *)imageWithSize:(NSSize)size;
@end

#endif
