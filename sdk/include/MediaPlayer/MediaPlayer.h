/* MediaPlayer: process-local now-playing metadata, artwork, and remote
 * command registration matching macOS MediaPlayer.framework APIs. */
#ifndef BITTEN_MEDIAPLAYER_H
#define BITTEN_MEDIAPLAYER_H
#import <AppKit/AppKit.h>

#pragma clang assume_nonnull begin

typedef NS_ENUM(NSUInteger, MPNowPlayingPlaybackState) {
    MPNowPlayingPlaybackStateUnknown = 0,
    MPNowPlayingPlaybackStatePlaying = 1,
    MPNowPlayingPlaybackStatePaused = 2,
    MPNowPlayingPlaybackStateStopped = 3,
    MPNowPlayingPlaybackStateInterrupted = 4,
};

typedef NS_ENUM(NSUInteger, MPNowPlayingInfoMediaType) {
    MPNowPlayingInfoMediaTypeNone = 0,
    MPNowPlayingInfoMediaTypeAudio = 1,
    MPNowPlayingInfoMediaTypeVideo = 2,
};

typedef NS_ENUM(NSInteger, MPRemoteCommandHandlerStatus) {
    MPRemoteCommandHandlerStatusSuccess = 0,
    MPRemoteCommandHandlerStatusNoSuchContent = 100,
    MPRemoteCommandHandlerStatusNoActionableNowPlayingItem = 110,
    MPRemoteCommandHandlerStatusDeviceNotFound = 120,
    MPRemoteCommandHandlerStatusCommandFailed = 200,
};

typedef NS_ENUM(NSInteger, MPRepeatType) {
    MPRepeatTypeOff = 0,
    MPRepeatTypeOne = 1,
    MPRepeatTypeAll = 2,
};

typedef NS_ENUM(NSInteger, MPShuffleType) {
    MPShuffleTypeOff = 0,
    MPShuffleTypeItems = 1,
    MPShuffleTypeCollections = 2,
};

typedef NS_ENUM(NSUInteger, MPSeekCommandEventType) {
    MPSeekCommandEventTypeBeginSeeking = 0,
    MPSeekCommandEventTypeEndSeeking = 1,
};

extern NSString *const MPMediaItemPropertyPersistentID;
extern NSString *const MPMediaItemPropertyMediaType;
extern NSString *const MPMediaItemPropertyTitle;
extern NSString *const MPMediaItemPropertyAlbumTitle;
extern NSString *const MPMediaItemPropertyAlbumPersistentID;
extern NSString *const MPMediaItemPropertyArtist;
extern NSString *const MPMediaItemPropertyArtistPersistentID;
extern NSString *const MPMediaItemPropertyAlbumArtist;
extern NSString *const MPMediaItemPropertyGenre;
extern NSString *const MPMediaItemPropertyComposer;
extern NSString *const MPMediaItemPropertyPlaybackDuration;
extern NSString *const MPMediaItemPropertyAlbumTrackNumber;
extern NSString *const MPMediaItemPropertyAlbumTrackCount;
extern NSString *const MPMediaItemPropertyDiscNumber;
extern NSString *const MPMediaItemPropertyDiscCount;
extern NSString *const MPMediaItemPropertyArtwork;
extern NSString *const MPMediaItemPropertyComments;
extern NSString *const MPMediaItemPropertyAssetURL;
extern NSString *const MPMediaItemPropertyPodcastTitle;

extern NSString *const MPNowPlayingInfoPropertyElapsedPlaybackTime;
extern NSString *const MPNowPlayingInfoPropertyPlaybackRate;
extern NSString *const MPNowPlayingInfoPropertyDefaultPlaybackRate;
extern NSString *const MPNowPlayingInfoPropertyPlaybackQueueIndex;
extern NSString *const MPNowPlayingInfoPropertyPlaybackQueueCount;
extern NSString *const MPNowPlayingInfoPropertyChapterNumber;
extern NSString *const MPNowPlayingInfoPropertyChapterCount;
extern NSString *const MPNowPlayingInfoPropertyIsLiveStream;
extern NSString *const MPNowPlayingInfoPropertyPlaybackProgress;
extern NSString *const MPNowPlayingInfoPropertyMediaType;
extern NSString *const MPNowPlayingInfoPropertyExternalContentIdentifier;
extern NSString *const MPNowPlayingInfoPropertyExternalUserProfileIdentifier;
extern NSString *const MPNowPlayingInfoPropertyServiceIdentifier;
extern NSString *const MPNowPlayingInfoPropertyAssetURL;
extern NSString *const MPNowPlayingInfoPropertyCurrentPlaybackDate;

@interface MPNowPlayingInfoCenter : NSObject
+ (MPNowPlayingInfoCenter *)defaultCenter;
@property (nullable, copy) NSDictionary<NSString *, id> *nowPlayingInfo;
@property MPNowPlayingPlaybackState playbackState;
@end

@interface MPMediaItemArtwork : NSObject
- (instancetype)initWithImage:(NSImage *)image;
- (instancetype)initWithBoundsSize:(NSSize)size requestHandler:(NSImage *(^)(NSSize size))requestHandler;
@property (readonly) NSSize boundsSize;
- (nullable NSImage *)imageWithSize:(NSSize)size;
@end

@class MPRemoteCommand;

@interface MPRemoteCommandEvent : NSObject
@property (nonatomic, readonly) MPRemoteCommand *command;
@property (nonatomic, readonly) NSTimeInterval timestamp;
@end

@interface MPChangePlaybackPositionCommandEvent : MPRemoteCommandEvent
@property (nonatomic, readonly) NSTimeInterval positionTime;
@end

@interface MPChangePlaybackRateCommandEvent : MPRemoteCommandEvent
@property (nonatomic, readonly) float playbackRate;
@end

@interface MPSkipIntervalCommandEvent : MPRemoteCommandEvent
@property (nonatomic, readonly) NSTimeInterval interval;
@end

@interface MPSeekCommandEvent : MPRemoteCommandEvent
@property (nonatomic, readonly) MPSeekCommandEventType type;
@end

@interface MPChangeRepeatModeCommandEvent : MPRemoteCommandEvent
@property (nonatomic, readonly) MPRepeatType repeatType;
@property (nonatomic, readonly) BOOL preservesRepeatMode;
@end

@interface MPChangeShuffleModeCommandEvent : MPRemoteCommandEvent
@property (nonatomic, readonly) MPShuffleType shuffleType;
@property (nonatomic, readonly) BOOL preservesShuffleMode;
@end

@interface MPRemoteCommand : NSObject
@property (nonatomic, assign, getter=isEnabled) BOOL enabled;
- (void)addTarget:(id)target action:(SEL)action;
- (void)removeTarget:(nullable id)target action:(nullable SEL)action;
- (void)removeTarget:(nullable id)target;
- (id)addTargetWithHandler:(MPRemoteCommandHandlerStatus (^)(MPRemoteCommandEvent *event))handler;
@end

@interface MPSkipIntervalCommand : MPRemoteCommand
@property (nonatomic, copy) NSArray<NSNumber *> *preferredIntervals;
@end

@interface MPFeedbackCommand : MPRemoteCommand
@property (nonatomic, assign, getter=isActive) BOOL active;
@property (nonatomic, copy) NSString *localizedTitle;
@property (nonatomic, copy) NSString *localizedShortTitle;
@end

@interface MPRatingCommand : MPRemoteCommand
@property (nonatomic, assign) float minimumRating;
@property (nonatomic, assign) float maximumRating;
@end

@interface MPChangePlaybackRateCommand : MPRemoteCommand
@property (nonatomic, copy) NSArray<NSNumber *> *supportedPlaybackRates;
@end

@interface MPChangePlaybackPositionCommand : MPRemoteCommand
@end

@interface MPChangeRepeatModeCommand : MPRemoteCommand
@property (nonatomic, assign) MPRepeatType currentRepeatType;
@end

@interface MPChangeShuffleModeCommand : MPRemoteCommand
@property (nonatomic, assign) MPShuffleType currentShuffleType;
@end

@interface MPChangeLanguageOptionCommand : MPRemoteCommand
@end

@interface MPRemoteCommandCenter : NSObject
+ (MPRemoteCommandCenter *)sharedCommandCenter;
@property (nonatomic, readonly) MPRemoteCommand *pauseCommand;
@property (nonatomic, readonly) MPRemoteCommand *playCommand;
@property (nonatomic, readonly) MPRemoteCommand *stopCommand;
@property (nonatomic, readonly) MPRemoteCommand *togglePlayPauseCommand;
@property (nonatomic, readonly) MPRemoteCommand *enableLanguageOptionCommand;
@property (nonatomic, readonly) MPRemoteCommand *disableLanguageOptionCommand;
@property (nonatomic, readonly) MPChangePlaybackRateCommand *changePlaybackRateCommand;
@property (nonatomic, readonly) MPChangeRepeatModeCommand *changeRepeatModeCommand;
@property (nonatomic, readonly) MPChangeShuffleModeCommand *changeShuffleModeCommand;
@property (nonatomic, readonly) MPRemoteCommand *nextTrackCommand;
@property (nonatomic, readonly) MPRemoteCommand *previousTrackCommand;
@property (nonatomic, readonly) MPSkipIntervalCommand *skipForwardCommand;
@property (nonatomic, readonly) MPSkipIntervalCommand *skipBackwardCommand;
@property (nonatomic, readonly) MPRemoteCommand *seekForwardCommand;
@property (nonatomic, readonly) MPRemoteCommand *seekBackwardCommand;
@property (nonatomic, readonly) MPChangePlaybackPositionCommand *changePlaybackPositionCommand;
@property (nonatomic, readonly) MPRatingCommand *ratingCommand;
@property (nonatomic, readonly) MPFeedbackCommand *likeCommand;
@property (nonatomic, readonly) MPFeedbackCommand *dislikeCommand;
@property (nonatomic, readonly) MPFeedbackCommand *bookmarkCommand;
@end

#pragma clang assume_nonnull end
#endif
